-- MIT. What a player can set, and what the renderer gets of it (rtx.gmod.fluid.*, through the companion's renderer_options.lua: what nobody changed here is
-- never written). A switch for each sort of thing, one number for each effect: percent, 100 as made (ADR 0572). The large switch over explosions, fire, smoke
-- and steam leaves all the others as they are.
local F = RTXFluid

local function setting(name, default, help, lo, hi) return CreateClientConVar(name, default, true, false, help, lo, hi) end
F.cv = {
    enable = setting("rtx_fluid_enable", "1", "Explosions, fire, smoke and steam are simulated while RTX draws (0: the game's own effects)", 0, 1),
    explosions = setting("rtx_fluid_explosions", "1", "Explosions are simulated", 0, 1),
    fire = setting("rtx_fluid_fire", "1", "Fires and burning things are simulated", 0, 1),
    smoke = setting("rtx_fluid_smoke", "1", "Smoke and steam are simulated", 0, 1),
    blood = setting("rtx_fluid_blood", "1", "Blood flies as a liquid while RTX draws (0: as drops)", 0, 1),
    quality = setting("rtx_fluid_quality", "-1", "How fine: -1 by the graphics card, 0 low, 1 medium, 2 high, 3 ultra", -1, 3),
    amount = setting("rtx_fluid_amount", "100", "How much smoke, dust and steam there is, percent", 25, 200),
    time = setting("rtx_fluid_smoke_time", "100", "How long smoke stays, percent", 25, 300),
    brightness = setting("rtx_fluid_fire_brightness", "100", "How bright fire is, percent", 25, 200),
    light = setting("rtx_fluid_fire_light", "100", "How much light fire throws on what is near it, percent (0: none)", 0, 200),
    embers = setting("rtx_fluid_embers", "100", "How many embers fly, percent (0: none)", 0, 200),
}
-- All of them with their defaults: for the ways back to those (menu.lua, and the companion's New effects).
F.SETTINGS = {}
for _, key in ipairs({"enable", "explosions", "fire", "smoke", "blood", "quality", "amount", "time", "brightness", "light", "embers"}) do
    F.SETTINGS[#F.SETTINGS + 1] = {F.cv[key]:GetName(), F.cv[key]:GetDefault()}
end

-- Whether a sort of thing is to be simulated: "explosions", "fire" or "smoke".
function F.Wants(id) return F.cv.enable:GetBool() and F.cv[id]:GetBool() end

-- What "by the graphics card" means here: the tier that the loader chose for this computer. The renderer has the same from the tier's own settings as long as
-- nobody has touched the page.
local TIERS = {low = 0, medium = 1, high = 2}
function F.Tier()
    if not F.tier then
        local ok, status = pcall(function() return util.JSONToTable(file.Read("native-loader/status.json", "DATA") or "") end)
        local activation = ok and istable(status) and status.activation
        local tier = istable(activation) and activation.performance_tier
        F.tier = istable(tier) and TIERS[tier.tier] or 2
    end
    return F.tier
end
function F.Quality()
    local chosen = math.floor(F.cv.quality:GetFloat() + 0.5)
    return chosen >= 0 and math.min(chosen, 3) or F.Tier()
end

local R = file.Exists("nativeloader/renderer_options.lua", "LUA") and include("nativeloader/renderer_options.lua") or nil
if R then
    local function share(option, c)
        R.Add("fluid." .. option, {c}, function() return {["rtx.gmod.fluid." .. option] = string.format("%.3f", c:GetFloat() / 100)} end)
    end
    R.Add("fluid.enable", {F.cv.enable}, function() return {["rtx.gmod.fluid.enable"] = F.cv.enable:GetBool() and "True" or "False"} end)
    R.Add("fluid.quality", {F.cv.quality}, function() return {["rtx.gmod.fluid.quality"] = tostring(F.Quality())} end)
    share("amount", F.cv.amount)
    share("smokeTime", F.cv.time)
    share("fireBrightness", F.cv.brightness)
    share("fireLight", F.cv.light)
    share("embers", F.cv.embers)
end

-- A switch takes effect at once: what is off is gone in the same moment (core.lua).
for _, key in ipairs({"enable", "explosions", "fire", "smoke"}) do
    cvars.AddChangeCallback(F.cv[key]:GetName(), function() if F.Changed then F.Changed() end end, "RTXFluid")
end
