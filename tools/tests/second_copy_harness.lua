-- The first lines of the package's add-ons that keep one table for all of their files (ADR 0584): which start loads them, and which stands down.
-- usage: luajit second_copy_harness.lua <autorun file> <the name of its global table>; prints PASS or fails with what was expected.
local path, name = arg[1], arg[2]
local code = assert(io.open(path, "rb")):read("*a")
-- Anything of the game's: can be called, read and written, and is itself again.
local anything = {} setmetatable(anything, {__index = function() return anything end, __call = function() return anything end, __newindex = function() end})
-- verified: the RTX client module starts it on somebody else's server; there: a copy that the server sent runs already; rtx: this game's own start.
local function files(verified, there, rtx)
    local loaded = 0
    local env = {NATIVELOADER_VERIFIED_MULTIPLAYER = verified or nil, NativeLoaderRTXStart = function() return rtx end, SERVER = false, CLIENT = true, pairs = pairs, ipairs = ipairs,
        tostring = tostring, tonumber = tonumber, type = type, string = string, math = math, table = table, AddCSLuaFile = function() end,
        include = function() loaded = loaded + 1 return anything end, file = {Exists = function() return true end, Find = function() return {}, {} end, Read = function() end}}
    if there then env[name] = there end
    setmetatable(env, {__index = function(_, key) if key == name then return nil end if key ~= "NATIVELOADER_VERIFIED_MULTIPLAYER" then return anything end end})
    local chunk = assert(loadstring(code, "@" .. path)) setfenv(chunk, env)
    -- (What comes after the files does not matter here, only whether they are loaded.)
    pcall(chunk)
    return loaded
end
local servers = setmetatable({}, {__index = function() return anything end})
assert(files(false, nil, true) > 0, "an ordinary start does not load it")
assert(files(false, servers, true) > 0, "Lua that is loaded again in an ordinary start stands down")
assert(files(true, nil, true) > 0, "on a server without the package nobody loads it")
assert(files(true, servers, true) == 0, "a second copy beside the one the server sent")
assert(files(false, nil, false) == 0, "a start without RTX loads it")
print("PASS " .. name)
