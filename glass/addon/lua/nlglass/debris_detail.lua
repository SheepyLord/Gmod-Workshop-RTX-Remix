-- MIT. Pure numeric planning. Keep exact polygons; a group merely shares one rigid transform.
local A = {}
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<=8192 end
local function bounds(f)
    if type(f)~="table" or type(f.poly)~="table" or #f.poly<3 or #f.poly>64 or
        not finite(f.thickness) or f.thickness<.01 or f.thickness>64 then return end
    local loX,loY,hiX,hiY,area,px,py=1e9,1e9,-1e9,-1e9,0
    for _,v in ipairs(f.poly) do
        if type(v)~="table" then return end
        local x,y=v[1] or v.x,v[2] or v.y
        if not finite(x) or not finite(y) then return end
        if px then area=area+px*y-py*x end
        px,py=x,y
        loX,loY,hiX,hiY=math.min(loX,x),math.min(loY,y),math.max(hiX,x),math.max(hiY,y)
    end
    local v=f.poly[1];area=area+px*(v[2] or v.y)-py*(v[1] or v.x)
    if area<=.0001 then return end
    return loX,loY,hiX,hiY
end
function A.Pack(fragments, first, last, coarse, eye)
    local out,cells={},{}
    for i=first,last do
        local f=fragments[i];local lx,ly,hx,hy=bounds(f)
        if lx then
            local cx,cy=(lx+hx)*.5,(ly+hy)*.5
            -- Preserve every fragment with any part of its bounds within 256 units of the eye.
            local radius=math.sqrt((hx-lx)^2+(hy-ly)^2)*.5
            local far=eye and (cx-eye[1])^2+(cy-eye[2])^2+eye[3]^2>(256+radius)^2
            local key=coarse and far and hx-lx<=64 and hy-ly<=64 and
                (math.floor(cx/32).."/"..math.floor(cy/32).."/"..f.thickness.."/"..math.floor((f.delay or 0)*20)) or nil
            local group=key and cells[key]
            local points=#f.poly*2
            if not group or #group.parts==8 or group.points+points>512 then
                group={parts={},points=0};out[#out+1]=group
                if key then cells[key]=group end
            end
            group.parts[#group.parts+1],group.points=f,group.points+points
        end
    end
    return out
end
-- What a break has just released and what has no body yet: a few meshes for each break, drawn from the receiving frame on
-- while the bounded body queue drains. Pieces may wait before they let go (tempered glass stands a moment, what lay beside a
-- piece that went lets go a little later): until then they hang where they were. Bodies start at the exact pose of the mesh.
local S,L=NLGlass.Shape,NLGlass.Look
local P={live={},serial=0,draws=0,uploads=0}
A.Preview=P
local function gravity() local c=GetConVar("sv_gravity") return c and c:GetFloat() or 600 end
function P.Add(rows,context)
    -- Chunks cap the cost of removing constructed pieces from a shared mesh. Each chunk follows one ballistic trajectory;
    -- pieces that let go at different moments never share one.
    local group,fresh=nil,{}
    for _,q in ipairs(rows) do
        local delay=q.parts[1].delay or 0
        if not group or #group.rows>=24 or math.abs(delay-group.delay)>.03 then
            P.serial=P.serial+1
            group={id=P.serial,rows={},context=context,velocity=Vector(),kicks={},matrix=Matrix(),dirty=true,delay=delay,
                surface=q.parts[1].craze and L.Craze or L.Edge}
            P.live[group.id]=group fresh[#fresh+1]=group
        end
        q.preview=group;group.rows[#group.rows+1]=q
    end
    for _,g in ipairs(fresh) do
        local n,cx,cy=0,0,0
        for _,q in ipairs(g.rows) do for _,f in ipairs(q.parts) do
            g.velocity=g.velocity+(f.velocity or vector_origin);n=n+1
            local x,y=0,0;for _,p in ipairs(f.poly)do x=x+(p[1] or p.x);y=y+(p[2] or p.y)end
            cx,cy=cx+x/#f.poly,cy+y/#f.poly
        end end
        g.velocity=g.velocity/math.max(1,n)
        cx,cy=cx/math.max(1,n),cy/math.max(1,n)
        g.center=LocalToWorld(Vector(cx,cy,0),angle_zero,context.origin,context.angles)
        local far=0
        for _,q in ipairs(g.rows) do for _,f in ipairs(q.parts) do for _,p in ipairs(f.poly) do
            far=math.max(far,((p[1] or p.x)-cx)^2+((p[2] or p.y)-cy)^2)
        end end end
        g.radius=math.sqrt(far)+3 -- bent edges reach a little farther
    end
end
function P.Offset(g)
    -- Never age a backlog for seconds through the map. Normal queues drain in <0.5s;
    -- a slow import pauses the preview and body clock at that bound.
    local t=math.min(math.max(0,CurTime()-g.context.born-g.delay),.5)
    local offset=g.velocity*t+Vector(0,0,-gravity()*t*t*.5)
    for _,kick in ipairs(g.kicks)do offset=offset+kick.velocity*math.max(0,t-kick.at)end
    -- The caller applies exact per-body blast history to velocity at handoff, not the
    -- preview's approximate chunk kick, so return gravity-aged base velocity separately.
    return offset,g.velocity+Vector(0,0,-gravity()*t)
end
-- Answers whether it shook something loose that was still holding.
function P.Impulse(origin,radius,speed)
    local loose=false
    for _,g in pairs(P.live)do
        local offset=P.Offset(g);local delta=g.center+offset-origin;local distance=delta:Length()
        if distance<radius then
            local age=CurTime()-g.context.born
            if g.delay>age then g.delay=age g.loose=true loose=true end
            if #g.kicks==8 then table.remove(g.kicks,1)end
            g.kicks[#g.kicks+1]={at=math.min(.5,math.max(0,CurTime()-g.context.born-g.delay)),
                velocity=(distance>.001 and delta/distance or Vector(0,0,1))*(speed*(1-distance/radius))}
        end
    end
    return loose
end
function P.Remove(q)
    local g=q.preview
    if g then q.consumed=true;g.dirty=true end
end
local glass,rim,points={},{},{}
local function drop(g,retire)
    if g.mesh then retire(g.mesh) g.mesh=nil end
    if g.rim then retire(g.rim) g.rim=nil end
end
local function build(g,retire)
    local n,m,remaining=0,0,0
    local waits=g.delay>.05 -- what hangs there for longer is looked at: it gets its walls too
    for _,q in ipairs(g.rows) do if not q.consumed then
        for _,f in ipairs(q.parts) do
            local poly,half=f.poly,(f.drawn or f.thickness)*.5
            local count,cx,cy,fill=0,0,0
            -- A sheet of dice is closed and shows no edge inside it: its clumps' own straight lines do, which meet everywhere,
            -- until one of them is a body and gets a ragged edge.
            if f.field and not f.craze then count,cx,cy,fill=S.Outline(f.field,poly,points,waits and 3 or 6)
            else
                for _,p in ipairs(poly) do points[count+1],points[count+2]=p[1] or p.x,p[2] or p.y count=count+2 cx,cy=cx+points[count-1],cy+points[count] end
                cx,cy,fill=cx/#poly,cy/#poly,nil
            end
            if f.craze and L.Traced then m=S.Faces(rim,m,points,count,cx,cy,half,24,fill,0,0,true)
            else
                n=S.Faces(glass,n,points,count,cx,cy,half,nil,fill,nil,nil,true)
                if L.Traced and f.area and f.area>=3 then
                    if waits then n=S.Walls(glass,n,points,count,half,true,cx+cy,nil,nil,true) end
                    m=S.Flakes(rim,m,points,count,half,true,cx+cy)
                end
            end
        end
        remaining=remaining+1
    end end
    drop(g,retire)
    if remaining==0 then P.live[g.id]=nil
    else g.mesh=L.Upload(glass,n,g.context.color,true) g.rim=L.Upload(rim,m,nil,true) P.uploads=P.uploads+1 end
    g.dirty=false
end
function P.Draw(retire,view)
    local calls,rims=0,false
    for _,g in pairs(P.live) do
        g.seen=false
        if g.dirty then build(g,retire) end
        if g.mesh or g.rim then
            local c=g.context
            local offset=P.Offset(g)
            g.matrix:SetTranslation(c.origin+offset);g.matrix:SetAngles(c.angles)
            g.at=g.center+offset
            if not view or view.Visible(g.at,g.radius) then
                g.seen=true
                if g.mesh then
                    render.SetMaterial(L.Seen(c.material));cam.PushModelMatrix(g.matrix);g.mesh:Draw();cam.PopModelMatrix()
                    calls=calls+1
                end
                rims=rims or g.rim~=nil
            end
        end
    end
    if rims then
        local bound=nil
        for _,g in pairs(P.live) do if g.rim and g.seen and (not L.raster or g.surface==L.Craze) then
            if bound~=g.surface then render.SetMaterial(L.Seen(g.surface)) bound=g.surface end
            cam.PushModelMatrix(g.matrix);g.rim:Draw();cam.PopModelMatrix() calls=calls+1
        end end
    end
    P.draws=calls
    return calls
end
function P.Clear(retire)
    for _,g in pairs(P.live) do drop(g,retire) end
    P.live={};P.draws=0;P.uploads=0
end
return A
