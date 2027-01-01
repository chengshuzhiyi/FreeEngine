-- SPDX-License-Identifier: GPL-3.0-or-later

-- All functions in this file are used by Qml

function Translate(src)
  return Fk:translate(src)
end

function GetGameModes()
  local ret = {}
  for _, name in ipairs(Fk.package_names) do
    local pk = Fk.packages[name]
    for _, v in ipairs(pk.game_modes) do
      table.insert(ret, {
        name = Fk:translate(v.name),
        orig_name = v.name,
        minPlayer = v.minPlayer,
        maxPlayer = v.maxPlayer,
      })
    end
  end
  -- table.sort(ret, function(a, b) return a.name > b.name end)
  return ret
end

-- 重新创建Lua client，但是继承ClientBase之类的数据，将和游戏状态有关的数据抹杀
-- 继承的数据只要足以支持等待界面的房间就行
function ResetClientLua()
  local self = ClientInstance
  local client_klass = self.class --[[@as Client]]
  local cpp_client = self.client

  -- 最优先处理自己是旁观者时的返回房间
  if self.observing and (self.observer_player or self.observer_setup_data) then
    local t = self.observer_setup_data
    -- 对局旁观时本人已被注册为独立身份（observer_player，cpp player 以本人 id 常驻），
    -- 直接把 cpp self 切回本人即可；这避免了 addPlayer 覆盖本人，也避免了之后收到
    -- RemovePlayer(observee) 时 cpp removePlayer 对不存在玩家空指针崩溃。
    local selfp = self.observer_player and self.observer_player.player
    if not selfp and t then
      selfp = cpp_client:addPlayer(t[1], t[2], t[3])
      selfp:addTotalGameTime(t[4] or Self.player:getTotalGameTime())
    end
    if selfp then
      -- 先更新 Lua Self 再切 cpp self：cpp Client::changeSelf 会同步 emit self_changed，
      -- 触发 QML/Lua 刷新链；若此时 Lua Self 仍指向已退出的 observee，刷新逻辑可能
      -- 访问到已被移除的玩家（player.lua 报 “attempt to index a nil value”）。
      -- 先让 Lua Self 指向本人（对局旁观时已常驻 map 的稳定对象）即可避开该窗口。
      Self = self:createPlayer(selfp)
      cpp_client:changeSelf(selfp:getId())
    end
    self.observer_player = nil
    self.observer_setup_data = nil
  end
  local selfId = Self and Self.id or 0
  local staleIds = self._gameOverStaleIds
  local cpp_players = {}
  local seenIds = {}
  for _, p in ipairs(self.players) do
    local cp = p.player
    if cp then
      local pid = cp:getId()
      local st = cp:getState()
      -- 过滤上一局局末会被服务端清理的机器人(id <= 0)以及离线/逃跑的残影真人（旧服可能未广播 RemovePlayer），
      -- 若已记录 _gameOverStaleIds 则仅剔除局末残留项，保留局后新加入的下一局机器人，并按 id 去重。
      local shouldDrop
      if staleIds ~= nil then
        shouldDrop = (pid ~= selfId) and (staleIds[pid] == true)
      else
        local isOfflineGhost = (pid ~= selfId) and (st == fk.Player_Offline or st == fk.Player_Run)
        shouldDrop = (pid <= 0) or isOfflineGhost
      end
      if not shouldDrop and not seenIds[pid] then
        seenIds[pid] = true
        table.insert(cpp_players, { cp, p.ready, p.owner })
      end
    end
  end

  -- 保留旁观者列表（结构为 {0, player, id}），供返回房间旁观区域使用
  local observers = table.map(self.observers or {}, function(t)
    return { t[3], t[2]:getScreenName(), t[2]:getAvatar(), false, t[2]:getTotalGameTime() }
  end)

  local _data = self.enter_room_data

  self = client_klass:new(cpp_client) -- clear old client data
  self._gameEnded = false
  self._gameOverStaleIds = nil
  self.players = table.map(cpp_players, function(p)
    local cp = self:createPlayer(p[1])
    cp.ready = p[2]
    cp.owner = p[3]
    return cp
  end)
  self.alive_players = table.simpleClone(self.players)
  -- 注意如果在开战前的ob的话会取不到Self
  Self = self:getPlayerById(Self.id) or Self

  -- 恢复旁观者列表
  self.observers = table.map(observers, function(o)
    local id, name, avatar, gameTime = o[1], o[2], o[3], o[5]
    local player = {
      getId = function() return id end,
      getScreenName = function() return name end,
      getAvatar = function() return avatar end,
      getState = function() return fk.Player_Online end,
      getTotalGameTime = function() return gameTime end,
    }
    return { 0, player, id }
  end)

  self.enter_room_data = _data;
  local data = cbor.decode(_data)
  self.capacity = data[1]
  self.timeout = data[2]
  self.settings = data[3]

  -- 刷新 _players / _observers，供等待界面初始化使用
  local settings = self.settings
  settings._players = table.map(cpp_players, function(p)
    local cp = p[1]
    local gameData = {}
    for _, value in fk.qlist(cp:getGameData()) do
      table.insert(gameData, value)
    end
    return { cp:getId(), cp:getScreenName(), cp:getAvatar(),
             p[2] == true, cp:getTotalGameTime(), p[3] == true, gameData }
  end)

  -- FIXME 怎么混入三国杀要素了，非常坏
  self.disabled_packs = ClientInstance.disabled_packs
  self.disabled_generals = ClientInstance.disabled_generals
  self.disabled_cards = ClientInstance.disabled_cards
  ClientInstance = self
