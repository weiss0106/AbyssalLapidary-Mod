-- controller.lua
-- 功能流程：排序、筛选、探测。只通过 adapter 接口和游戏打交道，不直接调用 UE4SS。
-- 以后游戏出官方 Mod 接口时，写一个新的 adapter 即可，本文件和 gem_logic.lua 不用改。
--
-- adapter 需要提供的接口（见 adapter_ue4ss.lua 的实现）：
--   adapter.find_storage()              -> storage | nil, 错误信息
--   adapter.list_items(storage)         -> { item, ... } | nil, 错误信息
--   adapter.read_field(obj, name)       -> 原始字段值（读不到时报错或返回 nil）
--   adapter.normalize(value)            -> 普通 Lua 值（数字/字符串/布尔）
--   adapter.set_hidden(item, hidden)    -> true | false
--   adapter.is_valid(item)              -> true | false
--   adapter.apply_order(storage, items) -> true | false, 说明      （可选）
--   adapter.call_getter(obj, def)       -> 调用 def.call 指定的游戏函数并返回值（可选）
--   adapter.storage_label(storage)      -> 仓库房间的名字，打日志用（可选）
--   adapter.take_errors()               -> { 函数名 = 失败原因 }，取完清空（可选）
--   adapter.dump(storage, items)        -> 说明 | nil, 错误信息    （可选）
--
-- 日志一律用英文：UE4SS 控制台显示不了中文。

local logic = require("gem_logic")

local Controller = {}
Controller.__index = Controller

-- log(fmt, ...) 由入口传进来，游戏里打到控制台，测试里收集到 table
function Controller.new(adapter, config, log)
    local self = setmetatable({}, Controller)
    self.adapter = adapter
    self.config = config
    self.log = log or function() end
    self.sortKey = nil
    self.descending = false
    self.filterOn = false
    self.hidden = {}
    return self
end

-- 默认方向：破损、杂质越小越好，先升序；其余先降序
local ASCENDING_FIRST = { damage = true, impurity = true }

