---@class TaskDefSpec
---@field type string
---@field handler fun(task: Task)
---@field allow_client? boolean

---@class TaskDef: Object
---@field type string
---@field allow_client boolean
local TaskDef = class("TaskDef")

function TaskDef:initialize(tp, allow_client)
  self.type = tp
  -- 仅当扩展显式写 allow_client = false 时才禁止客户端调用。
  self.allow_client = (allow_client ~= false)
end

---@param task Task
function TaskDef.handler(task)
end

return TaskDef
