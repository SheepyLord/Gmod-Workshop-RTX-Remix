-- Note to anyone reading: Try to do things on the client if you can!!!
-- Native loader (ADR 0206): only in this machine's RTX starts, as the companion's first autorun says, or under the
-- verified multiplayer initializer; an off switch, a removed loader or files a loader left behind run none of this.
if not (NATIVELOADER_VERIFIED_MULTIPLAYER or NativeLoaderRTXStart and NativeLoaderRTXStart()) then return end
if (SERVER) then
	-- Initialize NikNaks (the clients read the map with it). The server's own Lua does not use it, so one that does
	-- not load must not stop the rest of this file (ADR 0388).
	if file.Exists("includes/modules/niknaks.lua", "LUA") or file.Exists("includes/modules/niknaks/init.lua", "LUA") then
		pcall(function() require("niknaks") end)
	end

	-- Create debug ConVar for server-side debugging
	local cv_debug = CreateConVar("rtx_rt_debug_sv", "0", FCVAR_ARCHIVE, "Enable debug messages for RT States on server")

	-- Helper function for debug printing
	local function DebugPrint(message)
		if cv_debug:GetBool() then
			print("[gmRTX-SV] " .. message)
		end
	end

	local function LoadServerSubAddons()
		-- sv_allowcslua controls a guest's own scripts. The host must still send the dependencies
		-- of its autorun. Name only this package's files, since other add-ons can share a Lua folder.
		AddCSLuaFile("remixlua/rtx_map.lua")

		AddCSLuaFile("remixlua/sh/sh_flashlight_override.lua")

		AddCSLuaFile("remixlua/cl/cl_fix_bft_materials.lua")
		AddCSLuaFile("remixlua/cl/cl_fix_pbr_materials.lua")
		AddCSLuaFile("remixlua/cl/cl_fix_refract_materials.lua")
		AddCSLuaFile("remixlua/cl/cl_fix_solid_color_materials.lua")
		AddCSLuaFile("remixlua/cl/cl_map_fixes.lua")
		AddCSLuaFile("remixlua/cl/cl_map_markers.lua")
		AddCSLuaFile("remixlua/cl/cl_material_inspector.lua")
		AddCSLuaFile("remixlua/cl/cl_material_pipeline.lua")
		AddCSLuaFile("remixlua/cl/cl_nonapi_flashlight.lua")
		AddCSLuaFile("remixlua/cl/cl_remove_detail_textures.lua")
		AddCSLuaFile("remixlua/cl/cl_rtx_light_updater.lua")
		AddCSLuaFile("remixlua/cl/cl_rtx_material_fixer.lua")
		AddCSLuaFile("remixlua/cl/cl_rtx_misc.lua")
		AddCSLuaFile("remixlua/cl/cl_rtx_settings.lua")
		AddCSLuaFile("remixlua/cl/cl_rtx_topbr_conversion.lua")
		AddCSLuaFile("remixlua/cl/cl_viewmodel_materials.lua")

		AddCSLuaFile("remixlua/cl/customrender/cl_2d_skybox_renderer.lua")
		AddCSLuaFile("remixlua/cl/customrender/cl_build_progress.lua")
		AddCSLuaFile("remixlua/cl/customrender/cl_displacement_renderer.lua")
		AddCSLuaFile("remixlua/cl/customrender/cl_rtx_meshed_world_renderer.lua")
		AddCSLuaFile("remixlua/cl/customrender/cl_rtx_skybox_boundary_renderer.lua")
		AddCSLuaFile("remixlua/cl/customrender/cl_static_prop_renderer.lua")
		AddCSLuaFile("remixlua/cl/customrender/render_core.lua")

		AddCSLuaFile("remixlua/cl/remixapi/cl_physgun_color_sync.lua")
		AddCSLuaFile("remixlua/cl/remixapi/cl_remix_category_0_manager.lua")
		AddCSLuaFile("remixlua/cl/remixapi/cl_remix_category_1_pseudoplayer.lua")
		AddCSLuaFile("remixlua/cl/remixapi/cl_remix_category_debug.lua")
		AddCSLuaFile("remixlua/cl/remixapi/cl_remix_flashlight.lua")
		AddCSLuaFile("remixlua/cl/remixapi/cl_remix_light_cmd.lua")
		AddCSLuaFile("remixlua/cl/remixapi/cl_remix_light_gain.lua")
		AddCSLuaFile("remixlua/cl/remixapi/cl_remix_map_configs.lua")
		AddCSLuaFile("remixlua/cl/remixapi/debug_hash_hud.lua")
		AddCSLuaFile("remixlua/cl/remixapi/rtx_hash_lookup.lua")

		AddCSLuaFile("remixlua/cl/remixapi/wrappers/cl_remix_api_map_lights.lua")
		AddCSLuaFile("remixlua/cl/remixapi/wrappers/cl_remix_api_map_lights_menu.lua")
		AddCSLuaFile("remixlua/cl/remixapi/wrappers/cl_remix_dynamiclight_wrapper.lua")
		AddCSLuaFile("remixlua/cl/remixapi/wrappers/cl_remix_dynamiclight_wrapper_menu.lua")
		AddCSLuaFile("remixlua/cl/remixapi/wrappers/cl_remix_light_wrapper.lua")
		AddCSLuaFile("remixlua/cl/remixapi/wrappers/cl_remix_light_wrapper_menu.lua")
		AddCSLuaFile("remixlua/cl/remixapi/wrappers/cl_remix_maplight_animator.lua")
		AddCSLuaFile("remixlua/cl/remixapi/wrappers/cl_remix_projectedtexture_wrapper.lua")
		AddCSLuaFile("remixlua/cl/remixapi/wrappers/cl_remix_projectedtexture_wrapper_menu.lua")

		AddCSLuaFile("patcher/cl_init.lua")
		AddCSLuaFile("patcher/cl_intercepts.lua")
		AddCSLuaFile("patcher/sh_core.lua")

		AddCSLuaFile("patcher/addons/cl_arc9.lua")
		AddCSLuaFile("patcher/addons/cl_arc9_camos.lua")
		AddCSLuaFile("patcher/addons/cl_mwbase.lua")

		-- Load server-side files on the server
		local foldersToLoad = {}
		
		-- Always load shared files on server
		table.insert(foldersToLoad, "remixlua/sh/")
		
		-- Always load server files 
		table.insert(foldersToLoad, "remixlua/sv/")
		
		for _, folder in ipairs(foldersToLoad) do
			local files, _ = file.Find(folder .. "*.lua", "LUA")
			
			if files then
				DebugPrint("Found " .. #files .. " files in " .. folder)
				
				for _, fileName in ipairs(files) do
					local filePath = folder .. fileName
					local success, err = pcall(include, filePath)
					
					if not success then
						-- Always visible: a feature that failed to load is otherwise silently missing.
						ErrorNoHalt("[gmRTX-SV] Failed to load sub-addon " .. filePath .. ": " .. tostring(err) .. "\n")
					else
						DebugPrint("Successfully loaded sub-addon: " .. filePath)
					end
				end
			else
				DebugPrint("No files found in " .. folder)
			end
		end
	end

	-- Load sub-addons immediately when server starts
	print("[gmRTX] - Initialising Server") 
	LoadServerSubAddons()

	function RTXLoadServer( ply )  
		-- This still runs when players spawn for any per-player initialization
		DebugPrint("Player " .. tostring(ply) .. " spawned")
	end 
	hook.Add( "PlayerInitialSpawn", "RTXReadyServer", RTXLoadServer)  

end

if SERVER then
    -- The light's and the sky editor's limits, and the light's spawn policy, live with the entities
    -- (remix_rt_light/shared.lua and init.lua, remix_sky_editor/shared.lua and init.lua): the tools, dupes
    -- and every client's light and sky use the same ones (review findings 13, 14 and 22).
    local RT_LIGHT_SPAWN_COOLDOWN = 0.25

    -- The client only asks for a light; the server traces from the player's eyes and
    -- applies the spawn menu's policy (permissions, sbox_maxsents, creator, undo, cleanup).
    util.AddNetworkString("remix_spawn_rt_light")
    net.Receive("remix_spawn_rt_light", function(len, ply)
        if not IsValid(ply) then return end
        if (ply.RemixNextRTLightSpawn or 0) > CurTime() then return end
        ply.RemixNextRTLightSpawn = CurTime() + RT_LIGHT_SPAWN_COOLDOWN

        if isfunction(Spawn_SENT) then
            Spawn_SENT(ply, "remix_rt_light")
            return
        end

        -- Gamemodes without sandbox's spawn policy: admins only, and the light is theirs as a tool's light
        -- is (RemixRTLight: the limit where the gamemode has one, creator, owner and cleanup).
        if not ply:IsAdmin() or not RemixRTLight or not RemixRTLight.CanSpawn(ply) then return end
        local start = ply:EyePos()
        local tr = util.TraceLine({ start = start, endpos = start + ply:GetAimVector() * 4096, filter = ply })
        local stored = scripted_ents.GetStored("remix_rt_light")
        local spawnFunction = scripted_ents.GetMember("remix_rt_light", "SpawnFunction")
        if not tr.Hit or not stored or not spawnFunction then return end

        local ent = spawnFunction(stored.t, ply, tr, "remix_rt_light")
        if not IsValid(ent) then return end
        RemixRTLight.Claim(ply, ent)
        undo.Create("SENT")
            undo.SetPlayer(ply)
            undo.AddEntity(ent)
        undo.Finish("Remix RT Light")
    end)

    util.AddNetworkString("remix_rt_light_apply")
    net.Receive("remix_rt_light_apply", function(len, ply)
        if not IsValid(ply) or not ply:IsAdmin() then return end
        local ent = net.ReadEntity()
        if not IsValid(ent) or ent:GetClass() ~= "remix_rt_light" then return end
        local t = net.ReadTable()
        if not istable(t) or not RemixRTLight then return end

        -- The editor's settings, each within the light's limits; the editor changes the settings it
        -- always could (RemixRTLight.EDITOR_KEYS).
        RemixRTLight.Apply(ent, t, RemixRTLight.EDITOR_KEYS)
    end)

    -- Sky Editor entity net receiver
    util.AddNetworkString("remix_sky_editor_apply")
    net.Receive("remix_sky_editor_apply", function(len, ply)
        if not IsValid(ply) or not ply:IsAdmin() then return end
        local ent = net.ReadEntity()
        if not IsValid(ent) or ent:GetClass() ~= "remix_sky_editor" then return end
        local t = net.ReadTable()
        if not istable(t) or not RemixSkyEditor then return end

        -- Each value within the sky's limits.
        RemixSkyEditor.Apply(ent, t)
    end)
end