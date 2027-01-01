---@class Task: Object
---@field id integer
---@field co any
---@field type string
---@field data string
---@field player TaskPlayer?
---@field cServer any
---@field cTask any
local Task = class("Task")

local TaskPlayer = require "server.taskplayer"

function Task:initialize(cServer, cTask)
  self.cServer = cServer
  self.cTask = cTask

  self.id = cTask:getId()
  self.type = cTask:getTaskType()
  local rawData = cTask:getData()
  if type(rawData) ~= "string" or #rawData == 0 then
    self._init_error = "invalid_data"
    fk.qWarning("invalid task data on task initialization for task " .. tostring(self.id))
  else
    local ok, data = pcall(cbor.decode, rawData)
    if ok then
      self.data = data
    else
      self._init_error = "cbor_decode_failed"
      fk.qWarning("cbor decode error on task initialization for task " .. tostring(self.id))
    end
  end
  local p = cTask:getPlayer()
  if p then
    self.player = TaskPlayer:new(p, self)
  end

  -- 任务来源与玩家当前是否在线分开判断：
  -- 当前 asio 服务端下发数据不含 isInternal/userConnId 字段时无法区分任务来源，
  -- 沿用旧版放行逻辑以兼容现有服务端与扩展任务；仅当服务端明确提供这两个字段时，
  -- 才按内部任务（isInternal == true 且 userConnId == 0）与客户端任务区分权限。
  local internalFlag, connId
  if type(cTask.isInternal) == "function" and type(cTask.getUserConnId) == "function" then
    internalFlag = cTask:isInternal()
    connId = cTask:getUserConnId()
  end
  local hasSourceMeta = (internalFlag ~= nil) and (connId ~= nil)
  local isExplicitInternal = hasSourceMeta and internalFlag == true
    and type(connId) == "number" and connId == 0
  self.is_client_task = hasSourceMeta and not isExplicitInternal
end

-- 和Room:resume如出一辙 反正是管理协程
function Task:resume(reason)
  if reason == "abort" then
    if self.co then
      pcall(coroutine.close, self.co)
      self.co = nil
    end
    return true
  end

  if self._init_error then
    fk.qWarning(string.format("Task '%s' stopped due to initialization error: %s",
      tostring(self.type), tostring(self._init_error)))
    return true
  end

  if not self.co then
    local def = Fk:getTaskDef(self.type)
    local handler
    local isClientTask = (self.is_client_task ~= false)
    -- 客户端任务：发起玩家离线时终止执行；任务显式声明 allow_client = false 时也拒绝执行
    if isClientTask and not self.player then
      fk.qWarning(string.format("Client task '%s' stopped because initiating player is offline.", tostring(self.type)))
      return true
    end
    if def and type(def.handler) == "function" and (not isClientTask or def.allow_client ~= false) then
      handler = def.handler
    else
      fk.qWarning(string.format("Task of type '%s' not found or not allowed (client=%s), won't do anything!",
        tostring(self.type), tostring(isClientTask)))
      return true
    end
    self.co = coroutine.create(function()
      handler(self)
    end)
  end

  local main_co = self.co

  do
    local ret, err_msg, rest_time = coroutine.resume(main_co, reason)

    -- handle error
    if ret == false then
      fk.qCritical(err_msg .. "\n" .. debug.traceback(main_co))
      goto FIN
    end

    if rest_time == "over" then
      goto FIN
    end

    if coroutine.status(main_co) == "dead" then
      goto FIN
    end

    return false, rest_time
  end

  ::FIN::
  return true
end

--- 延迟一段时间。
---@param ms integer @ 要延迟的毫秒数
function Task:delay(ms)
  self.cTask:delay(math.ceil(ms))
  coroutine.yield("__handleRequest", ms)
end

--- 全局存档
---@param key string 存档名
---@param data table
function Task:saveGlobalState(key, data)
  local ok, jsonData = pcall(json.encode, data)
  if ok then
    local ret = self.cTask:saveGlobalState(key, jsonData)
    if type(ret) == "boolean" then
      coroutine.yield("__handleRequest")
    end
  else
    fk.qWarning("Failed to encode global save data: " .. jsonData)
  end
end

--- 获取全局存档
---@param key string 存档名
---@return table @ 不存在返回空表
function Task:getGlobalSaveState(key)
  local data = self.cTask:getGlobalSaveState(key)
  if type(data) == "boolean" then
    data = coroutine.yield("__handleRequest")
  end
  local ok, result = pcall(json.decode, data or "{}")
  if ok then
    return result
  else
    fk.qWarning("Failed to decode global save data: " .. result)
    return {}
  end
end

local SaveTable = require "server.save_table"

--- 绑定服务器共享的扩展存档表。
---@param schema SaveSchema
---@return SaveTable
function Task:globalSaveTable(schema)
  return SaveTable.new(self.cTask, nil, "task", schema)
end

return Task
