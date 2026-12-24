-- The LuaJIT side of test_lua_load_stores.py: runs one file's main chunk among stand-ins for the game and prints which of
-- the file's own functions were called meanwhile. Arguments: the file (plain Lua, translated by the test), the realm
-- (client, server or menu) and, for a second look down other paths, "other": every yes is a no, numbers are 1, no file is
-- there. Prints "OK <line>x<times> ..." or "STOPPED <why> | <line>x<times> ...", where <line> is the function's first line.
local path, realm, other = arg[1], arg[2], arg[3] == "other"
local source = assert(io.open(path, "rb")):read("*a")

-- Whatever the file asks the game for: a stand-in that can be called, indexed, reckoned with and joined to text.
local anything = {}
local function standin() return setmetatable({}, anything) end
-- What answers with a number, a yes or no, or text, because files compare it while they load.
local answers = { GetInt = 0, GetFloat = 0, GetNW2Int = 0, GetNWInt = 0, EntIndex = 1, Health = 100, GetWide = 100, GetTall = 100, Distance = 0,
    GetBool = false, IsValid = true, GetString = "", GetName = "", GetClass = "", GetDefault = "", GetHelpText = "" }
if other then answers.GetInt, answers.GetFloat, answers.GetBool, answers.GetString, answers.IsValid = 1, 1, true, "1", false end
local axes = { x = 0, y = 0, z = 0, p = 0, r = 0, w = 0, h = 0, a = 255, g = 0, b = 0 }
anything.__index = function(self, key)
    if type(key) == "string" and key:find("^__") then return nil end
    local value = axes[key]
    if value == nil then
        local answer = answers[key]
        if answer ~= nil then value = function() return answer end else value = standin() end
    end
    rawset(self, key, value)
    return value
end
anything.__call = function() return standin() end
for _, event in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm" }) do
    anything[event] = function() return standin() end
end
anything.__concat = function() return "text" end
anything.__tostring = function() return "text" end
anything.__lt = function() return false end
anything.__le = function() return true end

