-- MIT. "Glass & Optics" on a player's computer: the bodies' meshes, one for all of the same shape and size; the slots of the looks in sight (optics.lua) and the
-- renderer that is told what they stand for; and three ways to draw: the path tracer's, with a slot's texture; Source's, with the game's own glass or metal in the look's
-- colour; and plain glass for the moment in which one takes over from the other. Nothing of this runs while there is nothing to draw.
local X,O,C,Look=NLGlass.Optics,NLGlass.OpticShapes,NLGlass.Config,NLGlass.Look
local previous,had=NLGlass.OpticsClient,{}
if previous and previous.Clear then for index,r in pairs(previous.props) do had[index]=r.key end previous.Clear() end
-- DISTANCE: how far a body is drawn; BEHIND: what lies behind the eye as well, for its light may fall before it. GHOST: the slot of what the tool is about to put down;
-- it changes with every move of a slider, so nothing else has it. SOON: frames until a slot that got a new look is drawn with: the renderer takes the list with its next one.
local V={bodies={},list={},count=0,props={},looks=0,meshes={},DISTANCE=8192,BEHIND=3000,GHOST=X.SLOTS-1,SOON=2,tags={},lit={},known=nil,again=0,due=0,EVERY=.1}
NLGlass.OpticsClient=V
V.slots=X.Slots(X.SLOTS-1)
local ghost={slot={number=V.GHOST},at=-10} V.ghost=ghost
-- The package's own textures. (Whoever plays without them, on a server that has the package, sees the game's glass.)
V.Tagged=Look.Traced and file.Exists("materials/nlglass/optic/00.vtf","GAME")
local HOLDERS={brass=X.Look("brass"),grip=X.Look("grip")}

---------------------------------------------------------------- meshes
local function acquire(shape,sizes,detail)
    local key=shape.." "..table.concat(sizes," ")..(detail and " ghost" or "")
    local body=V.meshes[key]
    if not body then
        body={key=key,users=0,parts={},radius=0}
        for i,part in ipairs(O.Build(shape,sizes,detail)) do
            local o,n=part[2],part[3]
            for k=0,n-8,8 do body.radius=math.max(body.radius,o[k+1]^2+o[k+2]^2+o[k+3]^2) end
            body.parts[i]={kind=part[1],mesh=Look.Upload(o,n)}
        end
        body.radius=math.sqrt(body.radius) V.meshes[key]=body
    end
    body.users=body.users+1
    return body
end
local function release(body)
    if not body then return end
    body.users=body.users-1
    if body.users>0 then return end
    for _,part in ipairs(body.parts) do if part.mesh then part.mesh:Destroy() end end
    V.meshes[body.key]=nil
end

---------------------------------------------------------------- the renderer
-- The module that hands the list over (glass/native/optics.cpp). It is asked for when the first such thing is there. false: an older one, or none.
local function native()
    if V.module==nil then
        V.module=false
        if type(nlglass)~="table" and util.IsBinaryModuleInstalled and util.IsBinaryModuleInstalled("nlglass") then pcall(require,"nlglass") end
        if type(nlglass)=="table" and type(nlglass.SetOptics)=="function" then V.module=nlglass end
    end
    return V.module
end
-- known: whether the renderer takes looks. Then the slots' textures are what they stand for; if not, the glass add-on's older materials come nearest.
function V.Tell()
    V.slots.changed,V.again=false,math.huge
    local module=V.Tagged and native()
    if not module then V.known=false return end
    local rows,n={},0
    local function add(slot) if slot.look then n=n+1 rows[n]={slot.number,X.Numbers(slot.look)} end end
    for _,slot in ipairs(V.slots.all) do add(slot) end
    add(ghost.slot)
    local ok,why,later=module.SetOptics(rows)
    if ok and V.known==false then -- it takes them only now: what was drawn otherwise so far waits for the picture in which it has them
        for _,slot in ipairs(V.slots.all) do slot.ready=FrameNumber()+V.SOON end
    end
    V.known,V.why=ok==true,why
    if not ok and later then V.again=RealTime()+1 end -- (the renderer is not ready yet)
end

---------------------------------------------------------------- materials
-- model: for the engine's own drawing of a prop; else for a mesh of ours.
local function tag(number,model)
    local all=V.tags[model and 1 or 2] or {} V.tags[model and 1 or 2]=all
    if not all[number] then
        local t={["$basetexture"]=string.format("nlglass/optic/%02d",number),["$nocull"]="1"}
        if model then t["$model"]="1" end
        local name=string.format("nlglass_optic_%s_%02d",model and "prop" or "body",number)
        all[number]={name=name,material=CreateMaterial(name,model and "VertexLitGeneric" or "UnlitGeneric",t)}
    end
    return all[number]
