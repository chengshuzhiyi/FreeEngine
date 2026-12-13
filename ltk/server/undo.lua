--快照撤回系统

local Undo = {}
Undo.__index = Undo

-- 撤回栈最大深度
local MAX_DEPTH = 30

--- 玩家上需要快照的字段
local PLAYER_FIELDS = {
  -- 通用 / 基础
  "hp", "maxHp", "shield", "kingdom", "role_shown", "general", "deputyGeneral",
  "gender", "phase", "faceup", "chained", "dying", "dead", "drank", "rest",
  "role", "seat", "flag", "tag", "mark",
  -- 卡牌区域
  "player_cards", "special_cards", "equipSlots", "sealedSlots",
  -- 使用历史（记录的是事件 id，撤回后需裁剪）
  "cardUsedHistory", "skillUsedHistory", "skillBranchUsedHistory",
  -- 杂项
  "buddy_list", "surrendered", "mini_game_data",
  "phases", "phase_state", "phase_index",
}

--- 房间上需要快照的字段
local ROOM_FIELDS = {
  "tag", "banners", "extra_turn_list", "general_pile",
  "draw_pile", "discard_pile", "processing_area", "void",
  "card_place", "owner_map", "card_marks", "skill_costs",
  "status_skills",
  "next_print_card_id", "next_virt_card_id",
  "game_started", "game_finished",
}

--- 深拷贝。
---@param v any
---@param seen table|nil
---@return any
local function deepCopy(v, seen)
  if type(v) ~= "table" then return v end
  if getmetatable(v) ~= nil then return v end
  seen = seen or {}
  if seen[v] then return seen[v] end
  local r = {}
  seen[v] = r
  for k, val in pairs(v) do
    if type(k) == "table" then
      r[deepCopy(k, seen)] = deepCopy(val, seen)
    else
      r[k] = deepCopy(val, seen)
    end
  end
  return r
end

--- 就地替换一张表的内容，保持表引用不变（技能/闭包可能持有该表）
---@param dst table
---@param src table|nil
local function replaceTable(dst, src)
  for k in pairs(dst) do dst[k] = nil end
  for k, v in pairs(src or {}) do dst[k] = v end
end

--- 复制一个对象的全部字段（保留对象自身与其 metatable）
---@param obj table
---@param seen table|nil
---@return table
local function snapshotFields(obj, seen)
  local r = {}
  if type(obj) ~= "table" then return r end
  for k, v in pairs(obj) do r[k] = deepCopy(v, seen) end
  return r
end

--- 把快照字段写回原对象（保留 metatable）
---@param obj table
---@param data table
---@param seen table|nil
local function restoreFields(obj, data, seen)
  if type(obj) ~= "table" then return end
  for k in pairs(obj) do obj[k] = nil end
  for k, v in pairs(data or {}) do obj[k] = deepCopy(v, seen) end
end

--- 收集玩家 id 数组
---@param players table[]
---@return integer[]
local function playerIds(players)
  local ret = {}
  for _, p in ipairs(players) do table.insert(ret, p.id) end
  return ret
end

---@param room Room
function Undo:initialize(room)
  self.room = room
  self.stack = {}
  self.pending = nil
  self.vote_pending = nil
end

--- 是否允许撤回（房间设置）
---@return boolean
function Undo:enabled()
  return self.room ~= nil and not not self.room:getSettings("enableUndo")
end

-- 快照
--- 捕获一份完整快照
---@return table
function Undo:capture()
  local room = self.room
  local snap = { room = {}, players = {} }
  -- 共享seen同一张表
  local seen = {}

  for _, k in ipairs(ROOM_FIELDS) do
    snap.room[k] = deepCopy(room[k], seen)
  end

  snap.current_id = room.current and room.current.id or nil
  snap.alive_ids = playerIds(room.alive_players or {})
  snap.has_surrendered = room.hasSurrendered

  -- 随机数发生器状态
  if room._rng then
    snap.rng = { room._rng[1], room._rng[2], room._rng[3], room._rng[4] }
  end

  -- 撤回后要把之后的事件记录裁剪掉，
  local logic = room.logic
  if logic then
    snap.event_id = logic.current_event_id
    snap.trigger_event_id = logic.current_trigger_event_id
    -- 技能注册表
    snap.logic = {
      skills = { table.unpack(logic.skills or {}) },
      skill_table = deepCopy(logic.skill_table, seen),
      skill_priority_table = deepCopy(logic.skill_priority_table, seen),
    }
  else
    snap.event_id = 0
    snap.trigger_event_id = 0
  end

  for _, p in ipairs(room.players) do
    local ps = {}
    for _, k in ipairs(PLAYER_FIELDS) do
      ps[k] = deepCopy(p[k], seen)
    end

    -- 技能列表只保存引用数组，技能对象本身是全局共享的
    ps.player_skills = { table.unpack(p.player_skills or {}) }
    ps._fake_skills = { table.unpack(p._fake_skills or {}) }
    ps.prelighted_skills = { table.unpack(p.prelighted_skills or {}) }
    ps._manually_fake_skills = { table.unpack(p._manually_fake_skills or {}) }
    ps.derivative_skills = deepCopy(p.derivative_skills, seen)
    ps.virtual_equips = { table.unpack(p.virtual_equips or {}) }
    ps.card_tracker = snapshotFields(p.card_tracker, seen)

    snap.players[p.id] = ps
  end

  return snap
