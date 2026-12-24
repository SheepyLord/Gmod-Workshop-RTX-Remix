-- Draw only the toolgun's live screen in the HUD pass, after Remix's temporal reconstruction, as 2D.
-- Its original renderer still owns the texture; custom tool screens and Dynamic Toolgun Screen
-- keep updating it normally. No captured render-target hashes or persistent Remix categories.
-- R24: other live screens on the view model come from providers (NativeLoaderScreens.Register): the RTX fixes'
-- ARC9 patch gives its gun screen charms (kill counter, clock). The path-traced gun shows their render target too, lit
-- by the scene like any surface; this copy keeps the screen readable. ADR 0386: a provider names the camera its model
-- was drawn with (ARC9 draws its gun with a field of view of its own), so the copy lies on the gun's screen.
-- ADR 0206: nothing in a start where this machine's loader did not activate RTX (NativeLoaderRTXStart, set by
-- !!!!nativeloader_engine_guard.lua, which runs first).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
local enabled = CreateClientConVar("nativeloader_toolgun_screen", "1", true, false,
    "Draw the live toolgun screen after Remix upscaling to keep animated text readable")
local others = CreateClientConVar("nativeloader_weapon_screens", "1", true, false,
    "Draw other live screens on the view model (ARC9 gun screens) after Remix upscaling")
local drawing, failed = false, false
-- Two captures, used in turn: the one a frame fills and the one the HUD draws, which a capture that gives up leaves as
-- it is. Their tables are used again: with new ones a toolgun in hand made 90 KB of garbage in every frame.
local captured, spare = {parts = {}, count = 0, camera = {}}, {parts = {}, count = 0, camera = {}}
local cache = {}
-- Providers: function(player, weapon) returning a list of {model = <entity>, screen = function(material name) -> bool,
-- texture = function(material name) -> ITexture or nil}; the model must have been set up for this frame. An item may
-- also name the camera the model was drawn with this frame: origin (Vector), angles (Angle) and fov (the horizontal
-- field of view in degrees, as cam.Start3D takes it); what it leaves out is the frame's view, with the view model's
-- field of view.
-- A table already there is kept: the RTX fixes' ARC9 patch may have left its provider in it before this file ran.
NativeLoaderScreens = istable(NativeLoaderScreens) and NativeLoaderScreens or {}
NativeLoaderScreens.providers = istable(NativeLoaderScreens.providers) and NativeLoaderScreens.providers or {}
function NativeLoaderScreens.Register(id, provider)
    if isstring(id) and (provider == nil or isfunction(provider)) then NativeLoaderScreens.providers[id] = provider end
