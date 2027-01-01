-- What kind of water each body of water of the map is: a pool (any basin that people built), a lake, a river or the sea.
--
-- A map says nothing of it, but it shows it: what stands round the water and lies under it, whether the sky is over it, how large and
-- how long it is, and what its materials are called. Once a map has started, some traces a body answer that, spread over frames;
-- after that nothing runs. The renderer is told which bodies lie still (rtx.gmod.water.kinds): a pool is flat whatever waves the
-- player chose and keeps no foam, and under a roof no wind blows. Where the signs do not agree it is a pool: a lake
-- without foam is harmless, foam in a pool is wrong (ADR 0713).
--
-- A map's profile may name kinds (hook RTXWater_MapProfile): kinds = "pool" for all of its water, or a list of { x, y, z, "lake" }.
-- The player may correct each body on the page; that is kept for the map in data/rtx_water/kinds/.

local W = RTXWater
local K = W.Kinds or {}
W.Kinds = K

K.ORDER = { "pool", "lake", "river", "sea" }
local function NN(text) return text end
K.LABELS = { pool = NN("Pool"), lake = NN("Lake"), river = NN("River"), sea = NN("Sea") }
K.OPTION = "rtx.gmod.water.kinds"
K.BODIES = 96        -- bodies looked at closely, the largest first; a smaller one is a pool
K.FRAME = 0.001      -- s of a frame for the work after a map's start
local CALM, ROOF = 1, 2
local FOLDER = "rtx_water/kinds"

local floor, ceil, sqrt, max, min, abs = math.floor, math.ceil, math.sqrt, math.max, math.min, math.abs
local function set(words) local s = {} for w in words:gmatch("%S+") do s[w] = true end return s end

---------------------------------------------------------------- which faces are one body

local function find(parent, i)
	while parent[i] ~= i do
		parent[i] = parent[parent[i]]
		i = parent[i]
	end
	return i
end

