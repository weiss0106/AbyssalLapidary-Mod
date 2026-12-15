-- 用假适配层测试 controller.lua。也是“如何写新适配层”的最小示例。
-- 用法（在 gem-sorter-mod 目录下）：lua5.4 tests/test_controller.lua
package.path = "GemSorter/Scripts/?.lua;" .. package.path
local Controller = require("controller")

local passed, failed = 0, 0
local function check(name, cond)
    if cond then passed = passed + 1 else failed = failed + 1; print("FAIL: " .. name) end
end

local function make_fake(stones)
    local A = {}
    function A.find_storage() return { stones = stones } end
    function A.list_items(storage) return storage.stones end
    function A.read_field(obj, name) return obj[name] end
    function A.normalize(v) return v end
    function A.is_valid(item) return item ~= nil end
    function A.set_hidden(item, hidden) item.hidden = hidden return true end
    return A
end

local config = {
    attributes = {
        weight     = { name = "Weight", label = "重量", path = { "w" } },
        damage     = { label = "破损",   path = { "d" } },
        impurity   = { label = "杂质",   path = { "i" } },
        attraction = { label = "吸引力", path = { "a" } },
        category   = { label = "分类",   path = { "c" } },
    },
    filters = { weight = { min = 15 } },
    filterMode = "hide",
    sortMode = "log",
    maxListed = 2,
}

local stones = {
    { n = "A", w = 10, d = 0.2, i = 0.1, a = 1, c = "X" },
    { n = "B", w = 30, d = 0.0, i = 0.3, a = 2, c = "Y" },
    { n = "C", w = 20, d = 0.5, i = 0.2, a = 3, c = "X" },
}
local lines = {}
local ctl = Controller.new(make_fake(stones), config, function(fmt, ...) lines[#lines + 1] = string.format(fmt, ...) end)

local function names(list)
    local t = {}
    for _, e in ipairs(list) do t[#t + 1] = e.item.n end
    return table.concat(t)
end

check("重量第一次按：降序", names(ctl:sort("weight")) == "BCA")
check("重量再按：升序", names(ctl:sort("weight")) == "ACB")
check("破损第一次按：升序", names(ctl:sort("damage")) == "BAC")
check("未知属性返回 nil", ctl:sort("color") == nil)

local hit, miss = ctl:toggle_filter()
check("筛选命中", names(hit) == "BC" and #miss == 1)
check("未命中的被隐藏", stones[1].hidden == true and stones[2].hidden == nil)
ctl:toggle_filter()
check("关闭筛选后恢复显示", stones[1].hidden == false)

local listedMore = false
for _, l in ipairs(lines) do if l:find("1 more not listed", 1, true) then listedMore = true end end
check("maxListed 截断提示", listedMore)

-- 找不到仓库时不报错
local A2 = make_fake(stones)
A2.find_storage = function() return nil, "没仓库" end
local ctl2 = Controller.new(A2, config, function(fmt, ...) lines[#lines + 1] = string.format(fmt, ...) end)
check("没仓库时排序返回 nil", ctl2:sort("weight") == nil)
check("没仓库时打出原因", lines[#lines] == "没仓库")
check("适配层不支持探测时不报错", pcall(function() ctl2:probe() end))

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