end

function GetCompNum()
  local c = ClientInstance
  if not c then return { minComp = 0, maxComp = 0, curComp = 0 } end
  -- 房间设置可能尚未就绪（刚进房/重连中），取不到模式时不能让函数抛错，
  -- 否则 WaitingRoom 的 checkCanAddRobot 会中断，canAddRobot 永远为 false，导致无法添加 AI。
  local ok, modeName = pcall(function() return c:getSettings('gameMode') end)
  if not ok then modeName = nil end

  local mode = Fk.game_modes[modeName] or Fk.game_modes["aaa_role_mode"]
  local capacity = c.capacity or 0
  local min, max
  if mode then
    min, max = mode.minComp, mode.maxComp
  end
  if type(min) ~= "number" then min = 0 end
  if type(max) ~= "number" then max = -1 end
  if min < 0 then min = capacity + min end
  if max < 0 then max = capacity + max end
  min = math.min(min, max) -- 最小值大于最大值时，取较小的
  local players = c.players or {}
  local compNum = #table.filter(players, function(pl) return pl.id < -1 end)
  return { minComp = min, maxComp = max, curComp = compNum }
end

function GetPlayerGameData(pid)
  local c = ClientInstance
  local p = c:getPlayerById(pid)
  if not p then return { 0, 0, 0, 0 } end
  local raw = p.player:getGameData()
  local ret = {}
  for _, i in fk.qlist(raw) do
    table.insert(ret, i)
  end
  table.insert(ret, p.player:getTotalGameTime())
  return ret
end

function SetPlayerGameData(pid, data)
  local c = ClientInstance
  local p = c:getPlayerById(pid)
  local total, win, run = table.unpack(data)
  p.player:setGameData(total, win, run)
  table.insert(data, 1, pid)
  ClientInstance:notifyUI("UpdateGameData", data)
end

function SetObserving(o)
  ClientInstance.observing = o
end

function SetReplaying(o)
  ClientInstance.replaying = o
end

function SetReplayingShowCards(o)
  ClientInstance.replaying_show = o
  if o then
    for _, p in ipairs(ClientInstance.players) do
      ClientInstance:notifyUI("PropertyUpdate", { p.id, "role_shown", true })
    end
  end
end

function CheckSurrenderAvailable()
  local curMode = ClientInstance:getSettings('gameMode')
  local mode = Fk.game_modes[curMode] or Fk.game_modes["aaa_role_mode"]
  local playedTime = os.time() - ClientInstance.gameStartTime
  return mode:surrenderFunc(playedTime, Self:getMark("@ControledBy") ~= 0 and Self:getMark("@ControledBy") or Self)
end

function CheckSurrenderNegotiationAvailable()
  local curMode = ClientInstance:getSettings('gameMode')
  local mode = Fk.game_modes[curMode] or Fk.game_modes["aaa_role_mode"]
  local playedTime = os.time() - ClientInstance.gameStartTime
  local player = Self:getMark("@ControledBy") ~= 0 and Self:getMark("@ControledBy") or Self
  return (mode:surrenderNegotiationFunc(playedTime, player))