-- The faces of a plane that touch each other are one body: beside every edge lies another face, or a shore.
-- rest() is called now and then. Returns the bodies: { z, polys, area, perimeter, bounds, shore = { { x, y, nx, ny, length }, ... } }.
function K.Bodies(plane, rest)
	local S, polys = W.Surface, plane.polys
	local parent, cells, shores = {}, {}, {}
	for i, poly in ipairs(polys) do
		parent[i] = i
		cells[poly] = i
	end
	for i, poly in ipairs(polys) do
		local n = #poly
		for k = 1, n, 2 do
			local j = k + 2 > n and 1 or k + 2
			local ax, ay = poly[k], poly[k + 1]
			local ex, ey = poly[j] - ax, poly[j + 1] - ay
			local length = sqrt(ex * ex + ey * ey)
			if length > 0.5 then
				local nx, ny, parts = ey / length, -ex / length, min(max(ceil(length / 96), 2), 24)
				for p = 1, parts do
					local t = (p - 0.5) / parts
					local x, y = ax + ex * t, ay + ey * t
					local other = S.FaceAt(plane, x + nx, y + ny, poly)
					if other then
						local a, b = find(parent, i), find(parent, cells[other])
						if a ~= b then parent[a] = b end
					else
						shores[#shores + 1] = { x, y, nx, ny, length / parts, i }
					end
				end
			end
		end
		if rest then rest() end
	end
	local bodies, list = {}, {}
	for i, poly in ipairs(polys) do
		local root = find(parent, i)
		local b = bodies[root]
		if not b then
			b = { z = plane.z, polys = {}, names = {}, area = 0, perimeter = 0, bounds = { math.huge, math.huge, -math.huge, -math.huge }, shore = {} }
			bodies[root] = b
			list[#list + 1] = b
		end
		b.polys[#b.polys + 1] = poly
		local name = plane.named and plane.named[poly]
		if name and not b.names[name] then
			b.names[name] = true
			b.names[#b.names + 1] = name
		end
		b.area = b.area + S.area(poly)
		for k = 1, #poly, 2 do
			b.bounds[1], b.bounds[3] = min(b.bounds[1], poly[k]), max(b.bounds[3], poly[k])
			b.bounds[2], b.bounds[4] = min(b.bounds[2], poly[k + 1]), max(b.bounds[4], poly[k + 1])
		end
	end
	for _, s in ipairs(shores) do
		local b = bodies[find(parent, s[6])]
		b.shore[#b.shore + 1] = s
		b.perimeter = b.perimeter + s[5]
	end
	for _, b in ipairs(list) do
		table.sort(b.polys, function(p, q) return S.area(p) > S.area(q) end)
		local big, x, y = b.polys[1], 0, 0
		for k = 1, #big, 2 do x, y = x + big[k], y + big[k + 1] end
		b.x, b.y = x / (#big / 2), y / (#big / 2)
	end
	return list
end

---------------------------------------------------------------- what is round it

-- What a surface is made of, by what its material is called and by how the game says it sounds. The words may be parts of longer ones
-- (swimmingpooltiles, concretefloor); a wall or a floor says less than what it is of.
local GROWN = { "rock", "cliff", "boulder", "sand", "dirt", "grass", "mud", "gravel", "soil", "terrain", "seabed", "seafloor", "riverbed", "pebble", "coral", "snow", "moss", "nature/" }
local BUILT = { "tile", "pool", "concrete", "crete", "marble", "brick", "ceramic", "mosaic", "plaster", "stucco", "cement", "granite", "metal", "steel", "wood", "glass", "carpet", "plastic", "asphalt", "panel" }
local SAID = { crete = "concrete", ["nature/"] = "nature" }
local BUILT_PARTS = { "wall", "floor", "ceiling", "trim" }
local GROWN_PROPS = set("dirt mud sand quicksand grass gravel rock boulder snow ice mudslipperyslide foliage antlionsand")
local BUILT_PROPS = set("tile ceramic concrete concrete_block brick plaster metal metal_box metalpanel metalgrate metalvent solidmetal metalvehicle glass porcelain wood wood_panel wood_plank wood_solid wood_crate wood_box wood_furniture carpet rubber plastic cardboard asphalt pottery")

-- A material's name without the folder that a map's compiler puts before it.
local function plainName(name) return (string.lower(name or ""):gsub("\\", "/"):gsub("^maps/[^/]+/", "")) end

function K.Words(name)
	local words = {}
	for w in plainName(name):gmatch("%a+") do words[#words + 1] = w end
	return words
end

local function part(name, parts)
	for _, p in ipairs(parts) do if name:find(p, 1, true) then return p end end
end

-- "grown", "built", or nil for what says nothing (tool textures, the sky), and the word that said it.
function K.Matter(tr)
	local name = plainName(tr.HitTexture)
	if not tr.Hit or tr.HitSky or name == "" or name:find("^tools/") or name:find("^%*%*[es]") then return nil end
	if name:find("displacement", 1, true) then return "grown", "terrain" end
	local prop = tr.SurfaceProps and util.GetSurfacePropName(tr.SurfaceProps) or ""
	local grown, built = part(name, GROWN), part(name, BUILT)
	if grown and not built then return "grown", SAID[grown] or grown end
	if built and not grown then return "built", SAID[built] or built end
	if GROWN_PROPS[prop] then return "grown", prop end
	if BUILT_PROPS[prop] then return "built", prop end
	local side = part(name, BUILT_PARTS)
	if side then return "built", side end
	-- (a picture of nothing is no wall)
	if name:find("sky", 1, true) or name:find("black", 1, true) or name:find("water", 1, true) then return nil end
	local n = tr.HitNormal
	if n and max(abs(n.x), abs(n.y), abs(n.z)) > 0.999 then return "built", "straight faces" end
	return nil
end

local function trace(x, y, z, x2, y2, z2)
	return util.TraceLine({ start = Vector(x, y, z), endpos = Vector(x2, y2, z2), mask = MASK_SOLID_BRUSHONLY })
end

local function count(t, what, word)
	if not what then return end
	t[what] = (t[what] or 0) + 1
	if word then t.words[word] = (t.words[word] or 0) + 1 end
end

-- Some traces from places on the water and on its edge. Returns what they found.
function K.Look(b, rest)
	local f = { area = b.area, perimeter = b.perimeter, floor = { words = {} }, shore = { words = {} }, sky = 0, roofs = 0, depths = {}, level = 0, walls = 0, slopes = 0, edges = 0, lost = 0 }
	local places = {}
	for _, share in ipairs({ 0, 0.55, 0.85 }) do
		for i = 1, min(#b.polys, 6) do
			local poly = b.polys[i]
			local x, y, n = 0, 0, #poly / 2
			for k = 1, #poly, 2 do x, y = x + poly[k] / n, y + poly[k + 1] / n end
			if share == 0 then
				places[#places + 1] = { x, y }
			else
				for k = 1, #poly, 2 * max(floor(n / 3), 1) do
					places[#places + 1] = { x + (poly[k] - x) * share, y + (poly[k + 1] - y) * share }
				end
			end
		end
	end
	for i = 1, min(#places, 14) do
		local x, y = places[i][1], places[i][2]
		local up = trace(x, y, b.z + 2, x, y, b.z + 16000)
		if up.HitSky or not up.Hit then f.sky = f.sky + 1 elseif not up.StartSolid then f.roofs = f.roofs + 1 end
		local down = trace(x, y, b.z - 1, x, y, b.z - 8000)
		if not down.StartSolid then
			if down.Hit then f.depths[#f.depths + 1] = b.z - down.HitPos.z end
			if down.Hit and down.HitNormal.z > 0.995 then f.level = f.level + 1 end
			local what, word = K.Matter(down)
			count(f.floor, what, word)
		end
		if rest then rest() end
	end
	-- (the shore's pieces lie in the order of the faces: every so-many-th unit of it)
	local step, at, next_ = max(b.perimeter / 20, 1), 0, 0
	for _, s in ipairs(b.shore) do
		at = at + s[5]
		if at >= next_ then
			next_ = at + step
			local x, y, nx, ny = s[1], s[2], s[3], s[4]
			f.edges = f.edges + 1
			-- under water towards the shore, over the water in the same direction, and down onto what lies beside it
			local wall = trace(x - nx * 8, y - ny * 8, b.z - 7, x + nx * 40, y + ny * 40, b.z - 7)
			local over = trace(x - nx * 8, y - ny * 8, b.z + 6, x + nx * 40, y + ny * 40, b.z + 6)
			if wall.StartSolid then
				f.slopes = f.slopes + 1
			elseif wall.Hit then
				if abs(wall.HitNormal.z) < 0.35 and wall.HitTexture and not wall.HitTexture:find("displacement", 1, true) then f.walls = f.walls + 1 else f.slopes = f.slopes + 1 end
				count(f.shore, K.Matter(wall))
			end
			if over.Hit and not over.StartSolid then
				count(f.shore, K.Matter(over))
			elseif not over.Hit then
				local bank = trace(x + nx * 24, y + ny * 24, b.z + 48, x + nx * 24, y + ny * 24, b.z - 40)
				if bank.Hit and not bank.StartSolid then count(f.shore, K.Matter(bank)) elseif not wall.Hit then f.lost = f.lost + 1 end
			end
			if rest then rest() end
		end
	end
	return f
end

---------------------------------------------------------------- the judgement

local POOL_WORDS = { "pool", "swim", "fountain", "bath", "jacuzzi", "aquarium", "fishtank", "sewer", "sewage" }
-- (the game's own waters are called canals and coast, and are in every pool)
local OPEN_WORDS = set("ocean sea lake pond river creek stream swamp bay lagoon")
local SEA_WORDS = set("ocean sea coast lagoon bay")

local function common(words)
	local best, most = nil, 0
	for w, n in pairs(words) do if n > most or (n == most and best and w < best) then best, most = w, n end end
	return best
end

-- How much of what is known is grown, 0 to 1, or nil when nothing is.
local function grownShare(t)
	local all = (t.grown or 0) + (t.built or 0)
	return all > 0 and (t.grown or 0) / all or nil, all
end

-- facts: K.Look's, and names: those of the water's own materials. Returns the kind, whether it has a roof, the reasons and what spoke for a pool
-- and for open water.
function K.Judge(f, names)
	local pool, open, why = 0, 0, {}
	local function say(p, o, text) pool, open = pool + p, open + o why[#why + 1] = text end
	local ground, shore = grownShare(f.floor), grownShare(f.shore)
	if ground then say(2 * (1 - ground), 2.5 * ground, (ground >= 0.5 and "ground of " or "floor of ") .. (common(f.floor.words) or "?")) end
	local steep = f.edges > 0 and f.walls / f.edges or 0
	if shore then say((1 - shore) * (0.5 + 1.5 * steep), 2.5 * shore, (shore >= 0.5 and "shore of " or "walls of ") .. (common(f.shore.words) or "?")) end
	if #f.depths >= 3 and f.level >= 0.75 * #f.depths and steep >= 0.75 then say(1, 0, "level floor between upright walls") end
	local seen = f.sky + f.roofs
	local roof = seen > 0 and f.roofs >= 0.75 * seen
	if roof then say(1.5, 0, "under a roof") end
	-- (52.5 units are a metre: a pool for competitions has 3.4 million square units)
	local a = f.area
	if a < 1.5e6 then say(1, 0, "small") elseif a > 2e7 then say(0, roof and 1 or 4, "very large") elseif a > 8e6 then say(0, roof and 0.5 or 3, "larger than any pool") end
	local width, ratio = 2 * a / max(f.perimeter, 1), f.perimeter ^ 2 / (4 * max(a, 1))
	local long = ratio > 12 and f.perimeter > 6000
	if long and not roof then say(0, 2.5, "long and narrow") end
	local endless = f.edges > 0 and f.lost >= 0.4 * f.edges and a > 4e6
	if endless then say(0, 1.5, "no shore in sight") end
	local said, own, sea
	for _, name in ipairs(names or {}) do
		said = said or part(plainName(name), POOL_WORDS)
		for _, w in ipairs(K.Words(name)) do
			own, sea = own or (OPEN_WORDS[w] and w), sea or SEA_WORDS[w] == true
		end
	end
	if said then say(1.5, 0, "its material says " .. said) elseif own then say(0, 1.5, "its material says " .. own) end
	-- Size alone makes no lake: something has to have grown there, or its name says so, or it has neither floor nor end.
	local built = (f.floor.built or 0) + (f.shore.built or 0) > 0
	local may = (ground or 0) >= 0.5 or (shore or 0) >= 0.5 or (own and not said) or (endless and a > 2e7 and not built and not said)
	if not may or open < pool + 1.5 then return "pool", roof, why, pool, open end
	if a > 6.4e7 or (a > 8e6 and (sea or endless)) then return "sea", roof, why, pool, open end
	if long and width < 2200 then return "river", roof, why, pool, open end
	return "lake", roof, why, pool, open
end

---------------------------------------------------------------- the map

-- The origin of the map's sky_camera, or nil. Water that it sees from near by is part of the 3D skybox.
local function skyCamera()
	local f = file.Open("maps/" .. game.GetMap() .. ".bsp", "rb", "GAME")
	if not f then return nil end
	local text
	if f:Read(4) == "VBSP" then
		f:Skip(4)
		local offset, length = f:ReadLong(), f:ReadLong()
		if offset and length and length > 0 and length < 32 * 1024 * 1024 then
			f:Seek(offset)
			text = f:Read(length)
			-- Valve's header of a compressed lump: "LZMA", the size, the packed size, five bytes of properties
			if text and text:sub(1, 4) == "LZMA" then text = util.Decompress(text:sub(13, 17) .. text:sub(5, 8) .. "\0\0\0\0" .. text:sub(18)) end
		end
	end
	f:Close()
	local at = text and text:find('"sky_camera"', 1, true)
	if not at then return nil end
	local from = at
	while from > 1 and text:byte(from) ~= 123 do from = from - 1 end
	local x, y, z = text:sub(from, (text:find("}", at, true) or at)):match('"origin"%s+"([%-%d%.e]+) ([%-%d%.e]+) ([%-%d%.e]+)"')
	return x and Vector(tonumber(x), tonumber(y), tonumber(z))
end

local function inSkybox(b, camera)
	if not camera then return false end
	for _, p in ipairs({ { b.x, b.y }, { b.bounds[1] + 8, b.bounds[2] + 8 }, { b.bounds[3] - 8, b.bounds[4] - 8 } }) do
		local dx, dy, dz = p[1] - camera.x, p[2] - camera.y, b.z + 4 - camera.z
		if dx * dx + dy * dy + dz * dz < 6000 * 6000 then
			local t = trace(camera.x, camera.y, camera.z, p[1], p[2], b.z + 4)
			if not t.Hit and not t.StartSolid then return true end
		end
	end
	return false
end

-- The body whose water lies at a place, or nil.
function K.At(x, y, z)
	for _, b in ipairs(K.bodies or {}) do
		local q = b.bounds
		if abs(b.z - z) < 2 and x >= q[1] and x <= q[3] and y >= q[2] and y <= q[4] then
			for _, poly in ipairs(b.polys) do if W.Surface.inside(poly, x, y) then return b end end
		end
	end
end

-- The body in the middle of the view, or nil. Only while the game draws does it say where the view is.
local function lookAt()
	if not K.bodies or not W.running then return nil end
	local eye, hit = EyePos(), W.Surface.RayHit(EyePos(), EyeAngles():Forward(), 8000)
	if not hit then return nil end
	local wall = trace(eye.x, eye.y, eye.z, hit.x, hit.y, hit.plane.z)
	if wall.Hit and wall.HitPos:DistToSqr(Vector(hit.x, hit.y, hit.plane.z)) > 16 then return nil end
	return K.At(hit.x, hit.y, hit.plane.z)
end

-- The page asks from a timer which water the player looks at: K.seen is that of the picture after the last question.
function K.Ask()
	hook.Add("PreDrawTranslucentRenderables", "RTXWater_Kinds", function(depth, sky)
		-- (Source draws the mirrors of its water into targets of their own first)
		if depth or sky or (W.source and render.GetRenderTarget()) then return end
		hook.Remove("PreDrawTranslucentRenderables", "RTXWater_Kinds")
		K.seen = lookAt()
	end)
end

local function ownFile() return FOLDER .. "/" .. string.lower(game.GetMap()) .. ".json" end

-- What a body is: the player's word, then the map's, then what it looks like.
function K.Of(b) return b.chosen or b.named or b.kind end

-- A roof prevents wind, but only a protected pool ignores the chosen wave pattern.
function K.Still(b)
	return K.Of(b) == "pool" and (not W.cv.poolsCalm or W.cv.poolsCalm:GetBool())
end

-- Tells the renderer which bodies lie still, and which have a roof.
function K.Tell()
	-- (what cannot be told now waits: W.Refresh tells it when RTX draws the picture again)
	if not K.bodies or not W.running or W.source then K.told = nil return end
	local changed, places = false, {}
	for _, b in ipairs(K.bodies) do
		local still = K.Still(b)
		if b.still ~= still then b.still, changed = still, true end
		local flags = (still and CALM or 0) + (b.roof and ROOF or 0)
		if flags > 0 and #places < 500 then
			local q = b.bounds
			places[#places + 1] = string.format("%d %.0f %.0f %.2f %.0f %.0f %.0f %.0f", flags, b.x, b.y, b.z, floor(q[1]), floor(q[2]), ceil(q[3]), ceil(q[4]))
		end
	end
	K.told = W.SetOption(K.OPTION, #places > 0 and table.concat(places, ";") or "none")
	if changed then hook.Run("RTXWater_PoolRulesChanged", K.bodies) end
end

-- The player's word for a body: one of K.ORDER, or nil for what it looks like.
function K.Choose(b, kind)
	b.chosen = K.LABELS[kind] and kind or nil
	local own = {}
	for _, c in ipairs(K.bodies or {}) do
		if c.chosen then own[#own + 1] = { floor(c.x + 0.5), floor(c.y + 0.5), floor(c.z + 0.5), c.chosen } end
	end
	if #own > 0 then
		file.CreateDir(FOLDER)
		file.Write(ownFile(), util.TableToJSON(own))
	else
		file.Delete(ownFile())
	end
	K.Tell()
end

-- How many of each kind the map has, in K.ORDER.
function K.Count()
	local n = {}
	for _, b in ipairs(K.bodies or {}) do n[K.Of(b)] = (n[K.Of(b)] or 0) + 1 end
	return n
end

local function work()
	local since = SysTime()
	local function rest()
		if SysTime() - since > K.FRAME then
			coroutine.yield()
			since = SysTime()
		end
	end
	local bodies, camera = {}, skyCamera()
	for _, plane in ipairs(W.Surface.planes) do
		for _, b in ipairs(K.Bodies(plane, rest)) do
			if b.area > 64 and not inSkybox(b, camera) then bodies[#bodies + 1] = b end
		end
	end
	table.sort(bodies, function(p, q) return p.area > q.area end)
	for i, b in ipairs(bodies) do
		if i <= K.BODIES then
			b.kind, b.roof, b.why, b.pool, b.open = K.Judge(K.Look(b, rest), b.names)
		else
			b.kind, b.why = "pool", { "one of many small ones" }
		end
		b.shore = nil
	end
	-- what the map's author says, and then the player
	local named = W.profile and W.profile.kinds
	if K.LABELS[named] then for _, b in ipairs(bodies) do b.named = named end named = nil end
	K.bodies = bodies
	for field, list in pairs({ named = istable(named) and named or {}, chosen = util.JSONToTable(file.Read(ownFile(), "DATA") or "") or {} }) do
		for _, e in ipairs(list) do
			local b = istable(e) and K.LABELS[e[4]] and K.At(tonumber(e[1]) or 0, tonumber(e[2]) or 0, tonumber(e[3]) or 0)
			if b then b[field] = e[4] end
		end
	end
	K.Tell()
	hook.Run("RTXWater_KindsFound", bodies)
end

-- Looks at the map's water, a little in each frame.
function K.Start()
	K.bodies, K.told, K.seen = nil, nil, nil
	W.SetOption(K.OPTION, "none")
	local thread = coroutine.create(work)
	hook.Add("Think", "RTXWater_Kinds", function()
		local ok, why = coroutine.resume(thread)
		if not ok then ErrorNoHalt("[RTXWater] kinds of water: " .. tostring(why) .. "\n") end
		if not ok or coroutine.status(thread) == "dead" then hook.Remove("Think", "RTXWater_Kinds") end
	end)
end

function K.Stop()
	hook.Remove("Think", "RTXWater_Kinds")
	hook.Remove("PreDrawTranslucentRenderables", "RTXWater_Kinds")
	K.bodies, K.seen = nil, nil
end

-- Lines for rtx_water_status.
function K.Lines()
	local lines = {}
	for i, b in ipairs(K.bodies or {}) do
		if i > 24 then
			lines[#lines + 1] = string.format("... and %d smaller ones", #K.bodies - 24)
			break
		end
		lines[#lines + 1] = string.format("%s%s at %.0f %.0f %.0f, %.0f m2%s: %s", K.Of(b), b.chosen and " (chosen)" or (b.named and " (by the map)" or ""), b.x, b.y, b.z,
			b.area / 2756, b.roof and ", under a roof" or "", table.concat(b.why or {}, ", "))
	end
	return lines
end

return K
