-- Tests the actual client mesh. Coordinates are world units, time is simulation time.
local folder, case = assert(arg[1]), assert(arg[2])
local now, calls, releases, builds, triangles, draws = 100, 0, 0, 0, {}, 0
local actor1, actor2, hulls = {}, {}, 0
local hooks = {}
hook = {Add = function(event, id, f) hooks[event] = f end}
MASK_SOLID, MASK_SOLID_BRUSHONLY, CONTENTS_SOLID = 3, 1, 1
MATERIAL_TRIANGLES, MATERIAL_QUADS = 2, 7
function CurTime() return now end
function IsValid(e) return e and not e.gone end
function math.Clamp(v, a, b) return math.max(a, math.min(v, b)) end
local vt = {} vt.__index = vt
function Vector(x, y, z) return setmetatable({x=x or 0, y=y or 0, z=z or 0}, vt) end
function vt:SetUnpacked(x, y, z) self.x, self.y, self.z = x,y,z end
local function rotate(x,y,turn) return x*math.cos(turn)-y*math.sin(turn), x*math.sin(turn)+y*math.cos(turn) end
local function matrix(x,y,z,turn)
    local c, s = math.cos(turn), math.sin(turn)
    return {Unpack=function() return c,-s,0,x, s,c,0,y, 0,0,1,z, 0,0,0,1 end}
end
local platform, divider
local slope, ledge, wall, finish = 0, math.huge, math.huge, 0
local function height(x)
    if x>=wall and x<wall+1 then return 60 end
    if x>=ledge then return -50 end
    return x*slope+finish
end
local function top(x,y,z)
    local e=platform
    return e and not e.gone and math.abs(x-e.x)<24 and math.abs(y-e.y)<24 and z>e.z and e
end
util = {}
function util.PointContents(p) return p.z<height(p.x) and CONTENTS_SOLID or 0 end
-- Sample the swept AABB in the stand-in world, including solids between the old radial probes.
-- This is the test engine's collision query. The add-on calls TraceHull once per sweep.
local sample = Vector()
function util.TraceHull(t)
    hulls=hulls+1
    local a,b,r=t.start,t.endpos,t.output
    local x1,x2=math.min(a.x,b.x)+t.mins.x,math.max(a.x,b.x)+t.maxs.x
    local y1,y2=math.min(a.y,b.y)+t.mins.y,math.max(a.y,b.y)+t.maxs.y
    local dx,dy=b.x-a.x,b.y-a.y
    local square=dx*dx+dy*dy
    r.Hit,r.StartSolid,r.AllSolid=false,false,false
    for x=x1,x2,.20 do for y=y1,y2,.20 do
        local f=square==0 and 0 or math.Clamp(((x-a.x)*dx+(y-a.y)*dy)/square,0,1)
        sample:SetUnpacked(x,y,a.z+f*(b.z-a.z)+t.mins.z)
        if util.PointContents(sample)==CONTENTS_SOLID or divider and t.mask==MASK_SOLID and
                divider.hits(sample) and (not t.filter or t.filter(divider)) then
            r.Hit=true
            r.StartSolid=f==0
            return r
        end
    end end
    return r
end
function util.TraceLine(t)
    calls=calls+1
    local r, a, b = t.output, t.start, t.endpos
    local e=t.mask==MASK_SOLID and top(a.x,a.y,a.z)
    local s=e and 0 or slope
    local base=e and e.z or height(a.x)
    local frac=(a.z-base)/(a.z-b.z+s*(b.x-a.x))
    local x,y,z=a.x+frac*(b.x-a.x),a.y+frac*(b.y-a.y),a.z+frac*(b.z-a.z)
    local n=math.sqrt(1+s*s)
    r.Hit=frac>=0 and frac<=1 and (not e or math.abs(x-e.x)<24 and math.abs(y-e.y)<24)
    r.StartSolid,r.HitSky,r.HitNoDraw=false,false,false
    r.HitPos,r.HitNormal=Vector(x,y,z),Vector(-s/n,0,1/n)
    r.Entity,r.HitWorld,r.HitBox=e or nil,not e,0
    r.HitTexture,r.SurfaceProps=e and "steel" or "stone",1
    return r
