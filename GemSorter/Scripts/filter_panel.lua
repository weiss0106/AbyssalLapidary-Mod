-- filter_panel.lua
-- 筛选面板的状态：每个筛选项选中了哪一档，以及合成的筛选条件。不依赖 UE4SS。
--   kind = "range"  固定区间，ranges = { { text, min, max, minExclusive, unknownOnly }, ... }
--   kind = "is"     选项来自当前房间里实际出现的值

local P = {}
P.__index = P

P.ANY = "不限"

function P.new(defs)
    local self = setmetatable({}, P)
    self.defs = defs
    self.byKey = {}
    self.choice = {}   -- key -> 选中的档位，nil 为不限
    self.choices = {}  -- key -> 可选值列表（kind = "is"）
    for _, d in ipairs(defs) do self.byKey[d.key] = d end
    return self
end

-- 设置 "is" 类的可选值；当前选中的值不在列表里时保留在最前
function P:set_choices(key, values)
    local list, seen = {}, {}
    for _, v in ipairs(values) do
        if v ~= nil and not seen[v] then seen[v] = true list[#list + 1] = v end
    end
    local cur = self.choice[key]
    if cur ~= nil and not seen[cur] then table.insert(list, 1, cur) end
    self.choices[key] = list
end

function P:_steps(key)
    local d = self.byKey[key]
    if d.kind == "range" then
        local idx = {}
        for i = 1, #d.ranges do idx[i] = i end
        return idx
    end
    return self.choices[key] or {}
end

function P:_text(d, v)
    if d.kind == "range" then return d.ranges[v].text end
    return tostring(v)
end

-- 某个筛选项的全部选项，第一项是"不限"：{ { value, text, selected }, ... }
function P:options(key)
    local d = self.byKey[key]
    local cur = self.choice[key]
    local list = { { value = nil, text = P.ANY, selected = cur == nil } }
    for _, v in ipairs(self:_steps(key)) do
        list[#list + 1] = { value = v, text = self:_text(d, v), selected = cur == v }
    end
    return list
end

function P:set(key, value)
    self.choice[key] = value
end

function P:reset()
    self.choice = {}
end

function P:label(key)
    return self.byKey[key].title
end

-- 合成给 gem_logic.match_all 的条件表
function P:filters()
    local f = {}
    for _, d in ipairs(self.defs) do
        local v = self.choice[d.key]
        if v ~= nil then
            if d.kind == "range" then
                local r = d.ranges[v]
                f[d.key] = { min = r.min, max = r.max, minExclusive = r.minExclusive, unknownOnly = r.unknownOnly }
            else
                f[d.key] = { is = { v } }
            end
        end
    end
    return f
end

function P:any_active()
    return next(self:filters()) ~= nil
end

-- 统计某属性出现过的值。给了 order_of 按它排序，否则按出现次数从多到少
function P.collect_values(entries, key, order_of)
    local count = {}
    for _, e in ipairs(entries) do
        local v = e.attrs[key]
        if v ~= nil then count[v] = (count[v] or 0) + 1 end
    end
    local list = {}
    for v in pairs(count) do list[#list + 1] = v end
    table.sort(list, function(a, b)
        if order_of then
            local oa, ob = order_of(a), order_of(b)
            if oa ~= ob then return oa < ob end
        elseif count[a] ~= count[b] then
            return count[a] > count[b]
        end
        return tostring(a) < tostring(b)
    end)
    return list
end

return P
