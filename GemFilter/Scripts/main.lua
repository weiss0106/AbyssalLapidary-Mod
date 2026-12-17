local config = require("config")
local Controller = require("controller")
local Panel = require("filter_panel")
local adapter = require("adapter_ue4ss").new(config)

local function log(fmt, ...)
    print("[GemFilter] " .. string.format(fmt, ...) .. "\n")
end

adapter.log = log
local controller = Controller.new(adapter, config, log)
local panel = Panel.new(config.filterPanel.buttons)

local function safe(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then log("Error: %s", tostring(err)) end
    end
end

local function refresh_labels()
    if not adapter.panel_alive() then return end
    for key, btn in pairs(adapter.panel.buttons) do
        adapter.set_button_text(btn, panel:label(key))
    end
    local n = 0
    for _ in pairs(panel:filters()) do n = n + 1 end
    adapter.set_main_text(n == 0 and config.filterPanel.noneText or string.format(config.filterPanel.countText, n), n)
end

local COLOR_ORDER = { "红", "粉", "橙", "黄", "绿", "青", "蓝", "紫", "白", "黑" }
local function color_order(name)
    for i, n in ipairs(COLOR_ORDER) do if n == name then return i end end
    if name == config.otherColorName then return 200 end
    return 99
end

local function update_choices(entries)
    local cats = {}
    for _, n in ipairs(adapter.type_names()) do cats[#cats + 1] = n end
    if #cats == 0 then cats = Panel.collect_values(entries, "category") end
    cats[#cats + 1] = config.otherCategoryName
    panel:set_choices("category", cats)
    panel:set_choices("color", Panel.collect_values(entries, "color", color_order))
    panel:set_choices("name", Panel.collect_values(entries, "name"))
end

-- 整理完成和描边的钩子在第一次筛选时才挂
local filterHooked = false
local run_filter
local function ensure_filter_hooks()
    if filterHooked then return end
    filterHooked = true
    local ok, e = adapter.on_auto_arrange(function()
        if panel:any_active() then ExecuteInGameThread(safe(run_filter)) end
    end)
    if not ok then log("Could not hook auto-arrange: %s", tostring(e)) end
    adapter.guard_hidden_hover()
end

function run_filter()
    if panel:any_active() then ensure_filter_hooks() end
    local entries = controller:collect()
    if not entries then return end
    update_choices(entries)
    controller:apply_filters(entries, panel:filters())
    refresh_labels()
end

local function close_options()
    local openKey = adapter.panel and adapter.panel.optKey
    if openKey then adapter.mark_button(openKey, false) end
    adapter.hide_options()
    return openKey
end

local function open_options(key)
    local opts = panel:options(key)
    adapter.show_options(key, opts, function(i)
        panel:set(key, opts[i].value)
        run_filter()
        close_options()
        open_options(key)
    end)
    adapter.mark_button(key, true)
end

local function on_filter_button(key)
    if close_options() == key then return end
    local entries = controller:collect()
    if entries then update_choices(entries) end
    open_options(key)
end

local function clear_all()
    panel:reset()
    close_options()
    if adapter.popup_open() then adapter.toggle_popup(false) end
    run_filter()
end

local function ensure_panel()
    if adapter.panel_alive() then return end
    local buttons = {}
    for _, d in ipairs(config.filterPanel.buttons) do
        buttons[#buttons + 1] = { key = d.key, text = panel:label(d.key) }
    end
    local built, err = adapter.build_filter_panel(config.filterPanel.title, buttons, safe(on_filter_button),
        config.filterPanel.clearText, safe(clear_all))
    if not built then return err end
    refresh_labels()
end

-- 换房间时清空筛选
local lastRoom
local function on_room_switch()
    local room = adapter.viewed_storage_key()
    if lastRoom and room ~= lastRoom and (panel:any_active() or #controller.hidden > 0) then
        panel:reset()
        adapter.toggle_popup(false)
        controller:apply_filters({}, {})
        refresh_labels()
    end
    lastRoom = room
end
if not adapter.on_room_switch(safe(on_room_switch)) then log("Could not hook room buttons") end

-- 打开仓库后建筛选面板，最多重试 3 秒
local lastBuildError
local building, built = false, false
local function build_panel_soon()
    if building or adapter.panel_alive() then return end
    building, built = true, false
    local tries = 0
    LoopAsync(100, function()
        tries = tries + 1
        if built or tries > 30 then
            building = false
            return true
        end
        ExecuteInGameThread(safe(function()
            if built or not adapter.storage_widget() then return end
            local err = ensure_panel()
            if err and err ~= lastBuildError then log("Panel not built: %s", tostring(err)) end
            lastBuildError = err
            if not err then
                built = true
                if not lastRoom then lastRoom = adapter.viewed_storage_key() end
            end
        end))
        return false
    end)
end

local BUILD_DELAY_MS = 2000
local function build_panel_later()
    local fired = false
    LoopAsync(BUILD_DELAY_MS, function()
        if fired then return true end
        fired = true
        ExecuteInGameThread(safe(build_panel_soon))
        return true
    end)
end
if not adapter.on_storage_open(build_panel_later) then log("Could not hook storage open") end
ExecuteInGameThread(safe(build_panel_soon))

local function on_key(fn)
    return function() ExecuteInGameThread(safe(fn)) end
end

RegisterKeyBind(Key.F, { ModifierKey.CONTROL }, on_key(clear_all))

RegisterKeyBind(Key.F6, { ModifierKey.CONTROL }, on_key(function()
    adapter.remove_filter_panel()
    log("%s", tostring(ensure_panel() or "Panel rebuilt"))
end))

ExecuteInGameThread(safe(function()
    local n = adapter.restore_hidden_state()
    if n > 0 then log("Restored %d ores hidden before reload", n) end
end))

log("v%s loaded", config.version)
