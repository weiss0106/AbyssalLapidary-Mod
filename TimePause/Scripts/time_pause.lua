-- 通用逻辑：开关状态与读写，不依赖 UE4SS
local M = {}
M.__index = M

function M.new(store)
    return setmetatable({ store = store, enabled = false }, M)
end

function M:load()
    self.enabled = self.store.read() == "1"
end

function M:set(on)
    on = on and true or false
    if on == self.enabled then return false end
    self.enabled = on
    self.store.write(on and "1" or "0")
    return true
end

function M:value()
    return self.enabled and "true" or "false"
end

function M.parse(value)
    return value == "true"
end

return M
