-- Native loader (ADR 0395): nothing of this add-on in a start where this machine's loader did not start RTX (an off switch such as -nonativeloader, a removed loader), as the companion's first autorun answers.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
-- On a server whose host has the RTX package too, its copy of this add-on is here already and hears what the server says (ADR 0584). This
-- computer's own, which the RTX client module starts later without a net of its own, would take over its tables and hear nothing.
if NATIVELOADER_VERIFIED_MULTIPLAYER and NLGlass then return end
-- MIT. Shared bootstrap; the debris implementation belongs to task G1-B.
NLGlass=NLGlass or {}
local shared={"fracture","config","geometry","protocol","damage","optics_shapes","optics"}
local client={"i18n_data","i18n","shape","look","sounds","shine","caustics","client","optics_client","optics_panel","menu"}
if SERVER then
    for _,name in ipairs(shared) do AddCSLuaFile("nlglass/"..name..".lua") end
    for _,name in ipairs(client) do AddCSLuaFile("nlglass/"..name..".lua") end
    -- B's files are optional while the tasks are developed separately. Serve every supporting
    -- file too: clients do not need a separate local add-on install. B owns its client includes.
    for _,pattern in ipairs({"nlglass/debris*.lua","nlglass/world*.lua"}) do
        local files=file.Find(pattern,"LUA")
        for _,name in ipairs(files) do AddCSLuaFile("nlglass/"..name) end
    end
end
NLGlass.Fracture=include("nlglass/fracture.lua")
NLGlass.Config=include("nlglass/config.lua")
NLGlass.Geometry=include("nlglass/geometry.lua")
NLGlass.Protocol=include("nlglass/protocol.lua")
NLGlass.Damage=include("nlglass/damage.lua")
NLGlass.OpticShapes=include("nlglass/optics_shapes.lua")
NLGlass.Optics=include("nlglass/optics.lua")
include("nlglass/debris_bullets.lua")
include("nlglass/debris_melee.lua")
if SERVER then
    include("nlglass/server.lua") include("nlglass/optics_server.lua")
else
    NLGlass.Shape=include("nlglass/shape.lua")
    include("nlglass/look.lua") include("nlglass/sounds.lua")
    if file.Exists("nlglass/debris.lua","LUA") then include("nlglass/debris.lua") end
    NLGlass.I18n=include("nlglass/i18n.lua")
    include("nlglass/shine.lua") include("nlglass/caustics.lua")
    include("nlglass/client.lua") include("nlglass/optics_client.lua") include("nlglass/optics_panel.lua") include("nlglass/menu.lua")
end

-- Presets inherit the same implementation, so tool/dupe/save handling stays in one class.
for _,kind in ipairs({"annealed","tempered","wired"}) do
    for _,size in ipairs({{48,48},{96,64},{128,128}}) do
        local name="nlglass_"..kind.."_"..size[1].."x"..size[2]
        scripted_ents.Register({Type="anim",Base="nlglass_pane",PrintName="#"..name,
            Category="Glass Rewrite",Spawnable=true,NLGlassPreset={kind=kind,width=size[1],height=size[2]}},name)
    end
end
-- The bodies of the tool "Glass & Optics", one class for each shape: they only name the shape that they begin with.
for _,shape in ipairs(NLGlass.OpticShapes.Shapes) do
    scripted_ents.Register({Type="anim",Base="nlglass_optic",PrintName="#nlglass_optic_"..shape.id,
        Category="Glass Rewrite",Spawnable=true,NLGlassShape=shape.id},"nlglass_optic_"..shape.id)
end
