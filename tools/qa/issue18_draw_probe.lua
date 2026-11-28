-- Run once after entering a PoC map. One private colour target and one read-back for all five columns.
local guard = NativeLoaderRenderGuard
if not guard or not guard.QueryCapability then
    print("I18_PROBE missing branch guard")
    return
end
local target = GetRenderTargetEx("nl_issue18_draw_probe", 128, 64, RT_SIZE_LITERAL, MATERIAL_RT_DEPTH_SEPARATE,
    0, 0, IMAGE_FORMAT_RGBA8888)
local good = CreateMaterial("nl_issue18_probe_white", "UnlitGeneric", {
    ["$basetexture"]="color/white", ["$vertexcolor"]="1", ["$nocull"]="1", ["$ignorez"]="1"})
local refused = CreateMaterial("nl_issue18_probe_program", "screenspace_general", {})
local rows = {6, 22, 38}
local columns = {"PostDraw2DSkyBox", "PreDrawSkyBox", "PostDrawSkyBox", "world", "refused"}
local calls, meshes = {}, {}
local id = "nl_issue18_draw_probe"
local started

local function quad(x, y)
    mesh.Quad(Vector(x,y,0), Vector(x+12,y,0), Vector(x+12,y+12,0), Vector(x,y+12,0), color_white)
end
local function paint(column, mat)
    local x = (column-1)*24
    render.PushRenderTarget(target)
    cam.Start2D()
    surface.SetDrawColor(255,255,255,255)
    surface.SetMaterial(mat)
    surface.DrawTexturedRect(x, rows[1], 12, 12)
    render.SetMaterial(mat)
    mesh.Begin(MATERIAL_QUADS, 1)
    quad(x, rows[2])
    mesh.End()
    meshes[column]:Draw()
    render.SetMaterial(good)
    surface.SetMaterial(good)
    cam.End2D()
    render.PopRenderTarget()
end
hook.Add("PreRender", id, function()
    if started then return end
    for column=1,#columns do
        local item = Mesh(good)
        mesh.Begin(item, MATERIAL_QUADS, 1)
        quad((column-1)*24, rows[3])
        mesh.End()
        meshes[column], calls[column] = item, 0
    end
    render.PushRenderTarget(target)
    render.Clear(0,0,0,255,true,true)
    render.PopRenderTarget()
    started = FrameNumber()
end)
for column=1,3 do
    hook.Add(columns[column], id, function()
        if started then
            calls[column] = calls[column]+1
            paint(column, good)
        end
    end)
end
hook.Add("PostRender", id, function()
    if not started or FrameNumber() < started+30 then return end
    hook.Remove("PreRender", id)
    hook.Remove("PostRender", id)
    for column=1,3 do hook.Remove(columns[column], id) end
    paint(5, refused)
    paint(4, good)
    calls[4], calls[5] = 1, 1
    local sky = NATIVELOADER_SKY and NATIVELOADER_SKY.mapSky()
    print("I18_PROBE shown=" .. tostring(sky and sky.shown) .. " r_3dsky=" .. GetConVar("r_3dsky"):GetString()
        .. " custom-programs=" .. tostring(guard.QueryCapability("custom-shader-programs")))
    render.PushRenderTarget(target)
    render.CapturePixels()
    for column,name in ipairs(columns) do
        local values = {}
        for _, y in ipairs(rows) do
            local r,g,b = render.ReadPixel((column-1)*24+5, y+5)
            values[#values+1] = string.format("%d/%d/%d", r,g,b)
        end
        print(string.format("I18_PROBE %s calls=%d surface/dynamic/retained=%s", name, calls[column], table.concat(values, " ")))
    end
    render.PopRenderTarget()
    for _,item in ipairs(meshes) do item:Destroy() end
    print("I18_PROBE done")
end)
