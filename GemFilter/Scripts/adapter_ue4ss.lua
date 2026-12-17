local function new(config)
    local A = {}
    A.log = function() end
    local VIS_VISIBLE, VIS_COLLAPSED = 0, 1
    A._info_cache, A._mineral_cache = {}, {}

    function A.is_valid(obj)
        if obj == nil then return false end
        local ok, valid = pcall(function() return obj:IsValid() end)
        return ok and valid == true
    end

    -- UE 值转 Lua 值，无效对象返回 nil
    function A.normalize(value)
        if value == nil then return nil end
        local t = type(value)
        if t == "number" or t == "string" or t == "boolean" then return value end
        if t == "userdata" or t == "table" then
            local okValid, valid = pcall(function() return value:IsValid() end)
            if okValid and valid == false then return nil end
            local ok, s = pcall(function() return value:ToString() end)
            if ok and s ~= nil then return s end
            ok, s = pcall(function() return value:get() end)
            if ok and s ~= nil then return A.normalize(s) end
        end
        return value
    end

    function A.read_field(obj, name)
        return obj[name]
    end

    local function full_name(obj)
        local ok, n = pcall(function() return obj:GetFullName() end)
        return ok and n or nil
    end

    local function is_instance(obj)
        return A.is_valid(obj) and not (full_name(obj) or ""):find("Default__", 1, true)
    end

    local function first_instance(className)
        for _, o in ipairs(FindAllOf(className) or {}) do
            if is_instance(o) then return o end
        end
        return nil
    end

    function A.find_storage()
        local first
        for _, s in ipairs(FindAllOf(config.storageClass) or {}) do
            if is_instance(s) then
                first = first or s
                local ok, viewed = pcall(function() return s[config.viewedStorageFunction](s) end)
                if ok and A.is_valid(viewed) then return viewed end
            end
        end
        if first then return first end
        return nil, "Storage not found. Open the ore storage first."
    end

    function A.viewed_storage_key()
        local s = A.find_storage()
        return s and full_name(s) or nil
    end

    local function matches_where(obj, where)
        for field, expected in pairs(where or {}) do
            local ok, v = pcall(function() return A.normalize(obj[field]) end)
            if not ok or v ~= expected then return false end
        end
        return true
    end

    local function in_storage(obj, storage, field)
        if field == nil or storage == nil then return true end
        local ok, owner = pcall(function() return obj[field] end)
        return ok and A.is_valid(owner) and full_name(owner) == full_name(storage)
    end

    function A.list_items(storage)
        local src = config.itemSource
        A._info_cache, A._mineral_cache = {}, {}
        A._ore_storage_bp, A._detector = nil, nil
        local items = {}
        for _, obj in ipairs(FindAllOf(src.class) or {}) do
            if is_instance(obj) and matches_where(obj, src.where) and in_storage(obj, storage, src.storageField) then
                items[#items + 1] = obj
            end
        end
        return items
    end

    A.errors = {}
    function A.take_errors()
        local e = A.errors
        A.errors = {}
        return e
    end

    A.custom = {}

    -- 输出参数各传一个空表，调用后按参数名取值
    function A.call_getter(obj, def)
        local custom = A.custom[def.call]
        if custom then
            local ok, v = pcall(custom, obj, def)
            if not ok then
                A.errors[def.call] = A.errors[def.call] or tostring(v)
                return nil
            end
            return A.normalize(v)
        end
        local n = def.outs or (def.out and 1 or 0)
        local args = {}
        for i = 1, n do args[i] = {} end
        local ok, ret = pcall(function() return obj[def.call](obj, table.unpack(args, 1, n)) end)
        if not ok then
            A.errors[def.call] = A.errors[def.call] or tostring(ret)
            return nil
        end
        if not def.out then return A.normalize(ret) end
        for i = 1, n do
            if args[i][def.out] ~= nil then return A.normalize(args[i][def.out]) end
        end
        return nil
    end

    local function arrange_info(obj)
        local key = obj:GetFullName()
        local r = A._info_cache[key]
        if r then return r end
        if not A.is_valid(A._ore_storage_bp) then A._ore_storage_bp = first_instance("BP_OreStorage_C") end
        local bp = A._ore_storage_bp
        if not bp then error("BP_OreStorage_C not found") end
        local out = {}
        bp:GetArrangeInfo(obj, out)
        local info = out.Info or out
        r = { MineralTypeRank = A.normalize(info.MineralTypeRank), Quality = A.normalize(info.Quality) }
        A._info_cache[key] = r
        return r
    end

    local function mineral_table()
        if not A.is_valid(A._detector) then A._detector = first_instance("ActivationDetectorComponent") end
        return A._detector and A._detector.MineralDataTable
    end

    -- 矿物数据表的一行：中文名、大类资产、颜色
    local row_cache = {}
    local function mineral_row(rowName)
        if row_cache[rowName] ~= nil then return row_cache[rowName] or nil end
        local r = false
        pcall(function()
            local dt = mineral_table()
            if not A.is_valid(dt) then return end
            local row = dt:FindRow(rowName)
            if not row then return end
            local d = { name = A.normalize(row.MineralName) }
            pcall(function()
                local m = row.OreAsMaterial
                if A.is_valid(m) then d.materialPath = m:GetFullName() end
            end)
            pcall(function()
                local col = row.Color
                d.rawColor = { R = col.R, G = col.G, B = col.B, A = col.A or 1 }
            end)
            r = d
        end)
        row_cache[rowName] = r
        return r or nil
    end

    -- 已鉴定矿物中品质最高的一种
    local function best_mineral(obj)
        local data = obj["Output Data"]
        if not A.is_valid(data) then return nil end
        local bestName, bestQ
        pcall(function()
            data.MineralIdentificationInfos:ForEach(function(_, elem)
                local e = elem:get()
                local q = A.normalize(e.MineralQuality)
                if type(q) ~= "number" or q <= 0 then return end
                if not bestQ or q > bestQ then
                    local okN, n = pcall(function() return e.MineralName:ToString() end)
                    if okN and type(n) == "string" and n ~= "" and n ~= "None" then bestName, bestQ = n, q end
                end
            end)
        end)
        return bestName and mineral_row(bestName) or nil
    end

    -- 名称、分类、颜色取 best_mineral，没有时取主要矿物
    function A.mineral_data(obj)
        local key = obj:GetFullName()
        local r = A._mineral_cache[key]
        if r then return r end
        local best = best_mineral(obj)
        if best then
            r = { name = best.name, materialPath = best.materialPath, rawColor = best.rawColor }
        else
            local a, b, c = {}, {}, {}
            obj:GetMajorMineral(a, b, c)
            r = { name = A.normalize(c.MineralName) }
            pcall(function()
                local m = c.OreAsMaterial
                if A.is_valid(m) then r.materialPath = m:GetFullName() end
            end)
            pcall(function()
                local col = c.Color
                r.rawColor = { R = col.R, G = col.G, B = col.B, A = col.A or 1 }
            end)
        end
        if r.rawColor then r.color = A.classify_color(r.rawColor.R, r.rawColor.G, r.rawColor.B) end
        A._mineral_cache[key] = r
        return r
    end

    function A.type_names()
        if A._type_names then return A._type_names end
        for _, sm in ipairs(FindAllOf(config.storageClass) or {}) do
            if is_instance(sm) then
                local names, byPath = {}, {}
                local arr = sm.AutoArrangeMineralTypes
                if arr and arr.ForEach then
                    arr:ForEach(function(_, elem)
                        local okT, t = pcall(function() return elem:get() end)
                        local okN, nm = pcall(function() return t.SecondaryName:ToString() end)
                        nm = okN and nm or "?"
                        names[#names + 1] = nm
                        local p = okT and full_name(t)
                        if p then byPath[p] = nm end
                    end)
                end
                if #names > 0 then
                    A._type_names, A._type_by_path = names, byPath
                    return names
                end
            end
        end
        return {}
    end

    function A.category_of(obj)
        local other = config.otherCategoryName
        local okI, info = pcall(arrange_info, obj)
        local names = A.type_names()
        local okD, d = pcall(A.mineral_data, obj)
        if okD and d.materialPath and A._type_by_path then
            local n = A._type_by_path[d.materialPath]
            if n then return n end
        end
        local rank = okI and info.MineralTypeRank
        if type(rank) == "number" and names[rank + 1] then return names[rank + 1] end
        return other
    end


    local function to_srgb(x)
        x = math.max(0, math.min(1, x or 0))
        if x <= 0.0031308 then return x * 12.92 end
        return 1.055 * x ^ (1 / 2.4) - 0.055
    end

    function A.classify_color(r, g, b)
        if type(r) ~= "number" then return nil end
        r, g, b = to_srgb(r), to_srgb(g), to_srgb(b)
        local mx, mn = math.max(r, g, b), math.min(r, g, b)
        local d = mx - mn
        local h = 0
        if d > 0 then
            if mx == r then h = 60 * (((g - b) / d) % 6)
            elseif mx == g then h = 60 * ((b - r) / d + 2)
            else h = 60 * ((r - g) / d + 4) end
        end
        local sat = mx > 0 and d / mx or 0
        local c = config.colorRules
        if sat < c.whiteMaxSaturation then return mx < c.blackMaxValue and "黑" or "白" end
        local name
        if h < 15 or h >= 330 then name = "红"
        elseif h < 40 then name = "橙"
        elseif h < 70 then name = "黄"
        elseif h < 160 then name = "绿"
        elseif h < 200 then name = "青"
        elseif h < 260 then name = "蓝"
        elseif h < 290 then name = "紫"
        else name = "粉" end
        if name == "红" and sat < c.pinkMaxSaturation and mx > c.pinkMinValue then name = "粉" end
        return name
    end

    local static_fn = {}
    local function find_static_function(name)
        local hit = static_fn[name]
        if hit ~= nil then return hit or nil end
        local found = false
        pcall(function()
            ForEachUObject(function(obj)
                if found then return end
                local okN, n = pcall(function() return obj:GetFName():ToString() end)
                if not (okN and n == name) then return end
                local full = full_name(obj)
                if full and full:sub(1, 9) == "Function " then
                    local classPath = full:sub(10):match("^(.-):")
                    local pkg, cls = classPath:match("^(.*)%.([^%.]+)$")
                    local cdo = StaticFindObject(pkg .. ".Default__" .. cls)
                    if A.is_valid(cdo) then found = cdo end
                end
            end)
        end)
        static_fn[name] = found
        return found or nil
    end

    local function game_color_name(color)
        if color == nil then return nil end
        local cdo = find_static_function("LinearColorToColorNameText")
        if not cdo then return nil end
        local ok, txt = pcall(function() return cdo:LinearColorToColorNameText(color, false) end)
        if not ok then
            A.errors["LinearColorToColorNameText"] = tostring(txt)
            return nil
        end
        return A.normalize(txt)
    end

    local function activation_ratio(obj)
        if not A.is_valid(A._detector) then A._detector = first_instance("ActivationDetectorComponent") end
        local det = A._detector
        if not det then error("ActivationDetectorComponent not found") end
        local data = obj["Output Data"]
        if not A.is_valid(data) then return nil end
        local eligible, activated = {}, {}
        local r = det:CalculateActivationRatio(data, det.MineralDataTable, eligible, activated)
        if type(r) ~= "number" then r = A.normalize(r) end
        if A.normalize(eligible.EligibleCount) == 0 then return nil end
        return r
    end

    A.custom["@category"] = function(obj) return A.category_of(obj) end
    A.custom["@activation"] = function(obj) return activation_ratio(obj) end
    -- 品质等级 1~6，0 为无品质
    A.custom["@quality"] = function(obj)
        local q = arrange_info(obj).Quality
        if type(q) ~= "number" or q <= 0 then return nil end
        return q
    end
    A.custom["@mineral"] = function(obj, def)
        local d = A.mineral_data(obj)
        if def.pick == "color" then
            if d.gameColor == nil then d.gameColor = game_color_name(d.rawColor) or false end
            return d.gameColor or d.color or config.otherColorName
        end
        return d[def.pick]
    end

    local saved_vis = {}

    local function scene_components(actor)
        local list, seen = {}, {}
        local function add(c)
            local n = A.is_valid(c) and full_name(c)
            if n and not seen[n] then seen[n] = true list[#list + 1] = c end
        end
        local okR, root = pcall(function() return actor:K2_GetRootComponent() end)
        if okR and A.is_valid(root) then
            add(root)
            pcall(function()
                local out = {}
                root:GetChildrenComponents(true, out)
                if out.Children and out.Children.ForEach then
                    out.Children:ForEach(function(_, e) add(e:get()) end)
                end
            end)
        end
        pcall(function()
            local arr = actor:K2_GetComponentsByClass(StaticFindObject("/Script/Engine.SceneComponent"))
            arr:ForEach(function(_, e) add(e:get()) end)
        end)
        return list, root
    end

    local function object_path(obj)
        local n = full_name(obj)
        return n and n:match("^%S+%s+(.+)$") or n
    end

    -- 隐藏记录存对象路径
    local function hide_actor(actor, hidden)
        local key = actor:GetFullName()
        if hidden then
            if saved_vis[key] then return true end
            local comps, root = scene_components(actor)
            local saved = { path = object_path(actor), comps = {} }
            for _, c in ipairs(comps) do
                local okV, vis = pcall(function() return c:IsVisible() end)
                local cp = object_path(c)
                if cp then saved.comps[#saved.comps + 1] = { path = cp, v = okV and vis or false } end
            end
            local okC, coll = pcall(function() return actor:GetActorEnableCollision() end)
            saved.collision = okC and coll
            pcall(function() actor:SetActorEnableCollision(false) end)
            saved_vis[key] = saved
            if A.is_valid(root) then pcall(function() root:SetVisibility(false, true) end) end
            for _, c in ipairs(comps) do pcall(function() c:SetVisibility(false, false) end) end
            return pcall(function() actor:SetActorHiddenInGame(true) end)
        end
        local saved = saved_vis[key]
        if saved then
            pcall(function() actor:K2_GetRootComponent():SetVisibility(true, true) end)
            for _, rec in ipairs(saved.comps) do
                local c = StaticFindObject(rec.path)
                if A.is_valid(c) then pcall(function() c:SetVisibility(rec.v, false) end) end
            end
            if saved.collision ~= false then pcall(function() actor:SetActorEnableCollision(true) end) end
            saved_vis[key] = nil
        end
        return pcall(function() actor:SetActorHiddenInGame(false) end)
    end

    function A.set_hidden(item, hidden)
        local ok = hide_actor(item, hidden)
        pcall(function()
            local out = {}
            item:GetAttachedActors(out, true, true)
            if out.OutActors and out.OutActors.ForEach then
                out.OutActors:ForEach(function(_, e) hide_actor(e:get(), hidden) end)
            end
        end)
        return ok
    end

    -- 隐藏列表存对象路径，用时再查找
    function A.ref(item) return object_path(item) end
    function A.deref(path) return path and StaticFindObject(path) or nil end

    function A.is_hidden(actor)
        local n = full_name(actor)
        return n ~= nil and saved_vis[n] ~= nil
    end

    -- 隐藏状态存档，重载后还原
    local STATE_FILE = "ue4ss/Mods/GemFilter/hidden_state.txt"

    function A.save_hidden_state()
        local lines = {}
        for _, saved in pairs(saved_vis) do
            if saved.path then
                lines[#lines + 1] = "A " .. (saved.collision == false and "0" or "1") .. " " .. saved.path
                for _, rec in ipairs(saved.comps) do
                    if not rec.v then lines[#lines + 1] = "C " .. rec.path end
                end
            end
        end
        local f = io.open(STATE_FILE, "w")
        if not f then return end
        f:write(table.concat(lines, "\n"))
        f:close()
    end

    function A.restore_hidden_state()
        local f = io.open(STATE_FILE, "r")
        if not f then return 0 end
        local text = f:read("a") or ""
        f:close()
        local n, actor = 0, nil
        for line in text:gmatch("[^\n]+") do
            local kind, rest = line:match("^(%u) (.+)$")
            if kind == "A" then
                local coll, path = rest:match("^(%d) (.+)$")
                actor = StaticFindObject(path)
                local okH, isHidden = pcall(function() return actor.bHidden end)
                if A.is_valid(actor) and okH and isHidden == true then
                    n = n + 1
                    pcall(function() actor:K2_GetRootComponent():SetVisibility(true, true) end)
                    pcall(function() actor:SetActorHiddenInGame(false) end)
                    if coll == "1" then pcall(function() actor:SetActorEnableCollision(true) end) end
                else
                    actor = nil
                end
            elseif kind == "C" and actor then
                local c = StaticFindObject(rest)
                if A.is_valid(c) then pcall(function() c:SetVisibility(false, false) end) end
            end
        end
        saved_vis = {}
        A.save_hidden_state()
        return n
    end

    -- 沿类继承链找函数路径
    local function function_path(obj, name)
        local okC, c = pcall(function() return obj:GetClass() end)
        while okC and A.is_valid(c) do
            local found
            pcall(function()
                c:ForEachFunction(function(fn)
                    if not found and fn:GetFName():ToString() == name then found = object_path(fn) end
                end)
            end)
            if found then return found end
            okC, c = pcall(function() return c:GetSuperStruct() end)
        end
        return nil
    end

    -- 隐藏的石头不弹信息栏、不描边
    function A.guard_hidden_hover()
        if A._hover_guarded then return true end
        local ore = first_instance("BP_VoxelWorldCtl_C")
        if not ore then return false end
        local outlinePath = function_path(ore, "SetOutlineEnabled")
        if not outlinePath then
            if not A._hover_warned then A._hover_warned = true A.log("Hover functions not found") end
            return false
        end
        -- 下一帧关闭隐藏石头的描边
        local ok = pcall(RegisterHook, outlinePath, function() end, function(ctx, enabled)
            local okE, on = pcall(function() return enabled:get() end)
            if not (okE and on == true) then return end
            local o = ctx:get()
            if not A.is_hidden(o) then return end
            ExecuteInGameThread(function()
                if A.is_valid(o) and A.is_hidden(o) then pcall(function() o:SetOutlineEnabled(false) end) end
            end)
        end)
        A._hover_guarded = ok
        if not A._hover_guarded then A.log("Could not hook hover info") end
        return A._hover_guarded
    end

    local function child(w, i)
        local ok, c = pcall(function() return w:GetChildAt(i) end)
        if ok and A.is_valid(c) then return c end
        return nil
    end

    local function find_widget(root, name)
        local found
        local function walk(wd, depth)
            if found or depth > 30 or not A.is_valid(wd) then return end
            local okN, nm = pcall(function() return wd:GetFName():ToString() end)
            if okN and nm == name then found = wd return end
            local okK, n = pcall(function() return wd:GetChildrenCount() end)
            if okK and type(n) == "number" then
                for i = 0, n - 1 do walk(child(wd, i), depth + 1) end
            end
            local okT, r = pcall(function() return wd.WidgetTree.RootWidget end)
            if okT and A.is_valid(r) then walk(r, depth + 1) end
        end
        walk(root, 0)
        return found
    end

    local function create_widget(owner, widgetClass)
        local lib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        return lib:Create(owner, widgetClass, FindFirstOf("PlayerController"))
    end

    local function construct(className, outer)
        return StaticConstructObject(StaticFindObject("/Script/UMG." .. className), outer)
    end

    local function copy_slot(src, dst)
        local okS, ss = pcall(function() return src.Slot end)
        local okD, ds = pcall(function() return dst.Slot end)
        if not (okS and okD and A.is_valid(ss) and A.is_valid(ds)) then return end
        pcall(function()
            local p = ss.Padding
            ds:SetPadding({ Left = p.Left, Top = p.Top, Right = p.Right, Bottom = p.Bottom })
        end)
        pcall(function() ds:SetHorizontalAlignment(ss.HorizontalAlignment) end)
        pcall(function() ds:SetVerticalAlignment(ss.VerticalAlignment) end)
        pcall(function()
            local z = ss.Size
            ds:SetSize({ Value = z.Value, SizeRule = z.SizeRule })
        end)
    end

    local function copy_sizebox(src, dst, widthOverride)
        for _, f in ipairs({ "WidthOverride", "HeightOverride", "MinDesiredWidth", "MinDesiredHeight",
                             "MaxDesiredWidth", "MaxDesiredHeight" }) do
            pcall(function()
                if src["bOverride_" .. f] then dst["Set" .. f](dst, src[f]) end
            end)
        end
        if widthOverride then pcall(function() dst:SetWidthOverride(widthOverride) end) end
    end

    local function copy_fields(src, dst, fields)
        for _, f in ipairs(fields) do pcall(function() dst[f] = src[f] end) end
    end

    local BUTTON_FIELDS = { "EnableFrame", "TextWithButton", "OverrideTextStyle", "TextStyle", "EnableSound",
        "AutoHoverAnim", "Sound", "SoundVolume", "SoundPitch", "IconPadding", "ShowNameSlot", "HoverImageOverride" }
    local TEXT_FIELDS = { "TextStyle", "TextJustify", "OverrideColor", "SlateColorOverride", "Auto Text Wrap",
        "BrightnessFactor", "WrapTextAt", "TextWrappingPolicy" }

    function A.set_button_text(btn, text)
        pcall(function() btn.EnableIcon = false end)
        pcall(function() btn.Text = FText(text) end)
        pcall(function() btn:Refresh_1() end)
        pcall(function()
            local t = btn.WBP_GCMCText_1
            t.Text = FText(text)
            t:Refresh()
        end)
        pcall(function() btn.ScaleBox_TextBelowIcon:SetVisibility(VIS_COLLAPSED) end)
    end

    -- 从 icons/ 导入按钮图标
    local function load_icon(file)
        local sys = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        local render = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
        local world = FindFirstOf("PlayerController")
        local ok, tex = pcall(function()
            local path = sys:ConvertToAbsolutePath(sys:GetProjectDirectory():ToString()
                .. "Binaries/Win64/ue4ss/Mods/GemFilter/icons/" .. file)
            return render:ImportFileAsTexture2D(world, path)
        end)
        if ok and A.is_valid(tex) then return tex end
        A.log("Could not load icon %s: %s", file, tostring(tex))
        return nil
    end

    function A.set_button_icon(btn, file)
        local tex = load_icon(file)
        if not tex then return false end
        pcall(function() btn.Texture = tex end)
        pcall(function() btn.EnableIcon = true end)
        pcall(function() btn.Text = FText("") end)
        pcall(function() btn.Text_WithIcon = FText("") end)
        pcall(function() btn.WBP_GCMCText_1:SetVisibility(VIS_COLLAPSED) end)
        pcall(function() btn:Refresh_1() end)
        pcall(function() btn.Icon:SetBrushFromTexture(tex, false) end)
        return true
    end

    local BUTTON_CLICK = "/Game/AGCMC/UIMisc/WBPs/WBP_GCMCButton.WBP_GCMCButton_C:BndEvt__WBP_Button_Button_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"
    local click_handlers = {}
    local click_hooked = false
    -- 按钮点击钩子，按按钮名字分发，下一帧处理
    local function watch_buttons()
        if click_hooked then return end
        click_hooked = pcall(RegisterHook, BUTTON_CLICK, function(ctx)
            local okS, name = pcall(function() return ctx:get():GetFullName() end)
            local h = okS and click_handlers[name]
            if not h then return end
            ExecuteInGameThread(function()
                local ok, err = pcall(h)
                if not ok then A.log("Click handler error: %s", tostring(err)) end
            end)
        end)
    end

    local function on_button_click(btn, fn)
        click_handlers[btn:GetFullName()] = fn
        watch_buttons()
    end

    -- 仓库界面打开后下一帧调用 fn
    function A.on_storage_open(fn)
        return pcall(RegisterHook, "/Script/GCMC.StorageSelectionOverlay:ConfigureSelection", function() end, function()
            ExecuteInGameThread(function()
                local ok, err = pcall(fn)
                if not ok then A.log("Storage open handler error: %s", tostring(err)) end
            end)
        end)
    end

    function A.storage_widget()
        local best, bestScore = nil, -1
        for _, w in ipairs(FindAllOf("WBP_Storage_C") or {}) do
            if is_instance(w) then
                local score = 0
                if select(2, pcall(function() return w:IsInViewport() end)) == true then score = score + 2 end
                if select(2, pcall(function() return w:IsVisible() end)) == true then score = score + 1 end
                if score >= bestScore then best, bestScore = w, score end
            end
        end
        if bestScore <= 0 then return nil end
        return best
    end

    -- 仓库界面关闭或更换时丢弃旧面板引用
    function A.forget_stale_panel()
        if not A.panel then return end
        local cur = A.storage_widget()
        if not cur or full_name(cur) ~= A.panel.ownerName then A.panel = nil end
    end

    local function live_panel()
        A.forget_stale_panel()
        return A.panel
    end

    function A.panel_alive()
        local p = live_panel()
        if not (p and A.is_valid(p.window)) then return false end
        local ok, parent = pcall(function() return p.window:GetParent() end)
        return ok and A.is_valid(parent)
    end

    -- 删除重载前留下的面板
    function A.remove_stale_panels(row, nWin, title)
        local okN, count = pcall(function() return row:GetChildrenCount() end)
        if not okN then return end
        local nWinName = full_name(nWin)
        for i = count - 1, 0, -1 do
            local c = child(row, i)
            if A.is_valid(c) and full_name(c) ~= nWinName then
                local okT, text = pcall(function()
                    local vbox = child(child(c.NamedSlot, 0), 0)
                    return child(vbox, 0).Text:ToString()
                end)
                if okT and text == title then
                    local prev = i > 0 and child(row, i - 1) or nil
                    pcall(function() c:RemoveFromParent() end)
                    if prev and (full_name(prev) or ""):find("^Spacer ") then
                        pcall(function() prev:RemoveFromParent() end)
                    end
                end
            end
        end
    end

    -- 删除重载前留下的弹出列表
    local function is_popup(w)
        local okB, inner = pcall(function() return child(child(w.NamedSlot, 0), 0) end)
        return okB and (full_name(inner) or ""):find("^HorizontalBox ") ~= nil
    end

    local function remove_stale_popups(winClass)
        local short = (full_name(winClass) or ""):match("%.([^%.]+)$")
        for _, w in ipairs(short and FindAllOf(short) or {}) do
            if is_instance(w) and is_popup(w) then pcall(function() w:RemoveFromParent() end) end
        end
    end

    function A.build_filter_panel(title, buttons, onClick, clearText, onClear)
        local storageW = A.storage_widget()
        if not A.is_valid(storageW) then return nil, "storage screen not open" end
        local tree = storageW.WidgetTree
        local nWin = find_widget(tree.RootWidget, config.ui.sortWindowName)
        if not nWin then return nil, "sort-rule window not found" end
        local row = nWin:GetParent()
        local nOverlay = child(nWin.NamedSlot, 0)
        local nVBox = nOverlay and child(nOverlay, 0)
        local nTitle = nVBox and child(nVBox, 0)
        local nLineBox = nVBox and child(nVBox, 1)
        local nLine = nLineBox and child(nLineBox, 0)
        local nBtnRow = nVBox and child(nVBox, 2)
        local nBtnBox = nBtnRow and child(nBtnRow, 0)
        local nBtn = nBtnBox and child(nBtnBox, 0)
        if not (nTitle and nLine and nBtn) then return nil, "native window layout changed" end

        A.remove_stale_panels(row, nWin, title)
        remove_stale_popups(nWin:GetClass())
        for k in pairs(click_handlers) do click_handlers[k] = nil end
        local spacer
        local idx = row:GetChildIndex(nWin)
        local nSpacer = idx and idx > 0 and child(row, idx - 1) or nil
        if nSpacer then
            local sp = construct("Spacer", tree)
            pcall(function() sp:SetSize(nSpacer.Size) end)
            row:AddChild(sp)
            copy_slot(nSpacer, sp)
            spacer = sp
        end

        local win = create_widget(storageW, nWin:GetClass())
        copy_fields(nWin, win, { "ShowRec", "WindowStyle", "Border Brush Color" })
        pcall(function() win:SetWindowStyle(nWin.WindowStyle) end)
        row:AddChild(win)
        copy_slot(nWin, win)

        local overlay = construct("Overlay", tree)
        win.NamedSlot:AddChild(overlay)
        copy_slot(nOverlay, overlay)
        local vbox = construct("VerticalBox", tree)
        overlay:AddChild(vbox)
        copy_slot(nVBox, vbox)

        local titleW = create_widget(storageW, nTitle:GetClass())
        copy_fields(nTitle, titleW, TEXT_FIELDS)
        pcall(function() titleW.Text = FText(title) end)
        vbox:AddChild(titleW)
        copy_slot(nTitle, titleW)
        pcall(function() titleW:Refresh() end)

        local lineBox = construct("SizeBox", tree)
        copy_sizebox(nLineBox, lineBox)
        vbox:AddChild(lineBox)
        copy_slot(nLineBox, lineBox)
        local line = create_widget(storageW, nLine:GetClass())
        lineBox:AddChild(line)
        copy_slot(nLine, line)

        local function set_padding(w, l, t, r, b)
            pcall(function() w.Slot:SetPadding({ Left = l, Top = t, Right = r, Bottom = b }) end)
        end

        local function make_button(parentBox, text, width, height, onClickFn)
            local box = construct("SizeBox", tree)
            if width then
                pcall(function() box:SetWidthOverride(width) box:SetHeightOverride(height) end)
            else
                copy_sizebox(nBtnBox, box)
            end
            local btn = create_widget(storageW, nBtn:GetClass())
            copy_fields(nBtn, btn, BUTTON_FIELDS)
            box:AddChild(btn)
            parentBox:AddChild(box)
            A.set_button_text(btn, text)
            on_button_click(btn, onClickFn)
            return box, btn
        end

        local btnRow = construct("HorizontalBox", tree)
        vbox:AddChild(btnRow)
        copy_slot(nBtnRow, btnRow)
        local panel = { window = win, buttons = {}, ownerName = full_name(storageW), title = titleW, titleText = title }
        local mainBox, mainBtn = make_button(btnRow, title, nil, nil, function() A.toggle_popup() end)
        copy_slot(nBtnBox, mainBox)
        if config.ui.mainIcon then A.set_button_icon(mainBtn, config.ui.mainIcon) end
        panel.mainButton = mainBtn
        if onClear then
            local clearBox, clearBtn = make_button(btnRow, clearText or "", nil, nil, onClear)
            copy_slot(nBtnBox, clearBox)
            if config.ui.clearIcon then A.set_button_icon(clearBtn, config.ui.clearIcon) end
            panel.clearButton = clearBtn
        end

        -- 弹出列表挂在窗口底部的零尺寸锚点上
        local holder = construct("SizeBox", tree)
        pcall(function() holder:SetWidthOverride(0) holder:SetHeightOverride(0) end)
        vbox:AddChild(holder)
        pcall(function() holder.Slot:SetHorizontalAlignment(2) end)
        local anchor = construct("CanvasPanel", tree)
        holder:AddChild(anchor)
        local popup = create_widget(storageW, nWin:GetClass())
        copy_fields(nWin, popup, { "ShowRec", "WindowStyle", "Border Brush Color" })
        pcall(function() popup:SetWindowStyle(nWin.WindowStyle) end)
        pcall(function() popup:SetVisibility(VIS_COLLAPSED) end)
        local okA, pslot = pcall(function() return anchor:AddChildToCanvas(popup) end)
        if not (okA and A.is_valid(pslot)) then return nil, "could not attach popup" end
        pcall(function() pslot:SetAutoSize(true) end)
        pcall(function() pslot:SetAlignment({ X = 0.5, Y = 0 }) end)
        pcall(function() pslot:SetPosition({ X = 0, Y = 4 }) end)
        pcall(function() pslot:SetZOrder(100) end)

        local pOverlay = construct("Overlay", tree)
        popup.NamedSlot:AddChild(pOverlay)
        copy_slot(nOverlay, pOverlay)
        local body = construct("HorizontalBox", tree)
        pOverlay:AddChild(body)
        copy_slot(nVBox, body)
        local catCol = construct("VerticalBox", tree)
        body:AddChild(catCol)

        local gap = config.ui.listGap
        for _, b in ipairs(buttons) do
            local key = b.key
            local box, btn = make_button(catCol, b.text, config.ui.buttonWidth, config.ui.listButtonHeight,
                function() onClick(key) end)
            set_padding(box, 0, gap, 0, gap)
            panel.buttons[key] = btn
        end

        local listHeight = (config.ui.listButtonHeight + gap * 2) * #buttons
        local optHost = construct("SizeBox", tree)
        pcall(function()
            optHost:SetMinDesiredHeight(listHeight)
            optHost:SetMaxDesiredHeight(listHeight)
            optHost:SetWidthOverride((config.ui.listButtonWidth + gap * 2) * config.ui.listColumns + 12)
        end)
        local scroll = construct("ScrollBox", tree)
        optHost:AddChild(scroll)
        local wrap = construct("WrapBox", tree)
        pcall(function()
            wrap.bExplicitWrapSize = true
            wrap.WrapSize = (config.ui.listButtonWidth + gap * 2) * config.ui.listColumns
        end)
        scroll:AddChild(wrap)
        body:AddChild(optHost)
        set_padding(optHost, gap * 4, 0, 0, 0)
        panel.popup = popup
        panel.spacer = spacer
        panel.optHost, panel.optWrap = optHost, wrap
        panel.makeButton = function(text, width, height, onClickFn)
            local box, btn = make_button(wrap, text, width, height, onClickFn)
            set_padding(box, gap, gap, gap, gap)
            return box, btn
        end

        A.panel = panel
        A.log("Filter panel built")
        return panel
    end

    function A.show_options(key, items, onPick)
        local p = live_panel()
        if not p then return end
        A.hide_options()
        p.optButtons = {}
        for i, it in ipairs(items) do
            local box, btn = p.makeButton(it.text, config.ui.listButtonWidth, config.ui.listButtonHeight,
                function() onPick(i) end)
            pcall(function() btn:SetSelected(it.selected == true) end)
            p.optButtons[#p.optButtons + 1] = btn
        end
        p.optKey = key
    end

    function A.hide_options()
        local p = live_panel()
        if not p then return end
        for _, btn in ipairs(p.optButtons or {}) do
            pcall(function() click_handlers[btn:GetFullName()] = nil end)
        end
        p.optButtons = {}
        pcall(function() p.optWrap:ClearChildren() end)
        p.optKey = nil
    end

    function A.mark_button(key, on)
        local p = live_panel()
        local btn = p and p.buttons[key]
        if btn then pcall(function() btn:SetSelected(on) end) end
    end

    function A.popup_open()
        local p = live_panel()
        if not (p and A.is_valid(p.popup)) then return false end
        local ok, v = pcall(function() return p.popup:IsVisible() end)
        return ok and v == true
    end

    function A.toggle_popup(open)
        local p = live_panel()
        if not (p and A.is_valid(p.popup)) then return end
        if open == nil then open = not A.popup_open() end
        if open then
            pcall(function() p.popup:SetVisibility(VIS_VISIBLE) end)
        else
            A.hide_options()
            pcall(function() p.popup:SetVisibility(VIS_COLLAPSED) end)
        end
        pcall(function() p.mainButton:SetSelected(open) end)
        if A.on_popup_toggle then A.on_popup_toggle(open) end
    end

    -- 窗口标题显示筛选项数
    function A.set_main_text(text, count)
        local p = live_panel()
        if not p then return end
        if config.ui.mainIcon and A.is_valid(p.title) then
            local t = (count and count > 0) and (p.titleText .. " · " .. text) or p.titleText
            pcall(function() p.title.Text = FText(t) p.title:Refresh() end)
        elseif A.is_valid(p.mainButton) then
            A.set_button_text(p.mainButton, text)
        end
    end

    function A.remove_filter_panel()
        local p = live_panel()
        if p then
            for _, w in ipairs({ p.popup, p.window, p.spacer }) do
                if A.is_valid(w) then pcall(function() w:RemoveFromParent() end) end
            end
        end
        A.panel = nil
    end

    -- 点房间按钮（I/II/III）后，下一帧调用 fn
    function A.on_room_switch(fn)
        local ok = false
        for _, name in ipairs({ "ChooseFirstRoom", "ChooseSecondRoom", "ChooseThirdRoom" }) do
            local okH = pcall(RegisterHook, "/Script/GCMC.StorageSelectionOverlay:" .. name,
                function() end,
                function()
                    ExecuteInGameThread(function()
                        local okF, err = pcall(fn)
                        if not okF then A.log("Room switch handler error: %s", tostring(err)) end
                    end)
                end)
            ok = ok or okH
        end
        return ok
    end

    function A.on_auto_arrange(fn)
        return pcall(RegisterHook,
            "/Game/AGCMC/OreAndGem/OreStorage/BP_OreStorage.BP_OreStorage_C:On_AutoArrange_Event",
            function() end,
            function()
                local ok, err = pcall(fn)
                if not ok then A.log("After-arrange handler error: %s", tostring(err)) end
            end)
    end

    return A
end

return { new = new }
