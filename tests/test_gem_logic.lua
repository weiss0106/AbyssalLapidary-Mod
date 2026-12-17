package.path = "GemFilter/Scripts/?.lua;" .. package.path
local logic = require("gem_logic")

local passed, failed = 0, 0
local function check(name, cond)
    if cond then passed = passed + 1 else failed = failed + 1 print("FAIL: " .. name) end
end

local reader = function(obj, f) return obj[f] end
local cfg = { weight = { path = { "Data", "Weight" } }, cat = { path = { "Cat" } } }
local a = logic.read_attributes({ Data = { Weight = 10 }, Cat = "X" }, cfg, reader)
check("嵌套路径", a.weight == 10 and a.cat == "X")
check("缺失字段为 nil", logic.read_attributes({ Cat = "X" }, cfg, reader).weight == nil)

local callCfg = { w = { call = "GetNetWeight", out = "Value" } }
check("call", logic.read_attributes({}, callCfg, reader, nil, function() return 42 end).w == 42)
check("call 出错为 nil", logic.read_attributes({}, callCfg, reader, nil, function() error("x") end).w == nil)

local m = logic.match_condition
check("min/max", m(0.05, { min = 0, max = 0.1 }) and not m(0.2, { max = 0.1 }))
check("minExclusive", not m(0, { min = 0, minExclusive = true }) and m(0.01, { min = 0, minExclusive = true }))
check("maxExclusive", m(0.004, { max = 0.005, maxExclusive = true }) and not m(0.005, { max = 0.005, maxExclusive = true }))
check("is", m("红", { is = { "红" } }) and not m("蓝", { is = { "红" } }))
check("读不到不命中", not m(nil, { max = 1 }))
check("unknownOnly", m(nil, { unknownOnly = true }) and not m(0, { unknownOnly = true }))

local entries = {
    { attrs = { d = 0, c = "X" } }, { attrs = { d = 0.2, c = "Y" } }, { attrs = { d = 0.01, c = "X" } },
}
local hit, miss = logic.split_by_filter(entries, { d = { max = 0.1 }, c = { is = { "X" } } })
check("多个条件同时生效", #hit == 2 and #miss == 1)
check("无条件全命中", #logic.split_by_filter(entries, {}) == 3)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
