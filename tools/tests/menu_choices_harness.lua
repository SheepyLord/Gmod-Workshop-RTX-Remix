local input = assert(io.open(arg[1], "rb"))
local source = input:read("*a"); input:close()
local token, payload = 'start"\\\n', nil
local files, reads = {}, 0
function IsValid(value) return value ~= nil end
function isstring(value) return type(value) == "string" end
cookie = {GetString = function(key, default) reads = reads + 1; return files[key] or default end}
util = {TableToJSON = function(value) payload = value; return "{}" end}
pnlMainMenu = {Call = function(_, js) assert(js == "window.NativeLoaderReceiveMenuState({})") end}
local function run() assert(loadstring(string.format(source, string.format("%q", token))))() end
run(); assert(not payload.can_review_update)
NativeLoaderRTXClient = {ReviewUpdate = function() error("A capability check must not request an update") end}
run(); assert(payload.can_review_update)
NativeLoaderRTXClient = nil
run(); assert(not payload.update_seen and payload.multiplayer_dismissed == nil and payload.ignored_version == "")
files["nativeloader.loader-update-ignored"] = "0.16.0"
NativeLoaderUpdateSession = token
run(); assert(payload.update_seen and payload.multiplayer_dismissed == nil and payload.ignored_version == "0.16.0")
files["nativeloader.loader-update-ignored"] = string.rep("x", 129)
NativeLoaderUpdateSession = "another-start"
local before = reads
run(); assert(not payload.update_seen and payload.multiplayer_dismissed == nil and payload.ignored_version == "")
assert(reads == before + 1, "update cookie read, over-limit value discarded")
pnlMainMenu = nil; before = reads; run(); assert(reads == before)
print("PASS menu choices")
