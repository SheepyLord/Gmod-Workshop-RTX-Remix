-- What only the first character of a map costs is done while the map loads (native_render.lua, mmdhl.ReadyFirstCharacter;
-- actors.lua, mmdhl.ReadyActorReferences), and only with characters on this computer.
-- usage: luajit hotloader_first_character_harness.lua <native_render.lua> <actors.lua>
local function check(ok, why) if not ok then error("FAIL " .. why, 2) end end
local function cut(path, from, to)
    local f = assert(io.open(path, "rb")) local text = f:read("*a"):gsub("\r", "") f:close()
    local a = assert(text:find(from, 1, true), from) local b = assert(text:find(to, a, true), to) return text:sub(a, b + #to - 1)
end
local hooks, made, there, rows, carriers, asked = {}, {}, {}, {}, {}, {}
mmdhl = {}
hook = {Add = function(event, id, fn) hooks[event .. "/" .. id] = fn end}
file = {Exists = function(path, where) check(where == "GAME", "looked in " .. where) return there[path] ~= false end,
    Find = function(path, where) check(path == "mmd_hotloader/rigs/*" and where == "DATA", "looked for " .. path) return {}, carriers end}
function IsValid(v) return type(v) == "table" and not v.gone end
function ClientsideModel(path)
    if there[path] == nil and path:find("male_ss", 1, true) then return nil end -- the game can refuse one
    local m = {path = path} made[#made + 1] = m
    function m:SetNoDraw(on) self.hidden = on end
    function m:Remove() check(self.hidden, "a model that could be seen") self.gone = true end
    return m
end
assert(loadstring(cut(arg[1], "local VisualModel=", "\n") .. cut(arg[1], "function mmdhl.ReadyFirstCharacter()", "hook.Add('InitPostEntity','MMDHL.FirstCharacter',mmdhl.ReadyFirstCharacter)")))()
assert(loadstring(cut(arg[2], " function mmdhl.ReadyActorReferences()", " hook.Add('InitPostEntity','MMDHL.ActorReferences',mmdhl.ReadyActorReferences)")))()
mmdhl.ActorOptions = function(options) asked[#asked + 1] = options.role .. " " .. options.gender end
local client, server = hooks["InitPostEntity/MMDHL.FirstCharacter"], hooks["InitPostEntity/MMDHL.ActorReferences"]
-- Without the library's code, without a character, without a carrier: nothing.
client() mmdhl.library = {Rows = function() return rows end} client() server() check(#made == 0 and #asked == 0, "work without a character")
rows.a = {} client() check(#made >= 7 and made[1].path == "models/hunter/blocks/cube025x025x025.mdl", #made .. " models")
local seen = {} for _, m in ipairs(made) do check(m.gone and not seen[m.path], "left behind or twice: " .. m.path) seen[m.path] = true end
check(seen["models/humans/female_shared.mdl"] and seen["models/humans/male_gestures.mdl"], "the shared animations")
-- A file that is not there is not asked for: the game would print an error.
there["models/humans/female_shared.mdl"] = false made = {} client() for _, m in ipairs(made) do check(m.path ~= "models/humans/female_shared.mdl", "a missing model") end
carriers[1] = "a" server() check(table.concat(asked, ",") == "citizen female,citizen male", table.concat(asked, ","))
print("PASS")
