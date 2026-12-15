-- gem_logic.lua
-- 纯逻辑：读属性、排序、筛选。不依赖 UE4SS，可以在普通 Lua 5.4 里单独测试。
-- 和游戏打交道的部分（取对象、取字段）通过 reader 参数注入。

local M = {}

-- 五个属性的固定顺序，热键 Ctrl+1..5 按这个顺序对应
M.ATTRIBUTE_ORDER = { "weight", "damage", "impurity", "attraction", "category", "color", "name" }

-- 按 path（字段名列表）一层层往下取值。
-- reader(obj, fieldName) 负责从一个对象里取一个字段，游戏里用 UE4SS，测试里用普通 table。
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

-- 读出一块石头的全部五个属性，返回 { weight = 12.3, damage = 0.1, ... }
-- 读不到的属性为 nil。attrConfig 来自 config.lua 的 attributes。
-- def 有两种写法：
--   { path = { "字段", "子字段" } }                 读字段
--   { call = "函数名", out = "输出参数名" }          调用游戏函数（out 省略则取返回值）
-- 可选：invert = true 表示取 1 - 值；scale = 系数
-- caller(item, def) 负责调用游戏函数，只在 def.call 存在时用到。
function M.read_attributes(item, attrConfig, reader, normalize, caller)
    local result = {}
    for key, def in pairs(attrConfig) do
        local raw
        if def.disabled then
            raw = nil
        elseif def.call then
            if caller then
                local ok, v = pcall(caller, item, def)
                if ok then raw = v end
            end
        elseif def.path then
            raw = M.read_path(item, def.path, reader)
        end
        if normalize then raw = normalize(raw, def) end
        if type(raw) == "number" then
            if def.invert then raw = 1 - raw end
            if def.scale then raw = raw * def.scale end
        end
        result[key] = raw
    end
    return result
end

-- 把属性值变成可比较的值。分类可以给一个自定义顺序表 order，例如 {"钻石", "刚玉", ...}
local function sort_key(value, def)
    if value == nil then return nil end
    if def and def.order then
        for i, name in ipairs(def.order) do
            if tostring(value) == name then return i end
        end
        return #def.order + 1
    end
    return value
end

local function less(a, b)
    if type(a) == type(b) and (type(a) == "number" or type(a) == "string") then
        return a < b
    end
    return tostring(a) < tostring(b)
end

-- entries: { { item = <游戏对象>, attrs = {...} }, ... }
-- 返回新的有序数组；读不到该属性的石头永远排在最后。相同值保持原来顺序（稳定排序）。
function M.sort_entries(entries, attrKey, descending, attrConfig)
    local def = attrConfig and attrConfig[attrKey] or nil
    local decorated = {}
    for i, e in ipairs(entries) do
        decorated[i] = { entry = e, key = sort_key(e.attrs[attrKey], def), index = i }
    end
    table.sort(decorated, function(x, y)
        if x.key == nil and y.key == nil then return x.index < y.index end
        if x.key == nil then return false end
        if y.key == nil then return true end
        if x.key == y.key then return x.index < y.index end
        if descending then return less(y.key, x.key) end
        return less(x.key, y.key)
    end)
    local out = {}
    for i, d in ipairs(decorated) do out[i] = d.entry end
    return out
end

-- 单个条件：{ min = 数字 } / { max = 数字 } / { is = { 值1, 值2 } } / { isNot = {...} }，可组合
function M.match_condition(value, cond)
    if cond == nil then return true end
    -- unknownOnly：只要读不到值的石头（面板里的"其他"档）
    if cond.unknownOnly then return value == nil end
    if value == nil then return cond.keepUnknown == true end
    if cond.min ~= nil then
        if cond.minExclusive then
            if not (value > cond.min) then return false end
        elseif not (value >= cond.min) then return false end
    end
    if cond.max ~= nil and not (value <= cond.max) then return false end
    if cond.is ~= nil then
        local hit = false
        for _, v in ipairs(cond.is) do
            if tostring(v) == tostring(value) then hit = true break end
        end
        if not hit then return false end
    end
    if cond.isNot ~= nil then
        for _, v in ipairs(cond.isNot) do
            if tostring(v) == tostring(value) then return false end
        end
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

-- 把 entries 分成命中和不命中两组
function M.split_by_filter(entries, filters)
    local hit, miss = {}, {}
    for _, e in ipairs(entries) do
        if M.match_all(e.attrs, filters) then hit[#hit + 1] = e else miss[#miss + 1] = e end
    end
    return hit, miss
end

-- 生成一行便于在控制台阅读的描述
function M.describe(attrs, attrConfig)
    local parts = {}
    for _, key in ipairs(M.ATTRIBUTE_ORDER) do
        local def = attrConfig[key]
        if def then
            local v = attrs[key]
            if type(v) == "number" then v = string.format("%.3g", v) end
            parts[#parts + 1] = string.format("%s=%s", def.name or def.label or key, v == nil and "?" or tostring(v))
        end
    end
    return table.concat(parts, "  ")
end

return M
