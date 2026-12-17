-- 用假适配层测试 controller.lua，也是适配层接口的最小示例。
-- 用法（仓库根目录）：lua5.4 tests/test_controller.lua
package.path = "GemSorter/Scripts/?.lua;" .. package.path
local Controller = require("controller")

local passed, failed = 0, 0
local function check(name, cond)
    if cond then passed = passed + 1 else failed = failed + 1 print("FAIL: " .. name) end
end

local function make_fake(stones)
    local A = {}
    function A.find_storage() return { stones = stones } end
    function A.list_items(storage) return storage.stones end
    function A.read_field(obj, name) return obj[name] end
    function A.normalize(v) return v end
    function A.call_getter(obj, def) return obj[def.call] end
    function A.is_valid(item) return item ~= nil end
    function A.set_hidden(item, hidden) item.hidden = hidden return true end
    return A
end

local config = { attributes = { damage = { path = { "d" } }, name = { call = "n" } } }
local stones = { { n = "A", d = 0.2 }, { n = "B", d = 0 }, { n = "C", d = 0.5 } }
local ctl = Controller.new(make_fake(stones), config)

local entries = ctl:collect()
check("读出属性", #entries == 3 and entries[1].attrs.damage == 0.2 and entries[1].attrs.name == "A")

local shown, hidden = ctl:apply_filters(entries, { damage = { max = 0.3 } })
check("隐藏不符合的", shown == 2 and hidden == 1 and stones[3].hidden == true)
ctl:apply_filters(entries, { name = { is = { "B" } } })
check("换条件时先恢复再隐藏", stones[3].hidden == true and stones[1].hidden == true and stones[2].hidden ~= true)
ctl:apply_filters(entries, {})
check("清空条件全部恢复", not stones[1].hidden and not stones[3].hidden and #ctl.hidden == 0)

local A2 = make_fake(stones)
A2.find_storage = function() return nil, "no storage" end
local lines = {}
local ctl2 = Controller.new(A2, config, function(fmt, ...) lines[#lines + 1] = string.format(fmt, ...) end)
check("没有仓库返回 nil", ctl2:collect() == nil and lines[1] == "no storage")

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
