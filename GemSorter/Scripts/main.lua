local config = require("config")
local Controller = require("controller")
local Panel = require("filter_panel")
local adapter = require("adapter_ue4ss").new(config)

local function log(fmt, ...)
    print("[GemSorter] " .. string.format(fmt, ...) .. "\n")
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

local function run_filter()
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

-- 再点同一按钮收起选项列表
local function on_filter_button(key)
    if close_options() == key then return end
    local entries = controller:collect()
    if entries then update_choices(entries) end
    local opts = panel:options(key)
    adapter.show_options(key, opts, function(i)
        panel:set(key, opts[i].value)
        close_options()
        run_filter()
    end)
    adapter.mark_button(key, true)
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
            if panel:any_active() then ExecuteInGameThread(safe(run_filter)) end
        end)
        if not ok then log("Could not hook auto-arrange: %s", tostring(e)) end
    end
end

local lastRoom
LoopAsync(1000, function()
    ExecuteInGameThread(safe(function()
        if not adapter.storage_widget() then return end
        ensure_panel()
        local room = adapter.viewed_storage_key()
        if room ~= lastRoom then
            local first = lastRoom == nil
            lastRoom = room
            if not first and (panel:any_active() or #controller.hidden > 0) then
                panel:reset()
                close_options()
                controller:apply_filters({}, {})
            end
        end
    end))
    return false
end)

local function on_key(fn)
    return function() ExecuteInGameThread(safe(fn)) end
end

RegisterKeyBind(Key.F, { ModifierKey.CONTROL }, on_key(function()
    panel:reset()
    close_options()
    run_filter()
end))

RegisterKeyBind(Key.F6, { ModifierKey.CONTROL }, on_key(function()
    adapter.remove_filter_panel()
    log("%s", tostring(ensure_panel() or "Panel rebuilt"))
end))

log("v%s loaded", config.version)
