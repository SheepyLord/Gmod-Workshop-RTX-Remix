-- The surface materials driver and its menu page under a fake GMod: settings, what is named and when, the page's
-- numbers and controls. Usage: luajit tools/tests/surface_driver_harness.lua <driver.lua> <cl_rtx_settings.lua>
local driver, settings = assert(arg[1]), assert(arg[2])
SERVER, CLIENT, BRANCH = false, true, "x86-64"
file = {Exists = function() return false end}
local vars, callbacks, commands, hooks, printed = {}, {}, {}, {}, {}
function print(text) printed[#printed + 1] = tostring(text) end
function Color(...) return {...} end
function tobool(v) return v == true or v == 1 or v == "1" end
function isstring(v) return type(v) == "string" end
function IsValid(v) return v ~= nil and v.gone ~= true end
local now = 100
function RealTime() return now end
timer = {Simple = function(_, fn) fn() end}
util = {CRC = function(s) return tostring(#s) end}
-- A setting the player saved: an explicit value the driver must not replace.
local saved = {rtx_pbr_relief = "1.5"}
function CreateClientConVar(name, value)
    if vars[name] then return end
    local cv = {value = saved[name] or value}
    function cv:GetBool() return tonumber(self.value) ~= 0 end
    function cv:GetFloat() return tonumber(self.value) end
    function cv:GetInt() return math.floor(tonumber(self.value)) end
    vars[name] = cv
end
function GetConVar(name) return vars[name] end
function RunConsoleCommand(name, value) if vars[name] then vars[name].value = value end end
cvars = {AddChangeCallback = function(name, fn) callbacks[name] = fn end}
concommand = {Add = function(name, fn) assert(not vars[name], name) commands[name] = fn end}
hook = {Add = function(_, name, fn) hooks[name] = fn end}

local function Entity(class, model, materials, extra)
    local e = {class = class, model = model, materials = materials or {}, override = "", subs = {}, skin = 0}
    for k, v in pairs(extra or {}) do e[k] = v end
    function e:GetClass() return self.class end
    function e:GetModel() return self.model end
    function e:GetSkin() return self.skin end
    function e:GetMaterials() return self.materials end
    function e:GetMaterial() return self.override end
    function e:GetSubMaterial(i) return self.subs[i] or "" end
    function e:IsWeapon() return self.weapon == true end
    function e:IsPlayer() return self.class == "player" end
    function e:IsNPC() return self.npc == true end
    function e:IsNextBot() return false end
    function e:IsRagdoll() return false end
    function e:IsVehicle() return self.vehicle == true end
    function e:IsWorld() return false end
    return e
end
local crate = Entity("prop_physics", "models/props/crate.mdl", {"models/props/crate"})
local gun = Entity("weapon_ar2", "models/weapons/w_ar2.mdl", {"models/weapons/ar2"}, {weapon = true,
    GetWeaponViewModel = function() return "models/weapons/c_ar2.mdl" end,
    GetWeaponWorldModel = function() return "models/weapons/w_ar2.mdl" end})
local hands = Entity("gmod_hands", "models/weapons/c_arms.mdl", {"models/weapons/c_arms/skin"})
local view = Entity("viewmodel", "models/weapons/c_ar2.mdl", {"models/weapons/ar2_view"})
local npc = Entity("npc_alyx", "models/alyx.mdl", {"models/alyx/face", "mmd/0123/face", "!lua_made"}, {npc = true})
local jeep = Entity("prop_vehicle_jeep", "models/buggy.mdl", {"models/buggy"}, {vehicle = true})
local lvs = Entity("lvs_car", "models/car.mdl", {"models/car"}, {LVS = true})
local item = Entity("item_battery", "models/items/battery.mdl", {"models/items/battery"})
local brush = Entity("func_brush", "*12", {"brick/wall"})
local all = {crate, gun, npc, jeep, lvs, item, brush}
ents = {GetAll = function() local copy = {} for i, e in ipairs(all) do copy[i] = e end return copy end}
local ply = Entity("player", "models/player/kleiner.mdl", {"models/kleiner"})
ply.GetViewModel = function() return view end
ply.GetHands = function() return hands end
ply.GetEyeTrace = function() return {Hit = true, Entity = npc, HitTexture = "**studio**"} end
function LocalPlayer() return ply end
local world = {GetMaterials = function() return {"concrete/floor01"} end}
game = {GetWorld = function() return world end, GetMap = function() return "gm_test" end}

local offers, started, calls = {}, {}, {free = 0, pump = 0}
local function offer(what)
    return function(names, kind)
        assert(#names <= 4096)
        for _, name in ipairs(names) do
            local key = what .. " " .. kind .. " " .. name
            offers[key] = (offers[key] or 0) + 1
        end
    end
end
local stats = {converted = 3, reused = 2, waiting = 7, mapBytes = 5 * 1048576, diskBytes = 9 * 1048576, mapSeconds = 0,
    kinds = {[1] = 4, [2] = 1}}
local chosen = {}
MaterialPipeline = {ToPBR = {
    StartMap = function(map) started[#started + 1] = map return true end,
    OfferModels = offer("model"), OfferMaterials = offer("material"),
    SurfaceStats = function() return stats end,
    LookSurface = function(m) return {material = m, texture = "models/alyx/face", state = "converted", surface = "skin",
        because = "substance", word = "face", sure = .8, chosen = false} end,
    ChooseSurface = function(t, s) chosen[#chosen + 1] = {t, s} return true end,
    SurfaceNames = function() return {"generic", "skin", "painted metal"} end,
    FreeSurfaces = function() calls.free = calls.free + 1 end,
    PumpSnapshots = function() calls.pump = calls.pump + 1 end,
    ClearCache = function() end,
}}
jit.arch = "x64"
dofile(driver)

assert(started[1] == "gm_test", "StartMap when the file loads")
for _, setting in ipairs(RTXToPBR.Settings) do
    local name = setting[1]
    assert(vars[name] and vars[name].value == (saved[name] or setting[2]), "default of " .. name)
end
assert(#RTXToPBR.Settings == 16 and vars.rtx_pbr.value == "1" and vars.rtx_pbr_disk.value == "4096"
    and vars.rtx_pbr_style.value == "1" and vars.rtx_pbr_height.value == "1" and vars.rtx_pbr_gpu.value == "1")

local function Run(seconds)
    for _ = 1, seconds * 10 do now = now + .1 hooks.RTXToPBR_Offer() end
end
local function Count() local n = 0 for _ in pairs(offers) do n = n + 1 end return n end

vars.rtx_pbr.value = "0"
hooks.RTXToPBR_Start()
assert(started[2] == "gm_test", "StartMap again on InitPostEntity")
hooks.RTXToPBR_Born(crate)
Run(5)
assert(Count() == 0, "nothing is offered while off")
vars.rtx_pbr.value = "1"
Run(8)
local function Offered(key) assert(offers[key] == 1, key .. ": " .. tostring(offers[key])) end
Offered("material 1 concrete/floor01")
Offered("model 2 models/props/crate.mdl")
Offered("model 4 models/weapons/w_ar2.mdl")
Offered("model 4 models/weapons/c_ar2.mdl")
Offered("material 4 models/weapons/ar2_view")
Offered("model 8 models/weapons/c_arms.mdl")
Offered("model 16 models/alyx.mdl")
Offered("material 16 models/alyx/face")
Offered("model 32 models/buggy.mdl")
Offered("model 32 models/car.mdl")
Offered("model 64 models/items/battery.mdl")
for key in pairs(offers) do
    assert(not key:find("*12", 1, true) and not key:find("mmd/", 1, true) and not key:find("!", 1, true)
        and not key:find("brick/wall", 1, true), key)
end
local before = Count()
Run(8)
assert(Count() == before, "nothing new")
for key, n in pairs(offers) do assert(n == 1, "offered once: " .. key) end
crate.model, crate.materials = "models/props/barrel.mdl", {"models/props/barrel"}
npc.subs[1] = "models/alyx/blood"
jeep.override = "models/debug/white"
item.skin, item.materials = 1, {"models/items/battery_red"}
Run(5)
Offered("model 2 models/props/barrel.mdl")
Offered("material 2 models/props/barrel")
Offered("material 16 models/alyx/blood")
Offered("material 32 models/debug/white")
Offered("material 64 models/items/battery_red")
for key, n in pairs(offers) do assert(n == 1, "offered once: " .. key) end
-- A new entity is named without waiting for the next round.
local born = Entity("prop_dynamic", "models/props/new.mdl")
hooks.RTXToPBR_Born(born)
Run(2)
Offered("model 2 models/props/new.mdl")
hooks.RTXToPBR_Snapshots()
assert(calls.pump == 1)

local looked = RTXToPBR.LookedAt()
assert(table.concat(looked, ",") == "models/alyx/face,models/alyx/blood,!lua_made", table.concat(looked, ","))
-- A static prop under the crosshair: the smaller of the two whose boxes hold the point; one elsewhere does not count.
do
    local function V(x, y, z)
        return {x = x, y = y, z = z, Distance = function(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end}
    end
    local function P(model, at, half) return {model = model, origin = V(at, 0, 0), angles = 0, mins = V(-half, -half, -half), maxs = V(half, half, half)} end
    local before = ply.GetEyeTrace
    WorldToLocal = function(point, _, origin) return V(point.x - origin.x, point.y - origin.y, point.z - origin.z) end
    RTXMap = {Ready = function() return true end, ModelMaterials = function(model) return {model .. "_sheet"} end,
        StaticPropsNear = function() return {P("house", 0, 90), P("bin", 5, 10), P("far", 400, 5)} end}
    ply.GetEyeTrace = function() return {Hit = true, HitTexture = "**studio**", HitPos = V(8, 1, 1)} end
    local names = RTXToPBR.LookedAt()
    assert(#names == 1 and names[1] == "bin_sheet", tostring(names[1]))
    RTXMap = nil
    assert(#RTXToPBR.LookedAt() == 0)
    ply.GetEyeTrace = before
end
-- RTX off and on again: the module is paused and goes on, each told once.
do
    local told = {}
    MaterialPipeline.ToPBR.SetEnabled = function(on) told[#told + 1] = on end
    local tick = hooks.RTXToPBR_Snapshots
    tick() tick()
    NativeLoaderRasterActive = true tick() tick()
    NativeLoaderRasterActive = false tick() tick()
    assert(#told == 3 and told[1] == true and told[2] == false and told[3] == true, table.concat({#told}, " "))
end
commands.rtx_pbr_stats()
commands.rtx_pbr_look(nil, nil, {"models/alyx/face"})
commands.rtx_pbr_choose(nil, nil, {"models/alyx/face", "painted", "metal"})
commands.rtx_pbr_choose(nil, nil, {"models/alyx/face", "auto"})
commands.rtx_pbr_choose(nil, nil, {"models/alyx/face", "nonsense"})
assert(#chosen == 2 and chosen[1][2] == "painted metal" and chosen[2][2] == "")
commands.rtx_pbr_free()
assert(calls.free == 1 and #printed > 5)
offers = {}
commands.rtx_topbr_clear()
Run(8)
Offered("model 16 models/alyx.mdl")

-- The page.
local pages = {}
spawnmenu = {AddToolMenuOption = function(_, _, id, title, _, _, build) pages[id] = {title = title, build = build} end}
local function Widget(kind, label)
    local w = {kind = kind, label = label, enabled = true, choices = {}}
    function w:SetEnabled(v) self.enabled = v end
    function w:SetAlpha() end
    function w:SetText(t) self.text = t end
    function w:SetFont() end
    function w:SizeToContents() end
    function w:SetChecked(v) self.checked = v end
    function w:SetValue(v) self.value = v if self.OnValueChanged then self:OnValueChanged(v) end end
    function w:SetSortItems() end
    function w:AddChoice(text, data) self.choices[#self.choices + 1] = {text = text, data = data} end
    function w:ChooseOptionID(i) self.chosen = i if self.OnSelect then self:OnSelect(i, self.choices[i].text, self.choices[i].data) end end
    function w:Clear() self.choices = {} end
    function w:SetTall() end
    function w:SetKeepAspect() end
    function w:SetVisible(v) self.visible = v end
    function w:SetMaterial(m) self.material = m end
    return w
end
vgui = {Create = function(kind) return Widget(kind) end}
function CreateMaterial(name) return name end
hooks = {}
dofile(settings)
hooks.RTXOptionsClient_ToPBR()
local page = assert(pages.RTX_Client_ToPBR)
assert(page.title == "Surface materials (PBR)", page.title)
local widgets, panel = {}, {}
local function add(kind, label) local w = Widget(kind, label) widgets[#widgets + 1] = w return w end
function panel:ClearControls() end
function panel:Help(text) local w = add("help", text) w.text = text return w end
panel.ControlHelp = panel.Help
function panel:CheckBox(label, convar) local w = add("check", label) w.convar = convar return w end
function panel:NumSlider(label) return add("slider", label) end
function panel:ComboBox(label) return add("combo", label) end
function panel:Button(label) return add("button", label) end
function panel:AddItem() end
function panel:InvalidateLayout() end
page.build(panel)
local function Find(kind, label)
    for _, w in ipairs(widgets) do if w.kind == kind and w.label and w.label:find(label, 1, true) then return w end end
    error("no " .. kind .. " " .. label)
end
local function Text(part)
    for _, w in ipairs(widgets) do if w.kind == "help" and w.text and w.text:find(part, 1, true) then return true end end
    return false
end
local function Refresh() now = now + 1 panel:Think() end
assert(Find("check", "Surface materials (PBR)").convar == "rtx_pbr")
assert(Find("check", "Map").text == "Map (4)" and Find("check", "Props").text == "Props (1)")
assert(Text("Improved surfaces on this map: 3. Their maps use 5 MB. Still working on 7.")) -- "reused" are among the converted
assert(Text("In use: 9 of 4096 MB."))
assert(Find("combo", "Style").chosen == 2, "Vivid default style")
assert(Find("slider", "Height / POM").value == 100, "Height default 100%")
assert(Find("button", "Edit sub-regions"), "Sub-region editor button present")
RunConsoleCommand("rtx_pbr_disk", "0")
Refresh()
assert(Text("In use: 9 MB (Auto limit)."))
RunConsoleCommand("rtx_pbr_disk", "4096")
stats.waiting, stats.mapSeconds, stats.kinds[2] = 0, 12.3, 8
Refresh()
assert(Find("check", "Props").text == "Props (8)", "the numbers update")
assert(Text("Ready after 12.3 seconds."))
assert(Find("slider", "Relief").value == 150, "the saved value in percent")
Find("slider", "Shine"):SetValue(-40)
assert(vars.rtx_pbr_shine.value == "-0.4", vars.rtx_pbr_shine.value)
Find("button", "Take what I am looking at").DoClick()
assert(#Find("combo", "Material").choices == 3, "an entity with several materials gets a list")
local really = Find("combo", "It is really")
assert(really.choices[1].text == "Automatic" and really.choices[4].text == "Painted metal" and #chosen == 2,
    "filling the list chooses nothing")
really:ChooseOptionID(4)
assert(chosen[3][1] == "models/alyx/face" and chosen[3][2] == "painted metal")
assert(Text("Taken for: Skin") and Text("Why: its name (face)") and Text("How sure: 80%"))
Find("button", "Delete what other maps left").DoClick()
assert(calls.free == 2)
Find("button", "Back to defaults").DoClick()
assert(vars.rtx_pbr_shine.value == "0" and vars.rtx_pbr_relief.value == "1" and Find("slider", "Relief").value == 100)
RunConsoleCommand("rtx_pbr", "0")
Refresh()
assert(Text("Off: the game's textures are shown as they are."))
assert(not Find("slider", "Relief").enabled and not Find("check", "Props").enabled)
assert(Find("check", "Surface materials (PBR)").enabled, "the master switch stays usable")
io.write("PASS surface materials: defaults and a saved value, kinds, once per map, off, changes, commands, the page\n")
