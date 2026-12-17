-- Native loader (ADR 0395): nothing of this add-on in a start where this machine's loader did not start RTX (an off switch such as -nonativeloader, a removed loader), as the companion's first autorun answers.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
--[[---------------------------------------------------------------------------
	Advanced Material Editor
	Autorun loader.

	Loads every file in lua/advmat/ in a deterministic order:
		sh_*  shared     (AddCSLuaFile + include on both realms)
		sv_*  serverside (include on server only)
		cl_*  clientside (AddCSLuaFile on server, include on client)

	Files inside a prefix group are loaded alphabetically, so numeric ordering
	prefixes (sh_00_..., sh_10_...) can be used when load order matters.
-----------------------------------------------------------------------------]]

AdvMat = AdvMat or {}
AdvMat.Version = "1.0.0"
AdvMat.LuaFolder = "advmat"

local PRIORITY = { sh_ = 1, sv_ = 2, cl_ = 3 }

local function LoadFolder( folder )
	local files = file.Find( folder .. "/*.lua", "LUA" )
	if not files then return end

	table.sort( files, function( a, b )
		local pa = PRIORITY[ string.sub( a, 1, 3 ) ] or 9
		local pb = PRIORITY[ string.sub( b, 1, 3 ) ] or 9
		if pa ~= pb then return pa < pb end
		return a < b
	end )

	for _, name in ipairs( files ) do
		local path   = folder .. "/" .. name
		local prefix = string.sub( name, 1, 3 )

		if prefix == "sv_" then
			if SERVER then include( path ) end
		elseif prefix == "cl_" then
			if SERVER then
				AddCSLuaFile( path )
			else
				include( path )
			end
		else
			AddCSLuaFile( path )
			include( path )
		end
	end
end

LoadFolder( AdvMat.LuaFolder )

-- The localisation's phrase files, which cl_05_i18n.lua includes itself (lua/advmat/i18n/): a server sends no client
-- Lua file over 64 KB compressed, so that file is cut into these (native loader, ADR 0417).
if SERVER then
	for _, name in ipairs( file.Find( AdvMat.LuaFolder .. "/i18n/*.lua", "LUA" ) or {} ) do
		AddCSLuaFile( AdvMat.LuaFolder .. "/i18n/" .. name )
	end
end
