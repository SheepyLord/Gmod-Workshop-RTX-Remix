-- The Model Hotloader's adapters around the entity's bone and flex functions (autorun/mmdhl.lua), loaded from the shipped
-- file, with entities that count what they are asked.
-- usage: luajit hotloader_entity_adapters_harness.lua <autorun/mmdhl.lua>
local f = assert(io.open(arg[1], "rb")) local source = f:read("*a"):gsub("\r", "") f:close()
local first = assert(source:find("-- Engine Entity methods take precedence", 1, true), "the adapters are not there")
local block = source:sub(first)
block = block:sub(1, assert(block:find("\nend\n", 1, true)) + 4):gsub("then continue end", "then goto skip end")
-- GMod's Lua has continue. Here the loop's end gets its label.
block = block:gsub("(CarrierBoneMatrixMethod=meta%[name%]\n        end\n)(    end)", "%1        ::skip::\n%2")

local asked, calls = 0, {}
local meta = {}
function meta:GetClass() asked = asked + 1 return self.class end
for _, name in ipairs({"GetBoneMatrix", "GetBoneName", "GetBoneCount", "SetEyeTarget"}) do
    meta[name] = function(ent, ...) calls[#calls + 1] = name return "engine", ... end
end
function IsValid(ent) if ent == nil then return false end asked = asked + 1 return ent.valid ~= false end
function istable(v) return type(v) == "table" end
function isfunction(v) return type(v) == "function" end
function FindMetaTable() return meta end
local stored = {t = {GetBoneMatrix = function(_, bone) return "ragdoll", bone end}}
scripted_ents = {GetStored = function(class) assert(class == "mmdhl_ragdoll") return stored end}
local think
hook = {Add = function(event, id, fn) assert(event == "Think" and id == "MMDHL.EntityAdapters") think = fn end}
mmdhl = {}
local run = assert(loadstring(block, "adapters"))
run()
local function entity(class) return setmetatable({class = class}, {__index = meta}) end
local function check(got, want, why) if got ~= want then error(why .. ": " .. tostring(got) .. " instead of " .. tostring(want), 2) end end

-- A whole skeleton in one frame: one question for the entity, every call answered by the engine with its arguments.
local prop = entity("prop_physics")
for bone = 0, 68 do
    local who, back = prop:GetBoneMatrix(bone)
    check(who, "engine", "whose matrix") check(back, bone, "argument")
    check((prop:GetBoneName(bone)), "engine", "whose name")
end
check(asked, 2, "questions about one entity in a frame") check(#calls, 138, "calls that reached the engine")
-- The class the adapters are for is always asked, and answers itself where it can.
local ragdoll = entity("mmdhl_ragdoll")
for bone = 0, 9 do
    local who, back = ragdoll:GetBoneMatrix(bone)
    check(who, "ragdoll", "whose matrix") check(back, bone, "argument")
end
check((ragdoll:GetBoneName(1)), "engine", "a function it does not have")
-- The next frame asks again: an entity may not know its class yet when it is first seen.
local late = entity("") late:GetBoneCount()
late.class = "mmdhl_ragdoll"
think()
check((late:GetBoneMatrix(3)), "ragdoll", "the class it has now")
asked = 0 prop:GetBoneName(1) prop:GetBoneName(2) check(asked, 2, "questions in the next frame")
-- An entity that is gone and no entity at all go to the engine as before.
local gone = entity("prop_physics") gone.valid = false
check((gone:GetBoneName(1)), "engine", "a removed entity")
check((meta.GetBoneName(nil, 1)), "engine", "no entity")
-- Read again while the game runs: nothing is wrapped twice, and the frame still begins anew.
run() think() asked = 0
prop:GetBoneName(1) check(asked, 2, "questions after the file was read again")
print("PASS entity adapters")