end

function SaveRecord()
  local c = ClientInstance
  c.client:saveRecord(cbor.encode(c.record), c.record[2])
end

function GetQmlMark(mtype, name, p)
  local spec = Fk.qml_marks[mtype]
  if not spec then return {} end
  local value
  p = ClientInstance:getPlayerById(p)
  if p then
    local pile = p:getPile(name)
    if #pile > 0 then
      value = pile
    else
      value = p.mark[name]
    end
  else
    value = ClientInstance:getBanner(name)
  end
  if (not p) and (not value) or (value == 0) then return {} end
  local qmlData = spec.qml
  if type(qmlData) == "function" then
    qmlData = qmlData(name, value, p)
  elseif type(qmlData) == "table" then
    -- 避免所有qml全都要写function传入必须的值
    -- 如果不是函数的话，帮忙传入一下标记名、值和玩家id（如果有）
    local prop = qmlData.prop or {}
    prop.name = name
    prop.value = value
    prop.playerid = p and p.id
    qmlData.prop = prop
  end
  return {
    qml = qmlData,
    text = spec.how_to_show(name, value, p)
  }
end

local requestUIUpdating = false
function UpdateRequestUI(elemType, id, action, data)
  if requestUIUpdating then return end
  requestUIUpdating = true
  local h = ClientInstance.current_request_handler
  if not h then
    requestUIUpdating = false
    return
  end
  h.change = {}
  local finish = h:update(elemType, id, action, data)
  if not finish then
    h.scene:notifyUI()
  else
    h:_finish()
  end
  requestUIUpdating = false
end

function FinishRequestUI()
  local h = ClientInstance.current_request_handler
  if h then
    h:_finish()
    ClientInstance.current_request_handler = nil
  end
end

function GetPlayersAndObservers()
  local self = ClientInstance
  local ret = {}
  for _, p in ipairs(self.players) do
    local state = p.player:getState()
    if state == fk.Player_Run and p.dead then
      state = fk.Player_Offline
    end
    table.insert(ret, {
      id = table.contains(self.players, p) and p.id or p.player:getId(),
      general = p.general,
      deputy = p.deputyGeneral,
      name = p.player:getScreenName(),
      observing = table.contains(self.observers, p),
      state = state,
      avatar = p.player:getAvatar(),
      seat = p.seat,
    })
  end
  for _, p in ipairs(self.observers) do
    table.insert(ret, {
      id = p[2]:getId(),
      general = "",
      deputy = "",
      name = p[2]:getScreenName(),
      observing = true,
      state = fk.Player_Online,
      avatar = p[2]:getAvatar(),
      seat = -1,
    })
  end
  return ret
end

function ToUIString(v)
  local ok, obj = pcall(cbor.decode, v)
  if not ok then return "未知类型" end
  local mt = getmetatable(obj)
  if not mt then return "未知类型" end

  local f = mt.__touistring
  if f then
    local ret = f(obj)
    if type(ret) == "string" then
      return ret
    end
  end

  -- 这里故意返回中文
  return "未知类型"
end

local defaultQml = {
  -- 比照Qt.createComponent参数名而设
  uri = "QtQuick",
  name = "Rectangle",

  -- 或者可以写QML文件路径
  url = nil,

  -- 比照Component.createObject
  prop = {
    width = 80,
    height = 100,
    color = "green",
  },
}

function ToQml(v)
  local ok, obj = pcall(cbor.decode, v)
  if not ok then return defaultQml end
  local mt = getmetatable(obj)
  if not mt then return defaultQml end

  local f = mt.__toqml
  if f then
    local ret = f(obj)
    if type(ret) == "table" then
      return ret
    end
  end

  return defaultQml
end

local W = require "ui_emu.preferences"

function GetUIDataOfSettings(mode, settings, isBoardGame)
  local ui_settings
  if isBoardGame then
    local bg = Fk:getBoardGame(mode)
    ui_settings = bg and bg.ui_settings
  else
    local gm = Fk.game_modes[mode]
    ui_settings = gm and gm.ui_settings
  end

  if not ui_settings then return {} end
  return W.toQmlData(ui_settings, settings)
end

