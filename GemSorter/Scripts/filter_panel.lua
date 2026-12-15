-- filter_panel.lua
-- 筛选面板的状态：每个筛选按钮当前选的是哪一档、按钮上显示什么字、合成给 gem_logic 用的筛选条件。
-- 纯逻辑，不依赖 UE4SS，迁移到官方 Mod 接口时原样复用。
--
-- 点筛选按钮弹出可选项列表（options），选中一项即生效；next/prev 是旧的逐档切换，保留备用。
--   kind = "max"   固定档位，值越小越严格（破损，0.05 = 5%）
--   kind = "flag"  有/无两档（杂质：大于 0 就算有）
--   kind = "range" 自定义区间（破损：0%、≤8%、>8%），ranges = { { text, min, max, minExclusive }, ... }
--   kind = "is"    档位来自当前房间里实际出现的值（分类、颜色、名称）

local P = {}
P.__index = P

P.ANY = "不限"

-- defs: { { key = "damage", title = "破损", kind = "max", steps = { 0, 0.05, 0.1 } }, ... }
function P.new(defs)
    local self = setmetatable({}, P)
    self.defs = defs
    self.byKey = {}
    self.choice = {}   -- key -> 当前档位（nil 表示不限）
    self.choices = {}  -- key -> 动态档位列表（kind = "is"）
    for _, d in ipairs(defs) do self.byKey[d.key] = d end
    return self
end

local function percent(v)
    if v == 0 then return "无" end
    local p = v * 100
    if p == math.floor(p) then return string.format("≤%d%%", p) end
    return string.format("≤%.1f%%", p)
end

-- 动态档位：传入当前房间里出现的值（已按想要的顺序排好）。当前选中的值不在里面时保留它，免得点着点着丢了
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
    if d.kind == "max" then return d.steps end
    if d.kind == "flag" then return { true, false } end
    if d.kind == "range" then
        local idx = {}
        for i = 1, #d.ranges do idx[i] = i end
        return idx
    end
    return self.choices[key] or {}
end

-- 切换到下一档，返回新的档位（nil = 不限）
function P:next(key)
    local steps = self:_steps(key)
    local cur = self.choice[key]
    local idx = 0
    if cur ~= nil then
        for i, v in ipairs(steps) do
            if v == cur then idx = i break end
        end
    end
    local nxt = steps[idx + 1]  -- 超出末尾时为 nil，回到"不限"
    self.choice[key] = nxt
    return nxt
end

-- 上一档（右键或以后用）
function P:prev(key)
    local steps = self:_steps(key)
    local cur = self.choice[key]
    local idx = #steps + 1
    if cur ~= nil then
        for i, v in ipairs(steps) do
            if v == cur then idx = i break end
        end
    end
    self.choice[key] = steps[idx - 1]
    return self.choice[key]
end

-- 列表模式：某个筛选项的全部可选项（第一个是"不限"）
-- 返回 { { value = nil, text = "不限", selected = true }, { value = 0.05, text = "≤5%" }, ... }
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

function P:value_text(key)
    local d = self.byKey[key]
    local v = self.choice[key]
    if v == nil then return P.ANY end
    return self:_text(d, v)
end

function P:_text(d, v)
    if d.kind == "max" then return percent(v) end
    if d.kind == "flag" then return v and (d.yes or "有") or (d.no or "无") end
    if d.kind == "range" then return d.ranges[v].text end
    if d.display then return d.display(v) end
    return tostring(v)
end

-- 一级按钮上只显示标题；当前选中的档位在展开的列表里高亮
function P:label(key)
    return self.byKey[key].title
end

-- 合成给 gem_logic.match_all 用的条件表
function P:filters()
    local f = {}
    for _, d in ipairs(self.defs) do
        local v = self.choice[d.key]
        if v ~= nil then
            if d.kind == "max" then f[d.key] = { max = v + 1e-9 }
            elseif d.kind == "flag" then
                -- 有 = 大于阈值，无 = 不超过阈值（默认 0，留一点浮点误差）
                local t = d.threshold or 1e-6
                if v then f[d.key] = { min = t } else f[d.key] = { max = t } end
            elseif d.kind == "range" then
                local r = d.ranges[v]
                f[d.key] = { min = r.min, max = r.max, minExclusive = r.minExclusive, unknownOnly = r.unknownOnly }
            else f[d.key] = { is = { v } } end
        end
    end
    return f
end

function P:any_active()
    return next(self:filters()) ~= nil
end

-- 从石头列表里统计某个属性出现过的值，按出现次数从多到少（次数相同按 order_of 或值本身）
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
            return tostring(a) < tostring(b)
        end
        if count[a] ~= count[b] then return count[a] > count[b] end
        return tostring(a) < tostring(b)
    end)
    return list
end

return P
