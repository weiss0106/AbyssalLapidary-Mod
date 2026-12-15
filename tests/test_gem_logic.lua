-- 用法（在 gem-sorter-mod 目录下）：lua5.4 tests/test_gem_logic.lua
package.path = "GemSorter/Scripts/?.lua;" .. package.path
local logic = require("gem_logic")

local passed, failed = 0, 0
local function check(name, cond)
    if cond then passed = passed + 1 else failed = failed + 1; print("FAIL: " .. name) end
end

local attrConfig = {
    weight     = { label = "重量",   path = { "Data", "Weight" } },
    damage     = { label = "破损",   path = { "Damage" } },
    impurity   = { label = "杂质",   path = { "Impurity" }, scale = 100 },
    attraction = { label = "吸引力", path = { "Attraction" } },
    category   = { label = "分类",   path = { "Cat" }, order = { "Diamond", "Corundum" } },
}
local reader = function(obj, f) return obj[f] end

local stones = {
    { name = "A", Data = { Weight = 10 }, Damage = 0.2, Impurity = 0.05, Attraction = 3, Cat = "Corundum" },
    { name = "B", Data = { Weight = 30 }, Damage = 0.0, Impurity = 0.20, Attraction = 7, Cat = "Diamond" },
    { name = "C", Data = { Weight = 20 }, Damage = 0.5, Impurity = 0.01, Attraction = 5, Cat = "Rock" },
    { name = "D", Damage = 0.1, Impurity = 0.02, Attraction = 5, Cat = "Diamond" }, -- 没有重量
}
local entries = {}
for _, s in ipairs(stones) do
    entries[#entries + 1] = { item = s, attrs = logic.read_attributes(s, attrConfig, reader) }
end
local function names(list)
    local t = {}
    for _, e in ipairs(list) do t[#t + 1] = e.item.name end
    return table.concat(t)
end

check("嵌套路径读取", entries[1].attrs.weight == 10)
check("缺失字段为 nil", entries[4].attrs.weight == nil)
check("scale 生效", math.abs(entries[1].attrs.impurity - 5) < 1e-9)

check("重量升序，缺失排最后", names(logic.sort_entries(entries, "weight", false, attrConfig)) == "ACBD")
check("重量降序，缺失仍排最后", names(logic.sort_entries(entries, "weight", true, attrConfig)) == "BCAD")
check("吸引力降序，相同值保持原顺序", names(logic.sort_entries(entries, "attraction", true, attrConfig)) == "BCDA")
check("分类按自定义顺序", names(logic.sort_entries(entries, "category", false, attrConfig)) == "BDAC")

local hit, miss = logic.split_by_filter(entries, { weight = { min = 15 }, impurity = { max = 10 } })
check("范围筛选", names(hit) == "C" and #miss == 3)
hit = logic.split_by_filter(entries, { category = { is = { "Diamond" } } })
check("分类等于", names(hit) == "BD")
hit = logic.split_by_filter(entries, { category = { isNot = { "Rock" } } })
check("分类不等于", names(hit) == "ABD")
hit = logic.split_by_filter(entries, { weight = { min = 0, keepUnknown = true } })
check("keepUnknown 保留缺失值", names(hit) == "ABCD")
hit = logic.split_by_filter(entries, {})
check("无条件全命中", #hit == 4)

check("describe 包含标签", logic.describe(entries[1].attrs, attrConfig):find("重量=10", 1, true) ~= nil)

-- call 写法：通过 caller 调用游戏函数，invert 取 1 - 值
local callCfg = { purity = { call = "GetPurity", invert = true }, w = { call = "GetNetWeight", out = "Value" } }
local fakeCaller = function(item, def) if def.call == "GetPurity" then return 0.75 end return 42 end
local ca = logic.read_attributes({}, callCfg, reader, nil, fakeCaller)
check("call + invert", math.abs(ca.purity - 0.25) < 1e-9)
check("call 带 out", ca.w == 42)
local cb = logic.read_attributes({}, callCfg, reader, nil, function() error("boom") end)
check("call 出错时为 nil", cb.purity == nil)

-- unknownOnly："其他"档只命中读不到值的石头
check("unknownOnly 命中 nil", logic.match_condition(nil, { unknownOnly = true }) == true)
check("unknownOnly 不命中有值", logic.match_condition(0, { unknownOnly = true }) == false)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
