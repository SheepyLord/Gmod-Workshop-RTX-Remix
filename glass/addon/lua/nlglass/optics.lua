-- MIT. What the tool "Glass & Optics" makes things of, and how that is written down: the looks with nature's numbers, the short text that the server tells and that
-- saves and duplicates keep, and the slots that the looks in sight share. Server, client and tests have the same.
local O=NLGlass.OpticShapes
local floor,min,max,abs=math.floor,math.min,math.max,math.abs
-- LONGEST: letters of a text we read. METRE: a unit of the game, for weights and focal lengths (what people and things are measured by).
local X={VERSION=1,SLOTS=96,LONGEST=160,METRE=.0254,METAL=1,QUIET=2}
local function N(text) return text end -- (marks words for the translations)
local function srgb(...)
    local out={...}
    for i,v in ipairs(out) do out[i]=floor((v<=.0031308 and 12.92*v or 1.055*v^(1/2.4)-.055)*255+.5) end
    return out
end
-- index: how strongly it bends light, for yellow light (588 nm). dispersion: the index for blue (486 nm) less that for red (656 nm); both as measured on the real thing.
-- tint: the colour that white light has after so many units (distance) in it, sRGB; a metal: the colour that it mirrors (from its linear reflectance).
-- rough: percent. weight: kilograms a cubic metre. feel: how it sounds and slides. quiet: what holds a lens; its light on other things is not worked out.
X.Looks={
    {id="crown",name=N("Clear glass"),about=N("Window glass through and through. Light bends, gathers behind it, and has a little colour at its rims."),
        index=1.517,dispersion=.0081,tint={232,250,240},distance=200,rough=0,weight=2510,feel="glass"},
    {id="crystal",name=N("Lead crystal"),about=N("As in fine drinking glasses: it bends light more, and sparkles in colours."),
        index=1.62,dispersion=.017,tint={255,255,255},distance=400,rough=0,weight=3610,feel="glass"},
    {id="flint",name=N("Heavy flint glass"),about=N("The strongest rainbow of any real glass. Good for prisms."),
        index=1.755,dispersion=.0274,tint={255,249,222},distance=300,rough=0,weight=4790,feel="glass"},
    {id="diamond",name=N("Diamond"),about=N("Nothing clear bends light more. A cut stone throws flashes of every colour round itself."),
        index=2.417,dispersion=.0255,tint={255,255,255},distance=1000,rough=0,weight=3515,feel="glass"},
    {id="acrylic",name=N("Acrylic"),about=N("Clear plastic. It looks like glass and weighs half as much."),
        index=1.491,dispersion=.0086,tint={255,255,255},distance=400,rough=0,weight=1180,feel="glass"},
    {id="ice",name=N("Ice"),about=N("A little dull, a little blue, and slippery."),
        index=1.309,dispersion=.006,tint={212,236,252},distance=120,rough=3,weight=917,feel="ice"},
    {id="water",name=N("Water"),about=N("Bends light gently and is blue-green where it is thick."),
        index=1.333,dispersion=.006,tint={176,228,232},distance=150,rough=0,weight=998,feel="glass"},
    {id="red",name=N("Red glass"),index=1.52,dispersion=.0085,tint={214,18,24},distance=40,rough=0,weight=2540,feel="glass"},
    {id="amber",name=N("Amber glass"),index=1.52,dispersion=.0085,tint={255,150,18},distance=40,rough=0,weight=2540,feel="glass"},
    {id="green",name=N("Green glass"),index=1.52,dispersion=.0085,tint={24,168,66},distance=40,rough=0,weight=2540,feel="glass"},
    {id="blue",name=N("Blue glass"),index=1.52,dispersion=.0085,tint={26,70,222},distance=40,rough=0,weight=2540,feel="glass"},
    {id="violet",name=N("Violet glass"),index=1.52,dispersion=.0085,tint={122,38,204},distance=40,rough=0,weight=2540,feel="glass"},
    {id="frosted",name=N("Frosted glass"),about=N("Light comes through, but of what is behind it one sees only blurred colours."),
        index=1.517,dispersion=.0081,tint={255,255,255},distance=200,rough=35,weight=2510,feel="glass"},
    {id="mirror",name=N("Mirror (silver)"),about=N("Throws light back: the sun draws its shape on the wall as a bright patch."),
        metal=true,tint=srgb(.972,.960,.915),rough=0,weight=8000,feel="metal"},
    {id="gold",name=N("Polished gold"),about=N("A mirror with warm, golden light."),metal=true,tint=srgb(1,.782,.344),rough=3,weight=8000,feel="metal"},
    {id="copper",name=N("Polished copper"),about=N("A mirror with reddish light."),metal=true,tint=srgb(.955,.638,.538),rough=3,weight=8000,feel="metal"},
    -- What holds the lens of the magnifying glass. Nobody can choose these.
    {id="brass",metal=true,quiet=true,tint=srgb(.887,.789,.434),rough=12,weight=8000,feel="metal"},
    {id="grip",metal=true,quiet=true,tint=srgb(.045,.043,.042),rough=35,weight=8000,feel="metal"},
}
X.COLOURED=N("Light takes on its colour on the way through.")
X.ById={}
for _,p in ipairs(X.Looks) do X.ById[p.id]=p p.about=p.about or X.COLOURED end

