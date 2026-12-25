-- MIT. Pure Lua 5.1: no engine globals, random(), trigonometry or platform-dependent hash order.
local F = {MAX_IMPACTS = 8, MAX_CELLS = 512, ANNEALED_CELLS = 200, TEMPERED_CELLS = 120, GRID = 1024, MIN_EDGE = 1/256}
local abs, floor, min, max, sqrt = math.abs, math.floor, math.min, math.max, math.sqrt
-- What is in this file runs when glass is struck, not every frame. LuaJIT took three times as long to compile it for the first
-- panes of a game as it takes to run it as it is, in the one frame that must not stall.
if jit and jit.off then jit.off(true, true) end
local function clamp(x, a, b) return max(a, min(b, x)) end
local function snap(x) return floor(x * F.GRID + 0.5) / F.GRID end
F.Snap = snap
function F.CellLimit(def)
    return min(F.MAX_CELLS,def.kind=="tempered" and F.TEMPERED_CELLS or F.ANNEALED_CELLS)
end

-- All products are exact integers below 2^53, including in a LuaJIT without the bit library.
function F.Generator(seed)
    seed = floor(abs(seed or 1)) % 2147483646 + 1
    return function(limit)
        seed = (seed * 16807) % 2147483647
        return limit and seed % limit or seed / 2147483647
    end
end

function F.Root(n)
    -- Integer square root: even velocities and ring selection avoid libm rounding differences. The machine's root is only
    -- where to begin: the answer is made of whole numbers.
    n = floor(n)
    if not (n > 0) then return 0 end
    local a = min(2147483647, floor(sqrt(n)))
    while a * a > n do a = a - 1 end
    while a < 2147483647 and (a + 1) * (a + 1) <= n do a = a + 1 end
    return a
end

function F.Area(poly)
    local a = 0
    for i, p in ipairs(poly) do
        local q = poly[i % #poly + 1]
        a = a + p[1] * q[2] - p[2] * q[1]
    end
    return a * 0.5
end

local function before(a, b) return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]) end
function F.Hull(points)
    local p = {}
    for i = 1, #points do local v = points[i] p[i] = {snap(v[1]), snap(v[2])} end
    table.sort(p, before)
    local hull, n = {}, 0
    -- The lower side forward, then the upper side back; low: where a side began and nothing more is taken away.
    local function add(v, low)
        while n > low do
            local a, b = hull[n-1], hull[n]
            if (b[1]-a[1])*(v[2]-a[2])-(b[2]-a[2])*(v[1]-a[1]) > 0 then break end
            hull[n] = nil n = n - 1
        end
        n = n + 1 hull[n] = v
    end
    for i = 1, #p do add(p[i], 1) end
    local lower = n
    for i = #p - 1, 1, -1 do add(p[i], lower) end
    hull[n] = nil
    -- Clipping can produce distinct snapped points a single wire step apart. The debris mesh
    -- rejects such edges; collapse them here, identically in collision, drawing and snapshots.
    local changed=true
    while changed and #hull>=3 do
        changed=false
        for i,a in ipairs(hull) do
            local j=i%#hull+1 local b=hull[j]
            if (a[1]-b[1])^2+(a[2]-b[2])^2<F.MIN_EDGE^2 then
                table.remove(hull,j) changed=true break
            end
        end
    end
    return hull
end

