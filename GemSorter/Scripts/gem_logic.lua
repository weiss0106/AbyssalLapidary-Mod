-- gem_logic.lua
-- 纯逻辑：读属性、按条件筛选。不依赖 UE4SS。

local M = {}

-- 按字段名列表逐层取值；reader(obj, field) 负责取单个字段
function M.read_path(obj, path, reader)
    local cur = obj
    for _, field in ipairs(path) do
        if cur == nil then return nil end
        local ok, value = pcall(reader, cur, field)
        if not ok then return nil end
        cur = value
    end
    return cur
end

-- 读出一块石头的全部属性，读不到的为 nil。
-- def 的写法：{ path = { "字段", ... } } 读字段；{ call = "函数名" } 交给 caller(item, def) 调用游戏函数。
function M.read_attributes(item, attrConfig, reader, normalize, caller)
    local result = {}
    for key, def in pairs(attrConfig) do
        local raw
        if def.call then
            if caller then
                local ok, v = pcall(caller, item, def)
                if ok then raw = v end
            end
        elseif def.path then
            raw = M.read_path(item, def.path, reader)
        end
        if normalize then raw = normalize(raw) end
        result[key] = raw
    end
    return result
end

-- 单个条件：{ min, max, minExclusive } 数值区间；{ is = { 值, ... } } 等于其中之一；
-- { unknownOnly = true } 只命中读不到值的石头。读不到值的石头不命中其他条件。
function M.match_condition(value, cond)
    if cond == nil then return true end
    if cond.unknownOnly then return value == nil end
    if value == nil then return false end
    if cond.min ~= nil then
        if cond.minExclusive then
            if not (value > cond.min) then return false end
        elseif not (value >= cond.min) then return false end
    end
    if cond.max ~= nil and not (value <= cond.max) then return false end
    if cond.is ~= nil then
        for _, v in ipairs(cond.is) do
            if tostring(v) == tostring(value) then return true end
        end
        return false
    end
    return true
end

-- 所有条件同时满足才算命中
function M.match_all(attrs, filters)
    for key, cond in pairs(filters or {}) do
        if not M.match_condition(attrs[key], cond) then return false end
    end
    return true
end

function M.split_by_filter(entries, filters)
    local hit, miss = {}, {}
    for _, e in ipairs(entries) do
        if M.match_all(e.attrs, filters) then hit[#hit + 1] = e else miss[#miss + 1] = e end
    end
    return hit, miss
end

return M
