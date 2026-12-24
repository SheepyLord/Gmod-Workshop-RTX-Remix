local source, scenario = ...
local name = scenario
local hooks, commands, callbacks = {}, {}, {}
local active, frame, nowWidth, nowHeight = true, 1, 1280, 720
local calls, polys, warnings = {}, {}, 0
local currentMaterial, injected = nil, scenario ~= "hud_first"
local scenePolys, hudPolys = 0, 0
local function record(name) calls[name] = (calls[name] or 0) + 1 end
local vector = {}; vector.__index = vector
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},vector) end
vector.__add = function(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function vector:SetUnpacked(x,y,z) self.x,self.y,self.z=x,y,z end
vector.__sub = function(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
vector.__mul = function(a,b) return Vector(a.x*b,a.y*b,a.z*b) end
vector.__div = function(a,b) return Vector(a.x/b,a.y/b,a.z/b) end
function vector:Dot(b) return self.x*b.x+self.y*b.y+self.z*b.z end
local matrix = {}; matrix.__index = matrix
function Matrix(x,y,z) return setmetatable({offset=Vector(x or 0,y or 0,z or 0)},matrix) end
matrix.__mul = function(a,b)
    if b.offset then return Matrix(a.offset.x+b.offset.x,a.offset.y+b.offset.y,a.offset.z+b.offset.z) end
    return a.offset+b
end
function matrix:Unpack() return 1,0,0,self.offset.x, 0,1,0,self.offset.y, 0,0,1,self.offset.z, 0,0,0,1 end
-- Source's axes for angles (0, 0, 0): forward +x, right -y, up +z.
local angles = {isAngle=true,Forward=function() return Vector(1,0,0) end,Right=function() return Vector(0,-1,0) end,
    Up=function() return Vector(0,0,1) end}
-- Angles (0, 90, 0): forward +y, right +x, up +z.
local turned = {isAngle=true,Forward=function() return Vector(0,1,0) end,Right=function() return Vector(1,0,0) end,
    Up=function() return Vector(0,0,1) end}
isvector=function(value) return getmetatable(value)==vector end
isangle=function(value) return type(value)=="table" and value.isAngle==true end
local texture = {GetName=function() return "DTScreen_Screen512" end,IsError=function() return false end}
local originalWrites = 0
local original = {GetTexture=function() return texture end,SetTexture=function() originalWrites=originalWrites+1 end}
function Material() return original end
function CreateMaterial(name, shader, params)
    local first = {GetName=function() return params["$basetexture"] end}
    local shown = first
    return {shader=shader,params=params,GetTexture=function() return shown end,Reload=function() shown=first end,
        SetTexture=function(_, _, value) shown=value record("private_texture") end}
end
function CreateClientConVar() return {GetBool=function() return active end} end
cvars={AddChangeCallback=function(name,fn) callbacks[name]=fn end}
concommand={Add=function(name,fn) commands[name]=fn end}
hook={Add=function(event,name,fn) hooks[event]=fn end}
istable=function(value) return type(value)=="table" end
IsValid=function(value) return value~=nil and value.valid==true end
FrameNumber=function() return frame end
ScrW=function() return nowWidth end ScrH=function() return nowHeight end
VIEW_MAIN=0
RemixConfig=scenario~="no_api" and {} or nil
local player={valid=true}
LocalPlayer=function() return player end
function player:Alive() return true end
function player:ShouldDrawLocalPlayer() return scenario=="third_person" end
function player:GetHands() return nil end
local weapon={valid=true,GetClass=function()
    return (scenario=="other_weapon" or scenario=="provider" or scenario=="provider_camera"
        or scenario=="provider_bad_camera") and "weapon_pistol" or "gmod_tool"
end}
local model={valid=true}
function model:GetModel() return "models/weapons/c_toolgun.mdl" end
function model:GetSkin() return 0 end
function model:GetNumBodyGroups() return 1 end
function model:GetBodygroup() return 0 end
function model:GetColor() return {a=255} end
function model:GetBoneMatrix(bone) return bone==0 and Matrix(10,20,30) or Matrix(20,30,40) end
local triangles={}
for i=1,6 do triangles[i]={pos=Vector(1,2,3),u=0.2,v=0.3,weights={{bone=0,weight=0.25},{bone=1,weight=0.75}}} end
util={
    GetModelMeshes=function()
        record("mesh_read")
        return {{material=scenario=="unsupported" and "models/body" or "models/weapons/v_toolgun/screen",triangles=triangles}},
               {[0]={matrix=Matrix(-1,-2,-3)},[1]={matrix=Matrix(-5,-5,-5)}}
    end,
    TableToJSON=function() return "{}" end,
}
local origin = scenario=="behind" and Vector(100,0,0) or Vector(0,0,0)
-- Only what a 2D HUD draw needs: no render targets, cameras, overrides or depth (Remix takes any
-- perspective draw into its scene; a call to one of those would fail here as a nil function).
render={
    GetRenderTarget=function() return scenario=="subview" and texture or nil end,
    GetViewSetup=function() return {viewid=0,origin=origin,angles=angles,aspect=16/9,fovviewmodel=90} end,
}
render.SetMaterial=function(material) currentMaterial=material record("material") end
MATERIAL_TRIANGLES=2
local open, vertex
mesh={
    Begin=function(kind, count)
        assert(kind==MATERIAL_TRIANGLES and not open and count>=1 and count<=2048,"One mesh of triangles at a time")
        open, vertex = {count=count}, {}
    end,
    Position=function(v)
        if scenario=="poly_failure" then error("injected polygon failure") end
        vertex.x, vertex.y = v.x, v.y
    end,
    Color=function(r, g, b, a) assert(r==255 and g==255 and b==255 and a==255) end,
    TexCoord=function(stage, u, v) assert(stage==0) vertex.u, vertex.v = u, v end,
    AdvanceVertex=function() open[#open+1], vertex = vertex, {} end,
    End=function()
        local done=open
        open=nil
        if scenario=="poly_failure" then return end
        assert(#done==done.count*3,"A mesh has the vertices it was begun for")
        -- Model the runtime's orthographic UI boundary: a depth-writing opaque draw before the
        -- first UI draw goes into the scene; once injected, later HUD draws rasterize anyway.
        -- This caught R20-T even though capture/draw counts and projection tests all passed.
        if currentMaterial.params["$ignorez"] == "1" then injected=true end
        record("draws")
        for i=1,#done,3 do
            for k=i,i+2 do local v=done[k] assert(v.x and v.y and v.u and v.v,"Vertex without position or UV") end
            if injected then hudPolys=hudPolys+1 else scenePolys=scenePolys+1 end
            polys[#polys+1]={done[i],done[i+1],done[i+2]}
        end
    end,
}
function ErrorNoHalt() warnings=warnings+1 end
isstring=function(value) return type(value)=="string" end
isfunction=function(value) return type(value)=="function" end
local function is_screen(name) return name=="models/weapons/v_toolgun/screen" end
if scenario=="provider" then
    -- Another weapon's screen from a provider that was left before this file ran (the RTX fixes' ARC9 patch can apply
    -- first): the table is kept and the provider's screen drawn.
    NativeLoaderScreens={providers={early=function(p, w)
        return {{model=model,screen=is_screen,texture=function() return texture end}}
    end}}
end
-- ADR 0386: a provider names the camera its model was drawn with (ARC9 draws its gun with a field of view of its own).
local own_camera = {origin=Vector(1,2,3),angles=turned,fov=60}
if scenario=="provider_camera" or scenario=="mixed_cameras" then
    NativeLoaderScreens={providers={own=function(p, w)
        return {{model=model,screen=is_screen,texture=function() return texture end,
            origin=own_camera.origin,angles=own_camera.angles,fov=own_camera.fov}}
    end}}
elseif scenario=="provider_bad_camera" then
    -- What is not a camera is left out: the frame's view stands in (0 and 180 degrees, not a number, a string).
    NativeLoaderScreens={providers={bad=function(p, w)
        local item=function(fields)
            fields.model,fields.screen,fields.texture=model,is_screen,function() return texture end
            return fields
        end
        return {item({fov=0}),item({fov=0/0,origin="here"}),item({fov=180,angles=5}),item({fov="60"})}
    end}}
end
dofile(source)
if scenario=="provider_failure" then
    -- Providers whose callbacks fail are skipped; the toolgun's screen still draws and nothing is turned off.
    NativeLoaderScreens.Register("texture_fails",function()
        return {{model=model,screen=is_screen,texture=function() error("no texture") end}}
    end)
    NativeLoaderScreens.Register("screen_fails",function()
        return {{model=model,screen=function() error("no screen") end,texture=function() return texture end}}
    end)
    NativeLoaderScreens.Register("not_a_texture",function()
        return {{model=model,screen=is_screen,texture=function() return 5 end}}
    end)
    NativeLoaderScreens.Register("provider_fails",function() error("no provider") end)
end
local function draw()
    hooks.PostDrawViewModel(model,player,weapon)
    hooks.HUDPaint()
end
local function expected(width, height)
    -- The skinned vertex is (14.5, 25.25, 36) (0.25 of bone 0, 0.75 of bone 1); 90 degrees: scale 1.
    local depth, aspect = 14.5, width / height
    return (1 + (-25.25) / depth) * width * 0.5, (1 - 36 * aspect / depth) * height * 0.5
end
local function expected_own(width, height)
    -- The same vertex from (1, 2, 3), facing +y: offset (13.5, 23.25, 33), depth 23.25; 60 degrees: scale 1/tan(30).
    local depth, aspect, scale = 23.25, width / height, 1 / math.tan(math.rad(30))
    return (1 + 13.5 * scale / depth) * width * 0.5, (1 - 33 * scale * aspect / depth) * height * 0.5
end
local function near(poly, x, y) return math.abs(poly[1].x-x)<0.001 and math.abs(poly[1].y-y)<0.001 end
draw()
assert(originalWrites==0,"Original material was modified")
if scenario=="provider_camera" then
    assert(#polys==128,"The provider's screen was not drawn once")
    local x, y = expected_own(1280, 720)
    assert(near(polys[1],x,y),"Not projected with the provider's camera")
    nowWidth,nowHeight=1920,1080 frame=frame+1 draw()
    x, y = expected_own(1920, 1080)
    assert(#polys==256 and near(polys[129],x,y),"The provider's camera did not follow the output size")
elseif scenario=="mixed_cameras" then
    -- The toolgun's screen with the view's camera, the provider's with its own, in one frame.
    assert(#polys==256,"Both screens were not drawn")
    local x, y = expected(1280, 720)
    assert(near(polys[1],x,y),"The toolgun's screen left the view's camera")
    x, y = expected_own(1280, 720)
    assert(near(polys[129],x,y),"The provider's screen was not projected with its own camera")
elseif scenario=="provider_bad_camera" then
    assert(#polys==512 and warnings==0,"Screens with unusable cameras were not drawn with the view's")
    local x, y = expected(1280, 720)
    for first=1,385,128 do assert(near(polys[first],x,y),"Screen "..first.." was not projected with the view's camera") end
elseif scenario=="no_api" or scenario=="third_person" or scenario=="other_weapon" or scenario=="unsupported" or scenario=="subview" then
    assert(#polys==0 and warnings==0,"Unsupported view was changed")
elseif scenario=="behind" then
    assert(#polys==0 and warnings==0,"A screen behind the camera was drawn")
elseif scenario=="poly_failure" then
    assert(warnings==1,"Failure was not reported once")
    assert(not open,"A failure left the mesh open")
    draw() assert(warnings==1 and #polys==0,"Failure spammed every frame")
    active=false callbacks.nativeloader_toolgun_screen() active=true callbacks.nativeloader_toolgun_screen()
    scenario="normal" draw()
    assert(#polys==128,"Re-enabling did not draw again")
else
    assert(#polys==128,"Screen was not drawn once as 2 x 64 projected triangles")
    if scenario=="hud_first" or scenario=="hud_after_ui" then
        assert(scenePolys==0 and hudPolys==128,"Screen entered the lit scene instead of the raster HUD")
    end
    local x, y = expected(1280, 720)
    assert(math.abs(polys[1][1].x-x)<0.001 and math.abs(polys[1][1].y-y)<0.001,"Projection incorrect")
    assert(math.abs(polys[1][1].u-0.2)<0.001 and math.abs(polys[1][1].v-0.3)<0.001,"UV not carried")
    frame=frame+1 hooks.HUDPaint() assert(#polys==128,"Stale frame was painted")
    nowWidth,nowHeight=1920,1080 draw()
    x, y = expected(1920, 1080)
    assert(#polys==256 and math.abs(polys[129][1].x-x)<0.001 and math.abs(polys[129][1].y-y)<0.001,"Output resize was not respected")
    -- One mesh a frame, and the texture set once.
    assert(calls.draws==2 and calls.private_texture==1,"A frame's draws: "..calls.draws/2 ..", texture set "..calls.private_texture)
    -- A second view of the same frame that gives up halfway leaves the first one's capture as it is.
    frame=frame+1 polys={}
    hooks.PostDrawViewModel(model,player,weapon)
    local pose=model.GetBoneMatrix
    model.GetBoneMatrix=function() return nil end
    hooks.PostDrawViewModel(model,player,weapon)
    model.GetBoneMatrix=pose
    hooks.HUDPaint()
    assert(#polys==128 and math.abs(polys[1][1].x-x)<0.001,"A capture that gave up took the frame's screen away")
    -- A material that was reloaded has its first texture again: it gets the screen's back.
    currentMaterial.Reload() frame=frame+1 draw()
    assert(calls.private_texture==2 and warnings==0,"The screen stayed blank after its material was reloaded")
end
print("PASS "..name)
