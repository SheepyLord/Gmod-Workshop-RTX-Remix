-- MIT. The finest glass (ADR 0553): crumbs that spray out of a break and flash as they turn, the dice tempered glass bursts into,
-- and the glittering carpet they leave. Not bodies: they fall and bounce on the floor that a few traces found under them, and
-- nothing meets them. What flies is one mesh a frame (at most 1,100 of them, for a second or two); what lies are meshes that
-- never change, each crumb with a few grains around it, and drifts: a few shapes made once, hundreds of dice or splinters
-- each, that every break shares.
-- All this only where the native world has no grains (debris_grains.lua): there these functions hand over what they shed, and
-- nothing of it is worked out, kept or drawn here.
local S,L=NLGlass.Shape,NLGlass.Look
-- DIE, MOST: as grains, square units of tempered glass for each die one sees, and the most of them that a pane becomes.
local C={flying=0,carpets=0,DRIFTS=14,MAX=1100,CARPETS=40,SMALLEST=2,HEAP=2000,DIE=1.6,MOST=16000,amount=CreateClientConVar("rtx_glass_crumbs","1",true,false,
    "How many crumbs broken glass sheds: 0 none, 1 as made, 2 twice as many",0,2)}
local NEAR,DRIFTS=450,120 -- how far off a single die is still more than a pixel; drifts of all windows together
-- Shapes of drifts: three heaps of dice, two beds of splinters, the flat ring of dice under a heap, and dice that ran out over the
-- floor where a clump came down away from the wall.
local SHAPES,HEAPS,RING,RUN=7,3,6,7
local wantHeaps,wantBeds=false,false -- whether some glass has broken that leaves them
local x,y,z,vx,vy,vz={},{},{},{},{},{}
local size,angle,turn,ax,ay,az={},{},{},{},{},{} -- a crumb turns by angle about its axis
local long,look={},{} -- how much longer than wide, 0 a die; 1 white, 2 green in its depth, 3 a mirror, 4 glitter
local hop,burst,floor,lies={},{},{},{} -- bounces so far, its break, the floor under it, whether it lies there
local dies={} -- powder: when it is gone; false for what falls to the floor
local bursts,settling,carpets,lying={},{},{},{} -- breaks whose crumbs still fall; those whose last meshes are being made; carpets,
-- the oldest first; how many carpets lie on each square of 32 units
-- Chance, drawn once and picked in turn. A break needs ten thousand of these numbers in one frame: worked out one by one they
-- were most of its cost, in loops too long for the compiler.
local drawn,at={},0
do local seed=4711 for i=1,4096 do seed=(seed*16807)%2147483647 drawn[i]=seed%4096/4096 end end
local function dice() at=at%4096+1 return drawn[at] end
local function any(n) return 1+math.floor(dice()*n) end
-- What chance gives a crumb: which way it is flung aside, its size, whether it is a needle (one in five), its look, its turning.
local KINDS=1024
local ofKind,kindAt={sx={},sy={},sz={},size={},long={},look={},angle={},turn={},ax={},ay={},az={}},0
for i=1,KINDS do
    local k,d=ofKind,dice()
    k.sx[i],k.sy[i],k.sz[i],k.size[i]=dice()-.5,dice()-.5,dice()-.35,.08+d*d*d*.5
    d=dice() k.long[i]=d<.2 and 2+d*14 or 1
    d=dice() k.look[i]=d<.45 and 1 or d<.7 and 2 or d<.85 and 3 or 4
    k.angle[i],k.turn[i]=dice()*6.283,(dice()-.5)*60
    local a,h=dice()*6.283,dice()*2-1 local r=math.sqrt(1-h*h)
    k.ax[i],k.ay[i],k.az[i]=r*math.cos(a),r*math.sin(a),h
end
local down=Vector(0,0,-1)
local trace={mask=MASK_SOLID,filter=function() return false end} -- the map and its fixed props, nothing that moves
-- The floor under a place: a plane, z = a*x + b*y + c, and nothing when it is too far down or too steep to lie on.
local function floorUnder(from,depth)
    trace.start=from trace.endpos=from+down*depth
    local t=util.TraceLine(trace)
    if not t or not t.Hit or t.StartSolid or t.HitNormal.z<0.6 then return end -- no answer: a map that has just started
    local n,p=t.HitNormal,t.HitPos
    return {-n.x/n.z,-n.y/n.z,p.z+(n.x*p.x+n.y*p.y)/n.z,p.x,p.y,p.z}
end
-- as, longer: a look and a length of its own (0: a die); gone: powder, and for how long.
local function shed(b,f,px,py,pz,ux,uy,uz,spread,scale,exact,as,longer,gone)
    local G=C.Grains
    if G and G.on then
        local n,k=kindAt%KINDS+1,ofKind kindAt=n
        G.Put(px,py,pz,ux+k.sx[n]*spread,uy+k.sy[n]*spread,uz+k.sz[n]*spread,exact or k.size[n]*scale,longer==0 and 0 or 1,as or k.look[n],
            math.max(1,longer or k.long[n]),gone or 0)
        return 1
    end
    local i=C.flying+1
    if i>C.MAX then return end
    C.flying=i
    local n,k=kindAt%KINDS+1,ofKind kindAt=n
    x[i],y[i],z[i]=px,py,pz
    vx[i],vy[i],vz[i]=ux+k.sx[n]*spread,uy+k.sy[n]*spread,uz+k.sz[n]*spread
    size[i],long[i],look[i]=exact or k.size[n]*scale,longer or k.long[n],as or k.look[n]
    angle[i],turn[i],ax[i],ay[i],az[i]=k.angle[n],k.turn[n],k.ax[n],k.ay[n],k.az[n]
    hop[i],burst[i],floor[i],lies[i],dies[i]=0,b,f,false,gone and CurTime()+gone or false
    b.left=b.left+1
    return i