end
local stats = {captures = 0, draws = 0, fov = {}}
local white = "models/debug/debugwhite"
local screen = CreateMaterial("nativeloader_toolgun_screen", "UnlitGeneric", {
    ["$basetexture"] = white, ["$nocull"] = "1", ["$ignorez"] = "1",
})
-- A HUD material must not write depth. Without ignorez, an opaque first HUD draw still writes Z:
-- Remix classifies it as scene geometry instead of injecting RTX and rasterizing the HUD. Another
-- HUD element can hide that mistake by triggering injection first (R20-T's corner preview did).

local function screen_material(name)
    name = string.lower(name):gsub("%.vmt$", "")
    return name == "models/weapons/v_toolgun/screen"
end

local function same_groups(known, model)
    if model:GetNumBodyGroups() ~= known.count then return false end
    for index = 1, known.count do
        if model:GetBodygroup(index - 1) ~= known.groups[index] then return false end
    end
    return true
end

-- Each screen triangle is cut into SUBDIVISIONS^2 smaller ones so the texture follows the perspective closely. Only
-- their places on the screen change from frame to frame. The rest is made once: how much of each corner of the triangle
-- is in a small one's corner, its texture coordinates, and which corners make a small triangle, the same for every one.
local SUBDIVISIONS = 8
local TRIANGLES, GRIDS = {}, 32 -- so many of the screen's triangles, 64 small ones each, in one mesh at most
do
    local n, rows, count = SUBDIVISIONS, {}, 0
    for i = 0, n do
        rows[i] = {}
        for j = 0, n - i do
            count = count + 1
            rows[i][j] = count
        end
    end
    local at = 0
    local function triangle(a, b, c)
        TRIANGLES[at + 1], TRIANGLES[at + 2], TRIANGLES[at + 3] = a, b, c
        at = at + 3
    end
    for i = 0, n - 1 do
        for j = 0, n - 1 - i do
            triangle(rows[i][j], rows[i + 1][j], rows[i][j + 1])
            if i + j + 2 <= n then triangle(rows[i + 1][j], rows[i + 1][j + 1], rows[i][j + 1]) end
        end
    end
end
local function make_grid(a, b, c)
    local n, at, grid = SUBDIVISIONS, 0, {x = {}, y = {}, u = {}, v = {}, r = {}, s = {}, t = {}}
    for i = 0, n do
        for j = 0, n - i do
            local s, t = i / n, j / n
            local r = 1 - s - t
            at = at + 1
            grid.x[at], grid.y[at], grid.r[at], grid.s[at], grid.t[at] = 0, 0, r, s, t
            grid.u[at], grid.v[at] = a.u * r + b.u * s + c.u * t, a.v * r + b.v * s + c.v * t
        end
    end
    return grid
end

-- The screen meshes of a model, by its path, skin and bodygroups and the screen test (the toolgun's and a provider's
-- can differ for one model); a few models at most: the cache is bounded. A provider's failing test finds no screen.
local function template(model, is_screen)
    local path, skin = model:GetModel(), model:GetSkin()
    for index = 1, #cache do
        local known = cache[index]
        if known.path == path and known.skin == skin and known.is_screen == is_screen and same_groups(known, model) then
            return known
        end
    end
    if #cache >= 16 then cache = {} end
    local cached = {path = path, skin = skin, is_screen = is_screen, groups = {}, count = model:GetNumBodyGroups(),
        screens = {}, poses = {}}
    for index = 1, cached.count do cached.groups[index] = model:GetBodygroup(index - 1) end
    cache[#cache + 1] = cached
    local meshes, bind = util.GetModelMeshes(path, 0, table.concat(cached.groups, ""), skin)
    if not meshes or not bind then return cached end
    cached.bind = bind
    for _, part in ipairs(meshes) do
        local ok, match = pcall(is_screen, part.material)
        if ok and match then
            -- Plain numbers: every vertex is posed in every frame.
            local vertices, grids = {}, {}
            for index, vertex in ipairs(part.triangles) do
                local weights = {}
                for _, weight in ipairs(vertex.weights or {}) do
                    weights[#weights + 1], weights[#weights + 2] = weight.bone, weight.weight
                end
                vertices[index] = {x = vertex.pos.x, y = vertex.pos.y, z = vertex.pos.z, weights = weights}
            end
            for first = 1, #part.triangles - 2, 3 do
                grids[#grids + 1] = make_grid(part.triangles[first], part.triangles[first + 1], part.triangles[first + 2])
            end
            cached.screens[#cached.screens + 1] = {name = part.material, vertices = vertices, grids = grids}
        end
    end
    return cached
end

-- A provider's texture, or nil when its callback fails or gives no usable texture: one provider's mistake never
-- turns the toolgun's screen off.
local function is_error(texture) return texture:IsError() end
local function usable_texture(texture_of, name)
    local ok, texture = pcall(texture_of, name)
    if not ok or texture == nil then return nil end
    local checked, bad = pcall(is_error, texture)
    if checked and bad == false then return texture end
    return nil
end

local function base_texture(name)
    return Material(name):GetTexture("$basetexture")
end

-- A bone's pose in this capture as the twelve numbers that move a vertex, in a table of the model's that is used again;
-- nil when the bone has none.
local capturing = 0
local function pose_of(data, model, bone)
    local known = data.poses[bone]
    if not known then
        known = {}
        data.poses[bone] = known
    end
    if known.capture ~= capturing then
        known.capture = capturing
        local pose, rest = model:GetBoneMatrix(bone), data.bind[bone]
        known.set = pose ~= nil and rest ~= nil
        if known.set then
            known[1], known[2], known[3], known[4], known[5], known[6], known[7], known[8], known[9], known[10],
                known[11], known[12] = (pose * rest.matrix):Unpack()
        end
    end
    return known.set and known or nil
end

-- Adds a model's screens, posed for this frame, to a capture with the camera they are projected with; false when a
-- vertex has no bone pose.
local function capture_model(into, model, is_screen, texture_of, camera)
    local data = template(model, is_screen)
    if #data.screens == 0 then return true end
    capturing = capturing + 1
    for _, shape in ipairs(data.screens) do
        local texture = usable_texture(texture_of, shape.name)
        if texture then
            local part = into.parts[into.count + 1]
            if not part then
                part = {x = {}, y = {}, z = {}}
                into.parts[into.count + 1] = part
            end
            local vertices = shape.vertices
            for index = 1, #vertices do
                local vertex = vertices[index]
                local px, py, pz, weights = vertex.x, vertex.y, vertex.z, vertex.weights
                local x, y, z, total = 0, 0, 0, 0
                for at = 1, #weights, 2 do
                    local pose, share = pose_of(data, model, weights[at]), weights[at + 1]
                    if pose then
                        x = x + (pose[1] * px + pose[2] * py + pose[3] * pz + pose[4]) * share
                        y = y + (pose[5] * px + pose[6] * py + pose[7] * pz + pose[8]) * share
                        z = z + (pose[9] * px + pose[10] * py + pose[11] * pz + pose[12]) * share
                        total = total + share
                    end
                end
                if total == 0 then return false end
                part.x[index], part.y[index], part.z[index] = x / total, y / total, z / total
            end
            part.texture, part.shape, part.camera, part.vertices = texture, shape, camera, #vertices
            into.count = into.count + 1
        end
    end
    return true
end

-- The camera a screen's model was drawn with: the frame's view with the view model's field of view, or what its
-- provider names instead. A weapon base may draw its view model inside a camera of its own. ARC9 does, with a field of
-- view that does not follow an aimed sight's zoom, while the engine's view model field of view does (Source takes the
-- world's zoom off it): projected with the view's, its screen landed beside the gun's own while aiming.
-- `camera` is a table to fill instead of a new one.
local function camera_of(item, view, camera)
    camera = camera or {}
    local fov = item and item.fov
    if type(fov) ~= "number" or not (fov > 0 and fov < 180) then fov = view.fovviewmodel or view.fov end
    camera.origin = item and isvector(item.origin) and item.origin or view.origin
    camera.angles = item and isangle(item.angles) and item.angles or view.angles
    camera.fov = fov
    return camera
end

local function capture(model, player, weapon)
    if drawing or failed or not istable(RemixConfig) then return end
    if render.GetRenderTarget() ~= nil or not IsValid(model) or not IsValid(weapon) then return end
    if player ~= LocalPlayer() or not player:Alive() or player:ShouldDrawLocalPlayer() or model:GetColor().a == 0 then return end
    local toolgun = enabled:GetBool() and weapon:GetClass() == "gmod_tool"
    local provided = nil
    if others:GetBool() then
        for _, provider in pairs(NativeLoaderScreens.providers) do
            local ok, list = pcall(provider, player, weapon)
            if ok and istable(list) then
                for _, item in ipairs(list) do
                    provided = provided or {}
                    provided[#provided + 1] = item
                end
            end
        end
    end
    if not toolgun and not provided then return end
    local view = render.GetViewSetup(true)
    if VIEW_MAIN and view.viewid and view.viewid ~= VIEW_MAIN then return end
    local into = spare
    into.count, into.frame = 0, nil
    if toolgun and not capture_model(into, model, screen_material, base_texture, camera_of(nil, view, into.camera)) then return end
    for _, item in ipairs(provided or {}) do
        if istable(item) and IsValid(item.model) and isfunction(item.screen) and isfunction(item.texture) then
            capture_model(into, item.model, item.screen, item.texture, camera_of(item, view))
        end
    end
    if into.count > 0 then
        stats.captures = stats.captures + 1
        stats.texture = into.parts[1].texture:GetName()
        stats.triangles = into.parts[1].vertices / 3
        stats.screens = into.count
        local fovs = stats.fov
        for index = 1, into.count do fovs[index] = math.floor(into.parts[index].camera.fov * 100 + 0.5) / 100 end
        for index = into.count + 1, #fovs do fovs[index] = nil end
        into.frame, into.model = FrameNumber(), model
        captured, spare = into, captured
    end
end

hook.Add("PostDrawViewModel", "nativeloader_toolgun_screen", function(model, player, weapon)
    local ok, err = xpcall(capture, debug.traceback, model, player, weapon)
    if not ok then
        failed = true
        captured.frame = nil
        stats.error = tostring(err)
        ErrorNoHalt("[nativeloader] Toolgun capture disabled: " .. tostring(err) .. "\n")
    end
end)

-- The screen is drawn as screen-space triangles, projected here with the camera its model was drawn
-- with: Remix rasterizes 2D HUD draws after its upscaling, while any perspective draw, even one made in
-- HUDPaint into a render target, is taken into the path-traced scene (review R4: the earlier 3D redraw
-- never reached the screen, and scrolling text kept Remix's temporal smear).
-- Draws the grids from `first` to `last`, whose corners lie on the screen, as one mesh: the pixels of a draw for each small
-- triangle, in a fraction of its time.
local place, open = Vector(), false
local function draw_grids(grids, first, last)
    local position, colour, coordinate, advance = mesh.Position, mesh.Color, mesh.TexCoord, mesh.AdvanceVertex
    local count = #TRIANGLES
    mesh.Begin(MATERIAL_TRIANGLES, (last - first + 1) * count / 3)
    open = true
    for number = first, last do
        local grid = grids[number]
        local xs, ys, us, vs = grid.x, grid.y, grid.u, grid.v
        for at = 1, count do
            local corner = TRIANGLES[at]
            place:SetUnpacked(xs[corner], ys[corner], 0)
            position(place)
            colour(255, 255, 255, 255)
            coordinate(0, us[corner], vs[corner])
            advance()
        end
    end
    open = false
    mesh.End()
end

local function render_screen(data)
    local w, h = ScrW(), ScrH()
    local half_w, half_h, aspect = w * 0.5, h * 0.5, w / h
    for index = 1, data.count do
        local part = data.parts[index]
        local camera, xs, ys, zs = part.camera, part.x, part.y, part.z
        local origin, forward, right, up = camera.origin, camera.angles:Forward(), camera.angles:Right(), camera.angles:Up()
        local ox, oy, oz = origin.x, origin.y, origin.z
        local fx, fy, fz, rx, ry, rz = forward.x, forward.y, forward.z, right.x, right.y, right.z
        local ux, uy, uz = up.x, up.y, up.z
        -- A horizontal field of view, already scaled to the aspect ratio: CViewSetup's view model field of
        -- view, and what cam.Start3D takes.
        local scale = 1 / math.tan(math.rad(camera.fov) * 0.5)
        -- Set only when it is another one (a texture is the only one of its name): a set material is checked anew.
        local shown = screen:GetTexture("$basetexture")
        if not shown or shown:GetName() ~= part.texture:GetName() then screen:SetTexture("$basetexture", part.texture) end
        local grids, seen = part.shape.grids, 0
        for number = 1, #grids do
            local grid = grids[number]
            -- The triangle's corners along the camera's axes: between them everything is linear but the depth's division.
            local first = number * 3 - 2
            local x, y, z = xs[first] - ox, ys[first] - oy, zs[first] - oz
            local d1, a1, b1 = x * fx + y * fy + z * fz, x * rx + y * ry + z * rz, x * ux + y * uy + z * uz
            x, y, z = xs[first + 1] - ox, ys[first + 1] - oy, zs[first + 1] - oz
            local d2, a2, b2 = x * fx + y * fy + z * fz, x * rx + y * ry + z * rz, x * ux + y * uy + z * uz
            x, y, z = xs[first + 2] - ox, ys[first + 2] - oy, zs[first + 2] - oz
            local d3, a3, b3 = x * fx + y * fy + z * fz, x * rx + y * ry + z * rz, x * ux + y * uy + z * uz
            local on_x, on_y, rs, ss, ts, behind = grid.x, grid.y, grid.r, grid.s, grid.t, false
            for at = 1, #rs do
                local r, s, t = rs[at], ss[at], ts[at]
                local depth = d1 * r + d2 * s + d3 * t
                if depth <= 0.5 then behind = true break end
                on_x[at] = (1 + (a1 * r + a2 * s + a3 * t) * scale / depth) * half_w
                on_y[at] = (1 - (b1 * r + b2 * s + b3 * t) * scale * aspect / depth) * half_h
            end
            if behind then break end
            seen = number
        end
        render.SetMaterial(screen)
        for first = 1, seen, GRIDS do draw_grids(grids, first, math.min(first + GRIDS - 1, seen)) end
        if seen < #grids then return end
    end
    stats.draws = stats.draws + 1
end

hook.Add("HUDPaint", "nativeloader_toolgun_screen", function()
    if drawing or failed then return end
    local data = captured
    if data.frame ~= FrameNumber() or not IsValid(data.model) then return end
    drawing = true
    local ok, err = xpcall(render_screen, debug.traceback, data)
    drawing = false
    if not ok then
        if open then -- a mesh left open would fail everybody's next one
            open = false
            pcall(mesh.End)
        end
        failed = true
        stats.error = tostring(err)
        ErrorNoHalt("[nativeloader] Toolgun screen redraw disabled: " .. tostring(err) .. "\n")
    end
end)

cvars.AddChangeCallback("nativeloader_toolgun_screen", function() failed = false; captured.frame = nil; stats.error = nil end,
    "nativeloader_toolgun_screen")
cvars.AddChangeCallback("nativeloader_weapon_screens", function() failed = false; captured.frame = nil; stats.error = nil end,
    "nativeloader_weapon_screens")

concommand.Add("nativeloader_toolgun_status", function()
    print("[nativeloader] Toolgun screen " .. util.TableToJSON(stats))
end)