-- What another file would have filled is no table here.
local each, listed = pairs, ipairs
function pairs(t) return each(type(t) == "table" and t or {}) end
function ipairs(t) return listed(type(t) == "table" and t or {}) end
SERVER, CLIENT, MENU_DLL = realm == "server", realm == "client", realm == "menu"
function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function isnumber(v) return type(v) == "number" end
function isbool(v) return type(v) == "boolean" end
function isfunction(v) return type(v) == "function" end
function isvector() return false end
isangle, isentity, ispanel, ismatrix = isvector, isvector, isvector, isvector
function IsValid(v) return v ~= nil and v ~= false end
function RealTime() return 1 end
CurTime, SysTime, FrameTime, RealFrameTime, UnPredictedCurTime = RealTime, RealTime, RealTime, RealTime, RealTime
function FrameNumber() return 1 end
function ScrW() return 1920 end
function ScrH() return 1080 end
function tobool(v) return v and v ~= 0 and v ~= "0" and v ~= "false" or false end
function AddCSLuaFile() end
MsgN, Msg, MsgC, print, MsgAll = AddCSLuaFile, AddCSLuaFile, AddCSLuaFile, AddCSLuaFile, AddCSLuaFile
ErrorNoHalt, ErrorNoHaltWithStack, Error = AddCSLuaFile, AddCSLuaFile, AddCSLuaFile
function include() return standin() end
local bits = require("bit")
require = include
function string.Trim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
string.TrimLeft, string.TrimRight = string.Trim, string.Trim
function string.StartWith(a, b) return tostring(a):sub(1, #b) == b end
string.StartsWith = string.StartWith
function string.EndsWith(a, b) return b == "" or tostring(a):sub(-#b) == b end
function string.Explode() return {} end
function string.Split() return {} end
function string.Replace(s) return s end
function string.GetFileFromFilename(s) return s end
function table.Copy(t) return t end
function table.GetKeys(t) local keys = {} for k in pairs(t) do keys[#keys + 1] = k end return keys end
function table.Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
function table.HasValue() return false end
function table.Merge(t) return t end
function table.Add(t) return t end
function table.Empty(t) for k in pairs(t) do t[k] = nil end end
function table.IsEmpty(t) return next(t) == nil end
function table.sort() end
local function sorted(t) return pairs(t) end
SortedPairs, SortedPairsByMemberValue, SortedPairsByValue = sorted, sorted, sorted
-- The library itself, for numbers; anything else counts as 0.
for name, original in pairs(math) do
    if type(original) == "function" and name ~= "randomseed" then
        math[name] = function(...)
            local values = { ... }
            for i = 1, #values do values[i] = type(values[i]) == "number" and values[i] or 0 end
            return original(unpack(values))
        end
    end
end
function math.Clamp(v, low, high)
    if type(v) ~= "number" then return low end
    return math.max(low, math.min(high, v))
end
function math.Round(v) return type(v) == "number" and math.floor(v + .5) or 0 end
function math.Rand(low) return low end
function math.Remap() return 0 end
function FindMetaTable() return standin() end
bit = setmetatable({}, { __index = function(_, name)
    return function(...)
        local values = { ... }
        for i = 1, #values do values[i] = type(values[i]) == "number" and values[i] or 0 end
        return bits[name](unpack(values))
    end
end })
file = standin()
function file.Exists() return not other end
function file.Read() return nil end
function file.Open() return nil end
function file.Size() return 0 end
function file.Time() return 0 end
function file.Find() return {}, {} end
util = standin()
function util.JSONToTable() return nil end
function util.TableToJSON() return "{}" end
function util.CRC() return "1" end
function util.AddNetworkString() return 1 end
game = standin()
function game.SinglePlayer() return not other end
function game.IsDedicated() return other end
function game.GetMap() return "map" end
function game.MaxPlayers() return 1 end

-- An add-on's own table: what a file starts itself (x.y = x.y or 5) is not there yet. A table it starts (x.y = x.y or {})
-- is a stand-in all the same, because other files of the add-on fill it.
local starts = {}
for owner, field, value in source:gmatch("([%a_][%w_]*)%.([%a_][%w_]*) *= *%1%.%2 or *({? *}?)") do
    if value:gsub(" ", "") ~= "{}" then starts[owner .. "." .. field] = true end
end
local function addon(name)
    return setmetatable({}, { __index = function(self, key)
        if type(key) ~= "string" or key:find("^__") or starts[name .. "." .. key] then return nil end
        local value = standin()
        rawset(self, key, value)
        return value
    end })
end
setmetatable(_G, { __index = function(self, key)
    if type(key) ~= "string" then return nil end
    local value
    -- Names in capitals are the game's numbers, unless the file indexes or calls them or starts a table under that name
    -- (ENT, DEFINE_BASECLASS).
    if key:find("^[A-Z][A-Z0-9_]+$") and not source:find("%f[%w_]" .. key .. "%s*[%.:%[%(\"']") and not source:find("%f[%w_]" .. key .. "%s*or%s*{") then value = 0
    elseif source:find("%f[%w_]" .. key .. "%.[%a_]") then value = addon(key)
    else value = standin() end
    rawset(self, key, value)
    return value
end })

local chunk, why = loadstring(source, "@FILE")
if not chunk then io.write("STOPPED ", why, " |\n") return end
jit.off()
local calls = {}
debug.sethook(function()
    local info = debug.getinfo(2, "S")
    if info.source == "@FILE" and info.linedefined > 0 then calls[info.linedefined] = (calls[info.linedefined] or 0) + 1 end
end, "c")
local ok, err = pcall(chunk)
debug.sethook()
local lines = {}
for line in pairs(calls) do lines[#lines + 1] = line end
for i, line in ipairs(lines) do lines[i] = line .. "x" .. calls[line] end
io.write(ok and "OK " or "STOPPED " .. tostring(err):gsub("%s+", " "):sub(1, 160) .. " | ", table.concat(lines, " "), "\n")