end

--- 裁剪事件流水
---@param logic Base.GameLogic
---@param event_id integer
local function trimEvents(logic, event_id)
  if logic.current_event_id > event_id then
    logic.current_event_id = event_id
  end
  for i = #logic.all_game_events, event_id + 1, -1 do
    logic.all_game_events[i] = nil
  end
  for _, list in pairs(logic.event_recorder) do
    if type(list) == "table" then
      for i = #list, 1, -1 do
        if list[i].id and list[i].id > event_id then
          table.remove(list, i)
        end
      end
    end
  end
end

--- 裁剪玩家身上的使用历史（记录的是事件 id）
---@param player ServerPlayer
---@param event_id integer
local function trimPlayerHistory(player, event_id)
  local function trimIds(ids)
    if type(ids) ~= "table" then return end
    for i = #ids, 1, -1 do
      if type(ids[i]) == "number" and ids[i] > event_id then
        table.remove(ids, i)
      end
    end
  end

  for _, ids in pairs(player.cardUsedHistory or {}) do trimIds(ids) end
  for _, ids in pairs(player.skillUsedHistory or {}) do trimIds(ids) end
  for _, branches in pairs(player.skillBranchUsedHistory or {}) do
    if type(branches) == "table" then
      for _, ids in pairs(branches) do trimIds(ids) end
    end
  end
end

--- 用快照覆盖房间状态
---@param snap table
function Undo:restore(snap)
  local room = self.room
  local seen = {}

  for _, k in ipairs(ROOM_FIELDS) do
    local v = deepCopy(snap.room[k], seen)
    if type(v) == "table" and type(room[k]) == "table" then
      replaceTable(room[k], v)
    else
      room[k] = v
    end
  end

  room.current = snap.current_id and room:getPlayerById(snap.current_id) or nil
  room.hasSurrendered = snap.has_surrendered

  local alive = {}
  for _, id in ipairs(snap.alive_ids or {}) do
    local p = room:getPlayerById(id)
    if p then table.insert(alive, p) end
  end
  room.alive_players = alive

  if room._rng and snap.rng then
    for i = 1, 4 do room._rng[i] = snap.rng[i] end
  end

  for _, p in ipairs(room.players) do
    local ps = snap.players[p.id]
    if ps then
      for _, k in ipairs(PLAYER_FIELDS) do
        local v = deepCopy(ps[k], seen)
        if type(v) == "table" and type(p[k]) == "table" then
          replaceTable(p[k], v)
        else
          p[k] = v
        end
      end

      p.player_skills = { table.unpack(ps.player_skills or {}) }
      p._fake_skills = { table.unpack(ps._fake_skills or {}) }
      p.prelighted_skills = { table.unpack(ps.prelighted_skills or {}) }
      p._manually_fake_skills = { table.unpack(ps._manually_fake_skills or {}) }
      p.derivative_skills = deepCopy(ps.derivative_skills, seen) or {}
      p.virtual_equips = { table.unpack(ps.virtual_equips or {}) }
      restoreFields(p.card_tracker, ps.card_tracker, seen)
    end
  end

  -- 座位/下家关系按新的数组顺序重建
  for i = 1, #room.players do
    local p = room.players[i]
    p.seat = i
    p.next = room.players[i + 1] or room.players[1]
  end

  local logic = room.logic
  if logic then
    trimEvents(logic, snap.event_id or 0)
    logic.current_trigger_event_id = snap.trigger_event_id or 0
    if snap.logic then
      -- 技能调度表也回到撤回点避免获得技能类操作残留触发
      replaceTable(logic.skill_table, deepCopy(snap.logic.skill_table, seen))
      replaceTable(logic.skill_priority_table, deepCopy(snap.logic.skill_priority_table, seen))
      logic.skills = { table.unpack(snap.logic.skills or {}) }
    end
  end
  for _, p in ipairs(room.players) do
    trimPlayerHistory(p, snap.event_id or 0)
  end

  -- 印卡：裁掉撤回点之后新印出来的牌，否则 id 会与回退后的 next_print_card_id 冲突
  if room.printed_cards and room.next_print_card_id then
    for id in pairs(room.printed_cards) do
      if id > room.next_print_card_id then
        room.printed_cards[id] = nil
        room.card_marks[id] = nil
      end
    end
  end

  -- 锁视缓存是瞬态的，清空即可
  if room.filtered_cards then replaceTable(room.filtered_cards, {}) end