function Controller:_entries()
    local storage, err = self.adapter.find_storage()
    if not storage then return nil, nil, err or "Storage not found. Open the ore storage first." end
    local items, err2 = self.adapter.list_items(storage)
    if not items then return nil, nil, err2 or "Could not list the ores in storage." end
    local normalize = function(v) return self.adapter.normalize(v) end
    local entries = {}
    for _, item in ipairs(items) do
        local attrs = logic.read_attributes(item, self.config.attributes, self.adapter.read_field, normalize,
            self.adapter.call_getter)
        entries[#entries + 1] = { item = item, attrs = attrs }
    end
    if self.adapter.storage_label then
        self.log("Room: %s", tostring(self.adapter.storage_label(storage)))
    end
    -- 诊断：每个属性读不到的数量和几个样例值（排查原石房间筛选全部失效的问题）
    if self.config.diagnostics then
        for key, def in pairs(self.config.attributes) do
            if not def.disabled then
                local missing, samples, seen = 0, {}, {}
                for _, e in ipairs(entries) do
                    local v = e.attrs[key]
                    if v == nil then missing = missing + 1
                    elseif #samples < 6 and not seen[tostring(v)] then
                        seen[tostring(v)] = true
                        samples[#samples + 1] = type(v) == "number" and string.format("%.3g", v) or tostring(v)
                    end
                end
                self.log("  attr %s: %d/%d missing, e.g. %s", key, missing, #entries, table.concat(samples, ", "))
                -- 数值属性再给出分布：0 的个数和几个分位数
                local nums, zeros = {}, 0
                for _, e in ipairs(entries) do
                    local v = e.attrs[key]
                    if type(v) == "number" then
                        nums[#nums + 1] = v
                        if v == 0 then zeros = zeros + 1 end
                    end
                end
                if #nums > 0 then
                    table.sort(nums)
                    local q = {}
                    for _, p in ipairs({ 0, 0.1, 0.25, 0.5, 0.75, 0.9, 1 }) do
                        q[#q + 1] = string.format("%.3g", nums[math.max(1, math.ceil(p * #nums))])
                    end
                    self.log("    distribution %s: zeros %d, p0/10/25/50/75/90/100 = %s", key, zeros, table.concat(q, " / "))
                end
            end
        end
    end
    -- 诊断：列出某个属性有值（且不为 0）的前若干块石头，方便和游戏界面上的数字对照
    local listKey = self.config.diagnostics and self.config.diagnosticsListAttr
    if listKey then
        local n = 0
        for _, e in ipairs(entries) do
            local v = e.attrs[listKey]
            if type(v) == "number" and v ~= 0 then
                n = n + 1
                if n > 15 then break end
                self.log("    %s=%.3f  name=%s damage=%s", listKey, v, tostring(e.attrs.name), tostring(e.attrs.damage))
            end
        end
    end
    if self.adapter.take_errors then
        for fn, msg in pairs(self.adapter.take_errors()) do
            self.log("Getter %s failed: %s", fn, msg)
        end
    end
    return storage, entries
end

function Controller:_print(title, entries)
    self.log("%s (%d ores)", title, #entries)
    for i, e in ipairs(entries) do
        if i > self.config.maxListed then
            self.log("  ... %d more not listed", #entries - self.config.maxListed)
            break
        end
        self.log("  %2d. %s", i, logic.describe(e.attrs, self.config.attributes))
    end
end

-- 按某个属性排序；对同一属性连续调用会切换升降序。返回排好序的 entries
function Controller:sort(attrKey)
    if not self.config.attributes[attrKey] then
        self.log("Unknown attribute: %s", tostring(attrKey))
        return nil
    end
    if self.sortKey == attrKey then
        self.descending = not self.descending
    else
        self.sortKey = attrKey
        self.descending = not ASCENDING_FIRST[attrKey]
    end
    local storage, entries, err = self:_entries()
    if not storage then self.log("%s", err) return nil end
    local ordered = logic.sort_entries(entries, attrKey, self.descending, self.config.attributes)
    local label = self.config.attributes[attrKey].name or attrKey
    self:_print(string.format("Sorted by %s, %s", label, self.descending and "descending" or "ascending"), ordered)
    if self.config.sortMode == "autoArrange" then
        if self.adapter.apply_order then
            local ok, msg = self.adapter.apply_order(storage, ordered)
            if not ok then self.log("Could not apply order to storage: %s", tostring(msg)) end
        else
            self.log("This adapter cannot apply an order to the storage.")
        end
    end
    return ordered
end

function Controller:_unhide_all()
    local n = 0
    for _, item in ipairs(self.hidden) do
        if self.adapter.is_valid(item) and self.adapter.set_hidden(item, false) then n = n + 1 end
    end
    self.hidden = {}
    return n
end

-- 打开/关闭筛选。返回命中和未命中的 entries（关闭时返回 nil）
function Controller:toggle_filter()
    if self.filterOn then
        self.filterOn = false
        local n = self:_unhide_all()
        self.log("Filter off, %d ores shown again", n)
        return nil
    end
    local storage, entries, err = self:_entries()
    if not storage then self.log("%s", err) return nil end
    self.filterOn = true
    local hit, miss = logic.split_by_filter(entries, self.config.filters)
    self:_print("Filter matches", hit)
    self.log("%d ores do not match", #miss)
    if self.config.filterMode == "hide" then
        for _, e in ipairs(miss) do
            if self.adapter.set_hidden(e.item, true) then self.hidden[#self.hidden + 1] = e.item end
        end
        self.log("Hid %d ores (press the filter key again to show them)", #self.hidden)
    end
    return hit, miss
end

-- 面板用：读出当前房间所有石头的属性
function Controller:collect()
    local storage, entries, err = self:_entries()
    if not storage then self.log("%s", err) return nil end
    return entries, storage
end

-- 面板用：先把之前藏起来的都放出来，再按新条件隐藏不命中的。filters 为空表时等于全部显示
function Controller:apply_filters(entries, filters)
    local shown = self:_unhide_all()
    if next(filters or {}) == nil then
        self.filterOn = false
        self.log("Filters cleared, %d ores shown again", shown)
        return #entries, 0
    end
    if self.config.diagnostics then
        for k, c in pairs(filters) do
            local parts = {}
            for ck, cv in pairs(c) do
                parts[#parts + 1] = ck .. "=" .. (type(cv) == "table" and table.concat(cv, "|") or tostring(cv))
            end
            self.log("  filter %s: %s", k, table.concat(parts, " "))
        end
    end
    local hit, miss = logic.split_by_filter(entries, filters)
    for _, e in ipairs(miss) do
        if self.adapter.set_hidden(e.item, true) then self.hidden[#self.hidden + 1] = e.item end
    end
    self.filterOn = true
    self.log("Filter applied: %d shown, %d hidden", #hit, #self.hidden)
    return #hit, #self.hidden
end

function Controller:probe()
    if not self.adapter.dump then
        self.log("This adapter does not support probing.")
        return
    end
    local storage, err = self.adapter.find_storage()
    if not storage then self.log("%s", err or "Storage not found. Open the ore storage first.") return end
    local items = self.adapter.list_items(storage)
    local msg, err2 = self.adapter.dump(storage, items)
    self.log("%s", msg or err2 or "Probe failed")
end

return Controller
