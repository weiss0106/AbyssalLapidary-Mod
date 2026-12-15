-- GemSorter：《地渊珠宝匠》矿石仓库筛选 Mod —— UE4SS 入口
--
-- 结构（越往下越通用，迁移到官方 Mod 接口时只换上面两层）：
--   main.lua            入口：热键、面板接线、日志（UE4SS 专有）
--   adapter_ue4ss.lua   适配层：找仓库、读属性、隐藏石头、复制原生界面（UE4SS 专有）
--   controller.lua      流程：读属性、应用筛选（通用）
--   filter_panel.lua    面板状态：档位切换、按钮文字、筛选条件（通用）
--   gem_logic.lua       纯逻辑：读属性、筛选、排序（通用）
--   config.lua          字段名、档位、界面位置（通用）
--
-- 用法：打开矿石仓库，点齿轮，"排序规则"右边会出现"筛选"一栏。点一个筛选按钮会在下面展开选项列表，点选项即生效。
-- 排序用游戏原生的；自动整理之后筛选会自动重新生效。
-- 日志用英文：UE4SS 控制台显示不了中文。

local config = require("config")
local Controller = require("controller")
local Panel = require("filter_panel")
local adapter = require("adapter_ue4ss").new(config)

local function log(fmt, ...)
    print("[GemSorter] " .. string.format(fmt, ...) .. "\n")
end

local controller = Controller.new(adapter, config, log)
adapter.log = log
local panel = Panel.new(config.filterPanel.buttons)

local function refresh_labels()
    if not adapter.panel_alive() then return end
    for key, btn in pairs(adapter.panel.buttons) do
        adapter.set_button_text(btn, panel:label(key))
    end
end

-- 颜色：按主矿物颜色的色相/饱和度/明度分类（见 adapter.classify_color），按这个顺序排列
local COLOR_ORDER = { "红", "粉", "橙", "黄", "绿", "青", "蓝", "紫", "白", "黑" }
local function color_order(name)
    for i, n in ipairs(COLOR_ORDER) do if n == name then return i end end
    if name == (config.otherColorName or "其他") then return 200 end
    return 99
end

local function type_order(name)
    for i, n in ipairs(adapter.type_names()) do
        if n == name then return i end
    end
    return 999
end

local function update_choices(entries)
    -- 分类选项所有仓库统一：12 个大类 + "其他"（未处理的原石）
    local cats = {}
    for _, n in ipairs(adapter.type_names()) do cats[#cats + 1] = n end
    if #cats == 0 then cats = Panel.collect_values(entries, "category", type_order) end
    cats[#cats + 1] = config.otherCategoryName or "其他"
    panel:set_choices("category", cats)
    panel:set_choices("color", Panel.collect_values(entries, "color", color_order))
    panel:set_choices("name", Panel.collect_values(entries, "name"))
end

-- 读当前房间 → 更新可选项 → 应用当前筛选 → 刷新按钮文字
local function run_filter()
    local entries = controller:collect()
    if not entries then return end
    update_choices(entries)
    controller:apply_filters(entries, panel:filters())
    refresh_labels()
end

-- 点某个筛选按钮：展开它的选项列表；再点一次收起
local function on_filter_button(key)
    local openKey = adapter.panel and adapter.panel.optKey
    if openKey then adapter.mark_button(openKey, false) end
    if openKey == key then adapter.hide_options() return end
    -- 先读一遍当前房间，保证分类/颜色/名称的选项是最新的
    local entries = controller:collect()
    if entries then update_choices(entries) end
    local opts = panel:options(key)
    adapter.show_options(key, opts, function(i)
        panel:set(key, opts[i].value)
        adapter.mark_button(key, false)
        adapter.hide_options()
        run_filter()
    end)
    adapter.mark_button(key, true)
end

local function safe(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then log("Error: %s", tostring(err)) end
    end
end

local hooked_arrange = false
local function ensure_panel()
    if adapter.panel_alive() then return end
    local buttons = {}
    for _, d in ipairs(config.filterPanel.buttons) do
        buttons[#buttons + 1] = { key = d.key, text = panel:label(d.key) }
    end
    local built, err = adapter.build_filter_panel(config.filterPanel.title, buttons, safe(on_filter_button))
    if not built then return err end
    if not hooked_arrange then
        hooked_arrange = true
        local ok, e = adapter.on_auto_arrange(function()
            if panel:any_active() then
                log("Auto-arrange finished, re-applying filter")
                ExecuteInGameThread(safe(run_filter))
            end
        end)
        if not ok then log("Could not hook auto-arrange: %s", tostring(e)) end
    end
end

-- 每秒检查一次：仓库界面打开了就把面板放上去；换了房间就清空筛选
local lastRoom
LoopAsync(1000, function()
    ExecuteInGameThread(safe(function()
        if not adapter.storage_widget() then return end
        ensure_panel()
        local room = adapter.viewed_storage_key()
        if room ~= lastRoom then
            local first = lastRoom == nil
            lastRoom = room
            -- 换房间时清空筛选（用户要求）：上个房间藏起来的石头放出来，按钮状态复位，收起列表
            if not first and (panel:any_active() or #controller.hidden > 0) then
                log("Room changed, filters reset")
                panel:reset()
                local openKey = adapter.panel and adapter.panel.optKey
                if openKey then adapter.mark_button(openKey, false) end
                adapter.hide_options()
                controller:apply_filters({}, {})
            end
        end
    end))
    return false
end)

-- 热键回调放到游戏线程里执行，出错只打日志，不让游戏崩
local function on_key(fn)
    return function() ExecuteInGameThread(safe(fn)) end
end

-- Ctrl+F：清除全部筛选
RegisterKeyBind(Key.F, { ModifierKey.CONTROL }, on_key(function()
    panel:reset()
    adapter.hide_options()
    run_filter()
end))
-- Ctrl+F6：重建面板（界面出问题时用）
RegisterKeyBind(Key.F6, { ModifierKey.CONTROL }, on_key(function()
    adapter.remove_filter_panel()
    log("%s", tostring(ensure_panel() or "Panel rebuilt"))
end))
-- 调试用（config.debugHotkeys = true 才启用）：Ctrl+F5 读取信息测试；Ctrl+F7 整理/界面探测；Ctrl+F8 对象探测
if config.debugHotkeys then
RegisterKeyBind(Key.F5, { ModifierKey.CONTROL }, on_key(function()
    local storage = adapter.find_storage()
    log("%s", adapter.info_test(storage, adapter.list_items(storage) or {}))
end))
RegisterKeyBind(Key.F7, { ModifierKey.CONTROL }, on_key(function()
    local msg, err = adapter.arrange_probe(adapter.find_storage())
    log("%s", msg or err)
end))
RegisterKeyBind(Key.F8, { ModifierKey.CONTROL }, on_key(function() controller:probe() end))
end

log("v%s loaded. Filter panel appears in the storage auto-arrange settings. Ctrl+F clear filters, Ctrl+F6 rebuild panel.", config.version or "?")