end


-- 撤回栈
--- 建立撤回点：记录「本轮操作之前」的房间状态
---@param label string|nil
---@param owner ServerPlayer|nil @ 本撤回点属于谁（出牌阶段的执行者）
---@return table|nil
function Undo:checkpoint(label, owner)
  if not self:enabled() then return nil end

  local owner_id = owner and owner.id
  local top = self.stack[#self.stack]
  if top and not top.dirty and top.owner == owner_id then
    -- 本轮还没有产生操作，直接刷新该点（位置未变，状态可能被动变化）
    top.data = self:capture()
    top.label = label or top.label
    self:notifyState()
    return top
  end

  local entry = {
    label = label or "UndoPlayCard",
    owner = owner_id,
    data = self:capture(),
    dirty = false,
  }
  table.insert(self.stack, entry)
  if #self.stack > MAX_DEPTH then table.remove(self.stack, 1) end
  self:notifyState()
  return entry
end

--- 标记当前撤回点已被「一次真实操作」使用
function Undo:markDirty()
  local top = self.stack[#self.stack]
  if top and not top.dirty then
    top.dirty = true
    self:notifyState()
  end
end

--- 清空撤回栈
function Undo:clear()
  replaceTable(self.stack, {})
  self.vote_pending = nil
  self:notifyState()
end

--- 最近一个属于当前出牌阶段角色的可撤回点
---@return table|nil
function Undo:peek()
  local active = self:activePlayer()
  local active_id = active and active.id
  for i = #self.stack, 1, -1 do
    local e = self.stack[i]
    if e.dirty and e.owner == active_id then return e end
  end
  return nil
end

---@return boolean
function Undo:canUndo()
  if self.pending then
    -- 撤回因异常没能走完时超时后自动释放，否则按钮会永久置灰无法重试
    if os.getms() - (self.pending_time or 0) > 5000 then
      self.pending = nil
    else
      return false
    end
  end
  if self.vote_pending then return false end
  return self:peek() ~= nil
end

---@return string
function Undo:undoLabel()
  local entry = self:peek()
  return entry and entry.label or ""
end

--- 执行回滚：弹出最近一个可撤回点并覆盖房间状态
---@return table|nil
function Undo:rollback()
  local active = self:activePlayer()
  local active_id = active and active.id
  local idx
  for i = #self.stack, 1, -1 do
    local e = self.stack[i]
    if e.dirty and e.owner == active_id then idx = i break end
  end
  if not idx then return nil end

  local entry = self.stack[idx]
  for i = #self.stack, idx, -1 do
    table.remove(self.stack, i)
  end
  self:restore(entry.data)
  return entry
end


-- 对外流程
--- 当前真正处于出牌阶段的角色。
---@return ServerPlayer|nil
function Undo:activePlayer()
  local logic = self.room and self.room.logic
  if not logic or not logic.getCurrentEvent then return nil end
  local ev = logic:getCurrentEvent()
  while ev do
    local d = ev.data
    if type(d) == "table" and d.who ~= nil and type(d.phase) == "number" then
      if d.phase == Player.Play then return d.who end
      return nil
    end
    ev = ev.parent
  end
  return nil
end

--- 广播撤回按钮状态（只对正在执行出牌阶段的角色可用）
function Undo:notifyState()
  local room = self.room
  if not room or not room.players then return end
  local enabled = self:enabled() and room.game_started and not room.game_finished
  local can = enabled and self:canUndo()
  local label = self:undoLabel()
  local active = self:activePlayer()
  for _, p in ipairs(room.players) do
    p:doNotify("UndoState", {
      enabled = enabled,
      canUndo = can and (p == active) and not p.dead,
      label = label,
    })
  end
end

--- 收到撤回请求：设置 pending，唤醒当前挂起的协程，
---@param player ServerPlayer
---@return boolean
function Undo:request(player)
  local room = self.room
  if not self:enabled() then return false end
  if self.pending then
    -- 上一次撤回如果因为异常没有走完，超时后丢弃，避免按钮永久卡死
    if os.getms() - (self.pending_time or 0) <= 5000 then return false end
    self.pending = nil
  end
  if self.vote_pending then
    player:doNotify("ShowToast", Fk:translate("Undo vote in progress"))
    return false
  end
  if not room.game_started or room.game_finished then return false end
  -- 只能由正在执行出牌阶段的角色撤回
  if player ~= self:activePlayer() then
    player:doNotify("ShowToast", Fk:translate("Only the current player can undo"))
    return false
  end
  if not self:canUndo() then
    player:doNotify("ShowToast", Fk:translate("Nothing to undo"))
    return false
  end

  -- 需要表决的投票者：除发起者以外的在线真人玩家
  local voters = self:collectVoters(player)
  if #voters > 0 then
    self.vote_pending = { requester = player.id }
    self:notifyState()
    if not self:resumeRoom("undo_vote") then
      self.vote_pending = nil
      self:notifyState()
      return false
    end
    return true
  end

  -- 单人局直接回滚
  self.pending = { player = player.id }
  self.pending_time = os.getms()
  if not self:resumeRoom("undo") then
    self.pending = nil
    self:notifyState()
    return false
  end
  return true
end

--- 只有协程确实挂起时才允许 resume
---@param reason string
---@return boolean
function Undo:resumeRoom(reason)
  local room = self.room
  if not room.main_co or coroutine.status(room.main_co) ~= "suspended" then
    return false
  end
  room._resume_fn = Util.TrueFunc
  room:resume(reason)
  return true
end

--- 收集需要投票的玩家除发起者外的在线真人
---@param requester ServerPlayer
---@return ServerPlayer[]
function Undo:collectVoters(requester)
  local ret = {}
  for _, p in ipairs(self.room.players) do
    if p ~= requester and not p.dead and p.serverplayer and
      p.serverplayer:getState() == fk.Player_Online then
      table.insert(ret, p)
    end
  end
  return ret
end

--- 在协程内执行撤回表决
function Undo:runVote()
  local vote = self.vote_pending
  if not vote then return end
  self.vote_pending = nil

  local room = self.room
  local requester = room:getPlayerById(vote.requester)
  if not requester then return end

  local voters = self:collectVoters(requester)
  if #voters == 0 then
    self:acceptVote(requester)
    return
  end

  --这里只下发原始数据由客户端本地翻译拼装
  local req = Request:new(voters, "UndoVote")
  req.timeout = 30
  for _, p in ipairs(voters) do
    req:setData(p, {
      requester = requester.id,
      requester_name = requester._splayer and requester._splayer:getScreenName() or "",
      label = self:undoLabel(),
    })
    req:setDefaultReply(p, { agree = false })
  end

  local agree = 0
  for _, p in ipairs(voters) do
    local r = req:getResult(p)
    if type(r) == "table" and r.agree then agree = agree + 1 end
  end

  if agree >= #voters then
    self:acceptVote(requester)
  else
    self:rejectVote(requester, agree, #voters)
  end
end

--- 表决通过进入回滚流程
---@param requester ServerPlayer
function Undo:acceptVote(requester)
  local room = self.room
  room:sendLog({
    type = "#UndoVotePassed",
    from = requester.id,
  })
  room:doBroadcastNotify("UndoVoteEnd", { passed = true })
  self.pending = { player = requester.id }
  self.pending_time = os.getms()
end

--- 表决未通过放弃本次撤回
---@param requester ServerPlayer
---@param agree integer
---@param total integer
function Undo:rejectVote(requester, agree, total)
  local room = self.room
  room:doBroadcastNotify("UndoVoteEnd", { passed = false })
  room:doBroadcastNotify("ShowToast", Fk:translate("Undo vote failed"))
  room:sendLog({
    type = "#UndoVoteFailed",
    from = requester.id,
    arg = string.format("%d/%d", agree, total),
  })
  self:notifyState()
end

--- 回滚结束后的收尾：全量同步客户端
---@param entry table|nil
function Undo:finishRollback(entry)
  local room = self.room
  local requester = self.pending and self.pending.player
  self.pending = nil
  -- 重同步会连续下发大量通知，先清空过载计数，避免触发 doNotify 内部的 delay 死锁
  room.notify_count = 0

  -- 先记一条战报告知全场谁撤回了上一步
  room:sendLog({
    type = "#UndoRollback",
    from = requester,
  })

  self:notifyState()
  room:doBroadcastNotify("UndoRollback", {
    label = entry and entry.label or "",
  })

  -- 全量重建
  for _, p in ipairs(room.players) do
    p:reconnect()
  end
  self:notifyState()
end

---@param room Room
---@return table
local function new(room)
  local o = setmetatable({}, Undo)
  o:initialize(room)
  return o
end

return {
  new = new,
}