-- The numbers of a look that somebody chose. index, rainbow: percent of the colours that the real thing has; r, g, b: its tint; density: how fast that comes, percent;
-- rough: percent; wall: units, 0 for what is solid.
function X.Look(id)
    local p=X.ById[id]
    return p and {id=id,index=p.index or 1.5,rainbow=100,r=p.tint[1],g=p.tint[2],b=p.tint[3],density=100,rough=p.rough,wall=0}
end
X.LIMITS={index={1,3,.001},rainbow={0,500,1},r={0,255,1},g={0,255,1},b={0,255,1},density={10,1000,1},rough={0,100,1},wall={0,16,.25}}
function X.CleanLook(look)
    local p=type(look)=="table" and X.ById[look.id]
    if not p or p.quiet then return end
    local out={id=p.id}
    for key,l in pairs(X.LIMITS) do
        local v=look[key]
        if type(v)~="number" or v~=v or abs(v)>1e9 then return end
        v=floor(v/l[3]+.5)*l[3]
        out[key]=min(l[2],max(l[1],key=="index" and floor(v*1000+.5)/1000 or v))
    end
    return out
end
-- One line for all of it: "1 crown 1.517 100 e8faf0 100 0 0", and for a body its shape and sizes behind that: " prism 90 44 60".
function X.Encode(look,shape,sizes)
    local text=string.format("%d %s %g %d %02x%02x%02x %d %d %g",X.VERSION,look.id,look.index,look.rainbow,look.r,look.g,look.b,look.density,look.rough,look.wall)
    if shape then
        text=text.." "..shape
        for _,v in ipairs(sizes) do text=text..string.format(" %g",v) end
    end
    return text
