-- The Advanced Material Editor and the entities that appear while a map runs (cl_50_apply.lua, AdvMat.Apply.Refresh): one that
-- no rule can concern is not asked for its materials, which would wait for the game's render thread; every other is.
-- usage: luajit advmat_refresh_harness.lua <cl_50_apply.lua>
local function check(ok, why) if not ok then error("FAIL " .. why, 2) end end
local created = {}
hook = {Add = function(event, id, fn) created[event .. "/" .. id] = fn end}
local timers = {}
timer = {Create = function() end, Simple = function(_, fn) timers[#timers + 1] = fn end}
concommand = {Add = function() end}
function IsValid(v) return type(v) == "table" and v.valid ~= false end
function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function isfunction(v) return type(v) == "function" end
function table.IsEmpty(t) return next(t) == nil end
function TypeID() return 0 end
local serverside = true
function GetConVar(name) return name == "advmat_serverside" and {GetBool = function() return serverside end} or nil end
bit = require("bit")
local decals = 0
AdvMat = {
    Client = {Rules = {}, EntRules = {}, Preview = {}},
    GetMaterialLimit = function() return 32 end,
    RuleIsEmpty = function(rule) return next(rule.params) == nil end,
    ResolveRule = function(ent, idx, mat, rules, entRules) local own = entRules[ent:EntIndex()] return own and own[idx] or rules[mat] end,
}
assert(loadfile(arg[1]))()
local A = AdvMat.Apply
A.BuildForRule = function(rule) return true, rule.name end
local index = 0
local function entity(model, materials)
    index = index + 1
    local e = {index = index, asked = 0, slots = {}}
    function e:EntIndex() return self.index end
    function e:GetModel() return model end
    function e:GetMaterials() self.asked = self.asked + 1 return materials end
    function e:SetSubMaterial(slot, name) self.slots[slot] = name end
    function e:GetSubMaterial(slot) return self.slots[slot] or "" end
    function e:RemoveAllDecals() decals = decals + 1 end
    return e
end
local function appears(e) created["NetworkEntityCreated/AdvMat.NetworkEntityCreated"](e) local due = timers timers = {} for _, fn in ipairs(due) do fn() end return e.asked end
local C = AdvMat.Client
check(appears(entity("models/a.mdl", {"m/a"})) == 0, "asked without a rule")
check(appears(entity("", {"m/a"})) == 0, "asked without a model")
-- A rule for a material: whoever has it loses its decals, and another entity is asked as well.
C.Rules["m/a"] = {name = "advmat_1", params = {["$nodecal"] = "1"}}
local e = entity("models/a.mdl", {"m/a"}) check(appears(e) == 3 and A.DecalOverrides[e.index] and e.RenderOverride, "a rule for its material")
check(appears(entity("models/b.mdl", {"m/b"})) == 3, "a rule that may concern it")
-- The rule goes: what it did to the entity is taken back.
C.Rules = {} local before = e.asked A.Refresh(e) check(e.asked == before + 1 and not A.DecalOverrides[e.index] and not e.RenderOverride, "not taken back")
A.Refresh(e) check(e.asked == before + 1, "asked again with nothing left")
-- A rule for this entity alone, a preview in the editor, and the client that applies everything itself.
e = entity("models/a.mdl", {"m/a"}) C.EntRules[e.index] = {[0] = {name = "advmat_2", params = {["$nodecal"] = "1"}}} check(appears(e) == 3 and A.DecalOverrides[e.index], "a rule for the entity")
e = entity("models/a.mdl", {"m/a"}) C.Preview[e.index] = {[0] = {name = "advmat_3", params = {["$color"] = "1"}}} check(appears(e) == 3 and e.slots[0] == "!advmat_3", "a preview")
C.Preview[e.index] = nil A.Refresh(e) check(e.slots[0] == nil and not A.ClientSet[e.index], "the preview stays")
serverside = false check(appears(entity("models/a.mdl", {"m/a"})) == 3, "the client's own mode")
print("PASS")
