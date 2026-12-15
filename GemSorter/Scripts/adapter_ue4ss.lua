-- adapter_ue4ss.lua
-- 适配层：所有 UE4SS 专有的调用都只在这个文件里。
-- 以后换成官方 Mod 接口时，照着同样的函数名写一个 adapter_official.lua 即可。

local function new(config)
    local A = {}

    function A.is_valid(obj)
        if obj == nil then return false end
        local ok, valid = pcall(function() return obj:IsValid() end)
        return ok and valid == true
    end

    -- UE 的 FName/FString/FText 转字符串；数字、布尔原样返回
    function A.normalize(value)
        if value == nil then return nil end
        local t = type(value)
        if t == "number" or t == "string" or t == "boolean" then return value end
        if t == "userdata" or t == "table" then
            -- 不存在的字段会返回一个无效对象（日志里显示成 TrivialObject），当作读不到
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

    function A.storage_label(storage)
        local n = full_name(storage) or "?"
        return n:match("([^%.]+)$") or n
    end

    -- 返回玩家当前正在看的那个仓库房间（StorageMgr:GetViewedStorage），失败时退回第一个
    function A.find_storage()
        local first
        for _, s in ipairs(FindAllOf(config.storageClass) or {}) do
            if A.is_valid(s) and not full_name(s):find("Default__", 1, true) then
                first = first or s
                if config.viewedStorageFunction then
                    local ok, viewed = pcall(function() return s[config.viewedStorageFunction](s) end)
                    if ok and A.is_valid(viewed) then return viewed end
                end
            end
        end
        if first then return first end
        return nil, string.format("No %s found. Open the ore storage first.", config.storageClass)
    end

    -- storageField：石头身上指向所属仓库房间的字段；为 nil 时不按房间过滤
    function A._in_storage(obj, storage, storageField)
        if storageField == nil or storage == nil then return true end
        local ok, owner = pcall(function() return obj[storageField] end)
        if not ok or not A.is_valid(owner) then return false end
        return full_name(owner) == full_name(storage)
    end

    -- where = { 字段名 = 期望值 }，例如 { InStorage = true } 只要放在仓库里的石头
    function A._matches_where(obj, where)
        for field, expected in pairs(where or {}) do
            local ok, v = pcall(function() return A.normalize(obj[field]) end)
            if not ok or v ~= expected then return false end
        end
        return true
    end

    -- 调用游戏函数读属性。UE4SS 的约定：输出参数传一个空 table，调用后值写在 table[参数名] 里。
    -- 每个函数第一次失败的原因，排序后打到日志里方便排查
    A.errors = {}

    -- UE4SS 调用约定（从日志里试出来的）：返回值（ReturnValue）不算参数，直接作为返回值；
    -- 每个输出参数要单独传一个空 table，调用后值写在 table[参数名] 里。
    -- def.outs = 函数的输出参数个数（不写时：有 out 就是 1，没有就是 0）
    -- 需要多步计算的属性，写在这里；config 里用 call = "@名字" 引用
    A.custom = {}

    local function find_cdo(path)
        local ok, o = pcall(function() return StaticFindObject(path) end)
        if ok and A.is_valid(o) then return o end
        return nil
    end

    -- 日志函数由 main.lua 设置；分步调试时用
    A.log = function() end

    -- 吸引力：照搬游戏信息面板 WBP_InfoClickOre 里 AddStorageAttraction 的算法
    --   1. 石头:GetOreValue → 底价和各项系数
    --   2. MonolithBlueprintLibrary.CalculateCatalysisIntrinsicInputValue → 内在价值
    --   3. ShopAttractionLibrary.RefreshAttractionDetails(…, 内在价值, Config) → 输出参数 Attraction
    -- 2026-12-14：整套跑在排序里时游戏崩溃了，还不知道是哪一步。
    -- 所以先只在 Ctrl+F9 里对“当前点开的那一块”分步跑，每步之前打日志，maxStage 控制跑到第几步。
    function A.attraction_steps(obj, maxStage, verbose)
        local say = verbose and A.log or function() end
        say("step 1: GetOreValue")
        local names = { "FinalValue", "BaseValue", "PurityFactor", "DamagedFactor", "BuyerPreferenceFactor",
            "OtherFactor", "SizeFactor", "QualityFactor", "RequestFactor", "CorruptedFactor", "AnomalyVariantFactor" }
        local outs = {}
        for i = 1, #names do outs[i] = {} end
        obj:GetOreValue(nil, false, table.unpack(outs))
        local f = {}
        for i, name in ipairs(names) do f[name] = outs[i][name] end
        say("step 1 ok: Base=%s Purity=%s Damaged=%s Quality=%s Corrupted=%s Anomaly=%s Final=%s",
            tostring(f.BaseValue), tostring(f.PurityFactor), tostring(f.DamagedFactor), tostring(f.QualityFactor),
            tostring(f.CorruptedFactor), tostring(f.AnomalyVariantFactor), tostring(f.FinalValue))
        if maxStage < 2 then return nil end

        say("step 2: CalculateCatalysisIntrinsicInputValue")
        local monolith = find_cdo("/Script/GCMC.Default__MonolithBlueprintLibrary")
        if not monolith then error("MonolithBlueprintLibrary not found") end
        local intrinsic = monolith:CalculateCatalysisIntrinsicInputValue(f.BaseValue, f.PurityFactor,
            f.DamagedFactor, f.QualityFactor, f.CorruptedFactor, f.AnomalyVariantFactor)
        say("step 2 ok: intrinsic=%s", tostring(intrinsic))
        if maxStage < 3 then return nil, intrinsic end

        say("step 3: RefreshAttractionDetails")
        local lib = find_cdo("/Script/GCMC.Default__ShopAttractionLibrary")
        local sub = FindFirstOf("ShopAttractionSubsystem")
        if not lib or not A.is_valid(sub) then error("ShopAttraction library/subsystem not found") end
        local outA, outS = {}, {}
        lib:RefreshAttractionDetails({}, {}, false, intrinsic, sub.Config, outA, outS)
        say("step 3 ok: attraction=%s source=%s", tostring(outA.Attraction), tostring(outS.SourceValue))
        return outA.Attraction, intrinsic
    end

    A.custom["@attraction"] = function(obj)
        local v = A.attraction_steps(obj, 3, false)
        return v
    end

    -- 找到玩家当前点开的那一块（信息面板 WBP_InfoClickOre_C 的 "Voxel World Ctl" 字段）
    function A.clicked_item()
        local panel = FindFirstOf("WBP_InfoClickOre_C")
        if not A.is_valid(panel) then return nil end
        local ok, ore = pcall(function() return panel["Voxel World Ctl"] end)
        if ok and A.is_valid(ore) then return ore end
        return nil
    end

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
        local v
        if def.out then
            for i = 1, n do
                if args[i][def.out] ~= nil then v = args[i][def.out] break end
            end
        else
            v = ret
        end
        if v == nil then
            local keys = {}
            for i = 1, n do
                for k, x in pairs(args[i]) do keys[#keys + 1] = tostring(k) .. "=" .. tostring(x) end
            end
            A.errors[def.call] = A.errors[def.call] or string.format(
                "no value (return=%s, out={%s})", tostring(ret), table.concat(keys, ", "))
        end
        return A.normalize(v)
    end

    function A.take_errors()
        local e = A.errors
        A.errors = {}
        return e
    end

    function A.list_items(storage)
        local src = config.itemSource
        if src == nil then
            return nil, "itemSource is not set in config.lua. Probe first (Ctrl+F8)."
        end
        A._info_cache = {}
        A._mineral_cache = {}
        local items = {}
        if src.mode == "findAll" then
            for _, obj in ipairs(FindAllOf(src.class) or {}) do
                if A.is_valid(obj) and not full_name(obj):find("Default__", 1, true)
                    and A._matches_where(obj, src.where)
                    and A._in_storage(obj, storage, src.storageField) then
                    items[#items + 1] = obj
                end
            end
        elseif src.mode == "field" then
            local arr = storage
            for _, name in ipairs(src.path) do
                if arr == nil then break end
                arr = arr[name]
            end
            if arr == nil then
                return nil, "Field not found on storage: " .. table.concat(src.path, ".")
            end
            arr:ForEach(function(_, elem)
                local v = elem:get()
                if v ~= nil then items[#items + 1] = v end
            end)
        else
            return nil, "itemSource.mode must be field or findAll"
        end
        return items
    end

    -- 隐藏一块石头：石头是体素渲染的，光 SetActorHiddenInGame 不够，要把各个组件设为不可见。
    -- 但石头身上还有平时就隐藏的辅助部件（箭头、图钉之类），所以隐藏前先记下每个组件原来是否可见，
    -- 恢复时按记录还原，不能一股脑全部设为可见（2026-12-14 出过这个问题）
    A._saved_vis = {}
    -- 根组件及其所有下级组件（包括运行时挂上去的体素网格）
    local function scene_components(actor)
        local list, seen = {}, {}
        local function add(c)
            if not A.is_valid(c) then return end
            local okN, n = pcall(function() return c:GetFullName() end)
            if okN and not seen[n] then seen[n] = true list[#list + 1] = c end
        end
        local okR, root = pcall(function() return actor:K2_GetRootComponent() end)
        if okR and A.is_valid(root) then
            add(root)
            pcall(function()
                local out = {}
                root:GetChildrenComponents(true, out)
                local arr = out.Children
                if arr and arr.ForEach then arr:ForEach(function(_, e) add(e:get()) end) end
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
            if A._saved_vis[key] then return true end
            local comps, root = scene_components(actor)
            local saved = {}
            for _, c in ipairs(comps) do
                local okV, vis = pcall(function() return c:IsVisible() end)
                saved[#saved + 1] = { c = c, v = okV and vis or false }
            end
            -- 碰撞也关掉，否则鼠标移到隐藏的石头上还会弹信息栏；记下原来的状态以便还原
            local okC, coll = pcall(function() return actor:GetActorEnableCollision() end)
            saved.collision = okC and coll
            pcall(function() actor:SetActorEnableCollision(false) end)
            A._saved_vis[key] = saved
            -- 隐藏：从根组件往下全部设为不可见（这个办法之前实测有效）
            if A.is_valid(root) then pcall(function() root:SetVisibility(false, true) end) end
            for _, c in ipairs(comps) do pcall(function() c:SetVisibility(false, false) end) end
            if not A._logged_comp_count and A.log then
                A._logged_comp_count = true
                A.log("Hiding ore: %d components recorded", #comps)
            end
            return pcall(function() actor:SetActorHiddenInGame(true) end)
        end
        local saved = A._saved_vis[key]
        if saved then
            -- 恢复：先整体设为可见（覆盖记录里没有的组件），再把原本就隐藏的辅助部件（箭头、图钉）重新藏回去
            pcall(function() actor:K2_GetRootComponent():SetVisibility(true, true) end)
            for _, rec in ipairs(saved) do
                if A.is_valid(rec.c) then pcall(function() rec.c:SetVisibility(rec.v, false) end) end
            end
            if saved.collision ~= false then pcall(function() actor:SetActorEnableCollision(true) end) end
            A._saved_vis[key] = nil
        end
        return pcall(function() actor:SetActorHiddenInGame(false) end)
    end
    function A.set_hidden(item, hidden)
        local ok = hide_actor(item, hidden)
        pcall(function()
            local out = {}
            item:GetAttachedActors(out, true, true)
            local arr = out.OutActors
            if arr and arr.ForEach then
                arr:ForEach(function(_, e) hide_actor(e:get(), hidden) end)
            end
        end)
        return ok
    end

    -- 【待探测后实现】调用游戏自带的自动整理。
    -- 线索：AOreStoragePages 有 BuildAutoArrangeSortInfo / AutoArrangeStorageWithSortInfo / ItemSortInfoMap。
    function A.apply_order(storage, ordered)
        return false, "autoArrange is not implemented yet"
    end

    -- 一个 UObject 的“名字 + 类名”，不是 UObject 时返回 nil
    local function object_label(v)
        if type(v) ~= "userdata" then return nil end
        local ok, name = pcall(function() return v:GetFullName() end)
        if ok and type(name) == "string" and name ~= "" then return name end
        return nil
    end

    -- 把字段值写成一行；数组写出长度和前几个元素
    local function describe_value(v, ptype, follow)
        if ptype == "ArrayProperty" then
            local ok, n = pcall(function() return v:GetArrayNum() end)
            if not ok then return "(array, read failed)" end
            local parts = {}
            pcall(function()
                v:ForEach(function(i, elem)
                    if i > 3 then return true end
                    local e = elem:get()
                    local label = object_label(e)
                    if label then follow[#follow + 1] = e end
                    parts[#parts + 1] = label or tostring(A.normalize(e))
                end)
            end)
            return string.format("[%d] %s", n, table.concat(parts, " | "))
        end
        local label = object_label(v)
        if label and (ptype == "ObjectProperty" or ptype == "WeakObjectProperty") then
            follow[#follow + 1] = v
            return label
        end
        return tostring(A.normalize(v))
    end

    local function dump_object(out, obj, title, follow)
        follow = follow or {}
        out:write(string.format("==== %s ====\n%s\n", title, obj:GetFullName()))
        local class = obj:GetClass()
        while A.is_valid(class) do
            local cname = class:GetFName():ToString()
            out:write(string.format("-- fields of %s\n", cname))
            class:ForEachProperty(function(prop)
                local name = prop:GetFName():ToString()
                local ptype = prop:GetClass():GetFName():ToString()
                local ok, value = pcall(function() return describe_value(obj[name], ptype, follow) end)
                out:write(string.format("  %-40s %-22s %s\n", name, ptype, ok and value or "(read failed)"))
            end)
            out:write(string.format("-- functions of %s\n", cname))
            pcall(function()
                class:ForEachFunction(function(func)
                    local params = {}
                    func:ForEachProperty(function(p)
                        params[#params + 1] = p:GetFName():ToString() .. ":" .. p:GetClass():GetFName():ToString()
                    end)
                    out:write(string.format("  %s(%s)\n", func:GetFName():ToString(), table.concat(params, ", ")))
                end)
            end)
            local ok, super = pcall(function() return class:GetSuperStruct() end)
            if not ok then break end
            class = super
            -- 到引擎基类就停，避免导出几千行
            if A.is_valid(class) then
                local n = class:GetFName():ToString()
                if n == "Actor" or n == "ActorComponent" or n == "Object" or n == "UserWidget" then break end
            end
        end
        out:write("\n")
    end

    -- 从仓库出发，顺着对象字段和数组往下导出，最多 MAX_DEPTH 层、MAX_OBJECTS 个对象
    local MAX_DEPTH, MAX_OBJECTS = 3, 80

    function A.dump(storage, items)
        local path = "GemSorter_dump.txt"
        local out = io.open(path, "w")
        if out == nil then return nil, "Cannot write " .. path end
        local seen, count = {}, 0
        local queue = { { obj = storage, depth = 0, title = "Storage" } }
        if items and items[1] then queue[#queue + 1] = { obj = items[1], depth = 1, title = "First ore" } end
        -- config.probeExtra：额外要导出的对象，{ class = "类名" } 用 FindFirstOf，{ path = "/Script/..." } 用 StaticFindObject
        for _, extra in ipairs(config.probeExtra or {}) do
            local ok, obj = pcall(function()
                if extra.class then return FindFirstOf(extra.class) end
                return StaticFindObject(extra.path)
            end)
            if ok and A.is_valid(obj) then
                table.insert(queue, 1, { obj = obj, depth = MAX_DEPTH - (extra.follow or 0), title = "Extra " .. (extra.class or extra.path), priority = true })
            else
                out:write("==== Extra not found: " .. tostring(extra.class or extra.path) .. " ====\n\n")
            end
        end
        local head = 1
        while head <= #queue and count < MAX_OBJECTS do
            local node = queue[head]
            head = head + 1
            local ok, key = pcall(function() return node.obj:GetFullName() end)
            if ok and key and not seen[key] then
                seen[key] = true
                count = count + 1
                local follow = {}
                local okDump, err = pcall(dump_object, out, node.obj,
                    string.format("%s (depth %d)", node.title, node.depth), follow)
                if not okDump then out:write("  (dump error: " .. tostring(err) .. ")\n\n") end
                if node.depth < MAX_DEPTH then
                    for i, child in ipairs(follow) do
                        local c = { obj = child, depth = node.depth + 1, title = "Child", priority = node.priority }
                        -- 额外对象的子对象紧接着导出，避免被数量上限截掉
                        if node.priority then table.insert(queue, head + i - 1, c) else queue[#queue + 1] = c end
                    end
                end
            end
        end
        out:close()
        return string.format("Dumped %d objects to %s (next to the game exe).", count, path)
    end

    -- 重排探测（只读）：导出自动整理相关的结构、枚举、函数，写到 GemSorter_arrange.txt
    function A.arrange_probe(storage)
        local path = "GemSorter_arrange.txt"
        local out = io.open(path, "w")
        if out == nil then return nil, "Cannot write " .. path end
        local function w(fmt, ...) out:write(string.format(fmt, ...) .. "\n") end
        local function props(title, struct)
            w("==== %s ====", title)
            if not A.is_valid(struct) then w("  (not found)") return end
            local ok, err = pcall(function()
                struct:ForEachProperty(function(prop)
                    w("  %-32s %s", prop:GetFName():ToString(), prop:GetClass():GetFName():ToString())
                end)
            end)
            if not ok then w("  error: %s", tostring(err)) end
        end
        for _, name in ipairs({ "StorageAutoArrangeSortInfo", "StorageAutoArrangeItemChange", "OreStorageItem", "StoragePlacementPlan" }) do
            props("Struct " .. name, StaticFindObject("/Script/GCMC." .. name))
        end
        for _, name in ipairs({ "EStorageAutoArrangeRule", "EStorageAutoArrangeSortStrategy", "EStorageAutoArrangeHorizontalOrder",
                                "EStorageAutoArrangeVerticalOrder", "EStorageAutoArrangeScanPriority", "EStorageAutoArrangeStartDirection" }) do
            w("==== Enum %s ====", name)
            local e = StaticFindObject("/Script/GCMC." .. name)
            if A.is_valid(e) then
                local ok, err = pcall(function()
                    e:ForEachName(function(n, v) w("  %s = %s", n:ToString(), tostring(v)) end)
                end)
                if not ok then w("  error: %s", tostring(err)) end
            else w("  (not found)") end
        end
        w("==== Storage %s ====", storage and A.storage_label(storage) or "nil")
        if storage then
            for _, f in ipairs({ "AutoArrangeRule", "PlacedItems" }) do
                local ok, v = pcall(function() return storage[f] end)
                if ok and v ~= nil and type(v) == "userdata" and v.GetArrayNum then
                    w("  %s: array of %d", f, v:GetArrayNum())
                else
                    w("  %s: %s", f, tostring(ok and A.normalize(v) or v))
                end
            end
        end
        -- 原生仓库界面的控件树：看看有哪些按钮、下拉框可以复用
        for _, cls in ipairs(config.storageWidgetClasses or { "WBP_Storage_C" }) do
            w("==== Widget tree %s ====", cls)
            local okW, widget = pcall(FindFirstOf, cls)
            if okW and A.is_valid(widget) then
                local count = 0
                local function walk(wd, depth)
                    if count >= 800 or depth > 24 or not A.is_valid(wd) then return end
                    count = count + 1
                    local okC, cn = pcall(function() return wd:GetClass():GetFName():ToString() end)
                    local okN, nm = pcall(function() return wd:GetFName():ToString() end)
                    w("%s%s  [%s]", string.rep("  ", depth + 1), okN and nm or "?", okC and cn or "?")
                    local okK, n = pcall(function() return wd:GetChildrenCount() end)
                    if okK and type(n) == "number" then
                        for i = 0, n - 1 do
                            local okI, child = pcall(function() return wd:GetChildAt(i) end)
                            if okI then walk(child, depth + 1) end
                        end
                    end
                    -- 用户控件（子 WBP）要进入它自己的 WidgetTree
                    local okT, root = pcall(function() return wd.WidgetTree.RootWidget end)
                    if okT and A.is_valid(root) and depth > 0 then walk(root, depth + 1) end
                end
                local okR, root = pcall(function() return widget.WidgetTree.RootWidget end)
                if okR then walk(root, 0) else w("  (no WidgetTree)") end
            else
                w("  (not found; open the storage screen first)")
            end
        end
        -- 游戏蓝图里跟整理有关的函数，看参数（只读）
        for _, fpath in ipairs(config.arrangeFunctions or {}) do
            local f = StaticFindObject(fpath)
            local params = {}
            if A.is_valid(f) then
                pcall(function()
                    f:ForEachProperty(function(prop)
                        params[#params + 1] = prop:GetFName():ToString() .. ":" .. prop:GetClass():GetFName():ToString()
                    end)
                end)
                w("==== Params %s ====\n  (%s)", fpath, table.concat(params, ", "))
            else
                w("==== Params %s ====\n  (not found)", fpath)
            end
        end
        -- 原生控件类自己的函数和字段：看看按钮怎么改文字、怎么响应点击
        for _, cls in ipairs(config.widgetClassesToInspect or {}) do
            local okI, inst = pcall(FindFirstOf, cls)
            w("==== Class %s ====", cls)
            if okI and A.is_valid(inst) then
                local c = inst:GetClass()
                w("  path: %s", c:GetFullName())
                pcall(function()
                    c:ForEachProperty(function(prop)
                        w("  field %-30s %s", prop:GetFName():ToString(), prop:GetClass():GetFName():ToString())
                    end)
                end)
                pcall(function()
                    c:ForEachFunction(function(f)
                        local ps = {}
                        pcall(function()
                            f:ForEachProperty(function(prop)
                                local n = prop:GetFName():ToString()
                                if not n:find("^CallFunc_") and not n:find("^K2Node_") and not n:find("^Temp_") then ps[#ps + 1] = n end
                            end)
                        end)
                        w("  func  %s(%s)", f:GetFName():ToString(), table.concat(ps, ", "))
                    end)
                end)
            else
                w("  (not found)")
            end
        end
        -- 按关键字找函数（config.probeFunctionKeywords），并列出参数
        local kws = config.probeFunctionKeywords or { "Arrange", "Reorganize" }
        w("==== Functions named *%s* ====", table.concat(kws, "* / *"))
        local found = 0
        pcall(function()
            ForEachUObject(function(obj)
                if found >= 120 then return end
                local okN, n = pcall(function() return obj:GetFName():ToString() end)
                if not (okN and n) then return end
                local hit = false
                for _, k in ipairs(kws) do if n:find(k, 1, true) then hit = true break end end
                if hit then
                    local okF, full = pcall(function() return obj:GetFullName() end)
                    if okF and full and full:sub(1, 9) == "Function " then
                        local ps = {}
                        pcall(function()
                            obj:ForEachProperty(function(prop)
                                local pn = prop:GetFName():ToString()
                                if not pn:find("^CallFunc_") and not pn:find("^K2Node_") and not pn:find("^Temp_") then
                                    ps[#ps + 1] = pn .. ":" .. prop:GetClass():GetFName():ToString()
                                end
                            end)
                        end)
                        w("  %s(%s)", full, table.concat(ps, ", "))
                        found = found + 1
                    end
                end
            end)
        end)
        out:close()
        return string.format("Arrange info written to %s (next to the game exe), %d functions found.", path, found)
    end

    -- ===== 界面：在原生"自动整理设置"窗口里插入控件（UE4SS 专有）=====
    -- 按名字在控件树里找控件（包括子 WBP 内部）
    function A.find_widget(root, name)
        local found
        local function walk(wd, depth)
            if found or depth > 30 or not A.is_valid(wd) then return end
            local okN, nm = pcall(function() return wd:GetFName():ToString() end)
            if okN and nm == name then found = wd return end
            local okK, n = pcall(function() return wd:GetChildrenCount() end)
            if okK and type(n) == "number" then
                for i = 0, n - 1 do
                    local okI, child = pcall(function() return wd:GetChildAt(i) end)
                    if okI then walk(child, depth + 1) end
                end
            end
            local okT, r = pcall(function() return wd.WidgetTree.RootWidget end)
            if okT and A.is_valid(r) then walk(r, depth + 1) end
        end
        walk(root, 0)
        return found
    end

    -- 用游戏自己的方式创建一个控件（会跑控件的初始化，样式和原生一样）
    function A.create_widget(owner, widgetClass)
        local lib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        local pc = FindFirstOf("PlayerController")
        return lib:Create(owner, widgetClass, pc)
    end

    -- 原生按钮（WBP_GCMCButton_C）有 Text / EnableIcon 字段和 Refresh_1()，按它自己的方式改文字
    function A.set_widget_text(widget, text)
        pcall(function() widget.EnableIcon = false end)
        pcall(function() widget.Text = FText(text) end)
        pcall(function() widget:Refresh_1() end)
        local tb = A.find_widget(widget, "TextBlock")
        if not tb then return false end
        tb:SetText(FText(text))
        return true
    end

    -- 原生按钮被点击时游戏会调用这个函数；挂钩子后检查是不是我们的按钮
    local BUTTON_CLICK = "/Game/AGCMC/UIMisc/WBPs/WBP_GCMCButton.WBP_GCMCButton_C:BndEvt__WBP_Button_Button_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"
    A.click_handlers = {}  -- 按钮全名 -> 回调
    function A.on_button_click(btn, fn)
        A.click_handlers[btn:GetFullName()] = fn
        if A._click_hooked then return end
        A._click_hooked = true
        RegisterHook(BUTTON_CLICK, function(ctx)
            local okS, self = pcall(function() return ctx:get() end)
            if not okS or not A.is_valid(self) then return end
            local h = A.click_handlers[self:GetFullName()]
            if h then
                local ok, err = pcall(h)
                if not ok and A.log then A.log("Click handler error: %s", tostring(err)) end
            end
        end)
    end

    -- 测试：在"排序规则"那排按钮末尾插一个原生按钮（套一个同尺寸的 SizeBox），文字改成 Filter test
    function A.ui_test()
        local L = A.log or function() end
        if A.is_valid(A.ui_test_box) then pcall(function() A.ui_test_box:RemoveFromParent() end) end
        L("UI test step 1: find storage widget")
        local storageW = FindFirstOf("WBP_Storage_C")
        if not A.is_valid(storageW) then return "Open the ore storage first." end
        local root = storageW.WidgetTree.RootWidget
        L("UI test step 2: find a native sort-rule button and its row")
        local sample = A.find_widget(root, config.ui.sampleButtonName)
        if not sample then return "Sample button not found." end
        local sampleBox = sample:GetParent()
        local row = sampleBox and sampleBox:GetParent()
        if not A.is_valid(row) then return "Row not found." end
        L("  row: %s, children before: %d", row:GetFName():ToString(), row:GetChildrenCount())
        L("UI test step 3: create SizeBox")
        local box = StaticConstructObject(StaticFindObject("/Script/UMG.SizeBox"), storageW.WidgetTree, FName("GemSorter_TestBox"))
        if not A.is_valid(box) then return "SizeBox not created." end
        pcall(function()
            box:SetWidthOverride(sampleBox.WidthOverride)
            box:SetHeightOverride(sampleBox.HeightOverride)
            L("  size %s x %s", tostring(sampleBox.WidthOverride), tostring(sampleBox.HeightOverride))
        end)
        L("UI test step 4: create button")
        local btn = A.create_widget(storageW, sample:GetClass())
        if not A.is_valid(btn) then return "Create returned nothing." end
        L("UI test step 5: add to row")
        box:AddChild(btn)
        row:AddChild(box)
        pcall(function() btn:SetVisibility(0) box:SetVisibility(0) end)
        L("  children after: %d", row:GetChildrenCount())
        L("UI test step 6: set text")
        local okT = A.set_widget_text(btn, "Filter test")
        A.ui_test_box = box
        L("UI test step 7: hook click")
        local clicks = 0
        local okH, errH = pcall(A.on_button_click, btn, function()
            clicks = clicks + 1
            L("Test button clicked (%d)", clicks)
            A.set_widget_text(btn, "Clicked " .. clicks)
        end)
        if not okH then L("  hook failed: %s", tostring(errH)) end
        local okD, ds = pcall(function() local v = btn:GetDesiredSize() return tostring(v.X) .. " x " .. tostring(v.Y) end)
        L("  button desired size: %s", okD and ds or tostring(ds))
        return "UI test done, text set: " .. tostring(okT)
    end

    -- ===== 分类/颜色/名称：借用游戏整理时用的 GetArrangeInfo =====
    -- 分类列表：StorageMgr.AutoArrangeMineralTypes，下标对应 Info.MineralTypeRank（待核实）
    function A.mineral_type_names(storage)
        local names, paths = {}, {}
        local arr = storage and storage.AutoArrangeMineralTypes
        if arr and arr.ForEach then
            arr:ForEach(function(i, elem)
                local okE, t = pcall(function() return elem:get() end)
                local okN, nm = pcall(function() return t.SecondaryName:ToString() end)
                local okP, path = pcall(function() return t:GetFullName() end)
                names[#names + 1] = (okN and nm) or "?"
                paths[#paths + 1] = okP and path or "?"
            end)
        end
        A._type_paths_tmp = paths
        return names
    end

    -- 12 个大类的名字。只有部分房间的 StorageMgr 里有这张表（3 号房间是空的，2026-12-14），
    -- 所以在所有房间里找第一张不为空的，找到后记住
    function A.type_names()
        if A._type_names and #A._type_names > 0 then return A._type_names end
        for _, sm in ipairs(FindAllOf(config.storageClass) or {}) do
            if A.is_valid(sm) and not sm:GetFullName():find("Default__", 1, true) then
                local names = A.mineral_type_names(sm)
                if #names > 0 then
                    A._type_names = names
                    -- 资产全名 -> 大类名，用来按石头主矿物的 OreAsMaterial 查分类
                    A._type_by_path = {}
                    for i, pth in ipairs(A._type_paths_tmp or {}) do A._type_by_path[pth] = names[i] end
                    return names
                end
            end
        end
        return {}
    end

    function A.arrange_info(ore)
        local bp = A._ore_storage_bp
        if not A.is_valid(bp) then
            bp = nil
            for _, o in ipairs(FindAllOf("BP_OreStorage_C") or {}) do
                if A.is_valid(o) and not o:GetFullName():find("Default__", 1, true) then bp = o break end
            end
            A._ore_storage_bp = bp
            if bp and A.log then A.log("  using %s", bp:GetFullName()) end
        end
        if not A.is_valid(bp) then return nil, "BP_OreStorage_C not found" end
        local out = {}
        bp:GetArrangeInfo(ore, out)
        -- UE4SS 把结构体输出参数的字段直接摊开放进传入的表里（2026-12-14 实测）
        local info = out.Info or (out.Hue ~= nil and out) or nil
        if info == nil then
            local keys = {}
            for k, v in pairs(out) do keys[#keys + 1] = tostring(k) .. "=" .. tostring(v) end
            return nil, "no Info, out table has: " .. (#keys > 0 and table.concat(keys, ", ") or "(empty)")
        end
        local r = {}
        for _, f in ipairs({ "Name", "Hue", "ColorRank", "MineralTypeRank", "Quality", "ContextPriority", "Price", "bHasPrice", "bAnomalyVariant" }) do
            local okF, v = pcall(function() return info[f] end)
            r[f] = okF and A.normalize(v) or nil
        end
        return r
    end

    -- 测试：对当前房间前 5 块石头调用 GetArrangeInfo，写日志
    function A.info_test(storage, items)
        local L = A.log or function() end
        L("Info test step 1: mineral types")
        local names = A.mineral_type_names(storage)
        for i, n in ipairs(names) do L("  type[%d] = %s", i - 1, n) end
        L("Info test step 2: GetArrangeInfo on up to 5 ores")
        for i = 1, math.min(5, #items) do
            local okI, r, err = pcall(A.arrange_info, items[i])
            if okI and r then
                L("  ore %d: Name=%s Hue=%s ColorRank=%s TypeRank=%s Quality=%s", i,
                    tostring(r.Name), tostring(r.Hue), tostring(r.ColorRank), tostring(r.MineralTypeRank), tostring(r.Quality))
            else
                L("  ore %d failed: %s", i, tostring(okI and err or r))
            end
        end
        L("Info test step 2b: colors by mineral (name, sRGB-based H/S/V, class)")
        local seen = {}
        for _, it in ipairs(items) do
            local okD, d = pcall(A.mineral_data, it)
            if okD and d.name and not seen[d.name] then
                seen[d.name] = true
                local h, sat, v = A.hsv(d.r, d.g, d.b)
                L("  %s  H=%.0f S=%.2f V=%.2f -> ours %s, game %s / %s, rock=%s", tostring(d.name), h or -1, sat or -1, v or -1,
                    tostring(d.color), tostring(A.game_color_name(d.rawColor, false)), tostring(A.game_color_name(d.rawColor, true)),
                    tostring(A.is_unprocessed_rock(it)))
            end
        end
        -- 活化率探测：石头的加工数据 Output Data（WorkOutputData）里有什么；活化检测器组件在哪
        local function dump_props(title, o)
            L("  -- %s: %s", title, A.is_valid(o) and o:GetFullName() or "nil")
            if not A.is_valid(o) then return end
            pcall(function()
                local cls = o:GetClass()
                while A.is_valid(cls) do
                    cls:ForEachProperty(function(prop)
                        local pn = prop:GetFName():ToString()
                        local okV, v = pcall(function() return o[pn] end)
                        local txt = "?"
                        if okV then
                            local nv = A.normalize(v)
                            if type(nv) == "userdata" then
                                local okA, n = pcall(function() return v:GetArrayNum() end)
                                txt = okA and ("array[" .. n .. "]") or tostring(nv)
                            else txt = tostring(nv) end
                        end
                        L("     %s (%s) = %s", pn, prop:GetClass():GetFName():ToString(), txt)
                    end)
                    local okS, sup = pcall(function() return cls:GetSuperStruct() end)
                    if not okS or not A.is_valid(sup) or sup:GetFName():ToString() == "Object" then break end
                    cls = sup
                end
            end)
        end
        L("Info test step 2c: activation data")
        local okO, outData = pcall(function() return items[1]["Output Data"] end)
        dump_props("ore 1 Output Data", okO and outData or nil)
        local dets = FindAllOf("ActivationDetectorComponent") or {}
        L("  ActivationDetectorComponent instances: %d", #dets)
        for i, d in ipairs(dets) do
            if i > 2 then break end
            dump_props("detector " .. i, d)
        end
        L("Info test step 3: GetMajorMineral outputs of ore 1 (looking for a display name)")
        if items[1] then
            local a, b, c = {}, {}, {}
            local okM, errM = pcall(function() items[1]:GetMajorMineral(a, b, c) end)
            if not okM then L("  failed: %s", tostring(errM)) end
            for idx, t in ipairs({ a, b, c }) do
                for k, v in pairs(t) do
                    local nv = A.normalize(v)
                    L("  out%d.%s = %s", idx, tostring(k), tostring(nv))
                end
            end
        end
        return "Info test done."
    end

    -- ===== 分类/颜色/名称的取值（config 里写 call = "@arrange", pick = "category"/"color"/"name"）=====
    local HUE_NAMES = {
        { 15, "红" }, { 40, "橙" }, { 70, "黄" }, { 160, "绿" }, { 200, "青" },
        { 260, "蓝" }, { 290, "紫" }, { 340, "粉" }, { 361, "红" },
    }
    function A.hue_name(h)
        if type(h) ~= "number" then return nil end
        for _, e in ipairs(HUE_NAMES) do if h < e[1] then return e[2] end end
        return nil
    end

    function A.cached_info(obj)
        A._info_cache = A._info_cache or {}
        local key = obj:GetFullName()
        local r = A._info_cache[key]
        if r == nil then
            local info, err = A.arrange_info(obj)
            if not info then error(err) end
            r = info
            A._info_cache[key] = r
        end
        return r
    end

    A.custom["@arrange"] = function(obj, def)
        local info = A.cached_info(obj)
        if def.pick == "category" then
            return A.category_of(obj)
        elseif def.pick == "color" then
            -- 颜色用游戏整理时的 ColorRank 分组，显示名由 adapter.color_label 按色相给出
            return info.ColorRank
        elseif def.pick == "name" then
            return info.Name
        elseif def.pick == "rank" then
            return info.MineralTypeRank
        end
        return nil
    end

    -- ColorRank -> 中文颜色名：取这一组石头色相的平均（每次读完属性后更新）
    A._color_hue = {}
    function A.learn_colors(entries)
        local sum, cnt = {}, {}
        for _, e in ipairs(entries) do
            local rank = e.attrs.color
            local ok, info = pcall(A.cached_info, e.item)
            if rank ~= nil and ok and type(info.Hue) == "number" then
                sum[rank] = (sum[rank] or 0) + info.Hue
                cnt[rank] = (cnt[rank] or 0) + 1
            end
        end
        for rank, n in pairs(cnt) do A._color_hue[rank] = sum[rank] / n end
    end
    function A.color_name(rank)
        return A.hue_name(A._color_hue[rank]) or "其他"
    end
    function A.color_label(rank)
        local name = A.hue_name(A._color_hue[rank])
        return (name or "颜色") .. tostring(rank)
    end

    -- ===== 原生界面复制工具 =====
    local VIS_VISIBLE, VIS_COLLAPSED = 0, 1

    local function construct(className, outer)
        return StaticConstructObject(StaticFindObject("/Script/UMG." .. className), outer)
    end

    -- 把原生控件在父容器里的位置设置（边距、对齐、占比）抄给我们的控件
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
        local pairs_ = {
            { "WidthOverride", "SetWidthOverride" }, { "HeightOverride", "SetHeightOverride" },
            { "MinDesiredWidth", "SetMinDesiredWidth" }, { "MinDesiredHeight", "SetMinDesiredHeight" },
            { "MaxDesiredWidth", "SetMaxDesiredWidth" }, { "MaxDesiredHeight", "SetMaxDesiredHeight" },
        }
        for _, p in ipairs(pairs_) do
            pcall(function()
                if src["bOverride_" .. p[1]] then dst[p[2]](dst, src[p[1]]) end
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

    local function child(w, i)
        local ok, c = pcall(function() return w:GetChildAt(i) end)
        if ok and A.is_valid(c) then return c end
        return nil
    end

    -- 面板还在界面上吗
    -- 当前正在显示的仓库界面。关掉再打开时游戏会新建一个 WBP_Storage_C，旧的还没被回收，
    -- 所以不能用 FindFirstOf，要挑在屏幕上的那个
    function A.storage_widget()
        local best, bestScore, n = nil, -1, 0
        A._storage_scores = ""
        for _, w in ipairs(FindAllOf("WBP_Storage_C") or {}) do
            if A.is_valid(w) and not w:GetFullName():find("Default__", 1, true) then
                n = n + 1
                local score = 0
                if select(2, pcall(function() return w:IsInViewport() end)) == true then score = score + 2 end
                if select(2, pcall(function() return w:IsVisible() end)) == true then score = score + 1 end
                -- 同分时取后面的（通常是新建的那个）
                if score >= bestScore then best, bestScore = w, score end
                A._storage_scores = (A._storage_scores or "") .. string.format("%s:%d ", w:GetFName():ToString(), score)
            end
        end
        A._storage_widget_count = n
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

    -- 照着原生"排序规则"小窗口，在它右边造一个"筛选"小窗口。
    -- buttons: { { key = "damage", text = "破损\n不限" }, ... }；onClick(key) 在点击时调用
    function A.build_filter_panel(title, buttons, onClick)
        local L = A.log or function() end
        local storageW = A.storage_widget()
        if not A.is_valid(storageW) then return nil, "storage screen not open" end
        local tree = storageW.WidgetTree
        local root = tree.RootWidget
        local nWin = A.find_widget(root, config.ui.sortWindowName)
        if not nWin then return nil, "sort-rule window not found" end
        local row = nWin:GetParent()
        -- 原生结构：Window -> NamedSlot -> Overlay -> VerticalBox -> [标题, SizeBox(分隔线), HorizontalBox(按钮们)]
        local nOverlay = child(nWin.NamedSlot, 0)
        local nVBox = nOverlay and child(nOverlay, 0)
        local nTitle = nVBox and child(nVBox, 0)
        local nLineBox = nVBox and child(nVBox, 1)
        local nLine = nLineBox and child(nLineBox, 0)
        local nBtnRow = nVBox and child(nVBox, 2)
        local nBtnBox = nBtnRow and child(nBtnRow, 0)
        local nBtn = nBtnBox and child(nBtnBox, 0)
        if not (nTitle and nLine and nBtn) then return nil, "native window layout changed" end

        -- 窗口之间的间隔：抄排序规则左边那个 Spacer
        local idx = row:GetChildIndex(nWin)
        local nSpacer = idx and idx > 0 and child(row, idx - 1) or nil
        if nSpacer then
            local sp = construct("Spacer", tree)
            pcall(function() sp:SetSize(nSpacer.Size) end)
            row:AddChild(sp)
            copy_slot(nSpacer, sp)
            A._panel_spacer = sp
        end

        local win = A.create_widget(storageW, nWin:GetClass())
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

        local titleW = A.create_widget(storageW, nTitle:GetClass())
        copy_fields(nTitle, titleW, TEXT_FIELDS)
        pcall(function() titleW.Text = FText(title) end)
        vbox:AddChild(titleW)
        copy_slot(nTitle, titleW)
        pcall(function() titleW:Refresh() end)

        local lineBox = construct("SizeBox", tree)
        copy_sizebox(nLineBox, lineBox)
        vbox:AddChild(lineBox)
        copy_slot(nLineBox, lineBox)
        local line = A.create_widget(storageW, nLine:GetClass())
        lineBox:AddChild(line)
        copy_slot(nLine, line)

        local btnRow = construct("HorizontalBox", tree)
        vbox:AddChild(btnRow)
        copy_slot(nBtnRow, btnRow)

        local panel = { window = win, buttons = {}, owner = storageW }
        for _, b in ipairs(buttons) do
            local box = construct("SizeBox", tree)
            copy_sizebox(nBtnBox, box, config.ui.buttonWidth)
            local btn = A.create_widget(storageW, nBtn:GetClass())
            copy_fields(nBtn, btn, BUTTON_FIELDS)
            box:AddChild(btn)
            copy_slot(nBtn, btn)
            btnRow:AddChild(box)
            copy_slot(nBtnBox, box)
            A.set_button_text(btn, b.text)
            local key = b.key
            A.on_button_click(btn, function() onClick(key) end)
            panel.buttons[key] = btn
        end
        -- 选项列表区：按钮下面一块可滚动、自动换行的区域，平时收起
        local optHost = construct("SizeBox", tree)
        pcall(function() optHost:SetMaxDesiredHeight(config.ui.listMaxHeight or 260) end)
        local scroll = construct("ScrollBox", tree)
        optHost:AddChild(scroll)
        local wrap = construct("WrapBox", tree)
        pcall(function()
            wrap.bExplicitWrapSize = true
            wrap.WrapSize = (config.ui.buttonWidth or 60) * #buttons
        end)
        scroll:AddChild(wrap)
        vbox:AddChild(optHost)
        copy_slot(nBtnRow, optHost)
        pcall(function() optHost:SetVisibility(VIS_COLLAPSED) end)
        panel.optHost, panel.optWrap, panel.optKey = optHost, wrap, nil
        panel.makeButton = function(text, width, height, onClickFn)
            local box = construct("SizeBox", tree)
            pcall(function() box:SetWidthOverride(width) box:SetHeightOverride(height) end)
            local btn = A.create_widget(storageW, nBtn:GetClass())
            copy_fields(nBtn, btn, BUTTON_FIELDS)
            box:AddChild(btn)
            A.set_button_text(btn, text)
            A.on_button_click(btn, onClickFn)
            return box, btn
        end

        A.panel = panel
        L("Filter panel built with %d buttons on %s (candidates: %s)", #buttons, storageW:GetFName():ToString(), A._storage_scores or "")
        return panel
    end

    -- 在按钮下面展开 key 的选项列表。items: { { text, selected }, ... }；onPick(i) 选中第 i 项
    function A.show_options(key, items, onPick)
        local p = A.panel
        if not p then return end
        A.hide_options()
        local w = config.ui.listButtonWidth or 80
        local h = config.ui.listButtonHeight or 36
        p.optButtons = {}
        for i, it in ipairs(items) do
            local box, btn = p.makeButton(it.text, w, h, function() onPick(i) end)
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
            pcall(function() A.click_handlers[btn:GetFullName()] = nil end)
        end
        p.optButtons = {}
        pcall(function() p.optWrap:ClearChildren() end)
        pcall(function() p.optHost:SetVisibility(VIS_COLLAPSED) end)
        p.optKey = nil
    end

    -- 高亮正在展开的那个筛选按钮
    function A.mark_button(key, on)
        local btn = A.panel and A.panel.buttons[key]
        if btn then pcall(function() btn:SetSelected(on) end) end
    end

    function A.remove_filter_panel()
        if A.panel and A.is_valid(A.panel.window) then pcall(function() A.panel.window:RemoveFromParent() end) end
        if A.is_valid(A._panel_spacer) then pcall(function() A._panel_spacer:RemoveFromParent() end) end
        A.panel = nil
    end

    -- 游戏自己的"自动整理"结束后通知我们（用来重新应用筛选）
    function A.on_auto_arrange(fn)
        local ok, err = pcall(RegisterHook,
            "/Game/AGCMC/OreAndGem/OreStorage/BP_OreStorage.BP_OreStorage_C:On_AutoArrange_Event",
            function() end,
            function()
                local ok2, e2 = pcall(fn)
                if not ok2 and A.log then A.log("After-arrange handler error: %s", tostring(e2)) end
            end)
        return ok, err
    end

    function A.viewed_storage_key()
        local s = A.find_storage()
        if not s then return nil end
        local ok, n = pcall(function() return s:GetFullName() end)
        return ok and n or nil
    end

    -- ===== 名称和颜色：GetMajorMineral 第三个输出是主矿物的资料（中文名 MineralName、颜色 Color 等）=====
    function A.mineral_data(obj)
        A._mineral_cache = A._mineral_cache or {}
        local key = obj:GetFullName()
        local r = A._mineral_cache[key]
        if r == nil then
            local a, b, c = {}, {}, {}
            obj:GetMajorMineral(a, b, c)
            r = { name = A.normalize(c.MineralName) }
            pcall(function()
                local m = c.OreAsMaterial
                if A.is_valid(m) then r.materialPath = m:GetFullName() end
            end)
            if not A._logged_material and A.log then
                A._logged_material = true
                A.log("  OreAsMaterial of first ore: %s", tostring(r.materialPath))
            end
            pcall(function()
                local col = c.Color
                r.rawColor = { R = col.R, G = col.G, B = col.B, A = col.A or 1 }
                r.r, r.g, r.b = col.R, col.G, col.B
            end)
            r.color = A.classify_color(r.r, r.g, r.b)
            A._mineral_cache[key] = r
        end
        return r
    end

    -- 颜色分类：把矿物颜色（线性 RGB）转成屏幕上的 sRGB，再算 色相 / 饱和度 / 明度
    --   饱和度很低 → 白（很暗则为黑）；红色调里饱和度偏低、明度高的 → 粉
    local function to_srgb(x)
        x = math.max(0, math.min(1, x or 0))
        if x <= 0.0031308 then return x * 12.92 end
        return 1.055 * x ^ (1 / 2.4) - 0.055
    end
    function A.hsv(r, g, b)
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
        return h, sat, mx
    end
    function A.classify_color(r, g, b)
        local h, sat, v = A.hsv(r, g, b)
        if h == nil then return nil end
        local c = config.colorRules or {}
        if sat < (c.whiteMaxSaturation or 0.18) then
            return v < (c.blackMaxValue or 0.2) and "黑" or "白"
        end
        local name
        if h < 15 or h >= 330 then name = "红"
        elseif h < 40 then name = "橙"
        elseif h < 70 then name = "黄"
        elseif h < 160 then name = "绿"
        elseif h < 200 then name = "青"
        elseif h < 260 then name = "蓝"
        elseif h < 290 then name = "紫"
        else name = "粉" end
        if name == "红" and sat < (c.pinkMaxSaturation or 0.6) and v > (c.pinkMinValue or 0.6) then name = "粉" end
        return name
    end

    -- 游戏自己把颜色转成颜色名的函数（图鉴等处用）：LinearColorToColorNameText(Color, bUseBrightnessPrefix)
    -- 不知道它挂在哪个类上，第一次用时在所有对象里找一遍，记住它所在类的默认对象
    function A.find_static_function(name)
        A._static_fn = A._static_fn or {}
        local hit = A._static_fn[name]
        if hit ~= nil then return hit or nil end
        local found = false
        pcall(function()
            ForEachUObject(function(obj)
                if found then return end
                local okN, n = pcall(function() return obj:GetFName():ToString() end)
                if okN and n == name then
                    local okF, full = pcall(function() return obj:GetFullName() end)
                    if okF and full:sub(1, 9) == "Function " then
                        -- "Function /Script/GCMC.SomeLibrary:LinearColorToColorNameText" -> 类路径
                        local classPath = full:sub(10):match("^(.-):")
                        local pkg, cls = classPath:match("^(.*)%.([^%.]+)$")
                        local cdo = StaticFindObject(pkg .. ".Default__" .. cls)
                        if A.is_valid(cdo) then
                            found = { cdo = cdo, path = full }
                        end
                    end
                end
            end)
        end)
        A._static_fn[name] = found
        if found and A.log then A.log("Found %s", found.path) end
        return found or nil
    end

    function A.game_color_name(color, withBrightness)
        if color == nil then return nil end
        local f = A.find_static_function("LinearColorToColorNameText")
        if not f then return nil end
        local ok, txt = pcall(function()
            return f.cdo:LinearColorToColorNameText(color, withBrightness == true)
        end)
        if not ok then
            A.errors["LinearColorToColorNameText"] = tostring(txt)
            return nil
        end
        return A.normalize(txt)
    end

    -- 未处理的岩石（主矿物属于"岩石"大类，或者还没鉴定出主矿物）颜色统一算"其他"
    -- 分类：GetArrangeInfo 给的 MineralTypeRank 是按"当前房间"的大类表算的，
    -- 但只有 I 号房间有这张表，II、III 号房间里所有石头的 rank 都是无效值（2026-12-14 诊断日志）。
    -- 所以改成：用主矿物资料里的 OreAsMaterial（矿物材料资产）去 I 号房间的大类表里查；查不到再看 rank。
    -- 未鉴定出主矿物的、或者都查不到的，算"其他"（未处理的原石）
    function A.category_of(obj)
        local other = config.otherCategoryName or "其他"
        local okI, info = pcall(A.cached_info, obj)
        if okI and info and info.bMainMineralIdentified == false then return other end
        -- 未处理的原矿：游戏给它们的 MineralTypeRank 是 2147483647（不管哪个房间都一样）；
        -- 已处理但当前房间没有大类表的宝石是 2147483646，那些继续往下按矿物材料查（2026-12-14 推断）
        if okI and info and info.MineralTypeRank == (config.rawOreRank or 2147483647) then return other end
        local names = A.type_names()
        local okD, d = pcall(A.mineral_data, obj)
        if okD and d.materialPath and A._type_by_path then
            local n = A._type_by_path[d.materialPath]
            if n then return n end
        end
        local rank = okI and info and info.MineralTypeRank
        if type(rank) == "number" and names[rank + 1] then return names[rank + 1] end
        return other
    end

    -- 未处理的原石（分类为"其他"）以及岩石，颜色统一算"其他"
    function A.is_unprocessed_rock(obj)
        local c = A.category_of(obj)
        return c == (config.otherCategoryName or "其他") or c == (config.rockCategory or "岩石")
    end

    -- 活化率：用游戏的活化检测器组件（场景里一直有一个，没买工具也在）的 CalculateActivationRatio，
    -- 输入是石头的加工数据 Output Data 和检测器自带的矿物表 MineralDataTable
    function A.activation_ratio(obj)
        local det = A._detector
        if not A.is_valid(det) then
            det = nil
            for _, d in ipairs(FindAllOf("ActivationDetectorComponent") or {}) do
                if A.is_valid(d) and not d:GetFullName():find("Default__", 1, true) then det = d break end
            end
            A._detector = det
        end
        if not det then error("ActivationDetectorComponent not found") end
        local data = obj["Output Data"]
        if not A.is_valid(data) then return nil end
        local eligible, activated = {}, {}
        local r = det:CalculateActivationRatio(data, det.MineralDataTable, eligible, activated)
        if type(r) ~= "number" then r = A.normalize(r) end
        -- 没有可活化的体素时（Eligible = 0）算读不到
        local e = A.normalize(eligible.EligibleCount)
        if type(e) == "number" and e == 0 then return nil end
        return r
    end
    A.custom["@activation"] = function(obj, def)
        return A.activation_ratio(obj)
    end

    A.custom["@mineral"] = function(obj, def)
        local d = A.mineral_data(obj)
        if def.pick == "color" then
            if A.is_unprocessed_rock(obj) then return config.otherColorName or "其他" end
            if d.gameColor == nil then
                d.gameColor = A.game_color_name(d.rawColor, false) or false
            end
            return d.gameColor or d.color
        end
        return d[def.pick]
    end

    return A
end

return { new = new }
