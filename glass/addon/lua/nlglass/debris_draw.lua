-- MIT. Only individual pieces enter these material groups; stable merged piles are never scanned.
local geometry=include("nlglass/debris_mesh.lua")
local L=NLGlass.Look
local R={groups={},retired={},retireFirst=1,retireLast=0,released=0,NEAR=560}
function R.Retire(mesh)
    R.retireLast=R.retireLast+1;R.retired[R.retireLast]=mesh
end
-- A piece's meshes go with it, except a chip's shape, which all chips share.
function R.RetirePiece(p)
    if p.mesh then R.Retire(p.mesh);p.mesh=nil end
    if p.rim then if not p.geometry.chip then R.Retire(p.rim) end p.rim=nil end
end
function R.Tick()
    R.released=0
    -- Initial construction, up to six split children, evictions and shared preview replacements
    -- retire here. Keep releases bounded even when a receiving-frame preview changes in a burst.
    for _=1,24 do
        local mesh=R.retired[R.retireFirst];if not mesh then break end
        mesh:Destroy();R.retired[R.retireFirst]=nil;R.retireFirst=R.retireFirst+1;R.released=R.released+1
    end
    if R.retireFirst>R.retireLast then R.retireFirst,R.retireLast=1,0
    elseif R.retireFirst>8192 then
        local compact={};for i=R.retireFirst,R.retireLast do compact[#compact+1]=R.retired[i] end
        R.retired,R.retireFirst,R.retireLast=compact,1,#compact
    end
end
function R.ClearRetired()
    for i=R.retireFirst,R.retireLast do R.retired[i]:Destroy() end
    R.retired,R.retireFirst,R.retireLast,R.released={},1,0,0
end
function R.Add(p)
    if p.drawGroup then return end
    local group=R.groups[p.materialName]
    if not group then
        group={material=p.material,members={},count=0,key=p.materialName}
        R.groups[p.materialName]=group
    end
    p.drawGroup,group.members[p.id],group.count=group,p,group.count+1
end
function R.Remove(p)
    local group=p.drawGroup
    if not group then return end
    group.members[p.id],group.count,p.drawGroup=nil,group.count-1,nil
    if group.count==0 then R.groups[group.key]=nil end
end
-- Glass first, then the edges of what is near, then the clumps of tempered glass: three materials a frame at most, however
-- many pieces fly.
local edges,webs={},{}
function R.Draw(view)
    local calls,culled,m,w=0,0,0,0
    local near=R.NEAR*R.NEAR
    local ex,ey,ez=view.x or 0,view.y or 0,view.z or 0
    for _,group in pairs(R.groups) do
        local bound=false
        for _,p in pairs(group.members) do
            local scale=p.shrink or 1
            local at=p.position
            if view.Visible(at,p.geometry.radius*scale,true) then
                local rim=p.rim
                if p.geometry.craze then w=w+1 webs[w]=p
                elseif rim and (not L.raster or not p.mesh) then
                    local x,y,z=at.x-ex,at.y-ey,at.z-ez
                    if not p.mesh or x*x+y*y+z*z<near then m=m+1 edges[m]=p end
                end
                if p.mesh then
                    if not bound then render.SetMaterial(L.Seen(group.material));bound=true end
                    geometry.Place(p,scale) p.mesh:Draw() cam.PopModelMatrix() calls=calls+1
                end
            else culled=culled+1 end
        end
    end
    if m>0 then
        render.SetMaterial(L.Seen(L.Edge))
        for i=1,m do
            local p=edges[i] edges[i]=nil
            geometry.Place(p,p.shrink or 1) p.rim:Draw() cam.PopModelMatrix() calls=calls+1
        end
    end
    if w>0 then
        render.SetMaterial(L.Seen(L.Craze))
        for i=1,w do
            local p=webs[i] webs[i]=nil
            geometry.Place(p,p.shrink or 1) p.rim:Draw() cam.PopModelMatrix() calls=calls+1
        end
    end
    return calls,culled
end
return R
