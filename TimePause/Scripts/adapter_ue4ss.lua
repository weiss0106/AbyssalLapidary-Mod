-- UE4SS 适配层
local A = {}

local PROCEED = "/Script/GCMC.TimeSubsystem:ProceedTime"
local PROCEED_SAFE = "/Script/GCMC.TimeSubsystem:ProceedTimeSafe"
local TIME_SKIP_UI = "WBP_TimeProceed_C"
local PAUSE_MENU = "/Game/AGCMC/MenuAndSetting/WBP_PauseMenu.WBP_PauseMenu_C"
local SPINNER_CHANGED = "/Script/AutoSettings.SpinnerSetting:SpinnerSelectionChanged"
local BAR_CLASS = "/Game/AGCMC/MenuAndSetting/WBP_SettingBar.WBP_SettingBar_C"
local SPINNER_CLASS = "/AutoSettings/SettingControls/DefaultSpinnerSetting.DefaultSpinnerSetting_C"
local GAMEPLAY_BOX = "VerticalBox_Gameplay"

A.log = function() end

local function valid(o)
    return o ~= nil and type(o) == "userdata" and select(2, pcall(function() return o:IsValid() end)) == true
end

local function fname(o)
    local ok, n = pcall(function() return o:GetFName():ToString() end)
    return ok and n or nil
end

function A.store(path)
    return {
        read = function()
            local f = io.open(path, "r")
            if not f then return nil end
            local s = f:read("a")
            f:close()
            return s and s:match("^%s*(.-)%s*$")
        end,
        write = function(s)
            local f = io.open(path, "w")
            if f then f:write(s) f:close() end
        end,
    }
end

local function ui_open(className)
    for _, w in ipairs(FindAllOf(className) or {}) do
        local ok, v = pcall(function() return w:IsInViewport() or w:IsVisible() end)
        if ok and v then return true end
    end
    return false
end

-- 是否正好推进到某个时段开头
local function to_period_start(sub, minutes)
    for p = 0, 3 do
        for _, always in ipairs({ false, true }) do
            local ok, t = pcall(function() return sub:GetTimeUntilPeriod(p, always) end)
            if ok and type(t) == "number" and math.abs(t - minutes) < 0.01 then return true end
        end
    end
    return false
end

local function freeze(path, should_freeze)
    local saved = {}
    return pcall(RegisterHook, path, function(ctx, minutes)
        local sub = ctx:get()
        if not should_freeze(sub, minutes:get()) then return end
        saved.sub, saved.time = sub, sub.CurrentTime
        minutes:set(0.0)
    end, function()
        local sub, t = saved.sub, saved.time
        saved.sub, saved.time = nil, nil
        if valid(sub) and t and sub.CurrentTime ~= t then sub.CurrentTime = t end
    end)
end

-- 暂停时加工、打造等操作不推进时间，怀表和睡觉照常
function A.hook_time(is_paused)
    local ok1, e1 = freeze(PROCEED_SAFE, function() return is_paused() end)
    local ok2, e2 = freeze(PROCEED, function(sub, minutes)
        if not is_paused() then return false end
        return not (ui_open(TIME_SKIP_UI) or to_period_start(sub, minutes))
    end)
    if not ok1 then return false, e1 end
    return ok2, e2
end

local function find_child(panel, name)
    local okK, n = pcall(function() return panel:GetChildrenCount() end)
    if not okK then return nil end
    for i = 0, n - 1 do
        local ok, c = pcall(function() return panel:GetChildAt(i) end)
        if ok and valid(c) and fname(c) == name then return c, i end
    end
end

local function find_in_tree(root, name)
    local found
    local function walk(w, depth)
        if found or depth > 20 or not valid(w) then return end
        if fname(w) == name then found = w return end
        local okK, n = pcall(function() return w:GetChildrenCount() end)
        if okK and type(n) == "number" then
            for i = 0, n - 1 do
                local ok, c = pcall(function() return w:GetChildAt(i) end)
                if ok then walk(c, depth + 1) end
            end
        end
        local okT, r = pcall(function() return w.WidgetTree.RootWidget end)
        if okT and valid(r) then walk(r, depth + 1) end
    end
    walk(root, 0)
    return found
end

local function create(owner, classPath)
    local lib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    return lib:Create(owner, StaticFindObject(classPath), FindFirstOf("PlayerController"))
end

