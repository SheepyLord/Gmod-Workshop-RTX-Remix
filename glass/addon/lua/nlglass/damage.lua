-- MIT. Every server cause becomes this one impact representation, in the pane frame. A client uses D.Touching alone.
local D={BULLET_ENERGY=150000,PUNT_ENERGY=200000,TOUCH_MASS=6}
local F,G,C=NLGlass.Fracture,NLGlass.Geometry,NLGlass.Config
local function valid(e) return IsValid(e) end
function D.Mass(ent,physics)
    if valid(physics) then return math.Clamp(physics:GetMass(),0.1,50000) end
    if valid(ent) then
        local phys=ent:GetPhysicsObject()
        if valid(phys) then return math.Clamp(phys:GetMass(),0.1,50000) end
    end
    return C.Number("rtx_glass_player_mass",85)
end
-- What comes through leaves a hole of its own shape: up to eight discs in the pane's plane, x, y and radius, where the
-- parts of a body (or a prop, or a player's hull) will cross it. Quantized as the message carries them, so that the
-- server and every client cut the same hole.
D.MAX_PARTS=8
local function disc(parts,x,y,radius)
    if x~=x or y~=y or math.abs(x)>8000 or math.abs(y)>8000 then return end
    parts[#parts+1]={x=F.Snap(x),y=F.Snap(y),r=math.Clamp(math.Round(radius*4),4,255)/4}
end
local function merge(parts) -- two that lie together become one, until the message holds them
    while #parts>D.MAX_PARTS do
        local first,second,least=1,2,math.huge
        for i=1,#parts-1 do for j=i+1,#parts do
            local a,b=parts[i],parts[j]
            local size=math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)+a.r+b.r
            if size<least then first,second,least=i,j,size end
        end end
        local a,b=parts[first],parts[second]
        local distance=math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
        local radius=math.max(a.r,b.r,(distance+a.r+b.r)/2)
        table.remove(parts,second) table.remove(parts,first)
        disc(parts,(a.x*a.r+b.x*b.r)/(a.r+b.r),(a.y*a.r+b.y*b.r)/(a.r+b.r),math.min(radius,48))
    end
    return parts
end
local function crossing(r,point,velocity) -- where a point that moves so meets the pane's plane, within a quarter of a second
    local p=G.LocalPoint(r.frame,point)
    local v=G.LocalVector(r.frame,velocity)
    local t=math.abs(v.z)>1 and math.Clamp(-p.z/v.z,0,0.25) or 0
    return p.x+v.x*t,p.y+v.y*t
end
local function shape(r,hitter,velocity,phys,at)
    local parts={}
    if not valid(hitter) then return parts end
    if hitter:IsPlayer() or hitter:IsNPC() then
        -- The hull is a box on the map's axes: where its eight corners cross the pane says how wide and how high it is seen
        -- there, slanted runs and walls at an angle included. Discs that cover that rectangle to its corners.
        local mins,maxs=hitter:GetCollisionBounds()
        local origin,x0,y0,x1,y1=at or hitter:GetPos(),math.huge,math.huge,-math.huge,-math.huge
        for i=0,7 do
            local x,y=crossing(r,origin+Vector(i%2<1 and mins.x or maxs.x,i%4<2 and mins.y or maxs.y,i<4 and mins.z or maxs.z),velocity)
            x0,y0,x1,y1=math.min(x0,x),math.min(y0,y),math.max(x1,x),math.max(y1,y)
        end
        local wide,tall=x1-x0,y1-y0
        local short,long=math.min(wide,tall),math.max(wide,tall)
        local count=math.Clamp(math.ceil(long/math.max(8,short*0.8)),1,D.MAX_PARTS)
        local radius=math.sqrt((short/2)^2+(long/count/2)^2)+0.5
        for i=1,count do
            local at=(i-0.5)/count
            disc(parts,wide>tall and x0+wide*at or (x0+x1)/2,wide>tall and (y0+y1)/2 or y0+tall*at,radius)
        end
        return parts
    end
    local count=hitter.GetPhysicsObjectCount and math.min(hitter:GetPhysicsObjectCount() or 0,32) or 0
    if count<2 then
        phys=valid(phys) and phys or hitter:GetPhysicsObject()
        if not valid(phys) or not phys.GetAABB then return parts end
        local lo,hi=phys:GetAABB()
        if not lo or not hi then -- a ball (PhysicsInitSphere, a combine ball) has no box
            local a,b=hitter:GetCollisionBounds()
            local x,y=crossing(r,hitter:WorldSpaceCenter(),velocity)
            disc(parts,x,y,math.min((b.x-a.x)*0.55+1,60))
            return parts
        end
        local size=hi-lo
        -- A box is as wide as what it shows the glass: along each of the pane's directions the most its half axes reach.
        local x,y=crossing(r,phys:LocalToWorld((lo+hi)*0.5),velocity)
        local a=G.LocalVector(r.frame,phys:LocalToWorldVector(Vector(size.x/2,0,0)))
        local b=G.LocalVector(r.frame,phys:LocalToWorldVector(Vector(0,size.y/2,0)))
        local c=G.LocalVector(r.frame,phys:LocalToWorldVector(Vector(0,0,size.z/2)))
        local wide,tall=math.abs(a.x)+math.abs(b.x)+math.abs(c.x),math.abs(a.y)+math.abs(b.y)+math.abs(c.y)
        local radius,far=math.min(wide,tall),math.max(wide,tall)
        local steps=math.Clamp(math.ceil(far/math.max(1,radius)),1,D.MAX_PARTS)
        for i=1,steps do
            local offset=steps>1 and (far-radius)*((i-1)/(steps-1)*2-1) or 0
            disc(parts,x+(wide>tall and offset or 0),y+(wide>tall and 0 or offset),math.min(radius*1.1+1,60))
        end
        return parts
    end
    for i=0,count-1 do
        local bone=hitter:GetPhysicsObjectNum(i)
        if valid(bone) then
            local lo,hi=bone:GetAABB()
            if lo and hi then
                local s={hi.x-lo.x,hi.y-lo.y,hi.z-lo.z} table.sort(s)
                local x,y=crossing(r,bone:LocalToWorld((lo+hi)*0.5),velocity)
                disc(parts,x,y,math.Clamp((s[2]+s[3])*0.25,2,14)+1.5)
            end
        end
    end
    return merge(parts)
end
-- nil, never an empty list: the message cannot tell the two apart, and server and clients would cut different holes.
function D.Parts(...)
    local parts=shape(...)
    if #parts>0 then return parts end
end
-- What stands behind the part that hits: a body is not its forearm. Every part counts by how much of the blow's speed it
-- has itself, so an arm that swings from a body at rest brings an arm.
function D.BodyMass(hitter,phys,velocity)
    local count=valid(hitter) and hitter.GetPhysicsObjectCount and math.min(hitter:GetPhysicsObjectCount() or 0,32) or 0
    local speed=velocity:LengthSqr()
    if count<2 or speed<1 then return D.Mass(hitter,phys) end
    local mass=0
    for i=0,count-1 do
        local bone=hitter:GetPhysicsObjectNum(i)
        if valid(bone) then
            local share=bone==phys and 1 or math.Clamp(bone:GetVelocity():Dot(velocity)/speed,0,1)
            mass=mass+bone:GetMass()*share
        end
    end
    return math.Clamp(math.max(mass,D.Mass(hitter,phys)),0.1,50000)
end
function D.Normalize(r,point,direction,energy,kind,attacker,inflictor)
    local p=G.LocalPoint(r.frame,point or r.frame.origin)
    -- Clamp to the nearest point on the convex outline, so engine damage positions of (0,0,0)
    -- or blast centres outside a window cannot create a fracture kilometres away.
    local poly=r.state.def.outline
    local inside=true
    for i,a in ipairs(poly) do local b=poly[i%#poly+1] if (b[1]-a[1])*(p.y-a[2])-(b[2]-a[2])*(p.x-a[1])<0 then inside=false end end
    if not inside then
        local distance,bx,by=math.huge,0,0
        for i,a in ipairs(poly) do
            local b=poly[i%#poly+1] local dx,dy=b[1]-a[1],b[2]-a[2]
            local t=math.Clamp(((p.x-a[1])*dx+(p.y-a[2])*dy)/math.max(0.001,dx*dx+dy*dy),0,1)
            local x,y=a[1]+t*dx,a[2]+t*dy
            local ds=(p.x-x)^2+(p.y-y)^2
            if ds<distance then distance,bx,by=ds,x,y end
        end
        p=Vector(bx,by,0)
    end
    direction=direction or Vector()
    if direction:LengthSqr()<0.001 then direction=G.WorldVector(r.frame,{0,0,1}) end
    local d=G.LocalVector(r.frame,direction:GetNormalized())
    r.nextSeed=(r.nextSeed*16807)%2147483647
    local function component(v) return F.Snap(math.Clamp(v,-1,1)) end
    return {x=F.Snap(p.x),y=F.Snap(p.y),dx=component(d.x),dy=component(d.y),dz=component(d.z),
        energy=math.Clamp(math.floor(energy or 0),0,2147483647),kind=kind or "blunt",seed=r.nextSeed,
        attacker=attacker,inflictor=inflictor}
end
function D.Fallback(r,breaker)
    local point,direction=r.frame.origin,Vector()
    if valid(breaker) then point=breaker:WorldSpaceCenter() direction=breaker:GetVelocity() end
    if direction:LengthSqr()<1 and valid(breaker) then direction=r.frame.origin-point end
    local energy=math.max(F.Threshold(r.state.def),0.5*D.Mass(breaker)*direction:LengthSqr())
    return D.Normalize(r,point,direction,energy,"blunt",breaker,breaker)
end
-- Where somebody looks meets the pane: many scripted weapons tell of a blow and not where it fell.
local function aimed(r,attacker)
    if not valid(attacker) or not attacker.EyePos or not attacker.GetAimVector then return end
    local from,way=attacker:EyePos(),attacker:GetAimVector()
    local p,v=G.LocalPoint(r.frame,from),G.LocalVector(r.frame,way)
    local t=math.abs(v.z)>0.01 and -p.z/v.z or -1
    if t>0 and t<4096 then return from+way*t end
end
-- A swung weapon is wider than the trace that tells of it, and what is left of a pane is narrow: the blow falls on the
-- nearest piece within its reach.
function D.Onto(r,impact,reach)
    local cells=r.state.cells
    if not r.state.open or F.Meets(cells,impact) then return end
    local x,y,far=F.Nearest(cells,impact.x,impact.y)
    if far<=reach then impact.x,impact.y=F.Snap(x),F.Snap(y) end
end
D.REACH={sharp=2,blunt=14}
function D.FromDamage(r,dmg)
    local attacker,inflictor=dmg:GetAttacker(),dmg:GetInflictor()
    local point,force=dmg:GetDamagePosition(),dmg:GetDamageForce()
    if point:LengthSqr()==0 then point=aimed(r,attacker) or r.frame.origin end
    local kind,scale="blunt",16000
    local punt=dmg:IsDamageType(DMG_PHYSGUN)
    if dmg:IsDamageType(DMG_BLAST) then kind,scale="blast",20000
    elseif dmg:IsDamageType(DMG_BULLET) or dmg:IsDamageType(DMG_BUCKSHOT) then kind,scale="sharp",12000
    elseif dmg:IsDamageType(DMG_CRUSH) then scale=12000 end
    local energy=dmg:GetDamage()*scale
    -- A bullet is a point of steel at 300 m/s, however little it hurts a person (GMod's pistol does 5): a third of what a
    -- window of 96 x 64 units holds. A graze by an add-on's harmless round stays harmless.
    if kind=="sharp" and dmg:GetDamage()>=1 then energy=math.max(energy,D.BULLET_ENERGY) end
    -- The gravity gun tells of a blow of one point, whatever stands before it.
    if punt then energy=math.max(energy,D.PUNT_ENERGY) end
    -- Tempered glass takes a shoulder better than window glass does, and nothing pointed: whatever goes through its skin
    -- lets all of it go.
    if r.state.def.kind=="tempered" then
        if kind=="sharp" then energy=energy*6 elseif dmg:IsDamageType(DMG_CLUB) then energy=energy*4 end
    end
    if force:LengthSqr()<0.001 and valid(attacker) then force=r.frame.origin-attacker:WorldSpaceCenter() end
    local impact=D.Normalize(r,point,force,energy,kind,attacker,inflictor)
    if kind=="sharp" then
        impact.speed=240
        -- Buckshot is told as one damage, at the place of its last grain: here are the others.
        local grains=r.grains
        if grains and grains.tick==engine.TickCount() and #grains>1 and r.state.open then
            impact.parts={}
            for i=1,math.min(#grains,D.MAX_PARTS) do disc(impact.parts,grains[i].x,grains[i].y,1) end
        end
    elseif punt then impact.speed=320 impact.parts={} disc(impact.parts,impact.x,impact.y,7)
    elseif kind=="blast" then impact.speed=math.Clamp(math.floor(180+dmg:GetDamage()*4),180,700)
    elseif dmg:IsDamageType(DMG_CRUSH) and valid(inflictor) and inflictor:IsRagdoll() then
        -- The active ragdoll tells a body's blow as damage before the engine moves it through.
        local velocity=inflictor:GetVelocity()
        if velocity:LengthSqr()<100 then velocity=force:GetNormalized()*120 end
        impact.speed=math.floor(math.Clamp(velocity:Length(),60,1000)) impact.parts=D.Parts(r,inflictor,velocity)
    else impact.speed=230 end
    if D.REACH[kind] then D.Onto(r,impact,D.REACH[kind]) end
    return impact
end
-- least: energy below which a contact is none of our business (nothing is returned, and little was asked).
function D.FromCollision(r,data,least)
    local hitter,phys=data.HitEntity,data.HitObject
    local their=data.TheirOldVelocity or (valid(phys) and phys:GetVelocity()) or (valid(hitter) and hitter:GetVelocity()) or Vector()
    local relative=their-(data.OurOldVelocity or Vector())
    if relative:LengthSqr()<1 and data.Speed and data.Speed>0 then relative=-(data.HitNormal or Vector(0,0,1))*data.Speed end
    local half=0.5*relative:LengthSqr()
    if least then
        -- Three questions first: no part of a body weighs more than eight times the one that touches.
        local count=valid(hitter) and hitter.GetPhysicsObjectCount and hitter:GetPhysicsObjectCount() or 1
        if half*D.Mass(hitter,phys)*(count>1 and count*8 or 1)<least then return end
    end
    local energy=half*D.BodyMass(hitter,phys,relative)
    if least and energy<least then return end
    local impact=D.Normalize(r,data.HitPos,relative,energy,"blunt",hitter,hitter)
    impact.speed=math.floor(math.Clamp(relative:Length(),1,1000)) impact.parts=D.Parts(r,hitter,relative,phys)
    return impact
end
function D.FromBody(r,body,velocity,point)
    if not valid(body) or not (body:IsPlayer() or body:IsNPC() or body:IsVehicle()) then return end
    velocity=velocity or body:GetVelocity()
    if velocity:LengthSqr()<1 then return end
    local normal=G.WorldVector(r.frame,{0,0,1})
    local speed=velocity:Dot(normal)
    if math.abs(speed)<C.Number("rtx_glass_player_break_speed",250) then return end
    point=point or body:WorldSpaceCenter()
    local p=G.LocalPoint(r.frame,point)
    if p.z*speed>0 then return end -- departing from the body's side of the pane
    local mins,maxs=body:GetCollisionBounds()
    local half=(maxs-mins)*0.5
    -- Players/NPCs use an axis-aligned movement hull; eye/yaw angles do not rotate that hull.
    local n=body:IsVehicle() and WorldToLocal(normal,angle_zero,Vector(),body:GetAngles()) or normal
    local width=math.abs(n.x)*half.x+math.abs(n.y)*half.y+math.abs(n.z)*half.z
    if math.abs(p.z)>r.state.def.thickness*0.5+width+1/32 then return end
    -- Touch uses an expanded trigger bound: a player wholly in a hole must not hit ghost glass.
    local inGlass=false
    for _,poly in ipairs(F.Remaining(r.state)) do
        local inside=true
        for i,a in ipairs(poly) do local b=poly[i%#poly+1] if (b[1]-a[1])*(p.y-a[2])-(b[2]-a[2])*(p.x-a[1])<0 then inside=false break end end
        if inside then inGlass=true break end
    end
    if not inGlass then return end
    local impact=D.Normalize(r,point,velocity,0.5*D.Mass(body)*velocity:LengthSqr(),"blunt",body,body)
    impact.speed=math.floor(math.Clamp(velocity:Length(),1,1000)) impact.parts=D.Parts(r,body,velocity)
    return impact
end
-- Somebody who moves through a frame, or along it, at any pace: what their hull meets of the glass within two ticks, with
-- the weight of an arm; running, with all of theirs. at: where they stand. pressed: what they have pushed with so far.
-- Answers the touch, the middle of the body and whether something gives way; nothing at all where no glass is met.
function D.Touching(r,body,at,velocity,pressed)
    local mins,maxs=body:GetCollisionBounds()
    local half=(maxs-mins)*0.5
    local normal=G.WorldVector(r.frame,{0,0,1})
    local step=velocity*(engine.TickInterval()*2)
    local origin=at+step
    local centre=origin+(mins+maxs)*0.5
    local p=G.LocalPoint(r.frame,centre)
    local width=math.abs(normal.x)*half.x+math.abs(normal.y)*half.y+math.abs(normal.z)*half.z
    if math.abs(p.z)>r.state.def.thickness*0.5+width+math.abs(step:Dot(normal))+0.5 then return end
    local parts=D.Parts(r,body,Vector(),nil,origin)
    if not parts then return end
    local speed=velocity:LengthSqr()
    local mass=speed>=C.Number("rtx_glass_player_break_speed",250)^2 and D.Mass(body) or D.TOUCH_MASS
    local touch={x=p.x,y=p.y,kind="blunt",energy=0.5*mass*speed+(pressed or 0),parts=parts,seed=1}
    if not F.Meets(r.state.cells,touch) then return end
    return touch,centre,F.Takes(r.state,touch)
end
-- The blow of that touch, or how hard they have pushed by now: whoever leans on loose glass has it out within a second,
-- and never what still holds.
D.PRESS=100000
function D.FromTouch(r,body,at,velocity)
    local now=CurTime()
    local push=r.touched[body]
    local pressed=push and now-push.at<0.3 and push.pressed or 0
    local touch,centre,takes=D.Touching(r,body,at,velocity,pressed)
    if not touch then return end
    if not takes then r.touched[body]={at=now,pressed=math.min(D.PRESS,pressed+(touch.energy-pressed)*0.3)} return end
    r.touched[body]=nil
    local impact=D.Normalize(r,centre,velocity,touch.energy,"blunt",body,body)
    impact.speed=math.floor(math.Clamp(velocity:Length(),1,1000)) impact.parts=touch.parts
    return impact
end
return D
