package.path = "GemSorter/Scripts/?.lua;" .. package.path
local P = require("filter_panel")
local logic = require("gem_logic")
local passed, failed = 0, 0
local function check(name, cond)
    if cond then passed = passed + 1 else failed = failed + 1 print("FAIL: " .. name) end
end

local p = P.new({
    { key = "damage", title = "破损", kind = "max", steps = { 0, 0.05, 0.1 } },
    { key = "name", title = "名称", kind = "is" },
})
check("一级按钮只显示标题", p:label("damage") == "破损")
check("初始无条件", not p:any_active())
p:next("damage")
check("第一档 无", p:value_text("damage") == "无")
p:next("damage")
check("第二档 5%", p:value_text("damage") == "≤5%")
check("条件 max", math.abs(p:filters().damage.max - 0.05) < 1e-6)
p:next("damage") p:next("damage")
check("循环回不限", p.choice.damage == nil)
check("prev 从不限到最后一档", p:prev("damage") == 0.1)

local entries = {
    { attrs = { name = "红宝石", damage = 0 } },
    { attrs = { name = "蓝宝石", damage = 0.2 } },
    { attrs = { name = "蓝宝石", damage = 0.01 } },
}
local names = P.collect_values(entries, "name")
check("按次数排", names[1] == "蓝宝石" and names[2] == "红宝石")
p:set_choices("name", names)
p:next("name")
check("名称第一档", p:value_text("name") == "蓝宝石")
local hit = logic.split_by_filter(entries, p:filters())
check("两个条件同时生效", #hit == 1 and hit[1].attrs.damage == 0.01)
local opts = p:options("damage")
check("列表第一项是不限", opts[1].text == "不限" and opts[1].value == nil)
check("列表包含档位", #opts == 4 and opts[3].text == "≤5%")
check("当前档位标记选中", opts[4].selected == true)
p:set("damage", nil)
check("设为不限", p:options("damage")[1].selected)
local f = P.new({ { key = "impurity", title = "杂质", kind = "flag" } })
local fo = f:options("impurity")
check("杂质三项", #fo == 3 and fo[2].text == "有" and fo[3].text == "无")
f:set("impurity", true)
local es = { { attrs = { impurity = 0 } }, { attrs = { impurity = 0.02 } } }
local h = logic.split_by_filter(es, f:filters())
check("有杂质", #h == 1 and h[1].attrs.impurity == 0.02)
f:set("impurity", false)
h = logic.split_by_filter(es, f:filters())
check("无杂质", #h == 1 and h[1].attrs.impurity == 0)
local r = P.new({ { key = "damage", title = "破损", kind = "range", ranges = {
    { text = "0%", max = 1e-6 }, { text = "≤8%", min = 1e-6, minExclusive = true, max = 0.08 + 1e-6 },
    { text = ">8%", min = 0.08 + 1e-6, minExclusive = true } } } })
local ro = r:options("damage")
check("破损四项", #ro == 4 and ro[2].text == "0%" and ro[4].text == ">8%")
local ds = { { attrs = { damage = 0 } }, { attrs = { damage = 0.08 } }, { attrs = { damage = 0.081 } } }
r:set("damage", 1) h = logic.split_by_filter(ds, r:filters())
check("0%", #h == 1 and h[1].attrs.damage == 0)
r:set("damage", 2) h = logic.split_by_filter(ds, r:filters())
check("≤8% 不含 0", #h == 1 and h[1].attrs.damage == 0.08)
r:set("damage", 3) h = logic.split_by_filter(ds, r:filters())
check(">8%", #h == 1 and h[1].attrs.damage == 0.081)
print(string.format("%d passed, %d failed", passed, failed))
