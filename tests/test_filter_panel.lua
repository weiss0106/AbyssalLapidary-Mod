package.path = "GemFilter/Scripts/?.lua;" .. package.path
local P = require("filter_panel")
local logic = require("gem_logic")

local passed, failed = 0, 0
local function check(name, cond)
    if cond then passed = passed + 1 else failed = failed + 1 print("FAIL: " .. name) end
end

local p = P.new({
    { key = "damage", title = "破损", kind = "range", ranges = {
        { text = "0%", max = 1e-6 },
        { text = "≤8%", min = 1e-6, minExclusive = true, max = 0.08 + 1e-6 },
        { text = ">8%", min = 0.08 + 1e-6, minExclusive = true },
        { text = "其他", unknownOnly = true } } },
    { key = "name", title = "名称", kind = "is" },
})
check("按钮显示标题", p:label("damage") == "破损")
check("初始无条件", not p:any_active())

local o = p:options("damage")
check("第一项是不限且选中", o[1].text == "不限" and o[1].value == nil and o[1].selected)
check("区间选项", #o == 5 and o[3].text == "≤8%")

local ds = { { attrs = { damage = 0 } }, { attrs = { damage = 0.08 } }, { attrs = { damage = 0.081 } }, { attrs = {} } }
local function hits(key, v) p:reset() p:set(key, v) return (logic.split_by_filter(ds, p:filters())) end
check("0%", #hits("damage", 1) == 1)
check("≤8% 不含 0", #hits("damage", 2) == 1 and hits("damage", 2)[1].attrs.damage == 0.08)
check(">8%", #hits("damage", 3) == 1)
check("其他只含读不到的", #hits("damage", 4) == 1 and hits("damage", 4)[1].attrs.damage == nil)
check("选中项标记", p:options("damage")[5].selected)

local entries = { { attrs = { name = "红宝石" } }, { attrs = { name = "蓝宝石" } }, { attrs = { name = "蓝宝石" } } }
local names = P.collect_values(entries, "name")
check("按出现次数排序", names[1] == "蓝宝石" and names[2] == "红宝石")
check("自定义顺序", P.collect_values(entries, "name", function(v) return v == "红宝石" and 1 or 2 end)[1] == "红宝石")
p:reset()
p:set_choices("name", names)
check("is 选项", #p:options("name") == 3)
p:set("name", "翡翠")
p:set_choices("name", names)
check("当前值不在列表时保留", p:options("name")[2].value == "翡翠")
check("is 条件", p:filters().name.is[1] == "翡翠" and p:any_active())
p:reset()
check("reset 清空", not p:any_active())

local mp = P.new({
    { key = "name", title = "名称", kind = "is", multi = true },
    { key = "q", title = "品质", kind = "range", multi = true, ranges = {
        { text = "高", min = 5, max = 6 }, { text = "低", min = 1, max = 1 } } },
})
mp:set_choices("name", { "红宝石", "蓝宝石", "翡翠" })
mp:set("name", "红宝石")
mp:set("name", "翡翠")
check("多选两项", #mp:filters().name.is == 2 and mp:options("name")[2].selected and mp:options("name")[4].selected)
mp:set("name", "红宝石")
check("再点取消", #mp:filters().name.is == 1 and mp:filters().name.is[1] == "翡翠")
mp:set("name", "翡翠")
check("全部取消回到不限", mp:filters().name == nil and mp:options("name")[1].selected)
mp:set("q", 1) mp:set("q", 2)
local qs = { { attrs = { q = 6 } }, { attrs = { q = 3 } }, { attrs = { q = 1 } } }
check("区间多选取并集", #(logic.split_by_filter(qs, mp:filters())) == 2)
mp:set("name", "蓝宝石") mp:set("name", nil)
check("不限清空多选", mp:filters().name == nil)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
