-- The RTX fixes' BlueFlyTrap material fix and the entities that appear while a map runs (cl_fix_bft_materials.lua): an entity's
-- materials are fixed before it is drawn for the first time, and an ordinary one is not asked for them, which would wait
-- for the game's render thread.
-- usage: luajit bft_materials_harness.lua <cl_fix_bft_materials.lua>
local function check(ok, why) if not ok then error("FAIL " .. why, 2) end end
CLIENT = true
jit = {arch = "x64"}
local hooks, timers, asked, looked, hidden, reads = {}, {}, 0, {}, {}, {}
hook = {Add = function(event, id, fn) hooks[event .. "/" .. id] = fn end, Remove = function(event, id) hooks[event .. "/" .. id] = nil end}
timer = {Simple = function(_, fn) timers[#timers + 1] = fn end}
concommand = {Add = function() end}
function GetConVar() return {GetInt = function() return 0 end} end
function IsValid(v) return type(v) == "table" and v.valid ~= false end
function LocalPlayer() end
function Vector(x, y, z) return {x = x, y = y, z = z} end
function CreateMaterial() end
function string.EndsWith(s, e) return s:sub(-#e) == e end
local sets = {}
function Material(path)
    looked[path] = (looked[path] or 0) + 1
    local m = {tint = path:find("bft") and 1 or 0}
    function m:IsError() return false end
    function m:GetName() return path end
    function m:GetInt() return self.tint end
    function m:GetVector() return Vector(0, 0, 0) end
    function m:SetInt(key, value) sets[path .. key] = value end
    function m:SetVector() end
    function m:SetFloat() end
    function m:SetTexture() end
    return m
end
assert(loadfile(arg[1]))()
local files = {["models/plain.mdl"] = {"a", "bft/b"}, ["models/glow.mdl"] = {"c", "glow_ch"}, ["models/none.mdl"] = {}}
RTXMaterialPipeline = {ModelMaterialNames = function(model) reads[model] = (reads[model] or 0) + 1 return files[model:lower()] or {} end}
local function entity(model, materials)
    local e = {}
    function e:GetModel() return model end
    function e:GetMaterials() asked = asked + 1 return materials or files[model:lower()] end
    function e:SetSubMaterial(index, name) hidden[#hidden + 1] = index .. name end
    hooks["OnEntityCreated/RTX_FixBFTMaterials"](e)
    return e
end
local function beforeTheFrameIsDrawn() local due = timers timers = {} for _, fn in ipairs(due) do fn() end end

entity("models/Plain.mdl") beforeTheFrameIsDrawn()
check(looked.a == 1 and looked["bft/b"] == 1 and sets["bft/b$blendtintbybasealpha"] == 0 and sets["a$blendtintbybasealpha"] == nil, "not fixed before its first frame, or the wrong one")
check(asked == 0, "an ordinary entity was asked for its materials")
entity("models/plain.mdl") beforeTheFrameIsDrawn() check(looked.a == 1 and asked == 0, "looked at again")
-- One with a glow overlay hides it on the entity at once; for that it is asked which part it is.
entity("models/glow.mdl") beforeTheFrameIsDrawn()
check(#hidden == 1 and hidden[1] == "1!rtx_bft_transparent" and asked == 1, "the overlay is not hidden before the first frame")
-- What is no model file, and one that names nothing, are asked as before.
entity("*3", {"brush/bft"}) entity("models/none.mdl", {"late/bft"}) entity(nil, {"none/bft"}) beforeTheFrameIsDrawn()
check(asked == 4 and sets["brush/bft$blendtintbybasealpha"] == 0 and sets["late/bft$blendtintbybasealpha"] == 0 and sets["none/bft$blendtintbybasealpha"] == 0, "not asked: " .. asked)
-- An entity that goes before its turn, and a game without the pipeline.
local gone = entity("models/plain.mdl") gone.valid = false
RTXMaterialPipeline = nil entity("models/other.mdl", {"other/bft"}) beforeTheFrameIsDrawn()
check(asked == 5 and sets["other/bft$blendtintbybasealpha"] == 0, "without the pipeline")
print("PASS")
