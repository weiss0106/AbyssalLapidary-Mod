local config = require("config")
local TimePause = require("time_pause")
local adapter = require("adapter_ue4ss")

local function log(fmt, ...)
    print("[TimePause] " .. string.format(fmt, ...) .. "\n")
end
adapter.log = log

local state = TimePause.new(adapter.store(config.stateFile))
state:load()

local function safe(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then log("Error: %s", tostring(err)) end
    end
end

local ok, err = adapter.hook_time(function() return state.enabled end)
if not ok then log("Could not hook time: %s", tostring(err)) end

ok, err = adapter.on_setting_changed(safe(function(value)
    if state:set(TimePause.parse(value)) then
        log("Time pause %s", state.enabled and "on" or "off")
    end
end))
if not ok then log("Could not hook setting: %s", tostring(err)) end

adapter.on_menu_page(function(menu)
    local ok, built, e = pcall(adapter.build_setting, menu, config.setting, state:value())
    if not ok then log("Error: %s", tostring(built)) return false end
    if not built then log("Setting not added: %s", tostring(e)) end
    return built
end)

log("v%s loaded, pause %s", config.version, state.enabled and "on" or "off")

