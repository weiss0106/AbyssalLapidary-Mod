-- kind = "range"：固定区间 ranges；kind = "is"：选项为当前房间里出现的值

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
