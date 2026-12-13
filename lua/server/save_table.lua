-- SPDX-License-Identifier: GPL-3.0-or-later
-- A schema declares actual SQLite columns. JSON here is only the RPC envelope.
---@class SaveSchema
---@field package string 扩展名
---@field name string 表名
---@field fields table<string, "integer"|"real"|"text"|"boolean"> 可空列
---@field indexes? string[] 每项建立一个以归属为前缀的索引

---@class SaveQuery
---@field where? table<string, any> 字段等值或范围条件
---@field fields? string[] 只返回这些列和 id
---@field orderBy? string 默认按 id 排序
---@field desc? boolean 降序
---@field limit? integer 每页 1 到 128 行
---@field offset? integer 跳过前几行

---@class SaveTable
local SaveTable = {}
SaveTable.__index = SaveTable

function SaveTable.new(backend, room, scope, schema)
  return setmetatable({
    backend = backend, room = room, scope = scope, schema = schema,
  }, SaveTable)
end

-- Keep Lua 5.4 integers intact. The legacy json.encode rounds numbers to 14
-- significant digits. Changing its behaviour would also change old saves.
local function encode(v, depth)
  if type(v) == "number" then
    if math.type(v) == "integer" then return tostring(v) end
    assert(v > -math.huge and v < math.huge)
    return string.format("%.17g", v)
  end
  if type(v) ~= "table" then return json.encode(v) end
  assert(depth < 8)
  local array = v[1] ~= nil or next(v) == nil
  local parts, n = {}, 0
  for k, value in pairs(v) do
    n = n + 1
    if array then
      assert(math.type(k) == "integer" and k >= 1 and k <= #v)
      parts[k] = encode(value, depth + 1)
    else
      assert(type(k) == "string")
      parts[n] = json.encode(k) .. ":" .. encode(value, depth + 1)
    end
  end
  if array then
    assert(n == #v)
    return "[" .. table.concat(parts, ",") .. "]"
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

-- All operations return (result, nil) or (nil, code, details).
-- Do not send a write if the caller could not suspend for its completion.
local function request(self, command)
  local backend = self.backend
  if type(backend) ~= "table" or not backend.saveTables or
      type(backend.saveTableRequest) ~= "function" then return nil, "unsupported" end
  if not coroutine.isyieldable() then return nil, "not_yieldable" end
  local ok, payload = pcall(encode, { schema = self.schema, command = command }, 0)
  if not ok then return nil, "invalid" end
  if #payload > 65536 then return nil, "too_large" end
  local tag = backend:saveTableRequest(self.scope, payload)
  if tag == "too_large" then return nil, tag end
  if type(tag) ~= "string" or not tag:match("^table:%d+:$") then return nil, "unavailable" end
  local function matches(reason)
    return type(reason) == "string" and reason:sub(1, #tag) == tag
  end
  local reason
  repeat
    if self.room then
      reason = self.room:yield(matches)
    else
      reason = coroutine.yield("__handleRequest")
    end
  until matches(reason)
  local decoded, reply = pcall(json.decode, reason:sub(#tag + 1))
  if not decoded or type(reply) ~= "table" or type(reply.status) ~= "string" then
    return nil, "invalid_response"
  end
  if reply.status ~= "ok" then return nil, reply.status, reply end
  return reply.result, nil
end

--- Read one record. id is always included. An absent row returns nil, "not_found".
function SaveTable:get(id, fields)
  return request(self, { op = "get", id = id, fields = fields })
end

--- Project selected fields and filter, order or page rows on the server.
---@param options? SaveQuery
function SaveTable:list(options)
  if options ~= nil and type(options) ~= "table" then return nil, "invalid" end
  local cmd = { op = "list" }
  for k, v in pairs(options or {}) do
    if k == "op" then return nil, "invalid" end
    cmd[k] = v
  end
  return request(self, cmd)
end

function SaveTable:count(where)
  return request(self, { op = "count", where = where })
end

--- Insert or update only the supplied fields. Use {add = n} for numeric deltas,
--- {unset = true} to clear a column. Omitted fields are not overwritten.
function SaveTable:save(id, values)
  return request(self, { op = "save", id = id, values = values })
end

function SaveTable:insert(id, values)
  return request(self, { op = "insert", id = id, values = values })
end

function SaveTable:update(id, values)
  return request(self, { op = "update", id = id, values = values })
end

function SaveTable:delete(id)
  return request(self, { op = "delete", id = id })
end

--- One transaction. A failed command rolls back the batch and returns its 1-based index in details.at.
function SaveTable:batch(commands)
  return request(self, { op = "batch", commands = commands })
end

return SaveTable
