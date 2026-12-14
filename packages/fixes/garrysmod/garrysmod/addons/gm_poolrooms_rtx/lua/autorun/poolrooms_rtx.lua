-- Native loader (ADR 0206, ADR 0395): only in this machine's RTX starts, as the companion's first autorun says, or under the verified multiplayer initializer; an off switch, a removed loader or files a loader left behind run none of this.
if not (NATIVELOADER_VERIFIED_MULTIPLAYER or NativeLoaderRTXStart and NativeLoaderRTXStart()) then return end
-- gm_poolrooms RTX Remix remaster.
-- Lighting (Remix API lights), Remix settings and map fixes for gm_poolrooms only.
-- The PBR materials live in the Remix mod rtx-remix/mods/gm_poolrooms_rtx.

local FILES = {
	"poolrooms_rtx/sh_config.lua",
	"poolrooms_rtx/cl_lights_data.lua",
	"poolrooms_rtx/cl_main.lua",
}

if SERVER then
	for _, f in ipairs(FILES) do AddCSLuaFile(f) end
	return
end

local function boot()
	if game.GetMap() ~= "gm_poolrooms" then return end
	if not RemixLight or not RemixConfig then
		MsgC(Color(255, 120, 80), "[PoolRTX] Remix API (RemixLight/RemixConfig) not available; nothing to do.\n")
		return
	end
	for _, f in ipairs(FILES) do include(f) end
end

hook.Add("InitPostEntity", "PoolRTX_Boot", boot)

-- Water look for the RTX Water addon (if installed): swimming-pool water, calm and
-- mirror flat; players and objects still leave ripples.
hook.Add("RTXWater_MapProfile", "PoolRTX", function(map)
	if map == "gm_poolrooms" then return { type = "pool", waves = "calm" } end
end)

local function reload()
	if PoolRTX and PoolRTX.Shutdown then PoolRTX.Shutdown() end
	boot()
end

local function addReloadOption(bar)
	if game.GetMap() ~= "gm_poolrooms" then return end
	local menu = bar:AddOrGetMenu("RTX Remix")
	local option = menu.PoolRTXReloadOption
	if not IsValid(option) then
		option = menu:AddOption("Reload Poolrooms RTX")
		menu.PoolRTXReloadOption = option
	end
	option.DoClick = reload
end

hook.Add("PopulateMenuBar", "PoolRTX_ReloadMenu", addReloadOption)
-- The menu bar can already exist when the verified multiplayer package loads.
if menubar and IsValid(menubar.Control) then addReloadOption(menubar.Control) end
