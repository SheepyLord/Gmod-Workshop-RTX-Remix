-- Localized by the native-loader companion when bundled; standalone use keeps the English.
local bundle_i18n = CLIENT and file.Exists("nativeloader/i18n.lua", "LUA")
    and include("nativeloader/i18n.lua") or nil
local NL = bundle_i18n and bundle_i18n.A or function(text) return text end
-- RTX Water, standing on the water: a character that you choose (right-click it with the context menu open), or
-- you yourself (the page's switch), stands, walks and dances on the surface as on a mirror. The soles are
-- a little in the water, so every step makes its ring.
--
-- Under the feet lies a plate nobody sees, just below the surface. It collides with the chosen one alone, lines
-- (shots, tools, looks) go through it, and it follows. It is there only while somebody stands on it; the server
-- does it, for whoever may use the context menu's properties on that entity.
--
-- Which pairs collide has to be answered the same way for as long as an entity lives, or the game's physics breaks: the hook
-- is there from the start and stays (it is asked only about entities that want to be asked), and a plate knows whose it is
-- before it wants to be.

local MODEL = "models/hunter/plates/plate2x2.mdl" -- in every Garry's Mod: 95 units square, 3 thick
local SUNK = 1.2           -- units of the soles in the water
local HALF_THICK = 1.5
local STEP = 14            -- units somebody goes before the plate follows

if CLIENT then
	-- you yourself: the page's switch, off at each start
	local walk = CreateClientConVar("rtx_water_walk", "0", false, false, "You stand and walk on the water (in your own game, or as an admin)", 0, 1)
	RTXWater.cv.walk = walk -- (the page's reset puts this back, too)
	local function ask()
		if util.NetworkStringToID("rtx_water_stand") == 0 then return end
		net.Start("rtx_water_stand")
		net.WriteBool(walk:GetBool())
		net.SendToServer()
	end
	cvars.AddChangeCallback("rtx_water_walk", ask, "RTXWater_Walk")
	-- (the switch may be on when another map begins)
	hook.Add("InitPostEntity", "RTXWater_Walk", function() if walk:GetBool() then ask() end end)
	-- Your own feet are predicted on this computer, so your own plate has to be known here (the server sends it to nobody
	-- else): it is there for you alone.
	local plates = {}
	hook.Add("ShouldCollide", "RTXWater_Stand", function(a, b)
		if plates[a] then return b == LocalPlayer() end
		if plates[b] then return a == LocalPlayer() end
	end)
	local function know(ent)
		if plates[ent] then return end
		plates[ent] = true
		ent:SetCustomCollisionCheck(true)
		ent:CollisionRulesChanged()
	end
	hook.Add("EntityNetworkedVarChanged", "RTXWater_Stand", function(ent, name, _, on) if name == "RTXWaterPlate" and on == true then know(ent) end end)
	hook.Add("NetworkEntityCreated", "RTXWater_Stand", function(ent) if ent:GetClass() == "prop_dynamic" and ent:GetNW2Bool("RTXWaterPlate", false) then know(ent) end end)
	hook.Add("EntityRemoved", "RTXWater_StandPlate", function(ent) plates[ent] = nil end)
end

local function mayStand(ent)
	return IsValid(ent) and (ent:IsNPC() or ent:IsNextBot() or ent:IsPlayer())
end

if SERVER then
	util.AddNetworkString("rtx_water_stand")
	local plates, count = {}, 0
	local wish = setmetatable({}, { __mode = "k" }) -- players whose switch is on: they stand again after a death or a clean-up
	-- (there from the start, and it stays: see above)
	hook.Add("ShouldCollide", "RTXWater_Stand", function(a, b)
		local who = a.RTXWaterStands
		if who then return who == b end
		who = b.RTXWaterStands
		if who then return who == a end
	end)
	local probe, found = { mask = bit.bor(CONTENTS_WATER, CONTENTS_SLIME) }, {}
	probe.output = found

	-- The water's height at somebody's feet, nil where there is none (or the ground stands out of it).
	local function waterAt(pos)
		probe.start, probe.endpos = pos + Vector(0, 0, 80), pos - Vector(0, 0, 160)
		if bit.band(util.PointContents(probe.start), probe.mask) ~= 0 then
			probe.start = pos + Vector(0, 0, 4000)
			if bit.band(util.PointContents(probe.start), probe.mask) ~= 0 then return end
		end
		util.TraceLine(probe)
		return found.Hit and not found.StartSolid and found.HitPos.z or nil
	end

	-- Only a walking player's own computer needs his plate: to everybody else it would be a block that nobody sees and their
	-- own feet are predicted against.
	local function onlyTo(p, who)
		for _, ply in ipairs(player.GetAll()) do
			if ply ~= who then p:SetPreventTransmit(ply, true) end
		end
	end

	local function away(who)
		local p = plates[who]
		if not p then return end
		plates[who], count = nil, count - 1
		if IsValid(p) then p:Remove() end
		if IsValid(who) then who:SetNW2Bool("RTXWaterOnWater", false) end
		if count <= 0 then hook.Remove("Tick", "RTXWater_Stand") end
	end

	local function follow()
		for who, p in pairs(plates) do
			if not IsValid(who) or not IsValid(p) or (who:IsPlayer() and not who:Alive()) then
				away(who)
			else
				local pos = who:GetPos()
				local at = p.at
				if not at or (pos.x - at.x) ^ 2 + (pos.y - at.y) ^ 2 > STEP * STEP or CurTime() > (p.look or 0) then
					p.look = CurTime() + 0.5
					if who:IsPlayer() then onlyTo(p, who) end -- (who joins later too)
					-- (who drives or flies through walls is not held)
					local free = who:IsPlayer() and (who:InVehicle() or who:GetMoveType() == MOVETYPE_NOCLIP)
					local z = not free and waterAt(pos) or nil
					p.at = pos
					-- (nobody is caught from below: only who is at the surface or over it stands on it)
					local on = z ~= nil and pos.z > z - 30
					if on then p:SetPos(Vector(pos.x, pos.y, z - SUNK - HALF_THICK)) end
					if on ~= p.on then
						p.on = on
						p:SetNotSolid(not on)
					end
					if on and pos.z < z - SUNK - 0.5 then who:SetPos(Vector(pos.x, pos.y, z - SUNK + 0.2)) end
				end
			end
		end
	end

	-- Lets somebody stand on the water, or no more.
	function RTXWaterStand(who, on)
		if not mayStand(who) then return false end
		if not on then
			away(who)
			return true
		end
		if IsValid(plates[who]) then return true end
		local p = ents.Create("prop_dynamic")
		if not IsValid(p) then return false end
		p:SetModel(MODEL)
		p:SetPos(who:GetPos() - Vector(0, 0, 40))
		p:SetKeyValue("solid", "6")
		-- (whose it is comes before everything that could touch it)
		p.RTXWaterStands, p.DoNotDuplicate = who, true
		p:Spawn()
		p:SetCustomCollisionCheck(true)
		p:CollisionRulesChanged()
		if who:IsPlayer() then
			-- (SetNoDraw would keep it from him, too)
			p:SetNW2Bool("RTXWaterPlate", true)
			p:SetRenderMode(RENDERMODE_NONE)
			onlyTo(p, who)
		else
			p:SetNoDraw(true)
		end
		p:DrawShadow(false)
		p:AddSolidFlags(FSOLID_CUSTOMRAYTEST)
		if count == 0 then hook.Add("Tick", "RTXWater_Stand", follow) end
		plates[who], count = p, count + 1
		who:SetNW2Bool("RTXWaterOnWater", true)
		return true
	end

	hook.Add("EntityRemoved", "RTXWater_Stand", function(ent) if plates[ent] then away(ent) end end)
	-- The Model Hotloader's active ragdoll (its hooks) asks before it takes a character out of the game's hands: the physics gun
	-- carries one who stands on the water as she stands. A hit or a push may still knock her off it; then she falls in, and no
	-- plate waits under her body.
	hook.Add("MMDHLActiveCanTake", "RTXWater_Stand", function(npc, why) if why == "gun" and plates[npc] then return false end end)
	hook.Add("MMDHLActiveTaken", "RTXWater_Stand", function(npc) if plates[npc] then away(npc) end end)
	hook.Add("PreCleanupMap", "RTXWater_Stand", function() for who in pairs(plates) do away(who) end end)
	local function again(ply) if wish[ply] then RTXWaterStand(ply, true) end end
	hook.Add("PostCleanupMap", "RTXWater_Stand", function() for ply in pairs(wish) do if IsValid(ply) and ply:Alive() then again(ply) end end end)
	hook.Add("PlayerSpawn", "RTXWater_Stand", function(ply) if wish[ply] then timer.Simple(0, function() if IsValid(ply) and ply:Alive() then again(ply) end end) end end)

	-- You yourself: in your own game, or as an admin (it is a way to cross water nobody else has).
	net.Receive("rtx_water_stand", function(_, ply)
		local on = net.ReadBool()
		if not IsValid(ply) or (on and not (game.SinglePlayer() or ply:IsListenServerHost() or ply:IsSuperAdmin())) then return end
		wish[ply] = on or nil
		RTXWaterStand(ply, on)
	end)
end

properties.Add("rtx_water_stand", {
	MenuLabel = NL("Stand on the water"),
	Order = 1501,
	MenuIcon = "icon16/water.png",
	Type = "toggle",
	Filter = function(_, ent, ply)
		-- (nothing to stand on, or a server that does not know it)
		if CLIENT and (util.NetworkStringToID("rtx_water_stand") == 0 or not (RTXWater and RTXWater.Surface and #RTXWater.Surface.planes > 0)) then return false end
		return mayStand(ent) and not ent:IsPlayer() and gamemode.Call("CanProperty", ply, "rtx_water_stand", ent) ~= false
	end,
	Checked = function(_, ent) return ent:GetNW2Bool("RTXWaterOnWater", false) end,
	Action = function(self, ent)
		self:MsgStart()
			net.WriteEntity(ent)
			net.WriteBool(not ent:GetNW2Bool("RTXWaterOnWater", false))
		self:MsgEnd()
	end,
	Receive = function(self, _, ply)
		local ent, on = net.ReadEntity(), net.ReadBool()
		if not properties.CanBeTargeted(ent, ply) or not self:Filter(ent, ply) then return end
		RTXWaterStand(ent, on)
	end,
})
