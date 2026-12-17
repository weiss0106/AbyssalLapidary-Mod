-- adapter 接口：
--   find_storage()           -> storage | nil, 错误信息
--   list_items(storage)      -> { item, ... } | nil, 错误信息
--   read_field(obj, name)    -> 字段值
--   normalize(value)         -> 数字 / 字符串 / 布尔
--   call_getter(obj, def)    -> 属性值（def.call 指定的读取方式）
--   set_hidden(item, hidden) -> true | false
--   is_valid(item)           -> true | false
--   take_errors()            -> { 名称 = 错误 }（可选）
--   save_hidden_state()      -> 记下当前隐藏状态（可选）
--   ref(item) / deref(ref)   -> 隐藏列表里存的引用与还原（可选，默认直接存 item）

local logic = require("gem_logic")

local Controller = {}
Controller.__index = Controller

function Controller.new(adapter, config, log)
    local self = setmetatable({}, Controller)
    self.adapter = adapter
    self.config = config
    self.log = log or function() end
    self.hidden = {}
    return self
end

function Controller:collect()
    local A = self.adapter
    local storage, err = A.find_storage()
    if not storage then self.log("%s", err or "Storage not found") return nil end
    local items, err2 = A.list_items(storage)
    if not items then self.log("%s", err2 or "Could not list ores") return nil end
    local entries = {}
    for _, item in ipairs(items) do
        local attrs = logic.read_attributes(item, self.config.attributes, A.read_field, A.normalize, A.call_getter)
        entries[#entries + 1] = { item = item, attrs = attrs }
    end
    if A.take_errors then
        for name, msg in pairs(A.take_errors()) do self.log("Read %s failed: %s", name, msg) end
    end
    return entries, storage
end

function Controller:_unhide_all()
    local A = self.adapter
    local n = 0
    for _, ref in ipairs(self.hidden) do
        local item = A.deref and A.deref(ref) or ref
        if A.is_valid(item) and A.set_hidden(item, false) then n = n + 1 end
    end
    self.hidden = {}
    return n
end

function Controller:_save_state()
    if self.adapter.save_hidden_state then pcall(self.adapter.save_hidden_state) end
end

function Controller:apply_filters(entries, filters)
    local shown = self:_unhide_all()
    if next(filters or {}) == nil then
        self:_save_state()
        self.log("Filters cleared, %d ores shown", shown)
        return #entries, 0
    end
    local hit, miss = logic.split_by_filter(entries, filters)
    for _, e in ipairs(miss) do
        if self.adapter.set_hidden(e.item, true) then
            self.hidden[#self.hidden + 1] = self.adapter.ref and self.adapter.ref(e.item) or e.item
        end
    end
    self:_save_state()
    self.log("Filter applied: %d shown, %d hidden", #hit, #self.hidden)
    return #hit, #self.hidden
end

return Controller