-- Sutherland-Hodgman against a CCW convex tile. Snap every intersection to the wire grid.
function F.Clip(poly, tile)
    local out = poly
    for j = 1, #tile do
        local a, b = tile[j], tile[j % #tile + 1]
        local ax, ay = a[1], a[2]
        local ex, ey = b[1]-ax, b[2]-ay
        local input, count, kept = out, #out, 0
        if count < 3 then return nil end
        out = {}
        local prev = input[count]
        local dp = ex*(prev[2]-ay)-ey*(prev[1]-ax)
        for i = 1, count do
            local cur = input[i]
            local dc = ex*(cur[2]-ay)-ey*(cur[1]-ax)
            if (dp >= 0) ~= (dc >= 0) then
                local t = dp / (dp - dc)
                kept = kept + 1 out[kept] = {snap(prev[1] + (cur[1]-prev[1])*t), snap(prev[2] + (cur[2]-prev[2])*t)}
            end
            if dc >= 0 then kept = kept + 1 out[kept] = cur end
            prev, dp = cur, dc
        end
    end
    -- Remove duplicate/collinear points before giving a convex to either physics engine.
    out = F.Hull(out)
    if #out >= 3 and F.Area(out) >= 0.02 then return out end
end

function F.Center(poly)
    local x, y = 0, 0
    for _, p in ipairs(poly) do x, y = x + p[1], y + p[2] end
    return {snap(x / #poly), snap(y / #poly)}
end

function F.Threshold(def)
    -- A hall's front is no fortress: past four times the reference area a pane gets no stronger.
    local areaScale = clamp(F.Root(abs(F.Area(def.outline)) * 10000 / 6144) / 100, 0.35, 2)
    local kindScale = def.kind == "tempered" and 3.5 or def.kind == "wired" and 2 or 1
    return clamp(floor(450000 * areaScale * def.thickness * def.thickness * def.strength * kindScale + 0.5),1,2000000000)
end
function F.Unit(def) return F.Threshold(def)/450000 end -- how a pane compares with a window of 96 x 64 units
function F.CrackFloor(def) return min(36000,max(1,floor(F.Threshold(def)*0.08))) end

-- Integer circle, linearly interpolated. Rays split the turn at uneven seeded gaps, so their
-- ordering cannot cross, and every ray has its own seeded ring radii: holes and crack rings come out
-- as irregular polygons with a varying number of sides, not one regular shape.
local circle = {{1024,0},{946,392},{724,724},{392,946},{0,1024},{-392,946},{-724,724},{-946,392},
    {-1024,0},{-946,-392},{-724,-724},{-392,-946},{0,-1024},{392,-946},{724,-724},{946,-392}}
local function direction(t)
    t = t % 16384
    local i, f = floor(t / 1024), t % 1024
    local a, b = circle[i+1], circle[(i+1)%16+1]
    return {(a[1]*(1024-f)+b[1]*f)/1024, (a[2]*(1024-f)+b[2]*f)/1024}
end

local function rings(def, hit)
    local r, limit = {0}, 1
    for _, p in ipairs(def.outline) do limit = max(limit, abs(p[1]-hit.x)+abs(p[2]-hit.y)) end
    local radius = max(0.75,def.piece_size * 0.14) -- crushed impact core, down to sub-unit shards
    local reach=limit*2+def.piece_size
    local budget=max(1,floor(F.CellLimit(def)/(hit.rays*2)))
    while r[#r] < reach do
        -- Keep the small impact rings. On an enormous pane the final ring stretches to the
        -- frame instead of adding more far-away pieces; one fresh cut always fits the budget.
        if #r>=budget then radius=reach end
        r[#r+1] = snap(radius)
        radius = radius * 2.15 + def.piece_size * 0.22
    end
    return r
end

-- Cracks as window glass has them: from a crushed heart daggers run outward between uneven rays, split now and then into
-- two, and are crossed by short cracks that do not line up from dagger to dagger. Each piece of the plan is a convex quad
-- (or a heart's triangle); neighbours share their corners, so the plan is an exact partition however it branches.
local function unit(x,y) local l=F.Root(floor((x*x+y*y)*1048576+0.5))/1024 return x/l,y/l end
local function point(x,y) return {snap(x),snap(y)} end
local function outside(outline,p)
    for i,a in ipairs(outline) do
        local b=outline[i%#outline+1]
        if (b[1]-a[1])*(p[2]-a[2])-(b[2]-a[2])*(p[1]-a[1])<0 then return true end
    end
    return false
end
local function emit(g,poly) -- a cell keeps the number of the ring its middle lies in: the hole rule asks for it
    local c=F.Center(poly) local d=(c[1]-g.x)^2+(c[2]-g.y)^2
    local radii=g.radii local ring=#radii-1
    for k=2,#radii do if d<radii[k]*radii[k] then ring=k-1 break end end
    g.out[#g.out+1]={poly=poly,ring=ring}
end
local function grow(g,p,ux,uy,q,vx,vy,step,depth) -- between two cracks: one cell, then go on, or a new crack between them
    local random=g.random
    local s,t=step*(700+random(700))/1000,step*(700+random(700))/1000
    -- The last one when both cracks have left the pane (a corner of it may lie between them), or when what this wedge may
    -- have would not hold another: every branch still waiting has one coming.
    local last=depth>=9 or #g.out+g.waiting+2>g.budget or step*2>=g.reach or (outside(g.outline,p) and outside(g.outline,q))
    if last then s,t=g.reach*2,g.reach*2 end
    local p2,q2=point(p[1]+ux*s,p[2]+uy*s),point(q[1]+vx*t,q[2]+vy*t)
    emit(g,{p,p2,q2,q})
    if last then return end
    local width=F.Root(floor(((p2[1]-q2[1])^2+(p2[2]-q2[2])^2)*1048576))/1024
    local more=step*(1500+random(900))/1000
    if width>g.spacing and random(100)<62 and #g.out+g.waiting+2<=g.budget then
        local k=(350+random(301))/1000
        local m=point(p2[1]+(q2[1]-p2[1])*k,p2[2]+(q2[2]-p2[2])*k)
        local dx,dy=unit(ux*(1-k)+vx*k,uy*(1-k)+vy*k)
        g.waiting=g.waiting+1
        grow(g,p2,ux,uy,m,dx,dy,more,depth+1)
        g.waiting=g.waiting-1
        grow(g,m,dx,dy,q2,vx,vy,more*(800+random(500))/1000,depth+1)
    else grow(g,p2,ux,uy,q2,vx,vy,more,depth+1) end
end
local function tiles(def, hit)
    local random,radii=F.Generator(hit.seed),rings(def,hit)
    local g={x=hit.x,y=hit.y,radii=radii,reach=radii[#radii],random=random,out={},outline=def.outline,waiting=0,spacing=def.piece_size*1.4}
    local n,gaps,dirs,total,at=hit.rays,{},{},0,0
    local offset=random(16384)
    -- Gap weights 5..13: the widest wedge of six rays stays under 110 degrees, so every quad stays convex.
    for i=1,n do gaps[i]=5+random(9) total=total+gaps[i] end
    for i=1,n do local d=direction(offset+floor(at*16384/total)) dirs[i]={unit(d[1],d[2])} at=at+gaps[i] end
    local core,start,middle=radii[2],{},point(hit.x,hit.y)
    for i,d in ipairs(dirs) do local r=core*(600+random(800))/1000 start[i]=point(hit.x+d[1]*r,hit.y+d[2]*r) end
    for i=1,n do g.out[#g.out+1]={poly={middle,start[i],start[i%n+1]},ring=1} end
    for i=1,n do
        local d,e=dirs[i],dirs[i%n+1]
        g.budget=#g.out+max(1,floor((F.CellLimit(def)-#g.out)/(n-i+1))) -- each wedge a fair share of the cells left
        grow(g,start[i],d[1],d[2],start[i%n+1],e[1],e[2],core*(2200+random(1800))/1000,1)
    end
    return g.out,radii
end

local function bounds(poly)
    local b = {math.huge, math.huge, -math.huge, -math.huge}
    for _, p in ipairs(poly) do b[1], b[2], b[3], b[4] = min(b[1],p[1]),min(b[2],p[2]),max(b[3],p[1]),max(b[4],p[2]) end
    return b
end
local function overlap(a,b) return a[1]<=b[3]+0.01 and b[1]<=a[3]+0.01 and a[2]<=b[4]+0.01 and b[2]<=a[4]+0.01 end

-- A shared edge may be subdivided by another cut; endpoint equality alone loses islands.
local function sharedEdge(a,b,c,d)
    local dx,dy=b[1]-a[1],b[2]-a[2]
    local scale=max(abs(dx),abs(dy))
    if scale<0.0004 then return false end
    if abs(dx*(c[2]-a[2])-dy*(c[1]-a[1]))>scale*0.008 or
       abs(dx*(d[2]-a[2])-dy*(d[1]-a[1]))>scale*0.008 then return false end
    local axis=abs(dx)>abs(dy) and 1 or 2
    return min(max(a[axis],b[axis]),max(c[axis],d[axis]))-max(min(a[axis],b[axis]),min(c[axis],d[axis]))>0.0004
end
local function touches(first,second)
    for i,a in ipairs(first) do for j,c in ipairs(second) do
        if sharedEdge(a,first[i%#first+1],c,second[j%#second+1]) then return true end
    end end
    return false
end

local function adjacency(cells)
    -- Sweep bounds once to build adjacency. The previous flood repeatedly compared every pair,
    -- including distant cells, on every Remaining() call.
    local order,adj={},{}
    for i=1,#cells do order[i]=i adj[i]={} end
    table.sort(order,function(a,b) return cells[a].bounds[1]<cells[b].bounds[1] or
        (cells[a].bounds[1]==cells[b].bounds[1] and a<b) end)
    for a=1,#order do
        local i=order[a] local c=cells[i]
        for b=a+1,#order do
            local j=order[b] local d=cells[j]
            if d.bounds[1]>c.bounds[3]+0.01 then break end
            if overlap(c.bounds,d.bounds) and touches(c.poly,d.poly) then
                adj[i][#adj[i]+1]=j adj[j][#adj[j]+1]=i
            end
        end
    end
    return adj
end
local function supported(def,cells)
    local keep,queue={},{}
    for i,c in ipairs(cells) do
        keep[i]=false
        if touches(c.poly,def.outline) then keep[i]=true queue[#queue+1]=i end
    end
    local adj=adjacency(cells)
    local cursor=1
    while queue[cursor] do
        for _,j in ipairs(adj[queue[cursor]]) do if not keep[j] then keep[j]=true queue[#queue+1]=j end end
        cursor=cursor+1
    end
    return keep,adj
end
-- How much of a cell's edge from a to b another polygon has too, and how long that edge is.
local function common(a,b,other)
    local dx,dy=b[1]-a[1],b[2]-a[2]
    local axis=abs(dx)>abs(dy) and 1 or 2
    local long=F.Root((dx*dx+dy*dy)*10000)/100
    local sum=0
    for j,c in ipairs(other) do
        local d=other[j%#other+1]
        if sharedEdge(a,b,c,d) then
            sum=sum+(min(max(a[axis],b[axis]),max(c[axis],d[axis]))-max(min(a[axis],b[axis]),min(c[axis],d[axis])))/max(0.001,abs(b[axis]-a[axis]))*long
        end
    end
    return sum,long
end
-- The share of its round by which a cell is held: by the frame, and by the cells beside it (their numbers, if they are known).
local function held(def,cells,i,beside)
    local c,round,support=cells[i],0,0
    if not beside then
        beside={}
        for j,d in ipairs(cells) do if j~=i and overlap(c.bounds,d.bounds) then beside[#beside+1]=j end end
    end
    for k,a in ipairs(c.poly) do
        local b=c.poly[k%#c.poly+1]
        local sum,long=common(a,b,def.outline)
        round,support=round+long,support+sum
        for _,j in ipairs(beside) do support=support+common(a,b,cells[j].poly) end
    end
    return support/max(0.001,round)
end
-- A sliver or a splinter: the engine's collision passes over what is thinner than a third of a unit, and nothing could hit it.
local function thin(poly)
    local longest=0
    for i,a in ipairs(poly) do local b=poly[i%#poly+1] longest=max(longest,(b[1]-a[1])^2+(b[2]-a[2])^2) end
    local area=F.Area(poly)
    return area<1.5 or area*area<longest*0.25
end

local function cell(poly,tags,id) return {poly=poly,tags=tags or {},id=id,center=F.Center(poly),bounds=bounds(poly)} end
local function copyTags(tags)
    local out={} for i=1,F.MAX_IMPACTS do out[i]=tags[i] end return out
end
local function cache(state,topologyChanged)
    if not state.polys or topologyChanged~=false then
        state.polys={} for _,c in ipairs(state.cells) do state.polys[#state.polys+1]=c.poly end
    end
    state.visualRevision=state.revision
end
-- Clip both sides of one seeded oblique line together: intersections are shared snapped
-- values, so recursive cuts cannot leave gaps or overlap. No trig or platform hash order.
local function cut(poly,n,d)
    local a,b={},{}
    for i,p in ipairs(poly) do
        local q=poly[i%#poly+1]
        local dp,dq=p[1]*n[1]+p[2]*n[2]-d,q[1]*n[1]+q[2]*n[2]-d
        if dp>=0 then a[#a+1]=p end
        if dp<=0 then b[#b+1]=p end
        if (dp<0 and dq>0) or (dp>0 and dq<0) then
            local t=dp/(dp-dq)
            local v={snap(p[1]+(q[1]-p[1])*t),snap(p[2]+(q[2]-p[2])*t)}
            a[#a+1]=v b[#b+1]=v
        end
    end
    a,b=F.Hull(a),F.Hull(b)
    if #a>=3 and #b>=3 and F.Area(a)>=0.2 and F.Area(b)>=0.2 then return a,b end
end
local function granular(def,hit)
    local cells={cell(def.outline)}
    local random=F.Generator(hit.seed+31337)
    -- Clumps as they fall out of a real pane, nine units across or more; each is hundreds of dice (debris_crumbs.lua).
    local wanted=min(F.CellLimit(def),max(4,math.ceil(F.Area(def.outline)/max(81,def.piece_size^2*1.3))))
    local function score(c)
        local dx,dy=c.center[1]-hit.x,c.center[2]-hit.y
        -- More, smaller granules by the impact. Away from it the annealed-like long rays
        -- give way to short, differently oriented cracks typical of tempered glass.
        return F.Area(c.poly)/(1+min(8,F.Root(dx*dx+dy*dy)/max(1,def.piece_size*2)))
    end
    cells[1].score=score(cells[1])
    while #cells<wanted do
        local index,best=1,-1
        for i,c in ipairs(cells) do if c.score>best then index,best=i,c.score end end
        if best<=0 then break end
        local c=cells[index]
        local a,b
        -- Tempered glass dices into compact granules. Of six seeded directions, cut across the
        -- cell's longest extent near its middle: a random direction alone often cuts along a long
        -- side and leaves slivers. A linear scan (no sort) keeps every client's choice identical.
        local options={}
        for k=1,6 do
            local n=direction(random(16384))
            local lo,hi=math.huge,-math.huge
            for _,p in ipairs(c.poly) do local v=p[1]*n[1]+p[2]*n[2] lo=min(lo,v) hi=max(hi,v) end
            options[k]={n,lo,hi,(400+random(201))/1000}
        end
        for _=1,6 do
            local pick,extent=1,-1
            for k,o in ipairs(options) do if o[3]-o[2]>extent then pick,extent=k,o[3]-o[2] end end
            local o=table.remove(options,pick)
            a,b=cut(c.poly,o[1],o[2]+(o[3]-o[2])*o[4])
            if a then break end
        end
        if a then
            cells[index],cells[#cells+1]=cell(a),cell(b)
            cells[index].score=score(cells[index]) cells[#cells].score=score(cells[#cells])
        else c.score=-1 end
    end
    return cells
end

-- Retain the subdivision tree. A complete old subtree can return to its exact convex parent,
-- even when no pair of its clipped children has a convex union. An incomplete subtree (a hole)
-- can never coarsen. Only live nodes/complete groups survive, so the tree is bounded by 2*cells-1.
local function descendants(cells,groups)
    local nodes,memo={},{}
    for _,c in ipairs(cells) do memo[c.id]={c.id} end
    for _,g in ipairs(groups) do nodes[g.id]=g end
    local function visit(id)
        if memo[id]~=nil then return memo[id] end
        local g=nodes[id] if not g then memo[id]=false return false end
        local out,complete={},true
        for _,child in ipairs(g.children) do
            local leaves=visit(child)
            if not leaves then complete=false else for _,leaf in ipairs(leaves) do out[#out+1]=leaf end end
        end
        memo[id]=complete and out or false return memo[id]
    end
    for _,g in ipairs(groups) do visit(g.id) end
    return memo
end
local function prune(cells,groups)
    local leaves=descendants(cells,groups) local live,out={},{}
    for _,c in ipairs(cells) do live[c.id]=true end
    for _,g in ipairs(groups) do if not live[g.id] and leaves[g.id] then out[#out+1]=g end end
    return out
end
local function distanceSquared(poly,hit)
    local inside,closest=true,math.huge
    for i,a in ipairs(poly) do
        local b=poly[i%#poly+1] local dx,dy=b[1]-a[1],b[2]-a[2]
        if dx*(hit.y-a[2])-dy*(hit.x-a[1])<0 then inside=false end
        local t=clamp(((hit.x-a[1])*dx+(hit.y-a[2])*dy)/max(0.000001,dx*dx+dy*dy),0,1)
        closest=min(closest,(hit.x-a[1]-t*dx)^2+(hit.y-a[2]-t*dy)^2)
    end
    return inside and 0 or closest
end
local function coarsen(cells,groups,hit,target,protect)
    local leaves=descendants(cells,groups)
    local order={}
    for _,g in ipairs(groups) do
        local distance=distanceSquared(g.poly,hit)
        if leaves[g.id] and distance>protect*protect then order[#order+1]={group=g,distance=distance} end
    end
    table.sort(order,function(a,b) return a.distance>b.distance or (a.distance==b.distance and a.group.id<b.group.id) end)
    local replacement,chosen,count={},{},#cells
    for _,entry in ipairs(order) do
        if count<=target then break end
        local g=entry.group local list=leaves[g.id] local available=true
        for _,id in ipairs(list) do if replacement[id] then available=false break end end
        if available then
            for _,id in ipairs(list) do replacement[id]=g end
            chosen[g.id]=true count=count-#list+1
        end
    end
    local out,emitted={},{}
    for _,c in ipairs(cells) do
        local g=replacement[c.id]
        if not g then out[#out+1]=c elseif not emitted[g.id] then
            emitted[g.id]=true out[#out+1]=cell(g.poly,g.tags,g.id)
        end
    end
    return out,prune(out,groups)
end

local function refine(def,cells,groups,nextID,hit,slot,radius)
    local cuts=tiles(def,hit)
    for _,tile in ipairs(cuts) do tile.bounds=bounds(tile.poly) end
    local near={hit.x-radius,hit.y-radius,hit.x+radius,hit.y+radius}
    local out,newGroups,changed={},{},false
    for _,g in ipairs(groups) do newGroups[#newGroups+1]=g end
    for _,c in ipairs(cells) do
        if c.tags[slot] or not overlap(c.bounds,near) then out[#out+1]=c else
            changed=true
            local children={}
            for _,tile in ipairs(cuts) do if overlap(c.bounds,tile.bounds) then
                local poly=F.Clip(c.poly,tile.poly)
                if poly then
                    local tags=copyTags(c.tags) tags[slot]=tile.ring
                    nextID=nextID+1 children[#children+1]=cell(poly,tags,nextID)
                end
            end end
            if #children==1 then children[1].id=c.id end
            if #children==0 then out[#out+1]=c end
            if #children>1 then
                local ids={} for _,child in ipairs(children) do ids[#ids+1]=child.id end
                newGroups[#newGroups+1]={id=c.id,poly=c.poly,tags=c.tags,children=ids}
            end
            for _,child in ipairs(children) do out[#out+1]=child end
        end
    end
    if not changed then return cells,groups,nextID end
    return out,newGroups,nextID
end

function F.New(def)
    local s={def=def,impacts={},damage=0,pending=0,retiredEnergy=0,revision=0,all=false,open=false,cells={cell(def.outline,{},1)},groups={},nextCellID=1}
    cache(s) return s
end

function F.Restore(def,impacts,damage,revision,all,cells,pending,retiredEnergy,groups,nextCellID,open)
    local s={def=def,impacts=impacts,damage=damage,revision=revision,all=all,open=open or false,
        pending=pending or 0,retiredEnergy=retiredEnergy or 0,cells={},groups=groups or {},nextCellID=nextCellID or 1}
    for _,c in ipairs(cells or {}) do s.cells[#s.cells+1]=cell(c.poly,c.tags,c.id) end
    assert(#s.cells<=F.MAX_CELLS,"glass snapshot exceeds cell bound")
    cache(s) return s
end
function F.Snapshot(s)
    -- Cells/impacts are immutable across Apply. A pre-break snapshot needs no fracture rebuild.
    return {def=s.def,impacts=s.impacts,damage=s.damage,revision=s.revision,all=s.all,open=s.open,cells=s.cells,
        pending=s.pending,retiredEnergy=s.retiredEnergy,visualRevision=s.visualRevision,groups=s.groups,nextCellID=s.nextCellID}
end

function F.Remaining(state)
    if not state.polys then -- also supports hand-constructed diagnostic fixtures
        local keep=supported(state.def,state.cells)
        state.polys={}
        for i,c in ipairs(state.cells) do if keep[i] and not state.all then state.polys[#state.polys+1]=c.poly end end
    end
    return state.polys
end

-- What still stands in as few convex polygons as the cuts allow, for the engine's collision, which takes a tenth of a
-- millisecond for each: where every part of an older cell is there, the older cell stands for them. Kept until a cell goes.
function F.Solids(state)
    local polys=F.Remaining(state)
    if state.solids and state.solidsOf==polys then return state.solids end
    local leaves,whole=descendants(state.cells,state.groups or {}),{}
    for _,g in ipairs(state.groups or {}) do if leaves[g.id] then whole[#whole+1]=g end end
    table.sort(whole,function(a,b) if #leaves[a.id]~=#leaves[b.id] then return #leaves[a.id]>#leaves[b.id] end return a.id<b.id end)
    local taken,out={},{}
    for _,g in ipairs(#polys==#state.cells and whole or {}) do
        local list=leaves[g.id]
        if not taken[list[1]] then for _,id in ipairs(list) do taken[id]=true end out[#out+1]=g.poly end
    end
    if #out==0 then out=polys else for _,c in ipairs(state.cells) do if not taken[c.id] then out[#out+1]=c.poly end end end
    state.solids,state.solidsOf=out,polys
    return out
end

-- The share of a cell's round that lies on the frame.
local function framed(def,poly)
    local round,support=0,0
    for i,a in ipairs(poly) do
        local sum,long=common(a,poly[i%#poly+1],def.outline)
        round,support=round+long,support+sum
    end
    return support/max(0.001,round)
end
-- How a piece leaves: what hit the glass takes the pieces it met with it, the small ones ahead of it and tumbling, the
-- large ones behind and slowly turning, all of them fanned out from the middle; what was only held by them topples out
-- of the frame the same way and falls. Never a piece against the blow (the user, R9: that was a fault).
-- whole: the pane is gone. Tempered glass turns white at once and stands a moment before it lets go, from the hit outwards.
-- late: seconds, by a piece's place in the list, that something held it on after what it hung on was gone.
local function fly(state,impact,removed,whole,late)
    local def,pieces=state.def,{}
    local tempered=whole and def.kind=="tempered"
    local stands=0
    if tempered then local random=F.Generator(impact.seed+13) stands=impact.kind=="sharp" and 120+random(200) or 20+random(50) end
    local transfer=def.velocity_transfer
    local speed=impact.speed and impact.speed>0 and impact.speed or min(650,F.Root(clamp(floor(impact.energy+0.5),0,2147483647)/2))
    local reach=impact.parts and def.piece_size*4 or def.piece_size*(impact.kind=="sharp" and 3 or 8)
    for i,c in ipairs(removed) do
        local random=F.Generator(impact.seed+i*977)
        local area=F.Area(c.poly)
        local size=F.Root(area*10000)/100
        -- What came through: the body part nearest to the piece, or the point of the hit.
        local ox,oy,gap=impact.x,impact.y,nil
        local dx,dy=c.center[1]-ox,c.center[2]-oy
        gap=F.Root((dx*dx+dy*dy)*10000)/100
        for _,p in ipairs(impact.parts or {}) do
            local px,py=c.center[1]-p.x,c.center[2]-p.y
            local d=max(0,F.Root((px*px+py*py)*10000)/100-p.r)
            if d<gap then gap=d if d>0 or p.r>0 then dx,dy=px,py end end
        end
        local delay=late and late[i] or nil
        local near=delay and 0 or max(0,1-gap/reach) near=near*near
        local light=clamp(1.3-size*0.06,0.55,1.3)*(850+random(301))/1000
        local forward=speed*near*light
        local length=max(1,F.Root((dx*dx+dy*dy)*10000)/100)
        local aside=forward*(250+random(201))/1000
        local topple=6+random(16) -- the rest leans out and falls
        if tempered then delay=(gap<=6 and impact.kind~="sharp") and 0 or min(700,stands+floor(gap*2.2)+random(70))/1000 end
        local vx,vy,vz=impact.dx*forward+dx/length*aside,impact.dy*forward+dy/length*aside,impact.dz*forward+(impact.dz<0 and -topple or topple)
        local whirl=clamp(900/max(1,size*size),12,720)*(0.25+0.75*near)
        pieces[i]={poly=c.poly,thickness=def.thickness,area=area,near=near,delay=delay,craze=tempered or nil,brittle=tempered or nil,
            velocity={vx*transfer,vy*transfer,vz*transfer},
            spin={(random(2001)-1000)/1000*whirl,(random(2001)-1000)/1000*whirl,(random(2001)-1000)/1000*whirl*0.6},seed=impact.seed+i}
    end
    return pieces
end
local function struck(parts,poly) -- does a cell stand in the way of what comes through?
    for i=1,#parts do if distanceSquared(poly,parts[i])<=parts[i].r*parts[i].r then return true end end
    return false
end
-- Whether a blow meets a piece: a bullet at a point, a fist or a crowbar by its width, a body by its shape. A blast meets all.
F.WIDTH={sharp=0.6,blunt=3}
local function meets(poly,impact)
    local width=F.WIDTH[impact.kind] or math.huge
    return distanceSquared(poly,impact)<=width*width or impact.parts~=nil and struck(impact.parts,poly)
end
function F.Meets(cells,impact)
    for i,c in ipairs(cells) do if meets(c.poly,impact) then return i end end
end
-- The place on what still stands that lies nearest to a point, and how far off it is.
function F.Nearest(cells,x,y)
    local bx,by,least=x,y,math.huge
    for _,c in ipairs(cells) do
        local inside=true
        for i,a in ipairs(c.poly) do
            local b=c.poly[i%#c.poly+1] local dx,dy=b[1]-a[1],b[2]-a[2]
            if dx*(y-a[2])-dy*(x-a[1])<0 then inside=false end
            local t=clamp(((x-a[1])*dx+(y-a[2])*dy)/max(0.000001,dx*dx+dy*dy),0,1)
            local px,py=a[1]+t*dx,a[2]+t*dy
            local d=(x-px)^2+(y-py)^2
            if d<least then bx,by,least=px,py,d end
        end
        if inside then return x,y,0 end
    end
    return bx,by,F.Root(floor(min(least,2^30)*10000))/100
end

-- What is left of a pane with a hole in it is loose glass in a frame, and no pane any more (ADR 0567): whatever is struck of it
-- cracks through and goes, sooner the less of its round still holds it, and what it held comes along or lets go a little later.
-- hold: what the last part of it counts, less where less than half of the pane is there to hold on to.
local function need(def,cells,i,unit,beside,hold)
    local x=max(0,held(def,cells,i,beside)-0.35)/0.65
    return unit*(1000+20*F.Area(cells[i].poly)+hold*x*x)
end
local function splinter(poly,x,y,random) -- cracks through one point, the more the larger the piece is
    local parts,area={poly},F.Area(poly)
    local lines=area<24 and 0 or area<90 and 1 or area<260 and 2 or area<700 and 3 or 4
    local turn=random(16384)
    for k=1,lines do
        local n=direction(turn+floor((k-1)*8192/lines)+random(1800))
        local d=n[1]*x+n[2]*y+(random(201)-100)/100
        local out={}
        for _,p in ipairs(parts) do
            local a,b=cut(p,n,d)
            if a then out[#out+1]=a out[#out+1]=b else out[#out+1]=p end
        end
        parts=out
    end
    return parts
end
-- What lay beside a piece that is gone: slivers go with it, the rest lets go by chance, sooner the looser it is.
local function loosen(def,cells,gone,random,chance)
    local left,falls,slivers={},{},{}
    for i,c in ipairs(cells) do
        local beside,loose=false,false
        for _,g in ipairs(gone) do if overlap(c.bounds,g.bounds) and touches(c.poly,g.poly) then beside=true break end end
        if beside then
            if thin(c.poly) then loose=true slivers[#slivers+1]=c
            else
                local h=held(def,cells,i)
                local share=(h<0.2 and 100 or h<0.35 and 60 or h<0.5 and 34 or h<0.65 and 12 or 0)*chance
                if F.Area(c.poly)>900 then share=share/3 end
                loose=random(100)<share
                if loose then falls[#falls+1]=c end
            end
        end
        if not loose then left[#left+1]=c end
    end
    for _,c in ipairs(slivers) do gone[#gone+1]=c end
    return left,falls
end
-- Takes out what fell with gone; answers what stands, and the seconds that each of the added ones waits.
local function settle(def,cells,gone,random,chance)
    local left,falls=loosen(def,cells,gone,random,chance)
    local keep,stands,late=supported(def,left),{},{}
    for i,c in ipairs(left) do if keep[i] then stands[#stands+1]=c else gone[#gone+1]=c end end
    for _,c in ipairs(falls) do gone[#gone+1]=c late[#gone]=(60+random(620))/1000 end
    return stands,late
end
-- Which of the pieces a blow meets it takes out, the loosest first, each for its share of the energy; what earlier blows have
-- done since the last piece went counts too, but a breath takes nothing. Answers their numbers and the energy they took, and
-- how many were met.
local function loose(state,impact)
    local def,cells=state.def,state.cells
    local unit,blast=F.Unit(def),impact.kind=="blast"
    local energy=clamp(floor(impact.energy+0.5),0,2147483647)
    local adj=blast and adjacency(cells) or nil
    local found,stands={},0
    for i,c in ipairs(cells) do
        stands=stands+F.Area(c.poly)
        if blast or meets(c.poly,impact) then found[#found+1]={index=i} end
    end
    local hold=160000*min(1,2*stands/F.Area(def.outline))
    for _,f in ipairs(found) do f.need=need(def,cells,f.index,unit,adj and adj[f.index],hold) end
    table.sort(found,function(a,b) if a.need~=b.need then return a.need<b.need end return a.index<b.index end)
    local random=F.Generator(impact.seed+421)
    local has,spent,taken=min(2147483647,state.damage+energy),0,{}
    for _,f in ipairs(found) do
        if blast then taken[f.index]=random(100)<energy*25/f.need or nil
        elseif f.need<=has-spent and energy*10>=f.need then taken[f.index]=true spent=spent+f.need end
    end
    return taken,spent,#found,random
end
function F.Takes(state,impact) return state.open and not state.all and state.def.kind=="annealed" and next((loose(state,impact)))~=nil end
local function strike(state,impact)
    local def,cells=state.def,state.cells
    local blast=impact.kind=="blast"
    local taken,spent,found,random=loose(state,impact)
    if found==0 then return {},false end -- through the hole
    if next(taken)==nil then return end
    local gone,left,nextID={},{},state.nextCellID
    for i,c in ipairs(cells) do
        if not taken[i] then left[#left+1]=c
        else
            local inside=distanceSquared(c.poly,impact)==0
            local x,y=inside and impact.x or c.center[1],inside and impact.y or c.center[2]
            for _,poly in ipairs(splinter(c.poly,x,y,random)) do
                nextID=nextID+1
                local part=cell(poly,c.tags,nextID)
                -- A bit of a large piece may hold on to the frame.
                local bit=not blast and not impact.parts and F.Area(poly)<80 and poly~=c.poly and random(100)<15
                if bit and framed(def,poly)>0.2 and not thin(poly) then left[#left+1]=part else gone[#gone+1]=part end
            end
        end
    end
    local stands,late=settle(def,left,gone,random,blast and 1.6 or 1)
    local pieces=fly(state,impact,gone,false,late)
    state.revision=state.revision+1
    state.retiredEnergy=min(2147483647,state.retiredEnergy+state.pending+clamp(floor(impact.energy+0.5),0,2147483647))
    state.damage,state.pending=0,0
    state.cells,state.all,state.open=stands,#stands==0,true
    state.groups=prune(stands,state.groups)
    state.nextCellID=nextID
    cache(state,true)
    return pieces,true,true,spent
end
-- Of a window that breaks whole some shards stay in the frame, more of them in its corners: impact.left of a hundred of those
-- that could, at most sixteen.
local function teeth(def,cells,impact)
    local list,stay={},{}
    local random=F.Generator(impact.seed+613)
    for i,c in ipairs(cells) do
        local area=F.Area(c.poly)
        if area>=4 and area<900 and not thin(c.poly) and distanceSquared(c.poly,impact)>(def.piece_size*1.5)^2 then
            local share=framed(def,c.poly)
            if share>0.12 and random(100)<impact.left*(share>0.45 and 1.7 or 1) then list[#list+1]=i end
        end
    end
    while #list>16 do table.remove(list,random(#list)+1) end
    for _,i in ipairs(list) do stay[i]=true end
    return stay
end
-- sheet: asked when all of a pane of tempered glass comes down; true: somebody else works its pieces out (the client's native world; the server
-- wants none), and all of it is one piece here.
function F.Apply(state, impact, forceAll, watchOnly, sheet)
    local threshold=F.Threshold(state.def)
    local energy=clamp(floor(impact.energy+0.5),0,2147483647)
    if state.all or (not forceAll and energy==0) then return {},false end
    if state.open and not forceAll and not watchOnly and state.def.kind=="annealed" then
        local pieces,accepted,broke,spent=strike(state,impact)
        if pieces then return pieces,accepted,broke,spent end
    end
    state.damage=min(2147483647,state.damage+energy)
    state.pending=min(2147483647,state.pending+energy)
    state.revision=state.revision+1
    if not forceAll and state.pending<F.CrackFloor(state.def) then return {},true,false end
    local accumulated=state.pending state.pending=0
    local hits={}
    for i,h in ipairs(state.impacts) do local copy={} for k,v in pairs(h) do copy[k]=v end hits[i]=copy end
    local nearest,dist,furthest,far=1,math.huge,1,-1
    for i,h in ipairs(hits) do
        local dx,dy=h.x-impact.x,h.y-impact.y
        local d=dx*dx+dy*dy
        if d<dist then nearest,dist=i,d end
        if d>far then furthest,far=i,d end
    end
    local cells,groups,nextID=state.cells,state.groups,state.nextCellID
    if #hits==0 or dist>1 then
        nearest=#hits<F.MAX_IMPACTS and #hits+1 or furthest
        if hits[nearest] then state.retiredEnergy=min(2147483647,state.retiredEnergy+hits[nearest].energy) end
        -- 6..10 rays by the seed, two more per 120,000 energy: no fixed number of sides
        hits[nearest]={x=snap(impact.x),y=snap(impact.y),energy=0,seed=impact.seed,
            rays=clamp(6+F.Generator(impact.seed+7)(5)+floor(accumulated/120000)*2,6,16),kind=impact.kind,hole=0,dx=impact.dx,dy=impact.dy,dz=impact.dz}
        local cleared={}
        for _,c in ipairs(cells) do
            if c.tags[nearest] then local tags=copyTags(c.tags) tags[nearest]=nil cleared[#cleared+1]=cell(c.poly,tags,c.id)
            else cleared[#cleared+1]=c end
        end
        cells=cleared
        local clearedGroups={}
        for _,g in ipairs(groups) do
            if g.tags[nearest] then local tags=copyTags(g.tags) tags[nearest]=nil
                clearedGroups[#clearedGroups+1]={id=g.id,poly=g.poly,tags=tags,children=g.children}
            else clearedGroups[#clearedGroups+1]=g end
        end
        groups=clearedGroups
    end
    local hit=hits[nearest]
    hit.energy=min(2147483647,hit.energy+accumulated)
    local broke=forceAll or (not watchOnly and state.damage>=threshold)
    local whole=forceAll or (broke and state.def.kind=="tempered")
    if state.def.kind~="tempered" then
        -- Refine just the contact neighbourhood. Extending every new ray through all old rings
        -- recreates the quadratic cross-cut explosion this bound is meant to avoid.
        local refined,newGroups,newID=refine(state.def,cells,groups,nextID,hit,nearest,state.def.piece_size)
        local limit=F.CellLimit(state.def)
        if #refined>limit then refined,newGroups=coarsen(refined,newGroups,hit,max(1,limit-32),state.def.piece_size*3) end
        if #refined>limit then refined,newGroups=coarsen(refined,newGroups,hit,limit,state.def.piece_size) end
        if #refined>limit then
            -- A pane with too many non-convex hole boundaries cannot be coarsened exactly. Release
            -- the remaining bounded topology rather than moving a hit or creating invisible glass.
            if watchOnly or not broke or state.def.kind=="wired" then
                -- A visual-only impact cannot release a pane just because a more detailed
                -- cut reached the cell cap. Simplify an intact topology, preserve real holes.
                local area=0 for _,c in ipairs(cells) do area=area+F.Area(c.poly) end
                if area>=F.Area(state.def.outline)-0.1 then
                    nextID=nextID+1
                    cells,groups={cell(state.def.outline,{},nextID)},{}
                    refined,newGroups,newID=refine(state.def,cells,groups,nextID,hit,nearest,state.def.piece_size)
                    cells,groups,nextID=refined,newGroups,newID
                end -- never replace a perforated topology with the original solid pane
            else whole,broke=true,true end
        else cells,groups,nextID=refined,newGroups,newID end
    elseif whole then
        if sheet and sheet(hit) then
            state.damage,state.impacts,state.cells,state.groups,state.all,state.open=0,hits,{},{},true,true
            cache(state,true)
            return {{poly=state.def.outline,thickness=state.def.thickness,area=F.Area(state.def.outline),near=1}},true,true
        end
        cells=granular(state.def,hit)
    end
    if broke then
        if not whole then
            local radii=rings(state.def,hit)
            -- A body or a prop leaves by its own shape (below); a blast or a bullet makes the hole its energy pays for.
            local force=F.Root(state.damage*100/max(1,threshold))
            local radius=state.def.piece_size*(impact.parts and 1+force/10 or 2+force/4)
            if state.def.kind=="wired" then radius=radius*0.5 end -- the net holds what is only cracked
            local oldHole=hit.hole
            for i=2,#radii do if radii[i]<=radius then hit.hole=max(hit.hole,i-1) end end
            hit.hole=min(#radii-1,max(oldHole+1,hit.hole,1))
        end
        state.damage=0
    end
    local candidates,removed,late={},{},nil
    local stay=whole and state.def.kind=="annealed" and (impact.left or 0)>0 and teeth(state.def,cells,impact) or {}
    local holeRadius=0
    if broke and not whole then local radii=rings(state.def,hit) holeRadius=radii[hit.hole+1] or 0 end
    for i,c in ipairs(cells) do
        local near=(c.center[1]-impact.x)^2+(c.center[2]-impact.y)^2<=holeRadius*holeRadius
        local ring=c.tags[nearest] or math.huge
        if whole and not stay[i] or (broke and not whole and (ring<=hit.hole or (not c.tags[nearest] and near) or (impact.parts and struck(impact.parts,c.poly)))) then removed[#removed+1]=c
        else candidates[#candidates+1]=c end
    end
    if broke and not whole and state.def.kind~="wired" then
        candidates,late=settle(state.def,candidates,removed,F.Generator(impact.seed+811),0.6)
    end
    local pieces=fly(state,impact,removed,whole,late)
    if not broke then candidates=cells end
    local changed=candidates~=state.cells
    state.impacts,state.cells,state.all=hits,candidates,#candidates==0
    state.open=state.open or #removed>0
    state.groups=whole and {} or (broke and prune(candidates,groups) or groups)
    state.nextCellID=nextID
    cache(state,changed)
    return pieces,true,broke
end

-- Which shard hangs by a thread: one that borders a hole and is held along less than half of its edge, the heavier and the
-- looser the sooner. Only the server asks; the answer travels as a cell's number.
function F.Weak(state,seed)
    if state.all or #state.cells<2 then return end
    local cells=state.cells
    local adj=adjacency(cells)
    local found={}
    for i,c in ipairs(cells) do
        local area=F.Area(c.poly)
        if area>=12 and area<=700 then
            local free=1-held(state.def,cells,i,adj[i])
            if free>0.5 then found[#found+1]={id=c.id,score=free*F.Root(area*100)} end
        end
    end
    if #found==0 then return end
    table.sort(found,function(a,b) if a.score~=b.score then return a.score>b.score end return a.id<b.id end)
    return found[1+F.Generator(seed)(min(4,#found))].id
end
-- That shard lets go, and with it whatever hung only on it. The same on server and clients.
function F.Release(state,id,seed)
    local removed,candidates={},{}
    for _,c in ipairs(state.cells) do if c.id==id then removed[1]=c else candidates[#candidates+1]=c end end
    if #removed==0 or state.all then return {} end
    state.revision=state.revision+1
    local keep,left=supported(state.def,candidates),{}
    for i,c in ipairs(candidates) do if keep[i] then left[#left+1]=c else removed[#removed+1]=c end end
    local center=removed[1].center
    local pieces=fly(state,{x=center[1],y=center[2],dx=0,dy=0,dz=seed%2==0 and 1 or -1,energy=0,speed=1,seed=seed,kind="blunt"},removed)
    for _,piece in ipairs(pieces) do piece.near=0 end -- nothing struck it: no spray
    state.cells,state.all,state.open=left,#left==0,true
    state.groups=prune(left,state.groups)
    cache(state,true)
    return pieces
end
return F
