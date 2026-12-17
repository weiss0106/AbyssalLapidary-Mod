-- kind = "range"：固定区间 ranges；kind = "is"：选项为当前房间里出现的值；multi = true 时可多选

local P = {}
P.__index = P

P.ANY = "不限"

function P.new(defs)
    local self = setmetatable({}, P)
    self.defs = defs
    self.byKey = {}
    self.choice = {}
    self.choices = {}
    for _, d in ipairs(defs) do self.byKey[d.key] = d end
    return self
end

function P:set_choices(key, values)
    local list, seen = {}, {}
    for _, v in ipairs(values) do
        if v ~= nil and not seen[v] then seen[v] = true list[#list + 1] = v end
    end
    for _, cur in ipairs(self:_selected(key)) do
        if not seen[cur] then seen[cur] = true table.insert(list, 1, cur) end
    end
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

function P:_selected(key)
    local cur = self.choice[key]
    if cur == nil then return {} end
    if self.byKey[key].multi then return cur end
    return { cur }
end

function P:is_selected(key, v)
    for _, s in ipairs(self:_selected(key)) do
        if s == v then return true end
    end
    return false
end

function P:options(key)
    local d = self.byKey[key]
    local list = { { value = nil, text = P.ANY, selected = self.choice[key] == nil } }
    for _, v in ipairs(self:_steps(key)) do
        list[#list + 1] = { value = v, text = self:_text(d, v), selected = self:is_selected(key, v) }
    end
    return list
end

-- nil 清空；多选时再次选择同一值取消
function P:set(key, value)
    if value == nil or not self.byKey[key].multi then
        self.choice[key] = value
        return
    end
    local list, removed = {}, false
    for _, s in ipairs(self:_selected(key)) do
        if s == value then removed = true else list[#list + 1] = s end
    end
    if not removed then list[#list + 1] = value end
    self.choice[key] = #list > 0 and list or nil
end

function P:reset()
    self.choice = {}
end

function P:label(key)
    return self.byKey[key].title
end

function P:filters()
    local f = {}
    for _, d in ipairs(self.defs) do
        local sel = self:_selected(d.key)
        if #sel > 0 then
            if d.kind == "range" then
                local any = {}
                for _, i in ipairs(sel) do
                    local r = d.ranges[i]
                    any[#any + 1] = { min = r.min, max = r.max, minExclusive = r.minExclusive,
                        maxExclusive = r.maxExclusive, unknownOnly = r.unknownOnly }
                end
                f[d.key] = #any == 1 and any[1] or { any = any }
            else
                f[d.key] = { is = sel }
            end
        end
    end
    return f
end

function P:any_active()
    return next(self:filters()) ~= nil
end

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