end
-- Source's. One for each slot and for glass and metal each, whose colours follow the slot: a material once made is there until the game ends.
local function lit(slot)
    local look=slot.look
    local metal=X.ById[look.id].metal or false
    local all=V.lit[metal] or {} V.lit[metal]=all
    local m=all[slot.number]
    if not m then
        local t={["$basetexture"]="models/debug/debugwhite",["$model"]="1",["$envmap"]="env_cubemap",["$envmaptint"]="[.2 .2 .2]",["$color2"]="[1 1 1]"}
        if not metal then t["$translucent"],t["$alpha"]="1",".2" end
        local name=string.format("nlglass_optic_%s_%02d",metal and "metal" or "glass",slot.number)
        m={name=name,material=CreateMaterial(name,"VertexLitGeneric",t)} all[slot.number]=m
    end
    if m.look~=look then
        m.look=look
        local r,g,b=look.r/255,look.g/255,look.b/255
        local polish=1-look.rough/100
        if metal then
            m.material:SetVector("$color2",Vector(r*.3,g*.3,b*.3)) m.material:SetVector("$envmaptint",Vector(r*polish,g*polish,b*polish))
        else
            -- (as if a hand's breadth of it stood there: a strong colour hides more of what is behind)
            local depth=12/(X.ById[look.id].distance*100/look.density)
            r,g,b=math.max(r,.02)^depth,math.max(g,.02)^depth,math.max(b,.02)^depth
            m.material:SetVector("$color2",Vector(r,g,b)) m.material:SetVector("$envmaptint",Vector(.22*polish,.22*polish,.22*polish))
            m.material:SetFloat("$alpha",math.Clamp(.10+.5*(1-math.min(r,g,b))+.6*look.rough/100,.08,.85))
        end
    end
    return m
end
local older={}
local function plain(name) if not older[name] then older[name]={name=name,material=Material(name)} end return older[name] end
-- mode: 1 the path tracer, 2 Source, 3 neither for sure.
local function mode()
    if not Look.Traced then return 2 end
    return Look.source and 2 or Look.raster and 3 or 1
end
local function material(slot,model,now)
    if now==1 then
        if V.known then return tag(slot.number,model) end
        return plain(X.Older(slot.look) or X.StandIn(slot.look))
    end
    return now==2 and lit(slot) or plain(X.StandIn(slot.look))
end
local function take(look,key,now)
    local slot,new=V.slots.Take(key,look,now)
    if new then slot.ready=FrameNumber()+V.SOON end
    return slot
end

---------------------------------------------------------------- bodies
-- A copy of the server's collision, for traces (the tool's among them) and, where others play, for walking on it.
local function collide(r)
    local ent,parts=r.ent,{}
    for i,part in ipairs(O.Physics(r.shape,r.sizes)) do
        local points={} for k=1,#part,3 do points[#points+1]=Vector(part[k],part[k+1],part[k+2]) end
        parts[i]=points
    end
    ent:PhysicsInitMultiConvex(parts) ent:EnableCustomCollisions(true) ent:SetSolid(SOLID_VPHYSICS)
    r.at=nil
end
local function follow(r,at,turned)
    r.at,r.turned=at,turned
    r.x,r.y,r.z=at.x,at.y,at.z
    r.matrix:SetTranslation(at) r.matrix:SetAngles(turned)
    local phys=r.ent:GetPhysicsObject()
    if IsValid(phys) then phys:SetPos(at) phys:SetAngles(turned) phys:EnableMotion(false) phys:Sleep() end