end
-- Nothing for what we did not write: every number is a plain one, there are as many as belong there, and each is within its limits or brought there.
function X.Decode(text)
    if type(text)~="string" or #text>X.LONGEST or text:find("[^%w%. ]") then return end
    local t={} for word in text:gmatch("%S+") do t[#t+1]=word end
    local function number(i) local word=t[i] return word and #word<=12 and word:match("^%d+%.?%d*$") and tonumber(word) or nil end
    if number(1)~=X.VERSION or not t[8] then return end
    local r,g,b=t[5]:match("^(%x%x)(%x%x)(%x%x)$")
    if not r then return end
    local look=X.CleanLook({id=t[2],index=number(3),rainbow=number(4),r=tonumber(r,16),g=tonumber(g,16),b=tonumber(b,16),density=number(6),rough=number(7),wall=number(8)})
    if not look then return end
    if not t[9] then return look end
    local shape=O.ById[t[9]]
    if not shape or #t-9~=#shape.sizes then return end
    local sizes={} for i=10,#t do sizes[i-9]=number(i) end
    sizes=O.Clean(t[9],sizes)
    if not sizes then return end
    return look,t[9],sizes
end

-- What the renderer is told of a look: flags, index, dispersion, red, green, blue (0 to 1), units until that colour, roughness, wall.
function X.Numbers(look)
    local p=X.ById[look.id]
    local r,g,b=look.r/255,look.g/255,look.b/255
    if p.metal then return X.METAL+(p.quiet and X.QUIET or 0),1.5,0,r,g,b,1,look.rough/100,0 end
    return 0,look.index,min(.2,p.dispersion*look.rainbow/100),r,g,b,p.distance*100/look.density,look.rough/100,look.wall
end
-- Kilograms of so many cubic units with so much outside. Metal counts as a shell half a unit thick: a solid block of it would weigh more than the engine's physics carry.
function X.Weight(look,volume,area)
    local p=X.ById[look.id]
    if p.metal then volume=min(volume,area*.5) elseif look.wall>0 then volume=min(volume,area*look.wall) end
    return min(5000,max(1,volume*X.METRE^3*p.weight))
end
-- What stands in for a look where nothing of ours is drawn: a material that every Garry's Mod has.
function X.StandIn(look)
    local p=X.ById[look.id]
    if p.metal then return look.id=="mirror" and "debug/env_cubemap_model" or "phoenix_storms/chrome" end
    return look.rough>=20 and "models/props_c17/frostedglass_01a" or "models/props_combine/health_charger_glass"
end
-- With a renderer that knows no slots: which of the glass add-on's own glasses comes nearest (tools/glass/materials.py). Nothing for a metal: it has none.
function X.Older(look)
    local p=X.ById[look.id]
    if p.metal then return end
    if look.rough>=20 then return "nlglass/frost" end
    local high,low=max(look.r,look.g,look.b),min(look.r,look.g,look.b)
    if high-low<48 then return high<140 and "nlglass/grey" or "nlglass/clear" end
    if look.r==high then return look.b>look.g+24 and "nlglass/blue" or "nlglass/bronze" end
    return look.g>=look.b and "nlglass/green" or "nlglass/blue"
end

-- What may be turned into glass or metal: things with a model. (No people, no weapons, no brush of the map, and no pane of the glass tool's.)
function X.IsBody(ent)
    local class=ent:GetClass()
    return class=="nlglass_optic" or class:sub(1,14)=="nlglass_optic_"
end
function X.CanTurn(ent)
    if not IsValid(ent) or ent:IsPlayer() or ent:IsNPC() or ent:IsWeapon() or ent.IsNextBot and ent:IsNextBot() then return false end
    if X.IsBody(ent) then return true end
    if ent:GetClass():sub(1,7)=="nlglass" then return false end
    return string.lower(ent:GetModel() or ""):sub(-4)==".mdl"
end

-- Where a body goes that somebody puts down: its place and angles. pose: which of its ways to stand (O.Poses).
function X.Put(shape,sizes,pose,trace,ply)
    local x,y,z,fx,fy,fz,ux,uy,uz=O.Place(shape,sizes,pose,trace.HitPos,trace.HitNormal,ply:EyePos())
    return Vector(x,y,z),Vector(fx,fy,fz):AngleEx(Vector(ux,uy,uz))
end
X.USUAL={prism="flint",gem="diamond"} -- what a body from the spawn menu is made of: what shows it best, else clear glass

-- The slots: X.SLOTS textures whose only job is a name, and the renderer knows what each stands for. A look keeps its slot for as long as somebody sees it, and HOLD
-- seconds more; one that nobody has seen for longest goes first. When all of them are in use, a new look gets the slot whose look is nearest to it.
X.HOLD=2
function X.Apart(a,b)
    local p,q=X.ById[a.id],X.ById[b.id]
    local colour=(abs(a.r-b.r)+abs(a.g-b.g)+abs(a.b-b.b))/255
    if (p.metal or false)~=(q.metal or false) or (p.quiet or false)~=(q.quiet or false) then return 100+colour end
    if p.metal then return colour*2+abs(a.rough-b.rough)/25 end
    local _,i,d,_,_,_,m=X.Numbers(a) local _,j,e,_,_,_,n=X.Numbers(b)
    return abs(i-j)*4+abs(d-e)*30+colour*2+abs(math.log(m/n))*.5+abs(a.rough-b.rough)/25+((a.wall>0)~=(b.wall>0) and 2 or 0)
end
function X.Slots(many)
    local S={all={},byKey={},changed=false}
    for i=1,many or X.SLOTS do S.all[i]={number=i-1,seen=-math.huge} end
    -- key: a text for the look, look: its numbers, now: seconds. Returns the slot, and true when it is new to it: the renderer has to be told first.
    function S.Take(key,look,now)
        local slot=S.byKey[key]
        if slot then slot.seen=now return slot,false end
        local best
        for _,s in ipairs(S.all) do
            if not s.key then best=s break end
            if s.seen<now-X.HOLD and (not best or s.seen<best.seen) then best=s end
        end
        if best then
            if best.key then S.byKey[best.key]=nil end
            best.key,best.look,best.seen,S.byKey[key],S.changed=key,look,now,best,true
            return best,true
        end
        local least=math.huge
        for _,s in ipairs(S.all) do local d=X.Apart(look,s.look) if d<least then best,least=s,d end end
        best.seen=now
        return best,false
    end
    function S.Clear() for _,s in ipairs(S.all) do s.key,s.look,s.seen=nil,nil,-math.huge end S.byKey={} S.changed=true end
    return S
end
return X