local function copy_slot(src, dst)
    local okS, ss = pcall(function() return src.Slot end)
    local okD, ds = pcall(function() return dst.Slot end)
    if not (okS and okD and valid(ss) and valid(ds)) then return end
    pcall(function() ds:SetPadding(ss.Padding) end)
    pcall(function() ds:SetHorizontalAlignment(ss.HorizontalAlignment) end)
    pcall(function() ds:SetVerticalAlignment(ss.VerticalAlignment) end)
end

local barName, spinnerName

local function full_name(o)
    local ok, n = pcall(function() return o:GetFullName() end)
    return ok and n or nil
end

local function find_by_full_name(panel, name)
    if not name then return nil end
    local okK, n = pcall(function() return panel:GetChildrenCount() end)
    if not okK then return nil end
    for i = 0, n - 1 do
        local ok, c = pcall(function() return panel:GetChildAt(i) end)
        if ok and valid(c) and full_name(c) == name then return c end
    end
end

local function set_options(spinner, cfg)
    local opts = {
        { Value = "false", Label = FText(cfg.offLabel) },
        { Value = "true", Label = FText(cfg.onLabel) },
    }
    if pcall(function() spinner:UpdateOptions(opts) end) then return true end
    return pcall(function()
        spinner.Options = opts
        spinner:RegenerateOptions()
    end)
end

local function insert(box, bar, index)
    if index and pcall(function() box:InsertChildAt(index, bar) end) then return end
    box:AddChild(bar)
    if index then pcall(function() box:ShiftChild(index, bar) end) end
end

-- 在暂停菜单的游戏性页加一行原生开关
function A.build_setting(menu, cfg, value)
    local okB, box = pcall(function() return menu[GAMEPLAY_BOX] end)
    if not (okB and valid(box)) then box = find_in_tree(menu.WidgetTree.RootWidget, GAMEPLAY_BOX) end
    if not valid(box) then return false, "gameplay box not found" end
    local existing = find_by_full_name(box, barName)
    if existing then
        pcall(function() existing.NamedSlot:GetChildAt(0):UpdateSelection(value) end)
        return true
    end
    local anchor, index = find_child(box, cfg.after)

    local bar = create(menu, BAR_CLASS)
    local spinner = create(menu, SPINNER_CLASS)
    if not (valid(bar) and valid(spinner)) then return false, "create failed" end
    bar.Text = FText(cfg.title)
    bar.DetailText = FText(cfg.detail)
    pcall(function() bar.CanResetToDefault = false end)
    spinner.bAutoApply = false
    spinner.bAutoSave = false
    if not set_options(spinner, cfg) then return false, "options not set" end
    bar.NamedSlot:AddChild(spinner)

    barName, spinnerName = full_name(bar), full_name(spinner)
    insert(box, bar, index and index + 1)
    if anchor then copy_slot(anchor, bar) end
    pcall(function() spinner:UpdateSelection(value) end)
    return true
end

function A.on_setting_changed(callback)
    return pcall(RegisterHook, SPINNER_CHANGED, function(ctx, value)
        if not spinnerName or full_name(ctx:get()) ~= spinnerName then return end
        local okV, v = pcall(function() return value:get():ToString() end)
        if okV then callback(v) end
    end)
end

local SWITCH_PAGE = {
    "/Script/UMG.WidgetSwitcher:SetActiveWidgetIndex",
    "/Script/UMG.WidgetSwitcher:SetActiveWidget",
}

local function menu_of(widget)
    local okN, path = pcall(function() return widget:GetFullName() end)
    if not okN then return nil end
    local menuPath = path:match("^%S+%s+(.-WBP_PauseMenu_C_%d+)")
    if not menuPath then return nil end
    for _, m in ipairs(FindAllOf("WBP_PauseMenu_C") or {}) do
        if valid(m) and m:GetFullName():find(menuPath, 1, true) then return m end
    end
end

-- 暂停菜单切换页面时加开关，加上后卸掉钩子
function A.on_menu_page(callback)
    local ids = {}
    local function unhook()
        for fn, id in pairs(ids) do pcall(UnregisterHook, fn, id[1], id[2]) end
        ids = {}
    end
    NotifyOnNewObject(PAUSE_MENU, function()
        ExecuteInGameThread(function()
            if next(ids) then return end
            for _, fn in ipairs(SWITCH_PAGE) do
                local ok, pre, post = pcall(RegisterHook, fn, function() end, function(ctx)
                    local okW, w = pcall(function() return ctx:get() end)
                    local menu = okW and menu_of(w)
                    if menu and callback(menu) then ExecuteInGameThread(unhook) end
                end)
                if ok then ids[fn] = { pre, post } else A.log("Could not hook %s: %s", fn, tostring(pre)) end
            end
        end)
    end)
end

return A
