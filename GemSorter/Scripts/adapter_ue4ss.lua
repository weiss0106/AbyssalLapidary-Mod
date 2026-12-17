-- adapter_ue4ss.lua
-- 适配层：所有 UE4SS 专有的调用都在这个文件里。换用其他 Mod 接口时，实现同名函数即可。

local function new(config)
    local A = {}
    A.log = function() end  -- 由 main.lua 设置
    A._info_cache, A._mineral_cache = {}, {}

    -- ===== 基础工具 =====
    function A.is_valid(obj)
        if obj == nil then return false end
        local ok, valid = pcall(function() return obj:IsValid() end)
        return ok and valid == true
    end

    -- UE 的 FName/FString/FText 转字符串；数字、布尔原样返回；无效对象返回 nil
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

    -- ===== 仓库与石头 =====
    -- 当前查看的仓库房间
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
        local items = {}
        for _, obj in ipairs(FindAllOf(src.class) or {}) do
            if is_instance(obj) and matches_where(obj, src.where) and in_storage(obj, storage, src.storageField) then
                items[#items + 1] = obj
            end
        end
        return items
    end

    -- ===== 属性读取 =====
    -- 每种读取第一次出错的原因，由 controller 取走打日志
    A.errors = {}
    function A.take_errors()
        local e = A.errors
        A.errors = {}
        return e
    end

    -- config 里 call = "@名字" 对应的自定义读取
    A.custom = {}

    -- UE4SS 调用约定：返回值直接返回；每个输出参数传一个空表，调用后从表里按参数名取值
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

    -- 游戏自动整理用的排序信息（BP_OreStorage_C:GetArrangeInfo）。结构体输出参数的字段会直接写进传入的表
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
        r = { MineralTypeRank = A.normalize(info.MineralTypeRank) }
        A._info_cache[key] = r
        return r
    end

    -- 主矿物资料（GetMajorMineral 第三个输出）：中文名、颜色、矿物材料资产
    function A.mineral_data(obj)
        local key = obj:GetFullName()
        local r = A._mineral_cache[key]
        if r then return r end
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
            r.color = A.classify_color(col.R, col.G, col.B)
        end)
        A._mineral_cache[key] = r
        return r
    end

    -- 12 个矿物大类（StorageMgr.AutoArrangeMineralTypes）。不是每个房间都有这张表，取第一张非空的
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

    -- 分类：按主矿物的材料资产查大类表，查不到再用整理信息里的大类序号；未处理的原石为"其他"
    function A.category_of(obj)
        local other = config.otherCategoryName
        local okI, info = pcall(arrange_info, obj)
        if okI and info.MineralTypeRank == config.rawOreRank then return other end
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

    local function is_unprocessed(obj)
        local c = A.category_of(obj)
        return c == config.otherCategoryName or c == config.rockCategory
    end

    -- 颜色：优先用游戏自己的颜色名（LinearColorToColorNameText），取不到时按 HSV 分类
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

    -- 按函数名找到它所在类的默认对象（用来调用静态函数），结果缓存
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

    -- 活化率：场景里常驻的活化检测器组件的 CalculateActivationRatio，与信息栏显示的数值一致
    local function activation_ratio(obj)
        if not A.is_valid(A._detector) then A._detector = first_instance("ActivationDetectorComponent") end
        local det = A._detector
        if not det then error("ActivationDetectorComponent not found") end
        local data = obj["Output Data"]
        if not A.is_valid(data) then return nil end
        local eligible, activated = {}, {}
        local r = det:CalculateActivationRatio(data, det.MineralDataTable, eligible, activated)
        if type(r) ~= "number" then r = A.normalize(r) end
        -- 没有可活化体素的石头算读不到
        if A.normalize(eligible.EligibleCount) == 0 then return nil end
        return r
    end

    A.custom["@category"] = function(obj) return A.category_of(obj) end
    A.custom["@activation"] = function(obj) return activation_ratio(obj) end
    A.custom["@mineral"] = function(obj, def)
        local d = A.mineral_data(obj)
        if def.pick == "color" then
            if is_unprocessed(obj) then return config.otherColorName end
            if d.gameColor == nil then d.gameColor = game_color_name(d.rawColor) or false end
            return d.gameColor or d.color
        end
        return d[def.pick]
    end

    -- ===== 隐藏石头 =====
    -- 体素石头要逐个组件设为不可见并关闭碰撞。石头上有平时就隐藏的辅助部件，
    -- 所以隐藏前记下每个组件的可见状态，恢复时按记录还原。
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

    local function hide_actor(actor, hidden)
        local key = actor:GetFullName()
        if hidden then
            if saved_vis[key] then return true end
            local comps, root = scene_components(actor)
            local saved = {}
            for _, c in ipairs(comps) do
                local okV, vis = pcall(function() return c:IsVisible() end)
                saved[#saved + 1] = { c = c, v = okV and vis or false }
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
            for _, rec in ipairs(saved) do
                if A.is_valid(rec.c) then pcall(function() rec.c:SetVisibility(rec.v, false) end) end
            end
            if saved.collision ~= false then pcall(function() actor:SetActorEnableCollision(true) end) end
            saved_vis[key] = nil
        end
        return pcall(function() actor:SetActorHiddenInGame(false) end)
    end

    -- 同时处理附着在石头上的 Actor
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

    -- ===== 界面：在原生"自动整理设置"窗口里插入筛选栏 =====
    local VIS_VISIBLE, VIS_COLLAPSED = 0, 1

    local function child(w, i)
        local ok, c = pcall(function() return w:GetChildAt(i) end)
        if ok and A.is_valid(c) then return c end
        return nil
    end

    -- 按名字在控件树里找控件（包括子控件蓝图内部）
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

    -- 用游戏的方式创建控件，样式与原生一致
    local function create_widget(owner, widgetClass)
        local lib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        return lib:Create(owner, widgetClass, FindFirstOf("PlayerController"))
    end

    local function construct(className, outer)
        return StaticConstructObject(StaticFindObject("/Script/UMG." .. className), outer)
    end

    -- 复制原生控件在父容器里的边距、对齐和占比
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

    -- 点击原生按钮时游戏会调用这个函数；挂一次钩子，按按钮全名分发
    local BUTTON_CLICK = "/Game/AGCMC/UIMisc/WBPs/WBP_GCMCButton.WBP_GCMCButton_C:BndEvt__WBP_Button_Button_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"
    local click_handlers = {}
    local click_hooked = false
    local function on_button_click(btn, fn)
        click_handlers[btn:GetFullName()] = fn
        if click_hooked then return end
        click_hooked = true
        RegisterHook(BUTTON_CLICK, function(ctx)
            local okS, self = pcall(function() return ctx:get() end)
            if not okS or not A.is_valid(self) then return end
            local h = click_handlers[self:GetFullName()]
            if h then
                local ok, err = pcall(h)
                if not ok then A.log("Click handler error: %s", tostring(err)) end
            end
        end)
    end

    -- 当前显示的仓库界面。每次打开都会新建一个，旧的可能还在，所以挑在屏幕上的那个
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

    function A.panel_alive()
        local w = A.panel and A.panel.window
        if not A.is_valid(w) then return false end
        local ok, parent = pcall(function() return w:GetParent() end)
        if not (ok and A.is_valid(parent)) then return false end
        local cur = A.storage_widget()
        if cur and A.is_valid(A.panel.owner) and cur:GetFullName() ~= A.panel.owner:GetFullName() then return false end
        return true
    end

    -- 仿照原生"排序规则"窗口，在它右边建一个"筛选"窗口。
    -- buttons: { { key, text }, ... }；点击时调用 onClick(key)
    function A.build_filter_panel(title, buttons, onClick)
        local storageW = A.storage_widget()
        if not A.is_valid(storageW) then return nil, "storage screen not open" end
        local tree = storageW.WidgetTree
        local nWin = find_widget(tree.RootWidget, config.ui.sortWindowName)
        if not nWin then return nil, "sort-rule window not found" end
        local row = nWin:GetParent()
        -- 原生结构：Window -> NamedSlot -> Overlay -> VerticalBox -> [标题, SizeBox(分隔线), HorizontalBox(按钮)]
        local nOverlay = child(nWin.NamedSlot, 0)
        local nVBox = nOverlay and child(nOverlay, 0)
        local nTitle = nVBox and child(nVBox, 0)
        local nLineBox = nVBox and child(nVBox, 1)
        local nLine = nLineBox and child(nLineBox, 0)
        local nBtnRow = nVBox and child(nVBox, 2)
        local nBtnBox = nBtnRow and child(nBtnRow, 0)
        local nBtn = nBtnBox and child(nBtnBox, 0)
        if not (nTitle and nLine and nBtn) then return nil, "native window layout changed" end

        -- 与左侧窗口之间的间隔
        local idx = row:GetChildIndex(nWin)
        local nSpacer = idx and idx > 0 and child(row, idx - 1) or nil
        if nSpacer then
            local sp = construct("Spacer", tree)
            pcall(function() sp:SetSize(nSpacer.Size) end)
            row:AddChild(sp)
            copy_slot(nSpacer, sp)
            A._panel_spacer = sp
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

        local btnRow = construct("HorizontalBox", tree)
        vbox:AddChild(btnRow)
        copy_slot(nBtnRow, btnRow)

        local panel = { window = win, buttons = {}, owner = storageW }
        for _, b in ipairs(buttons) do
            local box = construct("SizeBox", tree)
            copy_sizebox(nBtnBox, box, config.ui.buttonWidth)
            local btn = create_widget(storageW, nBtn:GetClass())
            copy_fields(nBtn, btn, BUTTON_FIELDS)
            box:AddChild(btn)
            copy_slot(nBtn, btn)
            btnRow:AddChild(box)
            copy_slot(nBtnBox, box)
            A.set_button_text(btn, b.text)
            local key = b.key
            on_button_click(btn, function() onClick(key) end)
            panel.buttons[key] = btn
        end

        -- 选项列表：按钮下方可滚动、自动换行的区域，默认收起
        local optHost = construct("SizeBox", tree)
        pcall(function() optHost:SetMaxDesiredHeight(config.ui.listMaxHeight) end)
        local scroll = construct("ScrollBox", tree)
        optHost:AddChild(scroll)
        local wrap = construct("WrapBox", tree)
        pcall(function()
            wrap.bExplicitWrapSize = true
            wrap.WrapSize = config.ui.buttonWidth * #buttons
        end)
        scroll:AddChild(wrap)
        vbox:AddChild(optHost)
        copy_slot(nBtnRow, optHost)
        pcall(function() optHost:SetVisibility(VIS_COLLAPSED) end)
        panel.optHost, panel.optWrap = optHost, wrap
        panel.makeButton = function(text, width, height, onClickFn)
            local box = construct("SizeBox", tree)
            pcall(function() box:SetWidthOverride(width) box:SetHeightOverride(height) end)
            local btn = create_widget(storageW, nBtn:GetClass())
            copy_fields(nBtn, btn, BUTTON_FIELDS)
            box:AddChild(btn)
            A.set_button_text(btn, text)
            on_button_click(btn, onClickFn)
            return box, btn
        end

        A.panel = panel
        A.log("Filter panel built")
        return panel
    end

    -- 在按钮下方展开选项列表。items: { { text, selected }, ... }；点第 i 项调用 onPick(i)
    function A.show_options(key, items, onPick)
        local p = A.panel
        if not p then return end
        A.hide_options()
        p.optButtons = {}
        for i, it in ipairs(items) do
            local box, btn = p.makeButton(it.text, config.ui.listButtonWidth, config.ui.listButtonHeight,
                function() onPick(i) end)
            pcall(function() btn:SetSelected(it.selected == true) end)
            p.optWrap:AddChild(box)
            p.optButtons[#p.optButtons + 1] = btn
        end
        pcall(function() p.optHost:SetVisibility(VIS_VISIBLE) end)
        p.optKey = key
    end

    function A.hide_options()
        local p = A.panel
        if not p then return end
        for _, btn in ipairs(p.optButtons or {}) do
            pcall(function() click_handlers[btn:GetFullName()] = nil end)
        end
        p.optButtons = {}
        pcall(function() p.optWrap:ClearChildren() end)
        pcall(function() p.optHost:SetVisibility(VIS_COLLAPSED) end)
        p.optKey = nil
    end

    function A.mark_button(key, on)
        local btn = A.panel and A.panel.buttons[key]
        if btn then pcall(function() btn:SetSelected(on) end) end
    end

    function A.remove_filter_panel()
        if A.panel and A.is_valid(A.panel.window) then pcall(function() A.panel.window:RemoveFromParent() end) end
        if A.is_valid(A._panel_spacer) then pcall(function() A._panel_spacer:RemoveFromParent() end) end
        A.panel = nil
    end

    -- 游戏"自动整理"结束后调用 fn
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
