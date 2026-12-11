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
local captured, drawing, failed = nil, false, false
local cache, cacheSize = {}, 0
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

local function bodygroups(model)
    local groups = {}
    for index = 0, model:GetNumBodyGroups() - 1 do groups[#groups + 1] = model:GetBodygroup(index) end
    return table.concat(groups, "")
end

-- The screen meshes of a model, by its path, skin and bodygroups and the screen test (the toolgun's and a provider's
-- can differ for one model); a few models at most: the cache is bounded. A provider's failing test finds no screen.
local function template(model, is_screen)
    local path, skin, groups = model:GetModel(), model:GetSkin(), bodygroups(model)
    local key = path .. ":" .. skin .. ":" .. groups .. ":" .. tostring(is_screen)
    local cached = cache[key]
    if cached then return cached end
    if cacheSize >= 16 then cache, cacheSize = {}, 0 end
    cached = {key = key, screens = {}}
    cache[key], cacheSize = cached, cacheSize + 1
    local meshes, bind = util.GetModelMeshes(path, 0, groups, skin)
    if not meshes or not bind then return cached end
    cached.bind = bind
    for _, part in ipairs(meshes) do
        local ok, match = pcall(is_screen, part.material)
        if ok and match then
            cached.screens[#cached.screens + 1] = {name = part.material, vertices = part.triangles}
        end
    end
    return cached
end

-- A provider's texture, or nil when its callback fails or gives no usable texture: one provider's mistake never
-- turns the toolgun's screen off.
local function usable_texture(texture_of, name)
    local ok, texture = pcall(texture_of, name)
    if not ok or texture == nil then return nil end
    local checked, is_error = pcall(function() return texture:IsError() end)
    if checked and is_error == false then return texture end
    return nil
end

local function base_texture(name)
    return Material(name):GetTexture("$basetexture")
end

-- Adds a model's screen triangles, posed for this frame, to `parts` with the camera they are projected with; false
-- when a vertex has no bone pose.
local function capture_model(parts, model, is_screen, texture_of, camera)
    local data = template(model, is_screen)
    if #data.screens == 0 then return true end
    local matrices = {}
    for _, part in ipairs(data.screens) do
        local texture = usable_texture(texture_of, part.name)
        if texture then
            local vertices = {}
            for _, vertex in ipairs(part.vertices) do
                local position, total = Vector(0, 0, 0), 0
                for _, weight in ipairs(vertex.weights or {}) do
                    local bone = weight.bone
                    if not matrices[bone] then
                        local pose, rest = model:GetBoneMatrix(bone), data.bind[bone]
                        if pose and rest then matrices[bone] = pose * rest.matrix end
                    end
                    if matrices[bone] then
                        position = position + (matrices[bone] * vertex.pos) * weight.weight
                        total = total + weight.weight
                    end
                end
                if total == 0 then return false end
                vertices[#vertices + 1] = {position = position / total, u = vertex.u, v = vertex.v}
            end
            parts[#parts + 1] = {texture = texture, vertices = vertices, camera = camera}
        end
    end
    return true
end

-- The camera a screen's model was drawn with: the frame's view with the view model's field of view, or what its
-- provider names instead. A weapon base may draw its view model inside a camera of its own. ARC9 does, with a field of
-- view that does not follow an aimed sight's zoom, while the engine's view model field of view does (Source takes the
-- world's zoom off it): projected with the view's, its screen landed beside the gun's own while aiming.
local function camera_of(item, view)
    local fov = item and item.fov
    if type(fov) ~= "number" or not (fov > 0 and fov < 180) then fov = view.fovviewmodel or view.fov end
    return {
        origin = item and isvector(item.origin) and item.origin or view.origin,
        angles = item and isangle(item.angles) and item.angles or view.angles,
        fov = fov,
    }
end

local function capture(model, player, weapon)
    if drawing or failed or not istable(RemixConfig) then return end
    if render.GetRenderTarget() ~= nil or not IsValid(model) or not IsValid(weapon) then return end
    if player ~= LocalPlayer() or not player:Alive() or player:ShouldDrawLocalPlayer() or model:GetColor().a == 0 then return end
    local toolgun = enabled:GetBool() and weapon:GetClass() == "gmod_tool"
    local provided = {}
    if others:GetBool() then
        for _, provider in pairs(NativeLoaderScreens.providers) do
            local ok, list = pcall(provider, player, weapon)
            if ok and istable(list) then
                for _, item in ipairs(list) do provided[#provided + 1] = item end
            end
        end
    end
    if not toolgun and #provided == 0 then return end
    local view = render.GetViewSetup(true)
    if VIEW_MAIN and view.viewid and view.viewid ~= VIEW_MAIN then return end
    local parts = {}
    if toolgun and not capture_model(parts, model, screen_material, base_texture, camera_of(nil, view)) then return end
    for _, item in ipairs(provided) do
        if istable(item) and IsValid(item.model) and isfunction(item.screen) and isfunction(item.texture) then
            capture_model(parts, item.model, item.screen, item.texture, camera_of(item, view))
        end
    end
    if #parts > 0 then
        stats.captures = stats.captures + 1
        stats.texture = parts[1].texture:GetName()
        stats.triangles = #parts[1].vertices / 3
        stats.screens = #parts
        local fovs = stats.fov
        for index, part in ipairs(parts) do fovs[index] = math.floor(part.camera.fov * 100 + 0.5) / 100 end
        for index = #parts + 1, #fovs do fovs[index] = nil end
        captured = {frame = FrameNumber(), model = model, hands = player:GetHands(), parts = parts}
    end
end

hook.Add("PostDrawViewModel", "nativeloader_toolgun_screen", function(model, player, weapon)
    local ok, err = xpcall(function() capture(model, player, weapon) end, debug.traceback)
    if not ok then
        failed = true
        captured = nil
        stats.error = tostring(err)
        ErrorNoHalt("[nativeloader] Toolgun capture disabled: " .. tostring(err) .. "\n")
    end
end)

-- The screen is drawn as screen-space triangles, projected here with the camera its model was drawn
-- with: Remix rasterizes 2D HUD draws after its upscaling, while any perspective draw, even one made in
-- HUDPaint into a render target, is taken into the path-traced scene (review R4: the earlier 3D redraw
-- never reached the screen, and scrolling text kept Remix's temporal smear). Each triangle is cut into
-- SUBDIVISIONS^2 smaller ones so the texture follows the perspective closely.
local SUBDIVISIONS = 8
local function projector(camera, w, h)
    local forward, right, up = camera.angles:Forward(), camera.angles:Right(), camera.angles:Up()
    -- A horizontal field of view, already scaled to the aspect ratio: CViewSetup's view model field of
    -- view, and what cam.Start3D takes.
    local scale = 1 / math.tan(math.rad(camera.fov) * 0.5)
    local aspect = w / h
    local origin = camera.origin
    return function(position)
        local offset = position - origin
        local depth = offset:Dot(forward)
        if depth <= 0.5 then return end
        local x = offset:Dot(right) * scale / depth
        local y = offset:Dot(up) * scale * aspect / depth
        return (1 + x) * w * 0.5, (1 - y) * h * 0.5
    end
end

local function lerp_vertex(a, b, c, i, j, n)
    local s, t = i / n, j / n
    local r = 1 - s - t
    return a.position * r + b.position * s + c.position * t,
        a.u * r + b.u * s + c.u * t, a.v * r + b.v * s + c.v * t
end

local function draw_triangle(project, a, b, c)
    local n, rows = SUBDIVISIONS, {}
    for i = 0, n do
        rows[i] = {}
        for j = 0, n - i do
            local position, u, v = lerp_vertex(a, b, c, i, j, n)
            local x, y = project(position)
            if not x then return false end
            rows[i][j] = {x = x, y = y, u = u, v = v}
        end
    end
    for i = 0, n - 1 do
        for j = 0, n - 1 - i do
            surface.DrawPoly({rows[i][j], rows[i + 1][j], rows[i][j + 1]})
            if i + j + 2 <= n then surface.DrawPoly({rows[i + 1][j], rows[i + 1][j + 1], rows[i][j + 1]}) end
        end
    end
    return true
end

local function render_screen(data)
    local w, h, projectors = ScrW(), ScrH(), {}
    surface.SetDrawColor(255, 255, 255, 255)
    for _, part in ipairs(data.parts) do
        local project = projectors[part.camera]
        if not project then
            project = projector(part.camera, w, h)
            projectors[part.camera] = project
        end
        screen:SetTexture("$basetexture", part.texture)
        surface.SetMaterial(screen)
        local vertices = part.vertices
        for index = 1, #vertices - 2, 3 do
            if not draw_triangle(project, vertices[index], vertices[index + 1], vertices[index + 2]) then return end
        end
    end
    stats.draws = stats.draws + 1
end

hook.Add("HUDPaint", "nativeloader_toolgun_screen", function()
    if drawing or failed then return end
    local data = captured
    if not data or data.frame ~= FrameNumber() or not IsValid(data.model) then return end
    drawing = true
    local ok, err = xpcall(function() render_screen(data) end, debug.traceback)
    drawing = false
    if not ok then
        failed = true
        stats.error = tostring(err)
        ErrorNoHalt("[nativeloader] Toolgun screen redraw disabled: " .. tostring(err) .. "\n")
    end
end)

cvars.AddChangeCallback("nativeloader_toolgun_screen", function() failed = false; captured = nil; stats.error = nil end,
    "nativeloader_toolgun_screen")
cvars.AddChangeCallback("nativeloader_weapon_screens", function() failed = false; captured = nil; stats.error = nil end,
    "nativeloader_weapon_screens")

concommand.Add("nativeloader_toolgun_status", function()
    print("[nativeloader] Toolgun screen " .. util.TableToJSON(stats))
end)