end
-- What the server says it is now. (Its text is compared, not waited for: the engine tells a player's own computer of no change.)
local function read(r)
    local text=r.ent:GetOptic()
    if text==r.text then return end
    r.text=text
    local look,shape,sizes=X.Decode(text)
    if not shape then r.look=nil return end
    r.look,r.key=look,X.Encode(look)
    local form=shape.." "..table.concat(sizes," ")
    if form~=r.form then
        local body=acquire(shape,sizes) release(r.body)
        r.body,r.form,r.shape,r.sizes=body,form,shape,sizes
        collide(r)
    end
end
function V.Enter(ent)
    if V.bodies[ent] then return end
    local r={ent=ent,matrix=Matrix()}
    V.count=V.count+1 V.list[V.count],V.bodies[ent],r.place=r,r,V.count
    V.due=0
    V.Stir()
end
function V.Leave(ent)
    local r=V.bodies[ent] if not r then return end
    release(r.body) r.body=nil V.bodies[ent]=nil
    local last=V.list[V.count] V.list[r.place],last.place=last,r.place
    V.list[V.count]=nil V.count=V.count-1
    if V.count==0 then V.Settle() end
end

---------------------------------------------------------------- props
-- The server has given a prop the game's own glass or metal; here it is drawn with the slot's material over that. (Garry's Mod keeps to the server's material on
-- what is the server's: SetMaterial and SetSubMaterial do nothing here.) When it shows another material than that, another tool has painted it since: that holds.
-- The package's own fixes draw every prop with the server's material and, for the path tracer, without the engine's light on its corners. A prop of ours is drawn here
-- in the same way instead: RTXCustomDraw tells them so.
local over,unlit,drawn=render.MaterialOverride,render.SuppressEngineLighting,{}
local function draw_prop(ent,flags)
    local traced=V.by==1
    if traced then unlit(true) flags=bit.bor(flags or 0,STUDIO_STATIC_LIGHTING or 16) end
    over(drawn[ent]) ent:DrawModel(flags or 0) over()
    if traced then unlit(false) end
end
local function undress(r)
    local ent=r.ent
    r.shows=nil
    if not ent then return end
    drawn[ent]=nil
    if IsValid(ent) and ent.RenderOverride==draw_prop then ent.RenderOverride,ent.RTXCustomDraw=r.before,r.custom end
    r.before,r.custom=nil,nil
end
function V.Prop(index,text)
    local old,look=V.props[index],X.Decode(text)
    if old then V.props[index],V.looks=nil,V.looks-1 end
    if look then -- (what it shows of us stays until its new slot can be drawn with)
        V.props[index],V.looks={index=index,look=look,key=X.Encode(look),stand=X.StandIn(look),ent=old and old.ent,shows=old and old.shows,before=old and old.before,custom=old and old.custom},V.looks+1
        V.due=0 V.Stir()
    else
        if old then undress(old) end
        if V.looks==0 then V.Settle() end
    end
end
local function dress(r,now,frame,by)
    local ent=r.ent
    if not IsValid(ent) then ent=Entity(r.index) r.ent=ent if not IsValid(ent) then r.ent=nil return end end
    if ent:IsDormant() then return end
    local slot=take(r.look,r.key,now)
    if ent:GetMaterial()~=r.stand then
        if r.shows then undress(r) end
        return
    end
    if by==1 and slot.ready>frame then V.due=0 return end -- (as before until the renderer knows it)
    local want=material(slot,true,by)
    if want==r.shows then return end -- (whoever has laid another way to draw it over ours since keeps it)
    if ent.RenderOverride~=draw_prop then r.before,r.custom=ent.RenderOverride,ent.RTXCustomDraw end
    r.shows,drawn[ent],ent.RenderOverride,ent.RTXCustomDraw=want,want.material,draw_prop,true
end
net.Receive("nlglass_optic",function() local index=net.ReadUInt(13) V.Prop(index,net.ReadString()) end)
-- (all of them for whoever joins: client.lua asks for them together with the panes)
net.Receive("nlglass_optics",function() for _=1,net.ReadUInt(8) do local index=net.ReadUInt(13) V.Prop(index,net.ReadString()) end end)

---------------------------------------------------------------- what the tool is about to put down
-- Told in every picture in which the tool is in the hand; gone two pictures after the last. A new shape is coarse at first: while a slider moves there is one in each picture.
function V.Ghost(look,shape,sizes,at,turned)
    local g=ghost
    local key,form=X.Encode(look),shape.." "..table.concat(sizes," ")
    if not g.slot.look then g.slot.ready=FrameNumber()+V.SOON end
    if g.key~=key or not g.slot.look then g.key,g.slot.look=key,look V.slots.changed=true end
    if g.form~=form then
        local body=acquire(shape,sizes,.34) release(g.body)
        g.body,g.form,g.since,g.fine=body,form,RealTime(),false
    elseif not g.fine and RealTime()-g.since>.3 then
        local body=acquire(shape,sizes) release(g.body)
        g.body,g.fine=body,true
    end
    g.matrix=g.matrix or Matrix()
    g.matrix:SetTranslation(at) g.matrix:SetAngles(turned) g.x,g.y,g.z=at.x,at.y,at.z
    g.at=FrameNumber()
    V.Stir()
end
local function forget()
    release(ghost.body) ghost.body,ghost.form,ghost.key,ghost.slot.look=nil,nil,nil,nil
end

---------------------------------------------------------------- every picture
local think=C.Hook("Think","NLGlass.Optics",function()
    local now,frame,by=RealTime(),FrameNumber(),mode()
    if by~=V.by then -- the other renderer has just taken over: it is told again before anything is drawn with a slot
        V.by,V.slots.changed,V.due=by,true,0
        for _,slot in ipairs(V.slots.all) do slot.ready=frame+V.SOON end
    end
    local looks=now>=V.due -- (ten times a second is often enough to see what has changed)
    if looks then V.due=now+V.EVERY end
    for i=1,looks and V.count or 0 do
        local r=V.list[i]
        if IsValid(r.ent) then
            read(r) r.away=r.ent:IsDormant() or r.ent:GetNoDraw()
            if r.look and not r.away then
                r.slot=take(r.look,r.key,now)
                for k=2,#r.body.parts do local kind=r.body.parts[k].kind r[kind]=take(HOLDERS[kind],kind,now) end
            end
        else r.away=true end
    end
    if ghost.body and ghost.at<frame-1 then forget() V.slots.changed=true V.Settle() end
    if ghost.body then for k=2,#ghost.body.parts do local kind=ghost.body.parts[k].kind ghost[kind]=take(HOLDERS[kind],kind,now) end end
    if looks then for _,r in pairs(V.props) do dress(r,now,frame,by) end end
    if by==1 and (V.slots.changed or now>=V.again) then V.Tell() end -- (all slots of this picture have been given out)
end)
local shown={}
local function gather(frame)
    local eye,forward=EyePos(),EyeVector()
    local ex,ey,ez,fx,fy,fz=eye.x,eye.y,eye.z,forward.x,forward.y,forward.z
    local n,by=0,mode()
    local behind=by==1 and V.BEHIND^2 or 0
    local function add(r)
        local dx,dy,dz,radius=r.x-ex,r.y-ey,r.z-ez,r.body.radius
        r.far=dx*dx+dy*dy+dz*dz
        if r.far<=(V.DISTANCE+radius)^2 and (dx*fx+dy*fy+dz*fz>=-radius or r.far<behind) then n=n+1 shown[n]=r end
    end
    for i=1,V.count do
        local r=V.list[i]
        if r.slot and r.look and not r.away and IsValid(r.ent) then
            local at,turned=r.ent:GetPos(),r.ent:GetAngles()
            if at~=r.at or turned~=r.turned then follow(r,at,turned) end
            add(r)
        end
    end
    if ghost.body and ghost.at>=frame-1 then add(ghost) end
    for i=#shown,n+1,-1 do shown[i]=nil end
    if by==2 then table.sort(shown,function(a,b) return a.far>b.far end) end -- (Source lays one over the other)
    return n,by
end
local function draw(r,by,frame)
    cam.PushModelMatrix(r.matrix)
    for _,part in ipairs(r.body.parts) do
        local slot=part.kind=="glass" and r.slot or r[part.kind]
        if part.mesh and slot and slot.look and (by~=1 or (slot.ready or 0)<=frame) then
            render.SetMaterial(material(slot,false,by).material) part.mesh:Draw()
        end
    end
    cam.PopModelMatrix()
end
local many,way,picture=0,1,0
local function light(torch)
    for i=1,many do
        local r=shown[i]
        if not torch or r.far<Look.NEAR^2 then Look.Shine(Look.Place(r.x,r.y,r.z),r) draw(r,way,picture) end
    end
end
local draws=C.Hook("PostDrawTranslucentRenderables","NLGlass.Optics",function(depth,sky)
    if depth or sky then return end
    Look.Pass()
    picture=FrameNumber()
    many,way=gather(picture)
    if many==0 then return end
    if way==2 then Look.Lit(light) return end
    render.SetColorModulation(1,1,1) render.SetBlend(1)
    for i=1,many do draw(shown[i],way,picture) end
end)
function V.Stir()
    local wanted=V.count>0 or V.looks>0 or ghost.body~=nil
    think(wanted) draws(wanted)
end
function V.Settle() timer.Simple(0,V.Stir) end -- never out of the middle of a hook
function V.Clear()
    for i=V.count,1,-1 do V.Leave(V.list[i].ent) end
    for index in pairs(V.props) do V.Prop(index,"") end
    forget() V.slots.Clear() V.Stir()
end
hook.Add("ShutDown","NLGlass.OpticsClear",function() V.Clear() if V.known then V.module.SetOptics({}) end end) -- (the renderer outlives the map)
hook.Add("EntityRemoved","NLGlass.OpticsProps",function(ent) -- (looked up again by its number if it comes back)
    local r=V.looks>0 and V.props[ent:EntIndex()]
    if r and r.ent==ent then undress(r) r.ent=nil end
end)
if previous then for index,text in pairs(had) do V.Prop(index,text) end for _,ent in ipairs(ents.FindByClass("nlglass_optic*")) do V.Enter(ent) end end
return V