end
-- small: glass that breaks again where it lies. Its crumbs join a break that still sheds beside it, so that a fall that
-- splits thirty shards leaves one carpet and not thirty.
local function begin(now,at,area,small)
    if small then
        for k=#bursts,1,-1 do
            local b=bursts[k]
            if now-b.made<3 and (b.at-at):LengthSqr()<160^2 then return b end
        end
    end
    local b={left=0,hold=0,fresh=0,flushed=now,made=now,at=at,area=area,small=small,rest={},parts={}}
    bursts[#bursts+1]=b
    return b
end
-- The powder of a break: fine and white. quick: a small burst where it was struck, gone in a third of a second; else, of a whole window, a thin
-- veil that drifts on with the blow for a moment. size: 1 for a window, less for a shard.
local emitter
local function puff(at,velocity,count,wide,quick,size)
    if not ParticleEmitter or (at-EyePos()):LengthSqr()>1400^2 then return end
    local lit=GetConVar("nativeloader_lit_smoke")
    if lit and not lit:GetBool() then return end -- (New effects, "Light on smoke, dust and spray": without it the renderer draws a white cloud black)
    if not emitter then emitter=ParticleEmitter(at) end
    if not emitter then return end
    emitter:SetPos(at)
    local speed=velocity:Length()
    for _=1,count do
        local p=emitter:Add(L.Dust,at+Vector(dice()-.5,dice()-.5,dice()-.5)*wide)
        if p then
            if quick then
                p:SetVelocity(velocity*(.05+.35*dice())+Vector(dice()-.5,dice()-.5,dice()-.5)*(90+speed*.25))
                p:SetDieTime(.16+dice()*.2) p:SetStartAlpha(48+dice()*34) p:SetEndAlpha(0)
                p:SetStartSize((1.5+dice()*2.5)*size) p:SetEndSize((6+dice()*8)*size) p:SetAirResistance(240) p:SetGravity(Vector(0,0,-40))
            else
                p:SetVelocity(velocity*(.05+.45*dice())+Vector(dice()-.5,dice()-.5,dice()*.6)*(30+speed*.12))
                p:SetDieTime(.5+dice()*.7) p:SetStartAlpha(7+dice()*7) p:SetEndAlpha(0)
                p:SetStartSize((5+dice()*5)*size) p:SetEndSize((16+dice()*16)*size) p:SetAirResistance(120) p:SetGravity(Vector(0,0,-14))
            end
            p:SetRoll(dice()*360) p:SetRollDelta((dice()-.5)*.8)
            p:SetColor(246,246,246) p:SetCollide(false) p:SetLighting(false)
        end
    end
end
-- pieces: as NLGlassDebris.Spawn has them, in the pane's frame. Crumbs leave from the edges of the pieces that were struck,
-- most of them with the blow, some back at whoever struck it: only the finest ever do. Returns the pieces that are to be
-- bodies: what is smaller than two square units flies and lies as a crumb of its size, at a hundredth of a body's cost.
function C.Break(frame,pieces,impact,now)
    if not L.Traced or C.amount:GetFloat()<=0 or #pieces==0 then return pieces end
    if (frame.origin-EyePos()):LengthSqr()>2200^2 then return pieces end
    local area,struck,small,bodies,brittle=0,{},{},{},false
    for _,piece in ipairs(pieces) do
        area=area+(piece.area or 0)
        local at=(piece.delay or 0)<=.05
        if at and (piece.near or 0)>.12 then struck[#struck+1]=piece end
        if at and piece.area and piece.area<C.SMALLEST and not piece.brittle then small[#small+1]=piece else bodies[#bodies+1]=piece end
        brittle=brittle or piece.brittle
    end
    if #struck==0 and not brittle then return pieces end
    -- Where the pane stood, and where the flight takes them: two floors are enough for one break.
    local normal=LocalToWorld(Vector(0,0,1),angle_zero,vector_origin,frame.angles)
    local mean=Vector() for _,piece in ipairs(struck) do mean=mean+(piece.velocity or vector_origin) end mean=mean/math.max(1,#struck)
    local start=impact or frame.origin
    local grains=C.Grains and C.Grains.on
    local b,here,there
    if grains then
        -- What each piece sheds as it leaves the native world is told with its body.
        local amount=C.amount:GetFloat()
        for _,piece in ipairs(bodies) do piece.shed=math.min(90,math.ceil((3+(piece.area or 0)*.09*(.35+(piece.near or 0)))*amount)) end
    else
        here=floorUnder(start+normal*2,512)
        there=floorUnder(start+mean*.35+Vector(0,0,8),640) or here
        here=here or there
        if not here then return pieces end -- over a drop nothing would catch them
        b=begin(now,start,area)
        b.floor,b.brittle=there,brittle
        b.along=math.abs(normal.z)<.9 and math.atan2(normal.x,-normal.y) or nil -- which way the wall runs that the pane stood in
        if brittle then wantHeaps=true else wantBeds=true end
        for _,piece in ipairs(bodies) do if piece.brittle then piece.burst=b b.hold=b.hold+1 end end
        if C.flying+#small>C.MAX then bodies,small=pieces,{} end
    end
    -- The pane's own axes: a point (u, v) of it is o + u*e + v*g.
    local e,g=LocalToWorld(Vector(1,0,0),angle_zero,vector_origin,frame.angles),LocalToWorld(Vector(0,1,0),angle_zero,vector_origin,frame.angles)
    local ox,oy,oz=frame.origin.x,frame.origin.y,frame.origin.z
    local ex,ey,ez,gx,gy,gz=e.x,e.y,e.z,g.x,g.y,g.z
    for _,piece in ipairs(small) do
        local u,v=0,0 for _,p in ipairs(piece.poly) do u,v=u+(p[1] or p.x)/#piece.poly,v+(p[2] or p.y)/#piece.poly end
        local w=piece.velocity or vector_origin
        shed(b,there,ox+ex*u+gx*v,oy+ey*u+gy*v,oz+ez*u+gz*v,w.x,w.y,w.z,30,1,math.sqrt(math.max(.02,piece.area))*.62)
    end
    if #struck==0 then return bodies end
    local amount=C.amount:GetFloat()
    local large=math.Clamp(math.sqrt(area)/70,.45,1)
    if area>1800 then puff(start,mean,math.Clamp(math.floor(area/1800),1,7),math.min(40,4+math.sqrt(area)*.25),false,large) end
    -- Where it was struck the glass is powder and flakes: white, dense, off in every direction but mostly out of the pane's
    -- plane. It is what one sees of the first tenth of a second.
    local closest=0 for _,piece in ipairs(struck) do closest=math.max(closest,piece.near or 0) end
    local heart={} for _,piece in ipairs(struck) do if (piece.near or 0)>=closest*.6 then heart[#heart+1]=piece end end
    local mx,my,mz,sx,sy,sz=mean.x,mean.y,mean.z,start.x,start.y,start.z
    local speed=mean:Length()
    for i=1,math.floor(math.Clamp(40+area/24,50,190)*amount) do
        local poly=heart[any(#heart)].poly
        local p,q=poly[any(#poly)],poly[any(#poly)]
        local u,v=((p[1] or p.x)+(q[1] or q.x))/2,((p[2] or p.y)+(q[2] or q.y))/2
        local px,py,pz=ox+ex*u+gx*v,oy+ey*u+gy*v,oz+ez*u+gz*v
        local dx,dy,dz=px-sx,py-sy,pz-sz -- away from the blow
        local l=math.sqrt(dx*dx+dy*dy+dz*dz) l=l>.01 and 1/l or 0 dx,dy,dz=dx*l,dy*l,dz*l
        local ahead=i%3>0 and .2+1.5*dice() or -(.05+.3*dice())
        local side=20+120*dice()
        if i%8==0 then puff(Vector(px,py,pz),mean,1,3,true,large) end
        shed(b,ahead>0 and there or here,px,py,pz,mx*ahead+dx*side,my*ahead+dy*side,mz*ahead+dz*side,50+speed*.3,1)
        -- Powder: too light to fly far, white, and gone before one can say where.
        for _=0,i%2 do
            local w,o=ahead*(.1+.5*dice()),60*dice()
            if C.flying<C.MAX-60 then
                shed(b,here,px,py,pz,mx*w+dx*o,my*w+dy*o,mz*w+dz*o,70+speed*.25,1,.045+.06*dice(),1,1,.12+.3*dice()*dice()+.1*dice())
            end
        end
    end
    if grains then return bodies end -- their edges shed the rest when they are bodies
    for i=1,math.floor(math.Clamp(area/10,40,440)*amount) do
        local piece=struck[any(#struck)]
        local poly=piece.poly
        local k=any(#poly)
        local p,q,t=poly[k],poly[k%#poly+1],dice()
        local u,v=p[1] or p.x,p[2] or p.y
        u,v=u+((q[1] or q.x)-u)*t,v+((q[2] or q.y)-v)*t
        local w=piece.velocity or vector_origin
        -- Some fly back at the blow, a third just drops, some are faster than any shard.
        local f,share=here,0
        if i%7==0 then share=-(.08+.18*dice()) elseif i%3==0 then share=.02+.22*dice() else f,share=there,.3+1.2*dice() end
        local wx,wy,wz=w.x*share,w.y*share,w.z*share
        shed(b,f,ox+ex*u+gx*v,oy+ey*u+gy*v,oz+ez*u+gz*v,wx,wy,wz,40+math.sqrt(wx*wx+wy*wy+wz*wz)*.45,1)
    end
    return bodies
end
-- The spray where a sheet of tempered glass was struck: the sheet itself is the native world's (D.Sheet).
function C.Blow(frame,impact,speed,area)
    local at={} for _,p in ipairs(impact.parts or {}) do at[#at+1]=p end
    if #at==0 then at[1]={x=impact.x,y=impact.y,r=impact.kind=="sharp" and 2 or 6} end
    local push=LocalToWorld(Vector(impact.dx,impact.dy,impact.dz)*(speed*.9),angle_zero,vector_origin,frame.angles)
    local pieces={}
    for i,p in ipairs(at) do
        local r=math.Clamp(p.r,2,12)*.8
        pieces[i]={poly={{p.x-r,p.y-r},{p.x+r,p.y-r},{p.x+r,p.y+r},{p.x-r,p.y+r}},area=area/#at,near=1,velocity=push,brittle=true}
    end
    C.Break(frame,pieces,LocalToWorld(Vector(impact.x,impact.y,0),angle_zero,frame.origin,frame.angles),CurTime())
end
-- A shard that breaks again where it lies or falls. Answers its break and the floor under it, for the chips that come of it.
function C.Split(piece,now)
    if not L.Traced or C.amount:GetFloat()<=0 then return end
    local at=piece.position
    if (at-EyePos()):LengthSqr()>900^2 then return end
    if C.Grains and C.Grains.on then return true,true end -- the pieces it broke into shed them (debris.lua)
    local f=floorUnder(at+Vector(0,0,4),160) if not f then return end
    local b=begin(now,Vector(at.x,at.y,at.z),piece.geometry.area,true)
    if b.left>600 then return end
    local r=piece.geometry.radius*.6
    for _=1,math.floor(math.Clamp(piece.geometry.area/9,4,14)*C.amount:GetFloat()) do
        shed(b,f,at.x+(dice()-.5)*r,at.y+(dice()-.5)*r,at.z+.5,0,0,60,150,.8)
    end
    return b,f
end
-- One of the pieces it broke into: a crumb instead of a body when it is small enough. Answers whether it is.
function C.Chip(b,f,at,velocity,area)
    return area<C.SMALLEST and shed(b,f,at[1],at[2],at[3],velocity[1],velocity[2],velocity[3],20,1,math.sqrt(math.max(.02,area))*.62)~=nil
end
function C.Burst(at,velocity,radius,now) -- a bottle
    if not L.Traced or C.amount:GetFloat()<=0 or (at-EyePos()):LengthSqr()>1400^2 then return end
    local f=not (C.Grains and C.Grains.on) and floorUnder(at+Vector(0,0,2),400)
    if not f and not (C.Grains and C.Grains.on) then return end
    local b=f and begin(now,at,radius*radius*4,true)
    velocity=velocity*.5
    for _=1,math.floor(math.Clamp(radius*4,10,60)*C.amount:GetFloat()) do
        shed(b,f,at.x+(dice()-.5)*radius,at.y+(dice()-.5)*radius,at.z+(dice()-.5)*radius,velocity.x,velocity.y,velocity.z,160+radius*6,1)
    end
end
-- A clump of tempered glass has met something: it is a heap of dice from here on. Answers whether it is.
function C.Dice(piece,speed)
    local b,g=piece.burst,piece.geometry
    if not b or b.done then return false end
    local at=piece.position
    local f=floorUnder(at+Vector(0,0,g.radius*.5+2),g.radius+96) or b.floor
    b.hold=b.hold-1
    local forward,right,up=piece.angles:Forward(),piece.angles:Right(),piece.angles:Up()
    -- As many as there is room for: when a whole front pours down, each clump gives fewer.
    local room=1-C.flying/C.MAX
    local count=math.ceil(math.Clamp(g.area/9,3,12)*C.amount:GetFloat()*math.min(1,room*1.6))
    -- Below the opening the clumps of a pane are one heap; one that flew runs out the way it went.
    local ox,oy=at.x-b.at.x,at.y-b.at.y
    local nx,ny=b.along and -math.sin(b.along) or 0,b.along and math.cos(b.along) or 0
    local flew=ox*nx+oy*ny
    if math.abs(flew)>26 then
        local wx,wy=piece.velocity.x,piece.velocity.y
        if wx*wx+wy*wy<900 then wx,wy=nx*flew,ny*flew end
        C.Drift(b,f,at.x,at.y,g.area/400,RUN,RUN,20,math.atan2(wy,wx))
    else C.Drift(b,f,at.x,at.y,g.area/650,1,HEAPS,17) end
    local r=math.sqrt(g.area)*.5
    local wx,wy,wz=piece.velocity.x*.2,piece.velocity.y*.2,math.min(90,speed*.16)
    if g.area>40 and dice()<.2 then puff(at,Vector(wx,wy,20),1,10,false,.5) end
    for _=1,count do
        local u,v=(dice()*2-1)*r,(dice()*2-1)*r
        local px,py,pz=at.x+forward.x*u-right.x*v,at.y+forward.y*u-right.y*v,at.z+forward.z*u-right.z*v
        local d=dice() -- a die; few of them mirrors, which are black in a dark room
        shed(b,f,px,py,math.max(pz,f[1]*px+f[2]*py+f[3]+.2),wx,wy,wz,70+speed*.25,1,.24+dice()*.26,d<.5 and 1 or d<.88 and 2 or d<.97 and 4 or 3,0)
    end
    return true
end
local function away(i) -- the last one takes its place
    local n=C.flying
    x[i],y[i],z[i],vx[i],vy[i],vz[i]=x[n],y[n],z[n],vx[n],vy[n],vz[n]
    size[i],angle[i],turn[i],ax[i],ay[i],az[i],long[i],look[i]=size[n],angle[n],turn[n],ax[n],ay[n],az[n],long[n],look[n]
    hop[i],burst[i],floor[i],lies[i],dies[i]=hop[n],burst[n],floor[n],lies[n],dies[n]
    burst[n],floor[n]=nil,nil C.flying=n-1
end
local out={}
local LEAN,FOLD={.4103645,.4103645,0,0},{.911921,.911921,1,1} -- by look: how far its corners lean apart, 1/sqrt(1+.45^2)
-- One crumb: a splinter with four corners, folded a little. Four vertices. kind: which strip of the picture (look). Seen from
-- any side a white one glints a little, for its corners lean apart; a mirror flashes and is dark again. A die is drawn so too as long as
-- it flies.
local function splinter(o,n,px,py,pz,s,a,kx,ky,kz,longer,kind)
    local c,q=math.cos(a),math.sin(a) local t=1-c
    -- The rotation's columns: the splinter's length, its width, its normal.
    local lx,ly,lz=t*kx*kx+c,t*kx*ky+q*kz,t*kx*kz-q*ky
    local wx,wy,wz=t*kx*ky-q*kz,t*ky*ky+c,t*ky*kz+q*kx
    local nx,ny,nz=t*kx*kz+q*ky,t*ky*kz-q*kx,t*kz*kz+c
    -- No branches: this runs for a thousand crumbs a frame, and each way through it would be compiled by itself.
    longer=math.max(1,longer)
    local e,one=LEAN[kind],FOLD[kind]
    local l,w,h=s*1.4*longer,s*.85/math.sqrt(longer),s*.4/one
    local u0,u1=kind*.25-.19,kind*.25-.06
    nx,ny,nz=nx*one,ny*one,nz*one
    local a1,a2,a3,b1,b2,b3=lx*e,ly*e,lz*e,wx*e,wy*e,wz*e
    lx,ly,lz,wx,wy,wz=lx*l,ly*l,lz*l,wx*w,wy*w,wz*w
    o[n+1],o[n+2],o[n+3],o[n+4],o[n+5],o[n+6],o[n+7],o[n+8]=px+lx,py+ly,pz+lz,nx+a1,ny+a2,nz+a3,u0,.3
    o[n+9],o[n+10],o[n+11],o[n+12],o[n+13],o[n+14],o[n+15],o[n+16]=px-wx,py-wy,pz-wz,nx-b1,ny-b2,nz-b3,u1,.3
    o[n+17],o[n+18],o[n+19],o[n+20],o[n+21],o[n+22],o[n+23],o[n+24]=px-lx*.7+nx*h,py-ly*.7+ny*h,pz-lz*.7+nz*h,nx-a1,ny-a2,nz-a3,u1,.7
    o[n+25],o[n+26],o[n+27],o[n+28],o[n+29],o[n+30],o[n+31],o[n+32]=px+wx,py+wy,pz+wz,nx+b1,ny+b2,nz+b3,u0,.7
    return n+32
end
local function mark(c,by)
    local key=math.floor(c.x/32).."/"..math.floor(c.y/32).."/"..math.floor(c.z/64)
    local v=(lying[key] or 0)+by lying[key]=v>0 and v or nil
end
-- A die at rest: a little box with five sides that one can see, none of them square, turned and leaning a little.
local CORNERS={{-1,-1},{-1,1},{1,1},{1,-1}}
local function die(o,n,px,py,pz,s,a,kind,lean)
    local c,q=math.cos(a)*s,math.sin(a)*s
    local lx,ly=(a*5%1-.5)*(lean or .35),(a*11%1-.5)*(lean or .35)
    local u0,u1=kind*.25-.19,kind*.25-.06
    local h=s*(1.5+(a*3%1)*.7)
    local x,y,z={},{},{}
    for i=1,4 do
        local e,w=CORNERS[i][1]*(.82+(a*(6+i)%1)*.3),CORNERS[i][2]*(.82+(a*(13+i)%1)*.3)
        x[i],y[i]=e*c-w*q,e*q+w*c z[i]=x[i]*lx+y[i]*ly
    end
    local nz=1/math.sqrt(1+lx*lx+ly*ly)
    for i=1,4 do n=S.Vertex(o,n,px+x[i]*.86,py+y[i]*.86,pz+h+z[i],-lx*nz,-ly*nz,nz,i<3 and u0 or u1,i%3==1 and .3 or .7) end
    for i=1,4 do
        local j=i%4+1
        local ex,ey=x[j]-x[i],y[j]-y[i] local l=math.sqrt(ex*ex+ey*ey) local nx,ny=-ey/l,ex/l
        n=S.Vertex(o,n,px+x[i],py+y[i],pz-.02,nx,ny,0,u0,.3) n=S.Vertex(o,n,px+x[j],py+y[j],pz-.02,nx,ny,0,u1,.3)
        n=S.Vertex(o,n,px+x[j]*.86,py+y[j]*.86,pz+h+z[j],nx,ny,0,u1,.7) n=S.Vertex(o,n,px+x[i]*.86,py+y[i]*.86,pz+h+z[i],nx,ny,0,u0,.7)
    end
    return n
end
-- Crumbs at rest, from..to of a break's list (eight numbers each), as one mesh: flat on the floor but for a lean, turned
-- anyhow; dice as boxes. Around each lie a few grains, always the same ones: finer than anything that flies, they are what
-- makes a floor glitter under a flashlight. Stops after HEAP vertices; answers the mesh and where it stopped.
local function heap(rest,from,to)
    local n=0
    for i=from,to-7,8 do
        if n>=C.HEAP*8 then return L.Upload(out,n,nil,true),i end
        local px,py,pz,s,a=rest[i],rest[i+1],rest[i+2],rest[i+3],rest[i+4]
        local boxed=rest[i+5]==0
        if boxed then n=die(out,n,px,py,pz,s,a,rest[i+6]) else n=splinter(out,n,px,py,pz+s*.3,s,(a*7%1-.5)*1.3,math.cos(a*3),math.sin(a*3),0,rest[i+5],rest[i+6]) end
        local f=rest[i+7]
        local seed=math.floor(a*4096)%8191+1
        for _=1,boxed and 2 or 4 do
            seed=seed*4096%8191 local turned=seed*.000767
            seed=seed*4096%8191 local far=seed/8191 far=.4+far*far*7
            seed=seed*4096%8191 local small=.035+(seed%64)*.0011
            local gx,gy=px+math.cos(turned)*far,py+math.sin(turned)*far
            n=splinter(out,n,gx,gy,f[1]*gx+f[2]*gy+f[3]+small*.4,small,(seed%97/97-.5)*1.7,math.cos(turned*5),math.sin(turned*5),0,1,seed%5<3 and 4 or 1+seed%2)
        end
    end
    return L.Upload(out,n,nil,true),to+1
end
-- Drifts: heaps of dice where tempered glass came down (three shapes), and thin beds of splinters and grains between the shards
-- of window glass (two). A drift is a low hill whose picture shows thousands of pieces, each cut out by itself, and real ones
-- strewn over it. Each shape is worked out once and drawn wherever it is needed: two or three draws, no upload. A heap grows as
-- the glass pours: it rises out of the floor, its middle first, and dice spread around it. Without them a heap that got little
-- glass would end in the clean circle in which a dome meets a floor.
local HIGH={2.4,1.9,1.4,.3,.3,.2,.2}
local shapes={}
C.shapes=shapes
local function hill(k)
    local o,n={},0
    local next=NLGlass.Fracture.Generator(41+k*131)
    local dies=k<=HEAPS or k==RING
    local wide,left,off=dies and 17 or k==RUN and 22 or 24,dies and 0 or k==RUN and 2 or 1,k==RUN and 11 or 0 -- a run begins where it is laid
    local high=k<=HEAPS and HIGH[k] or 0
    local x,y,z={},{},{}
    local rings,sides=k<=HEAPS and 5 or 1,k==RUN and 4 or 12
    for ring=0,rings do for i=0,sides-1 do
        local d,a=wide*ring/rings*(k==RUN and 1.41421 or 1),(i+(k==RUN and .5 or 0))*2*math.pi/sides -- a run's picture is square
        local at=ring*sides+i+1
        local bump=ring>0 and ring<rings and (next(1000)/1000-.5)*.5*high*(1-ring/rings) or 0
        x[at],y[at],z[at]=math.cos(a)*d,math.sin(a)*d,high*math.max(0,1-d/wide)^1.6+bump+(k==RING and .02 or .06)
    end end
    local function corner(at)
        local nx,ny=-x[at],-y[at] local l=math.sqrt(nx*nx+ny*ny) -- leaning outwards as the hill does
        local slope=l>.1 and l<wide*.95 and high*1.6*(1-l/wide)^.6/wide or 0
        local nz=1/math.sqrt(1+slope*slope)
        local u,v=x[at]/wide*.5+.5,y[at]/wide*.5+.5 if k==RING then u,v=v,1-u end -- turned, or its dice would show behind the heap's
        n=S.Vertex(o,n,x[at]+off,y[at],z[at],l>.1 and -nx/l*slope*nz or 0,l>.1 and -ny/l*slope*nz or 0,nz,(left+u)/3,v)
    end
    for ring=0,rings-1 do for i=0,sides-1 do
        local a,b=ring*sides+i+1,ring*sides+(i+1)%sides+1
        corner(a) corner(b) corner(b+sides) corner(a+sides)
    end end
    return L.Upload(o,n,nil,true)
end
local function strewn(k)
    local o,n={},0
    local next=NLGlass.Fracture.Generator(90210+k*77)
    local function any() return next(4096)/4096 end
    -- Of dice only one in seven is a mirror: in a dark room those are black.
    local function kind(dies) local d=any() return d<.45 and 1 or d<(dies and .86 or .70) and 2 or d<(dies and .89 or .80) and 3 or 4 end
    if k<=HEAPS then
        local wide,high=17,HIGH[k]
        for _=1,190 do
            local d,a=wide*1.08*any()^.72,any()*6.283
            local up=high*math.max(0,1-d/wide)^1.6
            n=die(o,n,math.cos(a)*d,math.sin(a)*d,up*(.90+.15*any())-(up>.2 and .12 or 0),.15+.11*any(),any()*6.283,kind(true),up>.2 and 1.2 or .4)
        end
    elseif k==RUN then
        for i=1,110 do -- most where it came down, the rest strewn ahead of it
            local along=i%3==0 and any()*5-3 or any()^1.4*29
            local px,py=along,(any()+any()-1)*(5+10*math.max(0,along/29)^.7)
            n=die(o,n,px,py,0,.15+.11*any(),any()*6.283,kind(true),.4)
        end
    else
        for _=1,110 do
            local d,a=24*any()^.7,any()*6.283
            n=splinter(o,n,math.cos(a)*d,math.sin(a)*d,.10,.09+.26*any()^3,(any()-.5)*1.1,math.cos(a*3),math.sin(a*3),0,any()<.3 and 2+any()*2.5 or 1,kind())
        end
    end
    for _=1,(k<=HEAPS or k==RUN) and 90 or 200 do
        local d,a=25*any()^.62,k==RUN and (any()-.5)*1.5 or any()*6.283
        n=splinter(o,n,math.cos(a)*d,math.sin(a)*d,.07,.035+.075*any()^2,(any()-.5)*1.7,math.cos(a*5),math.sin(a*5),0,1,any()<.6 and 4 or 1+next(2))
    end
    return L.Upload(o,n,nil,true)
end
local function make(k) if not shapes[k] then shapes[k]={hill=hill(k),strewn=k~=RING and strewn(k) or nil} end end
-- The shapes a break will need, if it comes before they are ready: one a tick, begun when the glass is struck.
local function prepare()
    for k=1,SHAPES do
        if not shapes[k] and ((k<=HEAPS or k>=RING) and wantHeaps or k>HEAPS and k<RING and wantBeds) then make(k) return true end
    end
end
-- As soon as there is glass that could break: one after another in the seconds after, none in a frame that matters.
local ready=false
function C.Prepare()
    if ready or not L.Traced or C.amount:GetFloat()<=0 then return end
    ready=true
    for k=1,SHAPES do timer.Simple(4+k*.3,function() if not (C.Grains and C.Grains.on) then make(k) end end) end
end
-- Whether the floor is flat for some way around a place: no heap over a kerb, a stair or an edge.
local function flat(f,px,py,half)
    for i=0,3 do
        local x,y=px+(i%2*2-1)*half,py+(math.floor(i/2)*2-1)*half
        local h=f[1]*x+f[2]*y+f[3]
        trace.start=Vector(x,y,h+10) trace.endpos=Vector(x,y,h-10)
        local t=util.TraceLine(trace)
        if not t or not t.Hit or t.StartSolid or math.abs(t.HitPos.z-h)>1.2 then return false end
    end
    return true
end
-- The record of what a break leaves on the floor.
local function carpet(b,cx,cy,cz)
    if b.carpet then return b.carpet end
    local c={x=cx,y=cy,z=cz,made=b.made,parts=b.parts,drifts={}}
    b.carpet=c mark(c,1)
    carpets[#carpets+1]=c
    while #carpets>C.CARPETS do C.Retire(1) end
    C.carpets=#carpets
    return c
end
-- Adds what came down at a place to the drift that lies there, or begins one. share: how much of a whole drift it brings.
-- way: which way it runs out, for a run.
function C.Drift(b,f,px,py,share,first,last,apart,way)
    if not f then return end
    local c=carpet(b,px,py,f[1]*px+f[2]*py+f[3])
    if c.gone then return end
    for _,d in ipairs(c.drifts) do
        if (d.x-px)^2+(d.y-py)^2<apart*apart then d.full=math.min(1,d.full+share) return end
    end
    -- Many windows at once share them, at least four each: a house after one blast had five hundred.
    if #c.drifts>=math.Clamp(math.floor(DRIFTS/#carpets),4,C.DRIFTS) or not flat(f,px,py,apart*.6) then return end
    local nz=1/math.sqrt(1+f[1]*f[1]+f[2]*f[2])
    local up=Vector(-f[1]*nz,-f[2]*nz,nz)
    -- Longer than wide, and along the wall: heaps side by side are one drift under the opening.
    local a=way and way+(dice()-.5)*.6 or b.along and b.along+(dice()-.5)*.9 or dice()*6.283
    local ahead=Vector(math.cos(a),math.sin(a),0) ahead=(ahead-up*ahead:Dot(up)):GetNormalized()
    c.drifts[#c.drifts+1]={x=px,y=py,z=f[1]*px+f[2]*py+f[3],up=up,angles=ahead:AngleEx(up),shape=first-1+any(last-first+1),full=math.min(1,share),shown=0,
        scale=way and Vector(.85+.4*dice(),.8+.35*dice(),1) or Vector(1.1+.5*dice(),.75+.3*dice(),1),matrix=Matrix(),ring=first==1 and Matrix() or nil}
    c.growing=true
end
-- Raises the drifts that still grow; one that is whole is never touched again.
local function grow(c,dt)
    local still=false
    local k=1-math.exp(-7*dt)
    for _,d in ipairs(c.drifts) do
        if d.shown<d.full then
            d.shown=d.full-d.shown<.01 and d.full or d.shown+(d.full-d.shown)*k
            -- A heap rises out of the floor; a run spreads from where it began.
            local down,wide=d.shape~=RUN and (1-d.shown)*(HIGH[d.shape]+.35) or 0,d.shape==RUN and .45+.55*math.sqrt(d.shown) or 1
            d.matrix:SetTranslation(Vector(d.x,d.y,d.z)-d.up*down) d.matrix:SetAngles(d.angles) d.matrix:SetScale(Vector(d.scale.x*wide,d.scale.y*wide,1))
            if d.ring then
                local spread=.4+.7*math.sqrt(d.shown)
                d.ring:SetTranslation(Vector(d.x,d.y,d.z)) d.ring:SetAngles(d.angles) d.ring:SetScale(Vector(d.scale.x*spread,d.scale.y*spread,1))
            end
            still=true
        end
    end
    c.growing=still
end
-- What of a break has come to rest since the last time becomes a mesh of its own, so that it stands still for the eye while
-- the others still fall. When the last one lies, a few meshes of HEAP vertices take the place of all of them, one a tick.
-- all: what still flies lies down too. Answers whether nothing of the break is left in the air.
local function flush(b,all)
    if b.carpet and b.carpet.gone then b.left=0 end -- its carpet went before its last crumb came down
    local rest=b.rest local from=#rest+1
    local i,taken,done=1,0,true
    while i<=C.flying do
        if burst[i]==b and all and dies[i] then away(i)
        elseif burst[i]==b and (lies[i] or all) then
            if taken>=100 then done=false break end
            taken=taken+1
            local f,k=floor[i],#rest
            rest[k+1],rest[k+2],rest[k+3],rest[k+4]=x[i],y[i],f[1]*x[i]+f[2]*y[i]+f[3],size[i]
            rest[k+5],rest[k+6],rest[k+7],rest[k+8]=angle[i],long[i],look[i],f
            away(i)
        else i=i+1 end
    end
    if done then b.fresh=0 end
    if taken==0 or b.carpet and b.carpet.gone then return done end
    b.parts[#b.parts+1]=(heap(rest,from,#rest))
    local cx,cy,cz=0,0,0
    for k=from,#rest,8 do cx,cy,cz=cx+rest[k]/taken,cy+rest[k+1]/taken,cz+rest[k+2]/taken end
    carpet(b,cx,cy,cz)
    if not b.small and not b.brittle then -- between the shards of window glass, where its crumbs came down
        for _=1,2 do local k=from+(any(taken)-1)*8 if #b.carpet.drifts<5 then C.Drift(b,rest[k+7],rest[k],rest[k+1],1,HEAPS+1,RING-1,26) end end
    end
    return done
end
-- One more mesh of the final ones; true when they are all there and have taken the others' place.
local function settle(b)
    local rest,done=b.rest,b.final
    if b.carpet and b.carpet.gone then for _,m in ipairs(done) do m:Destroy() end return true end
    if #b.parts>1 then
        local from=b.next or 1
        if from<=#rest then done[#done+1],b.next=heap(rest,from,#rest) return false end
        -- In place: the carpet draws this very table.
        for k=#b.parts,1,-1 do b.parts[k]:Destroy() b.parts[k]=nil end
        for k,m in ipairs(done) do b.parts[k]=m end
    end
    return true
end
function C.Retire(index)
    local c=table.remove(carpets,index)
    for k=#c.parts,1,-1 do c.parts[k]:Destroy() c.parts[k]=nil end
    c.gone=true
    mark(c,-1) C.carpets=#carpets
end
function C.Tick(lifetime)
    local now=CurTime()
    if #carpets>0 and lifetime>0 and now-carpets[1].made>lifetime then C.Retire(1) end
    for i=1,#carpets do if carpets[i].growing then grow(carpets[i],math.min(FrameTime(),.05)) end end
    if (wantHeaps or wantBeds) and prepare() then return end -- one upload a tick
    if #bursts==0 then
        if settling[1] and settle(settling[1]) then table.remove(settling,1) end
        return
    end
    local dt=math.min(FrameTime(),.05)
    if dt<=0 then return end
    local cv=GetConVar("sv_gravity") local g=(cv and cv:GetFloat() or 600)*dt
    local drag=1-math.min(.5,.55*dt)
    local i=1
    while i<=C.flying do
        if dies[i] and now>dies[i] then burst[i].left=burst[i].left-1 away(i)
        elseif dies[i] then -- the air stops it
            local k=1-math.min(.9,7*dt) vx[i],vy[i],vz[i]=vx[i]*k,vy[i]*k,vz[i]*k-g*.25
            x[i],y[i],z[i],angle[i]=x[i]+vx[i]*dt,y[i]+vy[i]*dt,z[i]+vz[i]*dt,angle[i]+turn[i]*dt i=i+1
        else i=i+1 end
    end
    for i=1,C.flying do if not lies[i] and not dies[i] then
        vx[i],vy[i],vz[i]=vx[i]*drag,vy[i]*drag,vz[i]*drag-g
        x[i],y[i],z[i]=x[i]+vx[i]*dt,y[i]+vy[i]*dt,z[i]+vz[i]*dt
        angle[i]=angle[i]+turn[i]*dt
        local f=floor[i]
        local level=f[1]*x[i]+f[2]*y[i]+f[3]
        if z[i]<level+.05 and vz[i]<0 then
            z[i]=level+.05
            if hop[i]<2 and vz[i]<-70 then
                hop[i]=hop[i]+1 vz[i]=-vz[i]*(.16+.2*dice())
                vx[i],vy[i]=vx[i]*.5+(dice()-.5)*30,vy[i]*.5+(dice()-.5)*30 turn[i]=turn[i]*.6
            else
                local b=burst[i]
                lies[i]=true b.left=b.left-1 b.fresh=b.fresh+1
            end
        end
    end end
    for k=#bursts,1,-1 do
        local b=bursts[k]
        local last=b.left<=0 and b.hold<=0 or now-b.made>5
        if last or b.fresh>0 and now-b.flushed>.2 and #b.parts<12 then
            b.flushed=now
            if flush(b,last) and last then
                b.done,b.final=true,{} table.remove(bursts,k)
                if b.carpet then settling[#settling+1]=b end
            end
            return -- one upload a tick
        end
    end
end
function C.Draw(view)
    if C.flying==0 and #carpets==0 or L.raster then return 0 end
    local calls=0
    if C.flying>0 then
        local n=0
        for i=1,C.flying do n=splinter(out,n,x[i],y[i],z[i],size[i],angle[i],ax[i],ay[i],az[i],long[i],look[i]) end
        render.SetMaterial(L.Crumb) L.Now(out,n) calls=1
    end
    local ex,ey,ez=view.x or 0,view.y or 0,view.z or 0
    local bound,hills=false,0
    for i=1,#carpets do
        local c=carpets[i]
        local dx,dy,dz=c.x-ex,c.y-ey,c.z-ez
        if dx*dx+dy*dy+dz*dz<1500^2 and (not view.ready or dx*view.fx+dy*view.fy+dz*view.fz>-120) then
            if not bound then render.SetMaterial(L.Crumb) bound=true end
            for _,m in ipairs(c.parts) do m:Draw() calls=calls+1 end
            for _,d in ipairs(c.drifts) do
                local m=shapes[d.shape]
                if m and d.shown>0 then
                    hills=hills+1 d.near=(d.x-ex)^2+(d.y-ey)^2+(d.z-ez)^2<NEAR^2
                    if d.near then cam.PushModelMatrix(d.matrix) m.strewn:Draw() cam.PopModelMatrix() calls=calls+1 end
                end
            end
        end
    end
    if hills>0 then
        render.SetMaterial(L.Pile)
        for i=1,#carpets do
            local c=carpets[i]
            local dx,dy,dz=c.x-ex,c.y-ey,c.z-ez
            if dx*dx+dy*dy+dz*dz<1500^2 and (not view.ready or dx*view.fx+dy*view.fy+dz*view.fz>-120) then
                for _,d in ipairs(c.drifts) do
                    local m=shapes[d.shape]
                    if m and d.shown>0 then cam.PushModelMatrix(d.matrix) m.hill:Draw() cam.PopModelMatrix() calls=calls+1 end
                    if d.ring and d.near and shapes[RING] and d.shown>0 then cam.PushModelMatrix(d.ring) shapes[RING].hill:Draw() cam.PopModelMatrix() calls=calls+1 end
                end
            end
        end
    end
    return calls
end
-- Everything else in this file runs when glass breaks or lands: LuaJIT would take longer to compile it than it runs, in the one
-- frame that must not stall (fracture.lua).
if jit and jit.off then
    jit.off(true,true)
    for _,f in ipairs({dice,away,splinter,C.Tick,C.Draw}) do jit.on(f) end
end
function C.Carpets() return carpets end
function C.Lies(px,py,pz)
    return lying[math.floor(px/32).."/"..math.floor(py/32).."/"..math.floor((pz+8)/64)]~=nil
end
function C.Clear()
    for _,b in ipairs(bursts) do b.done=true end
    for i=#settling,1,-1 do for _,m in ipairs(settling[i].final) do m:Destroy() end settling[i]=nil end
    for i=#bursts,1,-1 do
        if not bursts[i].carpet then for _,m in ipairs(bursts[i].parts) do m:Destroy() end end
        bursts[i]=nil
    end
    while #carpets>0 do C.Retire(#carpets) end
    if emitter then emitter:Finish() emitter=nil end
    for i=1,C.MAX do burst[i],floor[i]=nil,nil end
    C.flying=0
end
return C