end
local transform
cam={PushModelMatrix=function(m) assert(not transform) transform=m end, PopModelMatrix=function() transform=nil end}
render={SetMaterial=function() end}
function CreateMaterial(name) return name end
function Mesh()
    builds=builds+1
    return {Destroy=function(m) assert(not m.gone) m.gone=true releases=releases+1 end,
        Draw=function(m)
            assert(not m.gone)
            draws=draws+1
            for _,t in ipairs(m.triangles) do
                local vertices={}
                for _,v in ipairs(t) do
                    local x,y,z=v.x,v.y,v.z
                    if transform then
                        local a,b,c,dx,d,e,f,dy,g,h,i,dz=transform:Unpack()
                        x,y,z=a*x+b*y+c*z+dx,d*x+e*y+f*z+dy,g*x+h*y+i*z+dz
                    end
                    local out=Vector(x,y,z)
                    out.alpha,out.cell=v.alpha,v.cell
                    vertices[#vertices+1]=out
                end
                triangles[#triangles+1]=vertices
            end
        end}
end
local current, expected, polygon, size, vtx
mesh = {
    Begin=function(m, primitive, count)
        assert(not current and count>0)
        size=primitive==MATERIAL_QUADS and 4 or 3
        current,expected,polygon=m,count,{}
        m.triangles={}
    end,
    Position=function(p) vtx=Vector(p.x,p.y,p.z) end,
    Color=function(r,g,b,a) assert(a>0 and a<=255) vtx.alpha=a end,
    Normal=function() end,
    TexCoord=function(i,u,v)
        assert(i==0 and u>0 and u<1 and v>0 and v<1)
        vtx.cell=(u>.5 and 1 or 0)+(v>.5 and 2 or 0)
    end,
    AdvanceVertex=function()
        polygon[#polygon+1]=vtx
        if #polygon==size then
            for j=2,size-1 do current.triangles[#current.triangles+1]={polygon[1],polygon[j],polygon[j+1]} end
            polygon={} expected=expected-1
        end
    end,
    End=function() assert(expected==0 and #polygon==0) current=nil end
}
local W = {Share=function() return 1 end,WetSeconds=function() return 90 end, Contacts={FIELDS=8},Bodies={FOOT=1}}
RTXWater, RTXWater_Data = W, {spray={wet={texture="test"}}}
dofile(folder.."/cl_prints.lua")
local K=W.Prints
K.Configure({interaction=true})
local function drop(e,x,y,z)
    K.Drop(e,nil,x,y,z or 30,.65)
end
local function view()
    triangles={}
    K.Draw()
    assert(not transform)
end
local function visit(test)
    assert(#triangles>0,"nothing drawn")
    for _,tri in ipairs(triangles) do for _,p in ipairs(tri) do test(p) end end
end
local function walk(x, y, turn, canMiss, prior)
    local m=matrix(x,y,3,turn)
    local d={n=1,kinds={1},flat={0,0,0,6,2,2}}
    local c={0,x-10,y,3,0,0,0,3}
    local st={x=x,y=y-3,vx=20,vy=0,c=c,steps=prior}
    for _=1,4 do K.Walk(actor1,st,d,{m},now) c[2]=x end
    if not canMiss then assert(st.steps==(prior or 0)+1) end
    return st.steps or 0
end
local tests={}
local function visible(x,y)
    local mark
    for _,t in ipairs(triangles) do
        local pos,neg=true,true
        for i=1,3 do
            local a,b=t[i],t[i%3+1]
            local q=(b.x-a.x)*(y-a.y)-(b.y-a.y)*(x-a.x)
            pos,neg=pos and q>1e-6,neg and q< -1e-6
        end
        if pos or neg then assert(not mark,"wet patch drawn twice") mark=t[1] end
    end
    return mark
end
function tests.still()
    for i=0,7199 do
        now=100+i/120
        drop((i%2==0 and not actor1.gone) and actor1 or actor2, i%2,0)
        view()
        if i==3600 then actor1.gone=true end
        assert(K.count==1,"overlapping owners left more than one puddle")
    end
    local m=K.marks[1]
    assert(m.a>8 and m.a<=16 and now-m.t0<.11,"growth capped but never refreshed")
    assert(calls+hulls<=720 and builds<60 and builds-releases==1)
    assert(K.stats.traces==calls+hulls and K.stats.merges==calls-1 and K.stats.triangles==#triangles)
    assert(K.stats.contents<600,"retested the whole puddle as it grew")
    now=now+46 view()
    assert(K.count==0 and builds==releases and #triangles==0)
    print("minute",calls,"lines",hulls,"hulls",builds,"meshes",K.stats.contents,"contents",K.stats.merges,"merges")
end
function tests.floors()
    drop(actor1,0,0,5)
    finish=10 now=now+.1 drop(actor1,0,0,15)
    assert(K.count==2,"same owner joined stacked floors")
    finish=0 now=now+.1 drop(actor2,0,0,5)
    assert(K.count==2)
end
function tests.platform()
    platform={x=0,y=0,z=12,id=7,turn=0,GetCreationID=function(s) return s.id end,
        IsDormant=function(s) return s.dormant end,GetNoDraw=function(s) return s.hidden end,
        GetWorldTransformMatrix=function(s) return matrix(s.x,s.y,s.z,s.turn) end}
    drop(actor1,5,0,30) view()
    visit(function(v) assert(math.abs(v.z-12)<.1,"landed below platform") end)
    platform.x,platform.y,platform.z,platform.turn=83,-4,40,math.pi*.5
    now=now+.03 view()
    visit(function(v) assert(math.abs(v.z-40)<.1 and math.abs(v.x-83)<5 and math.abs(v.y-1)<5,"lost local placement") end)
    assert(builds==1)
    now=now+.3 drop(actor2,83,1,60) view()
    assert(K.count==1,"receiver-local merge failed")
    platform.dormant=true view() assert(#triangles==0,"dormant surface was still visible")
    platform.dormant=false
    platform.id=8 now=now+.1 view()
    assert(#triangles==0,"index reuse restored an old mark")
    now=now+1.01 drop(actor1,81,-5,60) view()
    assert(K.count==1 and #triangles>0,"new platform lost its own first mark")
    platform.gone=true now=now+.3 view()
    assert(#triangles==0)
    now=now+1 view()
    assert(K.count==0 and builds==releases)
end
function tests.edges()
    slope=.33 wall=4 ledge=28
    for i=1,240 do now=now+.1 drop(actor1,0,0) view() end
    visit(function(p)
        assert(math.abs(p.z-slope*p.x)<.12,"left slope")
        assert(p.x<4,"passed through thin wall")
    end)
    K.Clear()
    for i=1,240 do now=now+.1 drop(actor2,24,0) view() end
    visit(function(p) assert(p.x<28,"spans ledge") end)
    assert(calls+hulls<=576)
end
function tests.platform_walls()
    local original, sweep = util.PointContents, util.TraceHull
    local function no() return false end
    local function part()
        return {IsPlayer=no, IsNPC=no, IsNextBot=no, IsRagdoll=no, GetNoDraw=no, IsDormant=no}
    end
    local passer=part()
    passer.IsPlayer=function() return true end
    local function wall(p)
        return p.x>=185 and p.x<186 and p.y>1.4 and p.y<4.2 and p.z>=.99 and p.z<20
    end
    for _, kind in ipairs({"platform brush", "rotated platform", "platform divider", "world divider", "raised rim"}) do
        K.Clear()
        platform = kind~="world divider" and part() or nil
        local turn = kind=="rotated platform"
        finish = platform and 0 or 1
        if platform then
            platform.x,platform.y,platform.z,platform.turn=turn and 0 or 180,0,1,0
            platform.GetCreationID=function() return 7 end
            platform.GetWorldTransformMatrix=function(s) return matrix(s.x,s.y,s.z,s.turn) end
        end
        if kind:find("divider") or kind=="raised rim" then
            divider = kind=="raised rim" and platform or part()
            divider.hits = wall
            util.PointContents = original
        else
            divider = nil
            util.PointContents=function(p) return wall(p) and CONTENTS_SOLID or original(p) end
        end
        local filtered = 0
        util.TraceHull = function(t)
            if t.mask==MASK_SOLID then
                assert(t.filter and not t.filter(actor1), "dripper blocked its own contact")
                assert(not t.filter(passer), "a passer-by blocked the sweep")
                if platform then assert(t.filter(platform), "ignored a raised rim on the support") end
                filtered=filtered+1
            end
            return sweep(t)
        end
        local initial, counts = calls+hulls, {}
        for i=1,140 do
            now=now+.12
            if turn and i==3 then
                assert(K.marks[1].room>5,"fixture must test clearance after moving")
                platform.x,platform.turn=180,math.pi*.5
            end
            drop(actor1,turn and i<=2 and 0 or 180,0)
            view()
            counts[i]=calls+hulls-initial
            assert(counts[i]-(counts[i-9] or 0)<=12,"exceeded rolling trace cap")
        end
        assert(visible(180.27,.12),kind.." lost supported contact")
        assert(not visible(187,2.3),kind.." leaked past a narrow wall")
        visit(function(p) assert(p.x<185,kind.." failed to stop at the wall") end)
        assert(K.stats.traces==calls+hulls-initial and K.stats.hulls>0,"unpaid platform probes")
        if divider then assert(filtered>0, "no solid prop sweep") end
        K.Clear()
        now=now+1.1 walk(180,0,0) view()
        visit(function(p) assert(p.x<185,kind.." left a sole across the wall") end)
    end
end
function tests.platform_growth()
    platform={x=0,y=0,z=1,id=7,turn=0,GetCreationID=function(s) return s.id end,
        IsDormant=function() return false end,GetNoDraw=function() return false end,
        GetWorldTransformMatrix=function(s) return matrix(s.x,s.y,s.z,s.turn) end}
    local counts={}
    for i=1,300 do
        now=now+.12
        drop(actor1,0,0)
        view()
        counts[i]=calls+hulls
        assert(counts[i]-(counts[i-9] or 0)<=12, "open platform trace cap")
    end
    assert(K.stats.traces==calls+hulls and K.count==1 and K.marks[1].a==16, "open platform stopped growing")
    local before=hulls
    for i=1,80 do now=now+.12 drop(actor1,0,0) view() end
    assert(hulls==before, "retested a full puddle without growth")
end
function tests.walls()
    local original=util.PointContents
    for _,grade in ipairs({0,.33}) do
        slope=grade
        for _,bounds in ipairs({{5,6,1.5,4.5},{2.3,2.65,-40,40},{-6,-5,-4.5,-1.5}}) do
            K.Clear()
            local x0,x1,y0,y1=unpack(bounds)
            util.PointContents=function(p)
                if p.x>=x0 and p.x<x1 and p.y>=y0 and p.y<y1 and p.z<20 then return CONTENTS_SOLID end
                return original(p)
            end
            local before=calls+hulls
            for i=1,100 do now=now+.11 drop(actor1,0,0) view() end
            assert(visible(.27,.12),"wall erased a supported spot")
            assert(not visible(x0>0 and x1+.5 or x0-.5,(y0+y1)*.5+.01),"wet through a wall")
            visit(function(p) assert(x0>0 and p.x<x0 or x1<0 and p.x>x1,"wet beyond wall") end)
            assert(calls+hulls-before<=132,"wall exhausted the trace budget")
        end
    end
end
function tests.fade()
    W.WetSeconds=function() return 5 end
    walk(0,0,0)
    now=now+.05 walk(0,0,math.pi*.5)
    now=now+.25 view()
    now=now+2 walk(0,0,0) view()
    assert(K.count==2 and visible(.27,.12).alpha>=205,"fresh sole stayed hidden")
    now=now+.21 view()
    local before=visible(.27,.12).alpha
    assert(before>=180 and K.marks[2].shown<10,"fading sole still wins")
    now=now+.21 view()
    local after=visible(.27,.12).alpha
    assert(K.count==1 and after<before and before-after<25,"expired sole caused a pop")
end
function tests.notch()
    local original=util.PointContents
    for _,grade in ipairs({0,.33}) do
        slope=grade
        for _,side in ipairs({1,-1}) do
            K.Clear()
            util.PointContents=function(p)
                if p.x*side>6 and p.y>.5 and p.y<5.4 and p.z>-80 then return 0 end
                return original(p)
            end
            for i=1,100 do now=now+.11 drop(actor1,0,0) view() end
            assert(visible(.27,.12),"no spot on the supported side")
            for _,p in ipairs({{8,2},{10,3},{12.5,4}}) do
                assert(not visible(side*p[1],p[2]),"unsupported mark over a notch")
            end
        end
    end
end
function tests.midfade()
    W.WetSeconds=function() return 5 end
    walk(0,0,0) view()
    now=now+1 walk(0,0,math.pi*.5,false,7) view()
    local before=visible(.27,.12).alpha
    assert(before==126,"lost stronger initial contact")
    for _,t in ipairs({102.05,102.26,102.47,102.68}) do
        now=t view()
        local actual=visible(.27,.12).alpha
        local strongest=math.max(210*(1-(now-100)/2.5),105*(1-(now-101)/2.5))
        assert(math.abs(actual-strongest)<2 and actual<=before,"weaker crossing hides wet ground")
        before=actual
    end
end
function tests.pool()
    for i=1,140 do now=now+.11 drop(actor1,0,0) view() end
    assert(K.marks[1].a==16)
    walk(10,0,0) walk(10,0,math.pi*.5)
    now=now+.25 view()
    assert(K.count==3)
    local wet=visible(5.7,1.75)
    assert(wet and wet.cell==3 and wet.alpha>=225,"a transparent margin cut a hole in the puddle")
    local low=builds
    for i=1,80 do now=now+.11 drop(actor2,0,0) view() end
    assert(builds-low<=10,"reclipped saturated drips on every contact")
    assert(visible(5.7,1.75).cell==3)
    assert(calls+hulls<=math.ceil((now-100)*12)+2)
end
function tests.rewet()
    -- Which mark the floor at x shows. The mesh holds the marks' triangles one after the other.
    local function owner(x)
        local corner,n=assert(visible(x,.13),"dry between two puddles"),0
        for _,m in ipairs(K.marks) do for _=1,m.triangles do
            n=n+1
            if triangles[n][1]==corner then return m end
        end end
    end
    for i=1,300 do now=now+.11 drop(actor1,i%2*22,0) view() end
    local right,left=K.marks[1],K.marks[2]
    assert(K.count==2 and left.a==16 and right.a==16 and left.alpha==235 and right.alpha==235,"two full puddles")
    now=now+.6 drop(actor1,0,0)
    now=now+.2 drop(actor1,22,0)
    now=now+.21 view()
    assert(left.alpha==235 and right.alpha==235 and owner(11.1)==right,"the fresher puddle has the floor they share")
    now=now+.1 drop(actor1,0,0) view()
    assert(owner(11.1)==right,"one drip clipped both again at once")
    now=now+.6 view()
    assert(owner(11.1)==left and right.covered,"the last drip's puddle stays cut out under the drier one")
    -- Drips that go on, now here and now there, still clip the pair twice a second at most.
    local before=builds
    for i=1,600 do
        now=now+1/120
        if i%13==0 then drop(actor1,i%2*22,0) end
        view()
    end
    assert(builds-before<=11,"reclipped rapid drips "..builds-before.." times in five seconds")
end
function tests.platform_budget()
    for i=0,420 do now=100+i/120 drop(actor1,0,0) view() end
    platform={x=50,y=0,z=1,id=7,turn=0,GetCreationID=function(s) return s.id end,
        IsDormant=function() return false end,GetNoDraw=function() return false end,
        GetWorldTransformMatrix=function(s) return matrix(s.x,s.y,s.z,s.turn) end}
    for i=1,1680 do
        now=103.5+i/120
        drop(actor1,0,0)
        if i%120==0 then walk(50,0,0) end
        view()
    end
    assert(K.count==2 and K.stats.receivers==2 and K.stats.steps==14)
    assert(K.stats.traces+K.stats.steps==calls+hulls and K.stats.traces<=210)
    now=now+2
    -- Each impression takes a sweep and four corners. A third must wait for more room.
    local probes=K.stats.traces
    for _,x in ipairs({36,43}) do walk(x,0,0) end
    assert(walk(57,0,0,true)==0,"unconfirmed sole spent a step")
    assert(K.stats.traces-probes==10,"a refused check spent sweep room")
    now=now+1.1 walk(57,0,0) walk(64,0,0) view()
    assert(K.count==6)
    -- A close wall needs one extra sweep for a reduced impression under the same drip pressure.
    K.Clear()
    local base = util.PointContents
    util.PointContents=function(p)
        if p.x>=55 and p.x<56 and p.y>1.4 and p.y<4.2 and p.z>=.99 and p.z<20 then return CONTENTS_SOLID end
        return base(p)
    end
    local accepted=false
    for i=1,1200 do
        now=now+1/120
        drop(actor1,0,0)
        if i>420 and i%120==0 and walk(50,0,0,true)>0 then accepted=true end
        view()
    end
    assert(accepted and K.count==2, "steady drips starved the extra sweep near a wall")
    assert(K.stats.traces<=120, "pending sole exceeded its allowance")
end
function tests.planted()
    platform={x=0,y=0,z=1,id=7,turn=0,GetCreationID=function(s) return s.id end,
        IsDormant=function() return false end,GetNoDraw=function() return false end,
        GetWorldTransformMatrix=function(s) return matrix(s.x,s.y,s.z,s.turn) end}
    actor1.GetGroundEntity=function() return platform end
    local d={n=1,kinds={1},flat={0,0,0,6,2,2}}
    local c={0,0,0,3,0,0,0,3}
    local st={x=0,y=-3,vx=66,vy=0,c=c}
    for i=1,135 do
        now=100+i/66
        platform.x,platform.turn=math.min(132,i),math.min(132,i)*.035
        local u=i==1 and 0 or i<=66 and 10 or -6
        local dx,dy=rotate(u,0,platform.turn)
        c[2],c[3]=platform.x+dx,dy
        st.x,st.y=c[2],c[3]-3
        K.Walk(actor1,st,d,{matrix(c[2],c[3],3,platform.turn)},now)
        view()
        if i==66 then
            assert(st.steps==1 and K.stats.steps==1 and K.count==1,"lost plant on moving floor")
            assert(math.abs(K.marks[1].x-10)<.001 and K.marks[1].ux>.99)
        end
    end
    assert(st.steps==2 and K.stats.steps==2 and K.count==2,"platform motion was a new step")
    assert(math.abs(K.marks[2].x+6)<.001 and K.marks[2].ux<-.99,"toe direction ignored local travel")
end
function tests.overlap()
    walk(47,0,0) walk(47,0,math.pi*.5) walk(47,0,0)
    view()
    assert(K.count==2,"must merge a repeated sole but keep its crossing")
    local function inside(t,x,y)
        local pos,neg=true,true
        for i=1,3 do
            local a,b=t[i],t[i%3+1]
            local q=(b.x-a.x)*(y-a.y)-(b.y-a.y)*(x-a.x)
            pos,neg=pos and q>1e-6,neg and q< -1e-6
        end
        return pos or neg
    end
    local function coverage(x,y)
        local n=0
        for _,t in ipairs(triangles) do if inside(t,x,y) then n=n+1 end end
        return n
    end
    for x=-6.17,6.2,.149 do for y=-6.12,6.2,.153 do
        local along,across=math.max(math.abs(x),math.abs(y)),math.min(math.abs(x),math.abs(y))
        local n=coverage(x+47,y)
        assert(n<=1,"layers at a crossing")
        if along<6 and across<.49 then assert(n==1,"lost a toe or heel") end
        if along>6.05 or across>1.54 then assert(n==0,"the sole's clear margin masked the floor") end
    end end
    drop(actor1,51,0) now=now+.22 drop(actor2,56,0) view()
    assert(K.count==4,"keep both neighbouring drops")
    local samples=0
    for x=39.017,61,.151 do for y=-7.03,7,.157 do
        local n=coverage(x,y)
        assert(n<=1,"more than one wet layer")
        samples=samples+n
    end end
    assert(samples>2000,"lost all the print detail")
    W.source=true view()
    W.source=false view()
    assert(builds==2,"switch rebuilt static geometry")
    hooks.PostCleanupMap()
    assert(K.count==0 and builds==releases)
end
function tests.budget()
    for i=1,340 do
        now=now+.11
        drop(actor1,30*i,0) view()
        assert(K.count<=160 and builds-releases<=1)
    end
    assert(K.count==160,"did not use existing room")
    K.Clear()
    for i=0,159 do
        now=now+.11
        drop(actor1, 4*(i%16), 4*math.floor(i/16))
    end
    view()
    assert(K.count==160 and #triangles==K.stats.triangles and #triangles>320 and #triangles<=160*48)
    local before=builds
    for i=1,50 do view() end
    assert(builds==before,"a still camera rebuilt the same mesh")
    local n=calls
    W.Share=function() return 0 end
    drop(actor2,20,0)
    assert(calls==n)
    K.Clear()
    assert(K.count==0 and builds==releases)
    W.Share=function() return 1 end
    W.WetSeconds=function() return 5 end
    drop(actor1,0,0) view() local initial=K.marks[1].shown
    now=now+.21 view() assert(K.marks[1].shown<initial,"short drying time did not fade")
    now=now+2.5 view() assert(K.count==0 and builds==releases)
end
assert(tests[case])()
print("PASS "..case)
