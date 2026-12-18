package.path = "TimePause/Scripts/?.lua;" .. package.path
local TimePause = require("time_pause")

local saved
local store = { read = function() return saved end, write = function(v) saved = v end }

local s = TimePause.new(store)
s:load()
assert(not s.enabled and s:value() == "false")
assert(s:set(TimePause.parse("true")) and saved == "1")
assert(not s:set(true))
assert(s:set(false) and saved == "0")

saved = "1"
local s2 = TimePause.new(store)
s2:load()
assert(s2.enabled and s2:value() == "true")

print("time_pause ok")
