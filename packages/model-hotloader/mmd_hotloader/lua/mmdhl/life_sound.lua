-- Bodies that are heard (ADRs 0539, 0759): how a Model Hotloader character's body meets things (by the part of it, what it meets, how fast, skin or
-- cloth), slides over them, falls into water, and how it walks in heels or with bare feet. The method and the recordings come from
-- the author's own add-on EEER Body Impact Sounds, written anew here for these characters alone.
--
-- The server knows the contacts. It has one PhysicsCollide callback on each of these ragdolls (which also tells the life layer of a
-- hard landing), weighs what a tick brought and sends the few that count as one small message. A matching stock thud stays available
-- to listeners who cannot admit the replacement. Each listener picks the take from the package's sounds (NLSounds).
-- No file name travels. A corpse that only one player's game has (the game's default for
-- a killed NPC) is weighed there in the same way. Without such a body there is no callback, hook or timer.
--
-- mmdhl.lifeVoices, at the end, is the voices' table that life_voice.lua asks.
mmdhl=mmdhl or {}
mmdhl.bodySound=mmdhl.bodySound or {}
local B=mmdhl.bodySound
local abs,floor,min,max,sqrt,clamp=math.abs,math.floor,math.min,math.max,math.sqrt,math.Clamp
-- Listener detail never consumes the simulation's random choices.
local audioSeed=2479
local function unit()
 audioSeed=audioSeed*16807%2147483647
 return audioSeed/2147483647
end
local function pick(n) return floor(unit()*n)+1 end
B.NET_HIT,B.NET_SLIDE,B.NET_STEP,B.NET_SPLASH,B.NET_HERE='MMDHL.BodyHit','MMDHL.BodySlide','MMDHL.BodyStep','MMDHL.BodySplash','MMDHL.BodyHere'
B.NET_BACK='MMDHL.BodyOriginal'
B.MATERIALS={'concrete','tile','wood','metal','grate','glass','plastic','drywall','flesh','dirt','grass','gravel','sand','mud','water','snow','soft'}
B.MATERIAL_AT={} for i,m in ipairs(B.MATERIALS) do B.MATERIAL_AT[m]=i end
B.PARTS={'head','torso','arm','hand','leg','foot'}
-- A carrier's 18 bodies, in their order: what each is, and the limb it belongs to (a fall is heard once a limb).
B.PART={[0]=2,2,2,1,3,3,3,4,3,3,3,4,5,5,6,5,5,6}
B.LIMB={[0]=1,1,1,2,3,3,3,3,4,4,4,4,5,5,5,6,6,6}
B.THUD=70        -- units a second: the game's own flesh thud begins here
B.HEARD=90       -- ... and ours here
B.OWN=170        -- a limb against its own body
B.MEDIUM,B.HARD=170,330
local function setting(name,default)
 local Life=mmdhl.life
 if Life and Life.Number and Life.DEFAULTS and Life.DEFAULTS['mmdhl_life_'..name]~=nil then return Life.Number(name) end
 return default
end
-- Look up the host's sliders only at an actual vocal cue, also for a client-only body.
if mmdhl.life and mmdhl.life.model then
 function mmdhl.life.model.VoiceRate(kind)
  return setting(kind=='idle' and 'idle_frequency' or 'reaction_frequency',100)/100
 end
end
-- Read-only migration from EEER. Exact paths are independent, including explicit silence.
-- Keep the latest automatic assignment for a new size, never another path's manual override.
local function carrier(path)
 if not isstring(path) then return end
 path=path:lower():gsub('\\','/')
 local name=path:match('^models/mmd/%x+/([^/]+)%.mdl$')
 if name then return path,name end
end
function B.Before(model)
 local path,name=carrier(model)
 if not path then return end
 local all=B.before
 if not all or not all.manual then
  all={voice={},skin={},automatic={},familySkin={},manual={}}
  local function each(source,take)
   local t=util.JSONToTable(file.Read(source,'DATA') or '')
   for key,v in pairs(istable(t) and t or {}) do
    local full,base=carrier(key)
    if full then take(full,base,v) end
   end
  end
  for _,source in ipairs({'assignments','overrides'}) do
   each('eeer_injury_voice/'..source..'.json',function(full,base,v)
    if not istable(v) then return end
    local id=v.bank=='none' and 'none' or isstring(v.persona) and v.persona
    if not id or id=='' then return end
    all.voice[full]=id
    if source=='overrides' then all.manual[full]=id end
    if source=='assignments' and id~='none' then
     local at,prior=tonumber(v.at) or 0,all.automatic[base]
     if not prior or at>prior.at or at==prior.at and full<prior.path then
      all.automatic[base]={voice=id,at=at,path=full}
     end
    end
   end)
  end
  each('eeer_body_impact/skin_models.json',function(full,base,v)
   if v~='bare' and v~='clothed' then return end
   all.skin[full]=v
   local prior=all.familySkin[base]
   if prior==nil then all.familySkin[base]=v elseif prior~=v then all.familySkin[base]=false end
  end)
  B.before=all
 end
 local automatic=all.automatic[name]
 return all.voice[path] or automatic and automatic.voice or nil,all.skin[path] or all.familySkin[name] or nil
end

-- What a surface is. The game's names and those of common add-ons; then a word in the name; then the kind the game gives it.
local SURFACES={
 concrete='concrete concrete_block rock boulder brick stone cavern_rock default asphalt player_control_clip no_decal friction_00 friction_10 friction_25',
 tile='tile porcelain pottery ice gmod_ice marble ceramic',
 wood='wood wood_lowdensity wood_box wood_crate wood_plank wood_solid wood_furniture wood_panel woodladder gm_ps_woodentire',
 metal='metal solidmetal metal_box metalpanel metal_bouncy slipperymetal metalvehicle metalvent combine_metal computer canister metal_barrel floating_metal_barrel metal_barrellight_hl metal_barrel_hl popcan paintcan weapon grenade gunship strider roller crowbar jalopy metal_seafloorcar gm_ps_metaltire phx_explosiveball phx_flakshell phx_ww2bomb gm_torpedo brass_bell_large brass_bell_medium brass_bell_small brass_bell_smallest frictionm_00 frictionm_10 frictionm_25',
 grate='metalgrate chainlink chain ladder',glass='glass glassbottle combine_glass',plastic='plastic plastic_box plastic_barrel plastic_barrel_buoyant plastic_barrel_verybuoyant item',
 drywall='plaster ceiling_tile',flesh='flesh bloodyflesh alienflesh armorflesh zombieflesh antlion hunter player watermelon',dirt='dirt floatingstandable',grass='grass foliage hay',
 gravel='gravel',sand='sand antlionsand quicksand',mud='mud slime slipperyslime',water='water wade puddle',snow='snow',
 soft='carpet cardboard paper papercup rubber rubbertire jeeptire jalopytire slidingrubbertire brakingrubbertire slidingrubbertire_front slidingrubbertire_rear slidingrubbertire_jalopyfront slidingrubbertire_jalopyrear phx_tire_normal phx_rubbertire phx_rubbertire2 gm_ps_soccerball',
}
local SILENT={default_silent=true,gmod_silent=true,gm_ps_egg=true}
local WORDS={'grate','grate','chainlink','grate','metal','metal','steel','metal','iron','metal','glass','glass','window','glass','wood','wood','plank','wood','tile','tile','marble','tile','ceramic','tile','porcelain','tile','concrete','concrete','asphalt','concrete',
 'rock','concrete','stone','concrete','brick','concrete','gravel','gravel','sand','sand','mud','mud','snow','snow','water','water','dirt','dirt','soil','dirt','grass','grass','foliage','grass','leaf','grass','flesh','flesh','plaster','drywall','drywall','drywall',
 'plastic','plastic','rubber','soft','carpet','soft','cloth','soft','fabric','soft','cardboard','soft','paper','soft','foam','soft','mattress','soft'}
local KINDS={[65]='flesh',[66]='flesh',[67]='concrete',[68]='dirt',[69]='plastic',[70]='flesh',[71]='grate',[72]='flesh',[73]='concrete',[74]='snow',[76]='plastic',[77]='metal',[78]='sand',[79]='grass',[80]='metal',[83]='water',[84]='tile',[85]='grass',[86]='metal',[87]='wood',[88]='concrete',[89]='glass',[90]='metal'}
local byName={} for material,names in pairs(SURFACES) do for name in names:gmatch('%S+') do byName[name]=material end end
function B.Surface(name,kind)
 name=string.lower(tostring(name or ''))
 if SILENT[name] then return nil end
 if byName[name] then return byName[name] end
 if name:sub(1,4)=='ice_' or name:sub(-4)=='_ice' then return 'tile' end
 if name~='' then for i=1,#WORDS,2 do if name:find(WORDS[i],1,true) then return WORDS[i+1] end end end
 return KINDS[tonumber(kind) or -1] or 'concrete'
end
-- By the number a contact carries: the material's place in B.MATERIALS, 0 for one that makes no sound, nil without a surface.
local known={}
function B.SurfaceAt(index)
 if not index or index<0 then return nil end
 local m=known[index]
 if m==nil then
  local name=util.GetSurfacePropName(index) or ''
  if name=='' then return nil end
  local data=util.GetSurfaceData and util.GetSurfaceData(index)
  m=B.MATERIAL_AT[B.Surface(name,data and data.material) or ''] or 0
  known[index]=m
 end
 return m
end
-- ... and by a look at the ground, where a contact does not say.
local look={mask=MASK_SOLID}
function B.Ground(from,to,filter)
 look.start,look.endpos,look.filter=from,to,filter
 local tr=util.TraceLine(look)
 if not tr or not tr.Hit then return nil end
 return B.MATERIAL_AT[B.Surface(util.GetSurfacePropName(tr.SurfaceProps or -1),tr.MatType) or ''] or 0,tr
end

local bodies={}      -- ragdoll -> its record
local row,turn={},0  -- the records in a row, for the sliding
B.bodies=bodies
B.count={contacts=0,sent=0,muted=0,slides=0,steps=0,heard=0,restored=0,splashes=0}
-- How a blow, a slide and a step go on from here: the server's half sends them, a player's game plays those of its own corpses.
local tell,tellSlide,tellStep
-- The sounds are there: else the game's own go on.
function B.Here() if B.here==nil then B.here=NLSounds~=nil and file.Exists('addons/nlsounds/data_static/nlsounds/bodies.gma','MOD') end return B.here end
-- Whether falls, slides, steps and splashes are ours to make; the landings for the life layer and the game's speech do not ask this.
-- (A game that plays as a guest is told by the server when the setting changes: there it runs no callback. B.said is what it was told last.)
function B.Sounding() return B.Here() and (B.said==nil and setting('body_sounds',1)~=0 or B.said==true) end

-- Where the parts of a single landing struck. The ring retains only a small
-- numeric receipt per group. An old entry must never keep an actor alive.
B.PLACES=64
local places,placeAt,placedAt={},0,-10
local struckBy=setmetatable({},{__mode='v'})
local groups,serial={},0
for i=1,B.PLACES*4 do places[i]=-1e9 end
local function room(count)
 local want=min(1536,max(64,24*count))
 for i=B.PLACES*4+1,want*4 do places[i]=-1e9 end
 B.PLACES=max(B.PLACES,want)
end
local function mark(at,now,st)
 if not st.group then
  serial=serial%65535+1
  st.group={id=serial}
 end
 placeAt=placeAt%B.PLACES+1
 struckBy[placeAt],groups[placeAt]=st,st.group
 local p=(placeAt-1)*4
 places[p+1],places[p+2],places[p+3],places[p+4],placedAt=at.x,at.y,at.z,now,now
end
-- The game puts its thud where the body was that struck, one to three ticks later.
function B.StruckAt(at)
 local now=CurTime()
 if now-placedAt>.18 then return false end
 local x,y,z,p=at.x,at.y,at.z,placeAt
 for _=1,B.PLACES do
  local q=(p-1)*4
  if now-places[q+4]>.18 then return false end
  if (x-places[q+1])^2+(y-places[q+2])^2+(z-places[q+3])^2<=1 then
   local st=struckBy[p]
   if st and bodies[st.ent]==st then return true,groups[p] end
  end
  p=p>1 and p-1 or B.PLACES
 end
 return false
end

-- What a tick brought ------------------------------------------------------------------------------------------------------
-- A contact's six numbers and things lie one after another in its body's list, used again every tick: body, speed, where, what
-- was met, its surface, against herself.
local STRIDE,MOST=6,16
local struck,strucks={},0
local flush,tread,tap
local function indexOf(st,phys)
 local index=phys.GetIndex and phys:GetIndex() or -1
 if index<0 then
  for i=0,17 do
   local ph=st.phys[i]
   if IsValid(ph) and ph==phys then return i end
  end
 end
 return index
end
-- The normal in a PhysicsCollide callback points out of our part. When the
-- shared landing module is absent (older installations), use translation only.
local function speeds(data)
 local landing=mmdhl.Landing
 if landing and landing.Speed then return landing.Speed(data) end
 local v,n=data.OurOldVelocity,data.HitNormal
 if not v or not n then return 0,0 end
 if data.TheirOldVelocity and IsValid(data.HitEntity) then v=v-data.TheirOldVelocity end
 local into=v:Dot(n)
 return max(0,into),sqrt(max(0,v:LengthSqr()-into*into))
end
local function contact(ent,data)
 local v=data.Speed
 if not v or not (v>=0 and v<math.huge) then return end
 local st=bodies[ent] if not st then return end
 if v<B.TREAD or v<B.TAP and not st.driven or v<80 and not B.sounds then
  -- A moving or rotating support can supply most of the closing speed.
  -- Cheap component reads leave a quiet floor free of engine calls.
  local t,w,u=data.TheirOldVelocity,data.TheirOldAngularVelocity,data.OurOldVelocity
  -- Older providers may expose optional geometry through an expensive lookup.
  local a=type(data)=="table" and rawget(data,"OurOldAngularVelocity")
  if (not t or t.x==0 and t.y==0 and t.z==0) and (not w or w.x==0 and w.y==0 and w.z==0)
     and (not a or a.x==0 and a.y==0 and a.z==0)
     and (not u or u.x*u.x+u.y*u.y+u.z*u.z<80*80) then return end
 end
 local ours,other=data.PhysObject,data.HitEntity
 if not IsValid(ours) then return end
 local into,along=speeds(data)
 if not (into and into>=0 and into<math.huge) then return end
 local Life=mmdhl.life
 if other~=ent and into>=80 and Life and Life.Impact then
  Life.Impact(ent,ours,into,other,data)
 end
 if not B.sounds then return end
 if other==ent and into<B.OWN then return end
 if into<B.HEARD then
  if st.driven and into>=B.TREAD and into<B.THUD and tread(st,data,into) then return end
  -- A brief brush can sound close up. A sustained slide has its own channel.
  if st.slide==0 and v<B.THUD and into>=B.TAP then tap(st,data,into)
  elseif st.slide==0 and into>0 and into<B.TAP and along and along>165 then
   tap(st,data,min(B.THUD-1,B.TAP+along*.035),true)
  end
  return
 end
 local index=indexOf(st,ours)
 if index<0 or index>17 then return end
 mark(ours:GetPos(),CurTime(),st)
 local n=st.n if n>=MOST then return end
 local q,l=n*STRIDE,st.list
 l[q+1],l[q+2],l[q+3],l[q+4],l[q+5],l[q+6]=index,into,data.HitPos,other,data.TheirSurfaceProps,other==ent
 st.n=n+1
 if n==0 then
  strucks=strucks+1 struck[strucks]=st
  if strucks==1 then timer.Simple(0,flush) end
 end
end
B.Contact=contact
-- Somebody lies there and a hand slides off her side and drops, a heel comes down: far under a fall, and heard close by only. Hands,
-- arms and feet; one in B.TAPS seconds a body, looked at five times a second at most. (The game is silent there.)
B.TAP,B.TAPS,B.TAP_NEAR=45,.8,260
tap=function(st,data,v,brush)
 local now=CurTime()
 if now<(st.tapAt or 0) or now-st.fellAt<.5 then return end
 st.tapAt=now+.2
 local other=data.HitEntity
 if other==st.ent then return end
 local index=indexOf(st,data.PhysObject)
 local part=B.PART[index] if part~=3 and part~=4 and part~=6 and not (brush and (part==2 or part==5)) then return end
 local pos=data.HitPos
 if not B.EarWithin(pos,B.TAP_NEAR) or st.n>=MOST then return end
 if data.Speed>=B.THUD then mark(data.PhysObject:GetPos(),now,st) end
 st.tapAt=now+B.TAPS
 local q,l,n=st.n*STRIDE,st.list,st.n
 l[q+1],l[q+2],l[q+3],l[q+4],l[q+5],l[q+6]=index,v,pos,other,data.TheirSurfaceProps,false
 st.n=n+1
 if n==0 then strucks=strucks+1 struck[strucks]=st if strucks==1 then timer.Simple(0,flush) end end
end
-- What was met: the material's place, how loud against dry land (0 for silence), and whether it is under water.
local up=Vector(0,0,18)
local function met(ent,pos,other,surface)
 if bit.band(util.PointContents(pos),CONTENTS_WATER)~=0 then
  -- Into the shallows it splashes; well under the surface it is a dull bump.
  if bit.band(util.PointContents(pos+up),CONTENTS_WATER)==0 then return B.MATERIAL_AT.water,false end
  return B.MATERIAL_AT.soft,true
 end
 local valid=IsValid(other)
 if valid and (other:IsPlayer() or other:IsNPC() or other:IsNextBot()) then return B.MATERIAL_AT.flesh,false end
 local m=B.SurfaceAt(surface)
 if m==nil and not valid then m=B.Ground(pos+up*.4,pos-up*.4,ent) end
 -- (Another ragdoll: most models leave their surface at the default.)
 if valid and other:IsRagdoll() and (m==nil or m==B.MATERIAL_AT.concrete) then m=B.MATERIAL_AT.flesh end
 return m or B.MATERIAL_AT.concrete,false
end
B.Met=met
B.WEIGHT={.9,1,.65,.5,.85,.6}  -- by part: who is heard first of what landed together
B.AGAIN,B.BETWEEN=.1,.045      -- same part, then the shared landing window
B.MOST_AT_ONCE=3
local chosen,used={},{}
flush=function()
 -- (Counted anew at once: were anything here to fail, the next tick begins again.)
 local now,all=CurTime(),strucks strucks=0
 for s=1,all do
  local st=struck[s] struck[s]=nil
  local l,n,group=st.list,st.n,st.group st.n,st.group=0,nil
  if IsValid(st.ent) and bodies[st.ent]==st then
   local count=0
   for i=1,6 do used[i]=false end
   while count<B.MOST_AT_ONCE do
    local best,bestAt=0,nil
    for i=0,n-1 do
     local q=i*STRIDE local index=l[q+1]
     if index and not used[B.LIMB[index]] and now>=(st.nextOf[index] or 0) then
      local w=l[q+2]*B.WEIGHT[B.PART[index]]
      if w>best then best,bestAt=w,q end
     end
    end
    if not bestAt then break end
    local index,speed=l[bestAt+1],l[bestAt+2]
    used[B.LIMB[index]]=true
    if count==0 and now<st.nextAny and speed<st.last*1.5 then break end
    local m,under
    if l[bestAt+6] then m,under=B.MATERIAL_AT.flesh,false else m,under=met(st.ent,l[bestAt+3],l[bestAt+4],l[bestAt+5]) end
    if m>0 then
     if count==0 then st.nextAny,st.last=now+B.BETWEEN,speed end
     if speed>=B.THUD then st.fellAt=now end
     st.nextOf[index]=now+B.AGAIN
     count=count+1
     local c=chosen[count] or {} chosen[count]=c
     c.index,c.speed,c.pos,c.material,c.own,c.under=index,speed,l[bestAt+3],m,l[bestAt+6],under
    end
   end
   for i=1,n*STRIDE do l[i]=nil end
   -- With an unreported listener the server keeps the game's own thud.
   -- A second body message would double it on every equipped listener.
   local send=count>0 and B.sounds and not (group and group.stock)
   if send and SERVER and not B.Everybody() then
    -- Keep only light touches, which have no stock counterpart.
    if group then send=false end
    for i=1,count do if chosen[i].speed>=B.THUD then send=false break end end
   end
   if send then
    B.count.contacts=B.count.contacts+n B.count.sent=B.count.sent+count
    local heard=tell(st.ent,count,chosen,group and group.id or 0)
    if group then group.accepted=SERVER or heard end
    local Life=mmdhl.life
    if SERVER and Life and Life.Trace then
     local c=chosen[1]
     Life.Trace(st.ent,'sound','impact','sent','group',group and group.id or 0,'part',c.index,'material',B.MATERIALS[c.material],'speed',c.speed,'count',count)
    end
   end
   for i=1,count do chosen[i].pos=nil end
  else for i=1,n*STRIDE do l[i]=nil end end
 end
end

-- Sliding ------------------------------------------------------------------------------------------------------------------
-- Eight times a second for each body that moves near somebody, a few bodies a turn: the parts that slide (B.SLIDERS from the heaviest
-- on, until B.SLIDING of them do), what they lie on with how much of their weight, and the loudest of it as one loop.
B.SLIDE_FROM,B.SLIDE_FULL=28,240    -- units a second
B.SLIDE_NEAR=1500
B.SLIDERS={0,2,12,15,13,16,7,11,3,14,17}  -- hips, chest, thighs, shins, hands, head, feet
B.SLIDING=4
local EVERY,TURNS=.025,5
local power,fastest={},{}
local ears,earsAt,earCount={},-1,0
local function listeners(now)
 if now<earsAt then return end
 earsAt,earCount=now+.4,0
 if CLIENT then earCount=1 ears[1]=EyePos() B.sounds=B.Audible() return end
 for _,ply in ipairs(player.GetHumans()) do earCount=earCount+1 ears[earCount]=ply:EyePos() end
end
local function near(pos,within)
 within=within or B.SLIDE_NEAR
 for i=1,earCount do if ears[i]:DistToSqr(pos)<within*within then return true end end
 return false
end
function B.EarWithin(pos,within) listeners(CurTime()) return near(pos,within) end
-- loud: 0 to 1. It travels as its root, so that the low end keeps its steps.
local function slides(st,material,loud,speed,now)
 -- (What is heard goes on until it is all but gone; what nobody would hear does not begin. Close by a heel is heard that pushes over the floor.)
 if loud<((st.slide or 0)==0 and .3 or .2)*(st.close and .17 or 1) then loud=0 end
 local strength=clamp(floor(sqrt(loud)*31+.5),0,31) speed=clamp(floor(speed/16),0,31)
 if strength==0 or SERVER and material~=0 and not B.Everybody() then material,strength,speed=0,0,0 end
 if material==0 and (st.slide or 0)==0 then return end
 -- What has not changed is said again now and then: a loop that hears nothing goes quiet by itself.
 if material==st.slide and abs(strength-st.slideStrength)<2 and abs(speed-st.slideSpeed)<3 and now<st.slideAt then return end
 local change=material~=st.slide
 st.slide,st.slideStrength,st.slideSpeed,st.slideAt=material,strength,speed,now+.28
 B.count.slides=B.count.slides+1
 st.heardSlide=tellSlide(st.ent,material,strength,speed,change,st.scrape)
 if material==0 then st.scrape=nil end
end
local gravity=600
-- What all of her weighs, looked at again every five seconds (a player may make her heavier).
local function weighs(st,now)
 if now>=(st.weighedAt or 0) then
  local all=0 for i=0,17 do local ph=st.phys[i] if IsValid(ph) then all=all+ph:GetMass() end end
  st.weight,st.weighedAt=max(all,1),now+5
 end
 return st.weight
end
local function slide(st,now)
 local hips=st.phys[0]
 if not B.sounds or not IsValid(hips) or hips:IsAsleep() or not near(hips:GetPos()) then slides(st,0,0,0,now) return end
 for m in pairs(power) do power[m],fastest[m]=nil,nil end
 st.close=near(hips:GetPos(),B.TAP_NEAR)
 local from=B.SLIDE_FROM*(st.close and .5 or 1)*(st.slide>0 and .64 or 1)
 local least=(from*.5)^2
 local loudest,loud,found,lies=0,0,0,0
 for k=1,#B.SLIDERS do
  if found>=B.SLIDING then break end
  local i=B.SLIDERS[k] local ph=st.phys[i]
  -- A moving support can slide under an almost stationary hip. Also sample
  -- the last moving part until release. Sleeping bodies never get this far.
  if IsValid(ph) and ph:IsMotionEnabled() and (i==0 or i==st.slidingPart or ph:GetVelocity():LengthSqr()>=least) then
   local mass,slid=ph:GetMass(),false
   for _,c in ipairs(ph:GetFrictionSnapshot() or {}) do
    local other=c.Other local valid=IsValid(other)
    local ent=valid and other:GetEntity() or nil
    local point,normal=c.ContactPoint,c.Normal
    if ent~=st.ent and point and normal then
     local vel=ph:GetVelocityAtPoint(point)
     if valid then vel=vel-other:GetVelocityAtPoint(point) end
     local into=vel:Dot(normal)
     local speed=sqrt(max(0,vel:LengthSqr()-into*into))
     -- (NormalForce: a part that lies on the floor reports about its own weight; 0 barely touches.)
     local force=tonumber(c.NormalForce)
     local load=not force and 1 or force>=0 and force<math.huge and min(force/max(mass*gravity,1e-3),3) or 0
     if speed>=from and speed<math.huge and load>=.05 and mass>0 and mass<math.huge then
      local m,under=met(st.ent,point,ent,c.MaterialOther)
      if m>0 and not under then
       local p=(power[m] or 0)+mass*load*speed lies=lies+mass*load
       power[m],fastest[m]=p,max(fastest[m] or 0,speed)
       slid=true
       if p>loud then loudest,loud,st.slidingPart=m,p,i end
      end
     end
    end
   end
   if slid then found=found+1 end
  end
 end
 if loudest==0 then st.slidingPart=nil slides(st,0,0,0,now) return end
 -- Keep a scrape on its current material while two supports share the
 -- load nearly equally. A full crossing takes effect on the first sample.
 if power[st.slide] and power[st.slide]>=loud*.77 then loudest=st.slide end
 local all=0 for _,p in pairs(power) do all=all+p end
 slides(st,loudest,B.SlideLoud(lies/weighs(st,now),all/lies),fastest[loudest],now)
end
-- How loud, 0 to 1: by how much of her slides (two fifths of her weight is a body that is dragged; an arm or a heel alone is far under it) and
-- by how fast (flattened: a slow drag is some 9 dB under a fast one, not 19).
function B.SlideLoud(share,speed) return min(1,share/.42)^.65*min(1,speed/B.SLIDE_FULL)^.5 end
local function sliding()
 local n=#row if n==0 then return end
 local now=CurTime()
 listeners(now)
 gravity=max(1,abs(physenv.GetGravity().z))
 for _=1,math.ceil(n/TURNS) do
  turn=turn%n+1
  local st=row[turn]
  -- (A few bodies have their turn sooner than they need it.)
  if st and now>=st.lookAt and IsValid(st.ent) then st.lookAt=now+EVERY*TURNS-.005 slide(st,now) if st.look then st.look(st,now) end end
 end
end

-- Steps ------------------------------------------------------------------------------------------------------------------------
-- An NPC's own steps the game makes on each computer (below, in the client's half). A body that the active ragdolls' engine moves has none:
-- where one of its feet is set down, that is told.
B.TREAD,B.TREADS=22,.28   -- units a second; seconds between two steps of a foot
function tread(st,data,into)
 local index=indexOf(st,data.PhysObject)
 if index~=14 and index~=17 or data.HitEntity==st.ent then return end
 local active=mmdhl.active
 if not (active and active.CanStep and active.CanStep(st.ent)) then return true end
 local now=CurTime()
 if now<(st.nextTread[index] or 0) or abs(data.HitNormal.z)<.6 then return true end
 local m=B.SurfaceAt(data.TheirSurfaceProps) if not m or m==0 then return end
 st.nextTread[index]=now+B.TREADS
 B.count.steps=B.count.steps+1
 tellStep(st.ent,m,clamp((into-B.TREAD)/70,0,1),data.HitPos)
 return true
end


-- The game's own sounds, by their names (the answer for a name is kept).
local kinds,kindCount={},0
local function stockPath(name)
 local n=string.lower(name)
 if n:find('\\',1,true) then n=n:gsub('\\','/') end
 if n:find('^[#%*%)%^]') then n=n:gsub('^[#%*%)%^]+','') end
 if n:sub(1,6)=='sound/' then n=n:sub(7) end
 return n
end
-- Only these exact Source effects may be offered back to a listener.
-- Files 1..3 are loops. Everything else is an impact at a fixed point.
local effects={'physics/body/body_medium_scrape_rough_loop1.wav','physics/body/body_medium_scrape_smooth_loop1.wav',
 'physics/flesh/flesh_scrape_rough_loop.wav'}
for _,row in ipairs({{'body/body_medium_impact_hard',6},{'body/body_medium_impact_soft',7},{'flesh/flesh_impact_hard',6}}) do
 for n=1,row[2] do effects[#effects+1]='physics/'..row[1]..n..'.wav' end
end
local codes={}
for i,path in ipairs(effects) do codes[path]=i end
local function kindOf(name)
 return codes[stockPath(name)] or false
end
local function kindFor(name)
 local kind=kinds[name]
 if kind==nil then
  if kindCount>=2048 then for k in pairs(kinds) do kinds[k]=nil end kindCount=0 end
  kind=kindOf(name) kinds[name]=kind kindCount=kindCount+1
 end
 return kind
end
-- Whether a thud or a scrape of the game's is one of our bodies'. Its flesh thud comes from the world, not from the ragdoll, at the place
-- its body had when it struck; only its scrape names her. (A flesh sound that names her is somebody's own: a kick, a punch.)
local function impactAt(d)
 if IsValid(d.Entity) or not d.Pos then return end
 local found,group=B.StruckAt(d.Pos)
 if not found then return end
 -- If the engine got there before selection, let it win on both paths.
 if not group.accepted then group.stock=true return end
 return group
end
local function stamp(ent)
 return ent.GetCreationID and ent:GetCreationID() or 0,ent.GetNW2Int and ent:GetNW2Int('MMDHLGeneration',0) or 0
end
local function writeOwner(ent)
 local created,generation=stamp(ent)
 net.WriteUInt(created,24) net.WriteUInt(generation,31)
end
local function readOwner(ent)
 local born,bound=net.ReadUInt(24),net.ReadUInt(31)
 if not IsValid(ent) then return false end
 local created,generation=stamp(ent)
 return created==born and generation==bound
end
local function stamped()
 -- The fixed fields follow the legacy packet. Vector sizes vary, so
 -- check remaining bytes only after consuming the old layout.
 return not net.BytesLeft or (net.BytesLeft() or 0)>=6
end

-- A server sound never reaches the client's EntityEmitSound hook. For the few stock lines
-- we can replace, send an exact numeric description of the original alongside the cue. A
-- listener who cannot start the cue can then play that line locally. Unknown speech stays
-- with the engine. Names, arbitrary paths and sentence indices never cross this channel.
B.NET_VOICE='MMDHL.BodyVoice'
local stock,byStem={},{}
local prefixes={'','*',')','^','#'}
local function addStock(class,folder,names,moment,sentence)
 for name in names:gmatch('%S+') do
  local stem=folder..name
  local row={code=#stock+1,stem=stem,class=class,moment=moment,sentence=sentence,pain=moment:sub(1,4)=='hurt'}
  stock[row.code],byStem[stem]=row,row
 end
end
for _,folder in ipairs({'vo/npc/male01/','vo/npc/female01/'}) do
 addStock('npc_citizen',folder,'ow','hurt1')
 addStock('npc_citizen',folder,'pain myleg mygut imhurt hitingut','hurt2')
 addStock('npc_citizen',folder,'uhoh incoming headsup strider watchout getdown takecover ohno gethellout runforyourlife','startle')
 addStock('npc_citizen',folder,'help no scream wetrustedyou','fear')
 addStock('npc_citizen',folder,'fantastic finally nice yeah gotone goodgod likethat','laugh')
 addStock('npc_citizen',folder,'ok lead ready squad holddown leadon imsticking letsgo hi hello','yes')
 addStock('npc_citizen',folder,'question answer vquestion vanswer gordead','hum')
end
for _,v in ipairs({{'npc_combine_s','combine_soldier','COMBINE_'},{'npc_metropolice','metropolice','METROPOLICE_'}}) do
 addStock(v[1],'npc/'..v[2]..'/','pain','hurt2')
 addStock(v[1],'npc/'..v[2]..'/','die','hurt3')
 addStock(v[1],v[3],'PAIN','hurt2',true)
 addStock(v[1],v[3],'DIE','hurt3',true)
end
addStock('player','player/','pl_pain pl_fallpain','hurt1')
function B.MatchStock(d)
 local sentence=(tonumber(d.SentenceIndex) or -1)>=0
 local name=sentence and d.OriginalSoundName or d.SoundName
 if not isstring(name) or not IsValid(d.Entity) then return end
 local prefix,stem,digits
 if sentence then
  stem,digits=name:match('^([A-Z_]+)(%d%d?)$')
  prefix=''
 else
  prefix,stem,digits=name:lower():match('^([*%)^#]?)([%w_/]-)(%d?%d?)%.wav$')
 end
 local row=stem and byStem[stem]
 if not row or row.class~=d.Entity:GetClass() or (row.sentence==true)~=sentence then return end
 for i,value in ipairs(prefixes) do
  if prefix==value then return row,i,#digits,tonumber(digits) or 0 end
 end
end
if SERVER then
 util.AddNetworkString(B.NET_VOICE)
 local ready=setmetatable({},{__mode='k'})
 net.Receive(B.NET_VOICE,function(bits,ply)
  if bits~=3 or not IsValid(ply) then return end
  local version,sentences=net.ReadUInt(2),net.ReadBool()
  ready[ply]=version==2 and (sentences and 2 or 1) or nil
 end)
 function B.EveryVoice(sentence)
  -- Do not reuse the body bank acknowledgement or a cached player count. The player
  -- who just joined may have no voices, including the host of a listen server.
  for _,ply in ipairs(player.GetHumans()) do
   if not ready[ply] or sentence and ready[ply]<2 then return false end
  end
  return true
 end
 function B.Offer(d,ent,row,prefix,width,value,moment,dice,strength,reuse)
  local code=mmdhl.life.MOMENT_AT[moment]
  if not code or not IsValid(ent) or not IsValid(d.Entity) then return false end
  local pos=d.Pos or d.Entity:GetPos()
  net.Start(B.NET_VOICE)
  net.WriteUInt(d.Entity:EntIndex(),13) net.WriteUInt(ent:EntIndex(),13) net.WriteVector(pos)
  net.WriteUInt(row.code,8) net.WriteUInt(prefix,3) net.WriteUInt(width,2) net.WriteUInt(value,7)
  net.WriteUInt(clamp(floor(d.SoundLevel or 75),0,255),8) net.WriteUInt(clamp(floor(d.Pitch or 100),0,255),8)
  net.WriteUInt(clamp(floor((d.Volume or 1)*255+.5),0,255),8)
  net.WriteUInt(code,6) net.WriteUInt(dice%4096,12) net.WriteUInt(clamp(floor(strength*15+.5),0,15),4)
  net.WriteBool(reuse)
  writeOwner(d.Entity) writeOwner(ent)
  net.SendPAS(pos)
  return true
 end
else
 net.Receive(B.NET_VOICE,function()
  local emitter,ent,pos=Entity(net.ReadUInt(13)),Entity(net.ReadUInt(13)),net.ReadVector()
  local row,prefix,width,value=stock[net.ReadUInt(8)],prefixes[net.ReadUInt(3)],net.ReadUInt(2),net.ReadUInt(7)
  local level,pitch,volume=net.ReadUInt(8),net.ReadUInt(8),net.ReadUInt(8)/255
  local cue,dice,strength,reuse=net.ReadUInt(6),net.ReadUInt(12),net.ReadUInt(4)/15,net.ReadBool()
  if not row or not prefix or width>2 or value>=10^width then return end
  local sourceOk,current=true,true
  if stamped() then sourceOk,current=readOwner(emitter),readOwner(ent) end
  local Life=mmdhl.life
  -- The body that is seen speaks, also when the NPC behind it is not sent any more or gone. Only the game's line is from the NPC.
  local r=current and Life and Life.here and Life.here[ent]
  local moment=Life and Life.MOMENTS[cue]
  local voice=Life and Life.voice
  local why='no_owner'
  if r and voice and moment and (moment==row.moment or row.pain and Life.model.PAIN[moment]) then
   local ok,seconds,reason=pcall(voice.Play,r,moment,strength,dice,true,reuse)
   if ok and seconds then return end
   why=ok and reason or 'play_error'
  end
  local suffix=width==0 and '' or width==2 and string.format('%02d',value) or tostring(value)
  local original=prefix..row.stem..suffix..(row.sentence and '' or '.wav')
  local source=sourceOk and IsValid(emitter) and emitter:GetClass()==row.class and emitter:EntIndex() or 0
  if row.sentence then EmitSentence(original,pos,source,CHAN_VOICE,volume,level,0,pitch)
  else
   EmitSound(original,pos,source,CHAN_VOICE,volume,level,0,pitch)
   if r and voice and voice.Words then
    local seconds=SoundDuration(row.stem..suffix..'.wav') or 0
    if seconds>=.15 and seconds<=30 then voice.Words(r,floor(seconds*5000/max(50,pitch)+.5),dice) end
   end
  end
  if Life and Life.Trace then Life.Trace(ent,'voice',row.moment,'stock_replayed','code',row.code,'why',why) end
 end)
end

-- A body comes and goes: its record, its callback, its place in the row. True when it is one of ours, with a carrier's 18 bodies.
local untrack
local function track(ent,who)
 if ent:GetPhysicsObjectCount()~=18 then return false end
 local st=bodies[ent]
 if st and (st.generation~=who.generation or st.asset~=who.asset or st.instance~=who.instance) then untrack(ent) st=nil end
 if st then st.driven=who.driven return true end
 st={ent=ent,driven=who.driven,phys={},list={},n=0,nextOf={},nextTread={},nextAny=0,last=0,fellAt=-1,slide=0,slideStrength=0,slideSpeed=0,slideAt=0,lookAt=0}
 st.generation,st.asset,st.instance=who.generation,who.asset,who.instance
 for i=0,17 do st.phys[i]=ent:GetPhysicsObjectNum(i) end
 bodies[ent]=st row[#row+1]=st
 room(#row)
 st.callback=ent:AddCallback('PhysicsCollide',contact)
 return true
end
untrack=function(ent)
 local st=bodies[ent] if not st then return end
 bodies[ent]=nil
 if IsValid(ent) then
  if st.callback then ent:RemoveCallback('PhysicsCollide',st.callback) end
  if st.slide~=0 and B.sounds then tellSlide(ent,0,0,0,true) end
 end
 for i=#row,1,-1 do if row[i]==st then table.remove(row,i) end end
end
local function watchSlides(on)
 if not on then timer.Remove('MMDHL.BodySlide') elseif not timer.Exists('MMDHL.BodySlide') then timer.Create('MMDHL.BodySlide',EVERY,0,sliding) end
end

if SERVER then
 for _,name in ipairs({B.NET_HIT,B.NET_SLIDE,B.NET_STEP,B.NET_SPLASH,B.NET_HERE,B.NET_BACK}) do util.AddNetworkString(name) end
 function tell(ent,count,chosen,id)
  -- Match a displaced original to the ordered receipt. A quiet touch
  -- without a Source counterpart can still use the unreliable channel.
  net.Start(B.NET_HIT,id==0)
  net.WriteUInt(ent:EntIndex(),13) net.WriteUInt(count,2)
  for i=1,count do
   local c=chosen[i]
   net.WriteUInt(c.index,5) net.WriteUInt(c.material,5) net.WriteUInt(min(511,floor(c.speed/4)),9) net.WriteBool(c.own) net.WriteBool(c.under) net.WriteVector(c.pos)
  end
  net.WriteUInt(id,16) writeOwner(ent)
  net.SendPAS(ent:GetPos())
 end
 local function writeMix(d)
  net.WriteUInt(clamp(floor(d.SoundLevel or 75),0,255),8)
  net.WriteUInt(clamp(floor(d.Pitch or 100),0,255),8)
  net.WriteUInt(clamp(floor((d.Volume or 1)*255+.5),0,255),8)
 end
 function tellSlide(ent,material,strength,speed,change,scrape)
  net.Start(B.NET_SLIDE,not change)
  net.WriteUInt(ent:EntIndex(),13) net.WriteUInt(material,5) net.WriteUInt(strength,5) net.WriteUInt(speed,5)
  writeOwner(ent)
  if scrape and (material==0 or scrape.passed and CurTime()-scrape.at>.3) then scrape=nil end
  net.WriteUInt(scrape and scrape.code or 0,2)
  if scrape then writeMix(scrape) net.WriteBool(scrape.passed) end
  net.SendPAS(ent:GetPos())
 end
 function tellStep(ent,material,strength,at)
  net.Start(B.NET_STEP,true)
  net.WriteUInt(ent:EntIndex(),13) net.WriteUInt(material,5) net.WriteUInt(floor(strength*15+.5),4) net.WriteVector(at)
  writeOwner(ent)
  net.SendPAS(at)
 end

 -- The game's own sounds --------------------------------------------------------------------------------------------------------
 -- Life's server hook is the only owner of speech. This hook handles physical sounds only.
 -- A guest who has not got the sounds (no RTX package) would hear nothing where the game's are silenced. So they stay for all as long as
 -- such a one plays here; each game that has the sounds says so once.
 local has=setmetatable({},{__mode='k'})
 local everybody,askedAt=true,-1
 local function membership(ply) has[ply]=nil askedAt=-1 end
 net.Receive(B.NET_HERE,function(bits,ply)
  if IsValid(ply) then has[ply]=bits==2 and net.ReadUInt(2)==1 askedAt=-1 end
 end)
 function B.Everybody()
  local now=CurTime()
  if now<askedAt then return everybody end
  everybody,askedAt=true,now+1
  for _,ply in ipairs(player.GetHumans()) do if IsValid(ply) and not has[ply] then everybody=false break end end
  return everybody
 end
 -- Whether the life layer gives this one a voice of her own ('none' was chosen: then the game's lines stay).
 function B.Speaks(ent)
  local Life=mmdhl.life
  if not Life or Life.active~=true or #mmdhl.lifeVoices.List()==0 then return false end
  if not Life.Person then return true end
  -- (Somebody the layer does not know, or who has no voice, keeps the game's.)
  local p=Life.Person(ent)
  return p~=nil and p.voice~=nil and p.voice~='none'
 end
 local function emitted(d)
  local name=d.SoundName if not name then return end
  local code=kindFor(name)
  if not code or not B.sounds then return end
  if code<=3 then
   local st=bodies[d.Entity] if not st then return end
   if bit.band(d.Flags or 0,36)~=0 then st.scrape=nil st.slideAt=0 return end
   local passed=st.slide==0 or not B.Everybody()
   local prior=st.scrape
   local s=prior or {}
   local first=not prior or s.code~=code or s.passed~=passed
   s.code,s.at,s.passed=code,CurTime(),passed
   s.SoundLevel,s.Pitch,s.Volume=d.SoundLevel,d.Pitch,d.Volume
   st.scrape=s
   if passed then return end
   if first then tellSlide(st.ent,st.slide,st.slideStrength,st.slideSpeed,true,s) end
  else
   local group=impactAt(d)
   if not group or not B.Everybody() then return end
   if not group.offered then
    net.Start(B.NET_BACK)
    net.WriteUInt(group.id,16) net.WriteUInt(code,5)
    writeMix(d) net.WriteVector(d.Pos)
    net.SendPAS(d.Pos)
    group.offered=true
   end
  end
  B.count.muted=B.count.muted+1 return false
 end

 -- Into the water -------------------------------------------------------------------------------------------------------------------
 -- The game lets a ragdoll fall into water without a sound. It says when the water rises on an entity; how fast she came is what
 -- her hips do then. (A game whose RTX Water hears each limb by itself leaves it out: B.Splash on the client.)
 local function wet(ent,old,new)
  local st=bodies[ent]
  if not st or old~=0 or new==0 then return end
  local hips=st.phys[0] if not IsValid(hips) then return end
  local now,v=CurTime(),hips:GetVelocity()
  if v.z>-60 or now<(st.splashAt or 0) then return end
  st.splashAt=now+.4
  -- The surface: from above her down to the first water.
  local at=hips:GetPos()
  look.mask,look.start,look.endpos,look.filter=MASK_WATER,at+Vector(0,0,96),at-Vector(0,0,48),ent
  local tr=util.TraceLine(look) look.mask=MASK_SOLID
  if tr and tr.Hit and not tr.StartSolid then at=tr.HitPos end
  net.Start(B.NET_SPLASH,true)
  net.WriteUInt(ent:EntIndex(),13) net.WriteUInt(min(255,floor(-v.z/5)),8) net.WriteVector(at)
  writeOwner(ent)
  net.SendPAS(at)
 end

 -- Who is here --------------------------------------------------------------------------------------------------------------------
 local listening
 local function hang()
  local sounds=next(bodies)~=nil and B.sounds==true
  if listening==sounds then return end
  listening=sounds
  if sounds then
   hook.Add('EntityEmitSound','MMDHL.BodySound',emitted)
   hook.Add('OnEntityWaterLevelChanged','MMDHL.BodySound',wet)
   hook.Add('PlayerInitialSpawn','MMDHL.BodySound',membership)
   hook.Add('PlayerDisconnected','MMDHL.BodySound',membership)
  else
   askedAt=-1
   hook.Remove('EntityEmitSound','MMDHL.BodySound')
   hook.Remove('OnEntityWaterLevelChanged','MMDHL.BodySound')
   hook.Remove('PlayerInitialSpawn','MMDHL.BodySound')
   hook.Remove('PlayerDisconnected','MMDHL.BodySound')
  end
  watchSlides(sounds)
 end
 local function drop(ent) untrack(ent) end
 local function take(ent,who)
  if not B.on or not IsValid(ent) then return end
  local kind=who.kind
  local life=mmdhl.life
  if (kind=='ragdoll' or kind=='corpse' or kind=='body') and not who.hidden and ent:GetClass()=='prop_ragdoll'
     and (not life or not life.Serves or life.Serves(kind)) then track(ent,who)
  else drop(ent) end
 end
 -- With the life layer the bodies are watched even if sounds are off, so she still feels a landing. The
 -- setting, or a missing archive, ends the sounds alone.
 function B.Wanted()
  local Life=mmdhl.life
  if Life then return Life.active~=false end
  return B.Sounding()
 end
 -- Begins or ends by the settings; whoever is here already is taken along.
 function B.Refresh()
  local on,sounds=B.Wanted(),B.Sounding()
  if on==(B.on==true) and sounds==(B.sounds==true) then return end
  local was=B.on==true
  if B.sounds~=nil and sounds~=B.sounds then net.Start(B.NET_HERE) net.WriteBool(sounds) net.Broadcast() end
  if B.sounds and not sounds then
   for _,st in pairs(bodies) do st.slide,st.heardSlide,st.scrape=0,nil,nil end
   placedAt=-10
   if placeAt>0 then places[placeAt*4]=-1e9 end
  end
  B.on,B.sounds=on,sounds
  if on and not was then for ent,who in pairs(mmdhl.Characters and mmdhl.Characters() or {}) do take(ent,who) end
  elseif was and not on then for ent in pairs(bodies) do drop(ent) end end
  hang()
 end
 hook.Add('MMDHLCharacterAppeared','MMDHL.BodySound',function(ent,who) B.Refresh() take(ent,who) hang() end)
 hook.Add('MMDHLCharacterChanged','MMDHL.BodySound',function(ent,who) take(ent,who) hang() end)
 hook.Add('MMDHLCharacterGone','MMDHL.BodySound',function(ent) drop(ent) hang() end)
 cvars.AddChangeCallback('mmdhl_life_body_sounds',function() timer.Simple(0,B.Refresh) end,'MMDHL.BodySound')
 local Life=mmdhl.life
 if Life then
  -- Group changes do not respawn the actor. Follow the authoritative ownership
  -- transition on the same entity, including the return to the original add-on.
  hook.Add('MMDHLLifeOwns','MMDHL.BodySound',function(ent,owned)
   local who=owned and mmdhl.Characters and mmdhl.Characters()[ent]
   if who then take(ent,who) else drop(ent) end
   hang()
  end)
  -- A replicated group convar has no listener callback. Reuse the existing
  -- settings message for NPC shoes and client-only corpses on actual changes.
  local function groups()
   if not Life.Number then return end
   net.Start(B.NET_HERE) net.WriteBool(B.Sounding())
   net.WriteBool(Life.Number('npcs')~=0) net.WriteBool(Life.Number('corpses')~=0) net.Broadcast()
  end
  cvars.AddChangeCallback('mmdhl_life_npcs',groups,'MMDHL.BodySound')
  cvars.AddChangeCallback('mmdhl_life_corpses',groups,'MMDHL.BodySound')
  Life.ImpactsComeFrom='sound'
  if Life.parts then Life.parts[#Life.parts+1]={on=function() B.Refresh() end,off=function() B.Refresh() end} end
 end
end

if CLIENT then
 hook.Add('InitPostEntity','MMDHL.BodySound',function()
  hook.Remove('InitPostEntity','MMDHL.BodySound')
  -- (A server without the Hotloader does not know the name.)
  if NLSounds and NLSounds.Open and NLSounds.Open('bodies') and util.NetworkStringToID(B.NET_HERE)~=0 then
   net.Start(B.NET_HERE) net.WriteUInt(1,2) net.SendToServer()
  end
  local v=NLSounds and NLSounds.Voices
  if v and v.BANK_VERSION==2 and v.Here and v.Here() and mmdhl.life and mmdhl.life.voice and CreateSound and util.NetworkStringToID(B.NET_VOICE)~=0 then
   net.Start(B.NET_VOICE) net.WriteUInt(v.BANK_VERSION,2) net.WriteBool(EmitSentence~=nil) net.SendToServer()
  end
 end)
 -- How loud each part is heard: its level in dB (how far), and what a hard landing of it weighs.
 B.LEVEL={76,78,73,69,75,72}
 B.TAKES={3,2,2}      -- of each part and ground: light, middle, hard
 local last,before={},{}
 local function sounds() return NLSounds and NLSounds.Open and NLSounds.Open('bodies') and NLSounds or nil end
 function B.Volume() return clamp(setting('body_volume',100)/100,0,1.5) end
 -- Skin or cloth of a part (head and hands are always bare in the recordings), by the character's own choice.
 function B.Bare(ent,part)
  if part==1 or part==4 then return false end
  return IsValid(ent) and B.SkinOf(ent)=='bare'
 end
 -- How loud a blow is, against its own recording: rises fast from the first touch and flattens towards a great fall. Set in the engine's
 -- own mix beside the game's thuds: a fall from the height of a room is as loud as theirs, a slip softer.
 function B.Loud(speed) return clamp(1-math.exp(-(speed/220)^1.3),.1,.95) end
 -- Under a landing of the heavy parts lies a low push of its own (the clips hold what the ground answers, this the weight): by the
 -- speed, and by the floor: stone answers short, earth dull, boards ring. One a landing: another only after B.PUSH seconds, or for a blow
 -- half as hard again.
 B.WEIGHTY={.45,1,0,0,.8,.8}
 B.FLOOR={concrete='hard',tile='hard',metal='hard',grate='hard',glass='hard',wood='hollow',plastic='hollow',drywall='hollow'}
 B.FLOORS={hard=.8,hollow=1,soft=.4}
 B.PUSH=.25
 local pushes=setmetatable({},{__mode='k'})
 local function push(S,index,ground,speed,part,pos)
  local weight=clamp((speed-90)/310,0,1)*part
  if weight<=0 then return end
  local now,p=RealTime(),pushes[index] if not p then p={at=-1,weight=0} pushes[index]=p end
  if now-p.at<B.PUSH and now>=p.at and weight<p.weight*1.5 then return end
  p.at,p.weight=now,weight
  local floor=B.FLOOR[ground] or 'soft'
  S.Play('body.weight_'..floor,pos,weight,nil,B.FLOORS[floor]*B.Volume())
 end
 -- What meets water RTX Water hears by itself, limb by limb, while it is on.
 local function waterSpeaks() local W=RTXWater and RTXWater.Sounds return W~=nil and (W.On==nil or W.On()==true) end
 local wetHit=setmetatable({},{__mode='k'})
 local function wetNow(ent,now)
  local wet=wetHit[ent]
  if wet and now>=wet.at-.03 and now<=wet.at+.2 then return wet end
 end
 -- (The first play of a clip reads it from the disk, up to a millisecond: two of them in a frame, then one that was heard before.)
 B.FRESH=2
 local known,strokes,fresh,freshAt={},{},0,-1
 function B.Hit(ent,index,material,speed,own,under,pos,first,entity)
  local S=sounds() if not S or not S.Emit or B.Volume()<=0 or not B.Sounding() then return end
  local part=B.PART[index] local ground=B.MATERIALS[material] if not part or not ground then return end
  -- A small movement was audible to someone here. Check this particular listener, too.
  local tap=speed<B.THUD
  if tap and EyePos():DistToSqr(pos)>B.TAP_NEAR*B.TAP_NEAR then return end
  if ground=='water' then
   local wet=wetNow(ent,CurTime())
   if wet then return wet.confirmed end
   if waterSpeaks() then return end
  end
  local tier=speed>=B.HARD and 3 or speed>=B.MEDIUM and 2 or 1
  local skin=B.Bare(ent,part) and 'b' or 'c'
  local key=((material*8+part)*4+tier)*2+(skin=='b' and 1 or 0)
  local n=B.TAKES[tier] local take=pick(n)
  if take==last[key] then take=take%n+1 end
  if n>2 and take==before[key] and unit()<.68 then
   repeat take=take%n+1 until take~=last[key]
  end
  local clips=string.format('nlsounds/b/%s/%s/%s_%s_%%02d.wav',skin,ground,B.PARTS[part],tier==3 and 'hard' or tier==2 and 'medium' or 'soft')
  -- (The first two times: the takes the engine has been handed ahead.)
  local times=strokes[key] or 0
  if times<2 and S.Known then for i=1,n do if i~=last[key] and S.Known(string.format(clips,i)) then take=i break end end end
  local path=string.format(clips,take)
  if not known[path] and S.Known and S.Known(path) then known[path]=true end
  local frame=FrameNumber() if frame~=freshAt then freshAt,fresh=frame,0 end
  if not known[path] and fresh>=B.FRESH then
   path=nil for i=1,n do if known[string.format(clips,i)] then take=i path=string.format(clips,i) break end end
   if not path then return end
  end
  if S.Present and not S.Present(path) then return end
  local volume=B.Loud(speed)*B.Volume()
  if not first then volume=volume*(.58+.1*unit()) end
  if own then volume=volume*.5 end
  if under then volume=volume*.7 end
  local level,pitch=B.LEVEL[part]+(speed>600 and 4 or 0),(under and 84 or 100)+pick(9)-5
  if tap then
   -- A hand settling is light, a heel a little lower. Neither gets the weight under a fall.
   volume=volume*(.6+.4*clamp((speed-B.TAP)/(B.THUD-B.TAP),0,1))
   level,pitch=level-4,pitch+(part==4 and 4 or part==6 and -3 or 0)
  end
  local heard,reason=S.Emit(path,pos,level,volume,pitch,CHAN_AUTO,under and S.DULL or 0)
  local Life=mmdhl.life
  if Life and Life.Trace then
   Life.Trace(ent,'sound','take',heard and 'accepted' or 'rejected','path',path,'gain',volume,'pitch',pitch,'speed',speed,'part',index,'material',ground,'reason',reason)
  end
  if not heard then return end
  B.count.heard=B.count.heard+1
  before[key],last[key],strokes[key]=last[key],take,times+1
  if heard and not known[path] then known[path]=true fresh=fresh+1 end
  if ground=='water' and IsValid(ent) then wetHit[ent]={at=CurTime(),ours=true,confirmed=true} end
  if first and S.Play and not own and not under and ground~='water' then push(S,IsValid(ent) and ent or entity or 0,ground,speed,B.WEIGHTY[part],pos) end
  return true
 end
 -- The server's stock impact never calls the local sound hook. Its numeric
 -- offer follows the ordered group. One admitted part accounts for the group.
 local receipts={}
 net.Receive(B.NET_HIT,function()
  local entity=net.ReadUInt(13) local ent=Entity(entity)
  local n=net.ReadUInt(2)
  for i=1,n do
   local c=chosen[i] or {} chosen[i]=c
   c.index,c.material,c.speed,c.own,c.under,c.pos=net.ReadUInt(5),net.ReadUInt(5),net.ReadUInt(9)*4,net.ReadBool(),net.ReadBool(),net.ReadVector()
  end
  local guarded=stamped()
  local id=guarded and net.ReadUInt(16) or 0
  -- A listener outside the visible set still has the point of contact.
  if guarded and not readOwner(ent) and IsValid(ent) then return end
  local heard=tell(ent,n,chosen,entity)
  if id>0 then
   local key=id%256
   local receipt=receipts[key] or {}
   receipt.id,receipt.at,receipt.entity,receipt.heard=id,CurTime(),entity,heard
   receipts[key]=receipt
  end
  local Life=mmdhl.life
  if Life and Life.Trace then Life.Trace(ent,'sound','impact',heard and 'accepted' or 'rejected','group',id,'count',n) end
 end)
 local replaying
 net.Receive(B.NET_BACK,function()
  local id,code=net.ReadUInt(16),net.ReadUInt(5)
  local level,pitch,volume,at=net.ReadUInt(8),net.ReadUInt(8),net.ReadUInt(8)/255,net.ReadVector()
  if code<=3 or not effects[code] then return end
  local receipt=receipts[id%256]
  if receipt and (receipt.id~=id or CurTime()-receipt.at>1) then receipt=nil end
  if receipt and receipt.heard then return end
  replaying=true
  local ok,started=pcall(EmitSound,effects[code],at,0,CHAN_AUTO,volume,level,0,pitch,0)
  replaying=nil
  if ok and started~=false then B.count.restored=B.count.restored+1 end
  local Life=mmdhl.life
  if Life and Life.Trace then Life.Trace(receipt and Entity(receipt.entity),'sound','impact',ok and started~=false and 'restored' or 'failed','group',id,'code',code) end
 end)
 -- Sliding: one loop a body. It follows what is said (loud: 0 to 1), changes with the ground, goes quiet at a stop and ends by itself when
 -- nothing more is said (NLSounds.FORGOTTEN).
 local loops=setmetatable({},{__mode='k'})
 local takes=setmetatable({},{__mode='k'})
 local function live(loop)
  return loop and not loop.gone and (not loop.Playing or loop:Playing())
 end
 local function release(ent,fade)
  local l=loops[ent]
  if l then l.loop:Stop(fade) loops[ent]=nil end
 end
 cvars.AddChangeCallback('mmdhl_life_body_volume',function(_,_,value)
  if tonumber(value)==0 then
   for ent in pairs(loops) do release(ent,.09) end
  end
 end,'MMDHL.BodyVolume')
 -- The player's own slider at 0 is silence: then no scrape of the game stands in for ours either.
 local function muted() return setting('body_volume',100)<=0 end
 -- The bank calls this only at capacity. Keep the body being handled,
 -- then prefer an audible nearby drag to a much more distant one.
 local function farthest(pool,ent)
  local me=LocalPlayer and LocalPlayer()
  local aim=IsValid(me) and me.GetEyeTrace and me:GetEyeTrace()
  local focus=aim and aim.Entity
  local eye=EyePos()
  local far=ent==focus and -1 or eye:DistToSqr(ent:GetPos())*1.5
  local choice
  for loop in pairs(pool) do
   if loop.bodySlide and loop.ent~=focus and IsValid(loop.ent) then
    local d=eye:DistToSqr(loop.ent:GetPos())
    if d>far then far,choice=d,loop end
   end
  end
  return choice
 end
 local function restoreSlide(ent,stock,prior)
  if not stock or not NLSounds or not NLSounds.GameLoop then release(ent,.1) return end
  if stock.passed and not (prior and prior.stopped) then release(ent,.1) return end
  local loop=NLSounds.GameLoop(effects[stock.code],ent,stock.level)
  if not loop then release(ent,.1) return end
  if not prior or loop~=prior.loop then
   release(ent,.08)
   loops[ent]={loop=loop,stock=true,stopped=prior and prior.stopped}
   B.count.restored=B.count.restored+1
  end
  loop:Set(1,stock.pitch,.08,stock.volume)
 end
 -- The metal recordings carry a pronounced ring, particularly on bare
 -- skin. Keep the texture below the nearby voices even on a quick drag.
 -- These are per-recording trims. Listener gain remains a final multiplier.
 local trim={metal=.65,grate=.87,glass=.85,wood=.92}
 function B.Slide(ent,material,loud,speed,stock)
  if not IsValid(ent) then return end
  local l=loops[ent]
  if l and not live(l.loop) then release(ent,0) l=nil end
  local ground=B.MATERIALS[material]
  if not ground or loud<=0 then
   -- Keep the silent patch for a short reversal. A lost end packet or
   -- a complete stop releases the slot via the shared loop watchdog.
   if l then l.loop:Set(0,l.loop.pitch,.1) l.quiet=true end
   return
  end
  if ground=='water' and waterSpeaks() then release(ent,.1) return end
  if muted() then
   release(ent,.1)
   if stock and stock.passed and ent.StopSound then replaying=true pcall(ent.StopSound,ent,effects[stock.code]) replaying=nil end
   return
  end
  local S=sounds()
  local gain=B.Volume()
  if not S or not S.Loop or gain<=0 or not B.Sounding() then return restoreSlide(ent,stock,l) end
  local skin=B.Bare(ent,2) and 'b' or 'c'
  if not l or l.material~=material or l.skin~=skin then
   local prior=l and l.loop
   local history=takes[ent] or {}
   local key=material+(skin=='b' and 32 or 0)
   local dice=history[key] and 1-history[key] or pick(2)-1
   local loop=S.Loop('slide.'..skin..'.'..ground,ent,dice,prior,farthest)
   if not live(loop) then return restoreSlide(ent,stock,l) end
   if prior and prior~=loop and not prior.gone then prior:Stop(.13) end
   history[key],takes[ent]=dice,history
   loop.bodySlide=true
   l={loop=loop,material=material,skin=skin,offset=unit()*4-2,stopped=l and l.stopped}
   loops[ent]=l
  end
  local pitch=89+22*min(speed/240,1.2)+l.offset
  if ground=='metal' then pitch=pitch*(skin=='b' and .77 or .84) end
  gain=gain*(trim[ground] or 1)
  if l.loop:Set(loud,pitch,.12,gain)==false or not live(l.loop) then return restoreSlide(ent,stock,l) end
  l.quiet=nil
  if stock and stock.passed and not l.stopped and ent.StopSound then
   replaying=true
   l.stopped=pcall(ent.StopSound,ent,effects[stock.code])
   replaying=nil
  end
  local Life=mmdhl.life
  if Life and Life.Trace then Life.Trace(ent,'sound','slide','playing','material',ground,'speed',speed,'strength',loud,'gain',gain,'pitch',pitch,'path',l.loop.file) end
  return true
 end
 net.Receive(B.NET_SLIDE,function()
  local ent,material,loud,speed=Entity(net.ReadUInt(13)),net.ReadUInt(5),(net.ReadUInt(5)/31)^2,net.ReadUInt(5)*16
  local guarded=stamped()
  local valid=not guarded or readOwner(ent)
  local code=guarded and net.ReadUInt(2) or 0
  local stock=code>0 and {code=code,level=net.ReadUInt(8),pitch=net.ReadUInt(8),volume=net.ReadUInt(8)/255,passed=net.ReadBool()} or nil
  if valid then B.Slide(ent,material,loud,speed,stock) end
 end)
 -- Into the water: the body, and a moment later what it threw up comes down again.
 local function sounded(ent,kind,x,y,z,now)
  if IsValid(ent) then wetHit[ent]={at=now,confirmed=true} end
 end
 local function taken(ent,now)
  local wet=wetNow(ent,now)
  if wet and wet.ours then return true end
 end
 function B.Splash(speed,at,ent)
  if not NLSounds or not NLSounds.Play or not B.Sounding() or B.Volume()<=0 then return end
  if ent and not IsValid(ent) or wetNow(ent,CurTime()) then return end
  local entry={at=CurTime()}
  if ent then wetHit[ent]=entry end
  local function current()
   return (not ent or IsValid(ent) and wetHit[ent]==entry) and B.Sounding() and B.Volume()>0 and NLSounds and NLSounds.Play
  end
  local function play()
   if not current() then return end
   local strength=clamp((speed-60)/640,0,1)
   if not NLSounds.Play('water.body',at,strength,nil,B.Volume()) then
    if ent then wetHit[ent]=nil end
    return
   end
   entry.ours,entry.confirmed,entry.at=true,true,CurTime()
   B.count.splashes=B.count.splashes+1
   if strength>.15 then timer.Simple(.35+.3*strength,function()
    if current() then NLSounds.Play('water.fallback',at,strength,nil,B.Volume()) end
   end) end
  end
  if not waterSpeaks() then play()
  elseif ent and RTXWater.Sounds.reportsHits then timer.Simple(.1,play)
  elseif ent then wetHit[ent]=nil end
 end
 net.Receive(B.NET_SPLASH,function()
  local ent,speed,at=Entity(net.ReadUInt(13)),net.ReadUInt(8)*5,net.ReadVector()
  if not stamped() or readOwner(ent) then B.Splash(speed,at,ent) end
 end)
 -- Steps. The game makes an NPC's on each computer, by the ground, in stout shoes. Of somebody in heels or with bare feet they are
 -- exchanged here; the hook is there only while such a one is.
 local GROUNDS={concrete='concrete',tile='tile',wood='wood',woodpanel='wood',metal='metal',duct='metal',ladder='metal',metalgrate='grate',chainlink='grate',dirt='dirt',grass='grass',gravel='gravel',sand='sand',mud='mud',snow='snow',slosh='water',wade='water',rubber='soft'}
 local shod={}
 local grounds,groundCount={},0
 local function trodden(ent,ground,strength,at)
  local S=NLSounds if not S or not S.Play then return nil end
  local name='step.'..(shod[ent] or B.Shoes(ent))..'.'..ground
  if not S.Has(name) then return nil end
  return S.Play(name,at,strength,nil,B.Volume())
 end
 local function stepped(d)
  local name=d.SoundName
  local ground=grounds[name]
  if ground==nil then
   if groundCount>=2048 then for k in pairs(grounds) do grounds[k]=nil end groundCount=0 end
   local path=isstring(name) and stockPath(name)
   local word=path and (path:match('^player/footsteps/(%a+)%d*%.wav$') or path:match('^npc/footsteps/(%a+)%d*%.wav$'))
   ground=word and GROUNDS[word] or false grounds[name or '']=ground groundCount=groundCount+1
  end
  if not ground then return end
  local ent=d.Entity
  if not IsValid(ent) or not shod[ent] or B.Volume()<=0 then return end
  -- This listener can run before the active controller's sound filter.
  if ent:GetNW2Bool('MMDHLActiveTaken',false) then return false end
  if trodden(ent,ground,clamp((ent:GetVelocity():Length()-50)/190,0,1),ent) then return false end
 end
 net.Receive(B.NET_STEP,function()
  local ent,material,strength,pos=Entity(net.ReadUInt(13)),net.ReadUInt(5),net.ReadUInt(4)/15,net.ReadVector()
  local ground=B.MATERIALS[material] if stamped() and not readOwner(ent) or not ground or not B.Sounding() or B.Volume()<=0 then return end
  if not trodden(ent,ground,strength,pos) and NLSounds and NLSounds.Play then NLSounds.Play('step.shoe.'..ground,pos,strength,nil,B.Volume()) end
 end)
 -- Corpses whose fall is this game's own affair. By the game's default a killed NPC leaves its body on each player's computer alone (its
 -- index is below zero), and a dead player's body, known to all, is moved by each game for itself. What such a one strikes is weighed here
 -- as the server weighs the others', and is heard at once; the thud, which the game makes here too, is silenced. Nobody else hears it from
 -- us: each player's game has its own.
 function tell(ent,count,chosen,entity)
  local heard
  for i=1,count do
   local c=chosen[i]
   if B.Hit(ent,c.index,c.material,c.speed,c.own,c.under,c.pos,i==1,entity) then heard=true end
   c.pos=nil
  end
  return heard
 end
 function tellSlide(ent,material,strength,speed,change,stock)
  return B.Slide(ent,material,(strength/31)^2,speed*16,stock)
 end
 function tellStep() end
 -- Into the water: nobody tells of it here, so it is looked at with the sliding, by the speed it had the time before.
 local function wet(st,now)
  local hips,level=st.phys[0],st.ent:WaterLevel() if not IsValid(hips) then return end
  if level>0 and st.level==0 and (st.fall or 0)>60 and now>=(st.splashAt or 0) then st.splashAt=now+.4 B.Splash(min(1275,st.fall),hips:GetPos(),st.ent) end
  st.level,st.fall=level,-hips:GetVelocity().z
 end
 local function emitted(d)
  if next(shod)~=nil and stepped(d)==false then return false end
  if replaying or not B.sounds or next(bodies)==nil then return end
  local code=d.SoundName and kindFor(d.SoundName)
  if not code then return end
  if code<=3 then
   local st=bodies[d.Entity]
   if not st then return end
   if bit.band(d.Flags or 0,36)~=0 then st.scrape=nil return end
   local l=loops[d.Entity]
   local passed=not muted() and (not l or l.stock or l.quiet or not live(l.loop))
   local s=st.scrape or {}
   s.code,s.passed,s.level,s.pitch,s.volume=code,passed,d.SoundLevel or 75,d.Pitch or 100,d.Volume or 1
   st.scrape=s
   if passed then return end
  elseif not impactAt(d) then return end
  B.count.muted=B.count.muted+1 return false
 end
 local bindings={}
 local function hang()
  local corpses=next(bodies)~=nil
  watchSlides(corpses)
  if corpses or next(shod)~=nil then hook.Add('EntityEmitSound','MMDHL.BodySound',emitted) else hook.Remove('EntityEmitSound','MMDHL.BodySound') end
  if next(bindings) then
   hook.Add('RTXWater_Sounded','MMDHL.BodySound',sounded)
   hook.Add('RTXWater_HitTaken','MMDHL.BodySound',taken)
  else
   hook.Remove('RTXWater_Sounded','MMDHL.BodySound')
   hook.Remove('RTXWater_HitTaken','MMDHL.BodySound')
  end
 end
 -- (Asked when one comes and, while one lies there, every 0.4 seconds with where the ear is.)
 function B.Audible() local Life=mmdhl.life return B.Sounding() and not (Life and Life.active==false) and sounds()~=nil end
 -- What is heard first of most falls is handed over to the engine ahead (NLSounds.Ready): both feet at once on the ground under her (two takes,
 -- light, middle and hard), and the push that lies under a landing there. Once a ground.
 local under={}
 function B.Ahead(ent)
  local S=NLSounds if not S or not S.Ready then return end
  local at=ent:GetPos() local ground=B.MATERIALS[B.Ground(at+up*2,at-up*8,ent) or 0]
  local skin=B.Bare(ent,2) and 'b' or 'c'
  if not ground or under[skin..ground] then return end
  under[skin..ground]=true
  local list={}
  for tier,name in ipairs({'soft','medium','hard'}) do
   local n=B.TAKES[tier] local take=pick(n)
   for i=0,1 do list[#list+1]=string.format('nlsounds/b/%s/%s/foot_%s_%02d.wav',skin,ground,name,(take-1+i)%n+1) end
  end
  S.Ready(list) S.Ready('body.weight_'..(B.FLOOR[ground] or 'soft'))
 end
 local npcSounds,corpseSounds
 local function here(ent,who)
  if who then
   local life=mmdhl.life
   local actor=who.kind
   local permit
   if actor=='npc' then permit=npcSounds elseif actor=='corpse' then permit=corpseSounds end
   if permit==false or permit==nil and life and life.Serves and not life.Serves(actor) then who=nil end
  end
  local prior=bindings[ent]
  if not who or who.hidden or prior and (prior.instance~=who.instance or prior.generation~=who.generation or prior.asset~=who.asset) then
   release(ent,.08) wetHit[ent],takes[ent],bindings[ent]=nil,nil,nil
  end
  if who and not who.hidden and (who.kind=='corpse' or who.kind=='ragdoll' or who.kind=='body') and B.Audible() then
   bindings[ent]={instance=who.instance,generation=who.generation,asset=who.asset}
  end
  local kind=who and who.kind=='npc' and not who.hidden and B.Audible() and B.Shoes(ent) or nil
  shod[ent]=kind~='shoe' and kind or nil
  if who and (who.kind=='npc' or who.kind=='ragdoll' or who.kind=='corpse' or who.kind=='body') and B.Audible() then B.Ahead(ent) end
  if who and not who.hidden and who.kind=='corpse' and (ent:EntIndex()<0 or ent:GetClass()=='class C_HL2MPRagdoll') then
   B.sounds=B.Audible()
   if B.sounds and ent:IsRagdoll() and track(ent,who) then local st=bodies[ent] st.look,st.level=wet,ent:WaterLevel() end
  else untrack(ent) end
  hang()
 end
 -- The setting, or the life layer, changed: off leaves nothing behind, on takes along whoever is here.
 local function changed()
  B.sounds=B.Audible()
  if not B.sounds then
   for ent in pairs(shod) do shod[ent]=nil end
   for i=#row,1,-1 do untrack(row[i].ent) end
   for ent,l in pairs(loops) do l.loop:Stop(.2) loops[ent]=nil end
   for ent in pairs(bindings) do bindings[ent]=nil end
   for ent in pairs(wetHit) do wetHit[ent]=nil end
   hang()
   return
  end
  for ent,who in pairs(mmdhl.Characters and mmdhl.Characters() or {}) do if IsValid(ent) then here(ent,who) end end
 end
 net.Receive(B.NET_HERE,function(bits)
  B.said=net.ReadBool()
  if (bits or 0)>=3 then npcSounds,corpseSounds=net.ReadBool(),net.ReadBool() end
  changed()
 end)
 if mmdhl.life and mmdhl.life.parts then local parts=mmdhl.life.parts parts[#parts+1]={on=changed,off=changed} end
 hook.Add('MMDHLCharacterAppeared','MMDHL.BodySound',here)
 hook.Add('MMDHLCharacterChanged','MMDHL.BodySound',here)
 hook.Add('MMDHLCharacterGone','MMDHL.BodySound',function(ent) here(ent,nil) end)
 -- What she has on her feet: 'heel' where the foot's own shape stands on one, 'bare' by choice, else 'shoe'.
 local shoes={}
 function B.Shoes(ent)
  if not IsValid(ent) then return 'shoe' end
  local rig=mmdhl.GetRig and mmdhl.GetRig(ent) if not rig then return 'shoe' end
  if B.SkinOf(ent)=='bare' then return 'bare' end
  local kind=shoes[rig.key]
  if kind==nil then
   local A=mmdhl.anatomy local heel=0
   if A and A.Heel and A.Frame then local ok,h=pcall(function() return A.Heel(rig,A.Frame(rig)) end) if ok then heel=tonumber(h) or 0 end end
   kind=heel>0 and 'heel' or 'shoe'
   shoes[rig.key]=kind
  end
  return kind
 end
 -- Skin or cloth, one choice a character, kept on this computer; until there is one, what was chosen in the author's add-on, else cloth.
 B.SKINS='mmd_hotloader/life_skins.json'
 local skins,readable
 local function choices()
  if skins then return skins end
  skins={}
  local raw=file.Read(B.SKINS,'DATA')
  local saved=util.JSONToTable(raw or '')
  readable=not raw or raw=='' or istable(saved)
  for asset,skin in pairs(istable(saved) and saved or {}) do if isstring(asset) and #asset==64 and (skin=='bare' or skin=='clothed') then skins[asset]=skin end end
  return skins
 end
 function B.Skin(asset) return choices()[asset] end
 local found=setmetatable({},{__mode='k'})
 function B.SkinOf(ent)
  local own=B.Skin(mmdhl.GetAsset and mmdhl.GetAsset(ent) or '') if own then return own end
  local model=ent:GetModel() local kept=found[ent]
  if kept==nil or kept.model~=model then local _,skin=B.Before(model) kept={model=model,skin=skin or 'clothed'} found[ent]=kept end
  return kept.skin
 end
 function B.SetSkin(asset,skin)
  if not isstring(asset) or #asset~=64 or skin~=nil and skin~='bare' and skin~='clothed' then return false end
  local before=choices()[asset]
  local life=mmdhl.life
  if not readable then
   if life and life.SaveProblem then return life.SaveProblem(B.SKINS) end
   return false
  end
  if before==skin then return true end
  skins[asset]=skin
  local ok
  if life and life.SavePreference then ok=life.SavePreference(B.SKINS,next(skins) and skins or nil)
  else
   file.CreateDir('mmd_hotloader')
   if next(skins)==nil then ok=file.Delete(B.SKINS)~=false
   else local data=util.TableToJSON(skins) ok=data and file.Write(B.SKINS,data)~=false end
  end
  if not ok then skins[asset]=before return false,'save_failed' end
  for ent,who in pairs(mmdhl.Characters and mmdhl.Characters() or {}) do if IsValid(ent) and who.kind=='npc' then here(ent,who) end end
  return true
 end
end

-- The voices (life_voice.lua asks; the table is the sound add-on's). Empty without it.
do
 local none={}
 local function voices()
  local v=NLSounds and NLSounds.Voices
  -- A previously loaded bank index could map a new take number to an old word.
  if v and NLSounds.voiceData and v.BANK_VERSION~=2 then return nil end
  return v
 end
 local noOverrides=false
 local function knownVoice(id)
  if id=='none' then return id end
  for _,v in ipairs(id and mmdhl.lifeVoices.List() or none) do if v.id==id then return id end end
 end
 mmdhl.lifeVoices={
  List=function() local v=voices() return v and v.List() or none end,
  Clip=function(voice,moment,n) local v=voices() return v and v.Clip(voice,moment,n) or nil end,
  Alternate=function(voice,moment,n)
   local v=voices()
   return v and (v.Alternate or v.Clip)(voice,moment,n) or nil
  end,
  -- A number for Clip that goes through all takes of a moment before one comes again.
  Dice=function(voice,moment,actor) local v=voices() return voice and v and v.Dice and v.Dice(voice,moment,actor) or pick(4096)-1 end,
  -- The voice somebody gave a character before (by a model of it), in the author's own voice add-on; nil without one.
  Before=function(model) return knownVoice(B.Before(model)) end,
  -- An exact manual entry, including a silent model. Never infer a manual choice.
  Override=function(model)
   local path=carrier(model) if not path then return end
   if not B.before or not B.before.manual then
    if noOverrides then return end
    if not file.Exists('eeer_injury_voice/overrides.json','DATA') then noOverrides=true return end
    B.Before(path)
   end
   return knownVoice(B.before.manual[path])
  end,
  -- Has the few of her clips that will be heard first handed over to the engine ahead (client). True once that is done.
  Ready=function(voice) local v=voices() return not v or not v.Ready or v.Ready(voice) end,
 }
 -- Air that is pushed out of somebody who does nothing any more (unconscious or dead): what strikes her chest, a foot on her, a fall. No voice in
 -- it: it is over as soon as the air is. how: 'hit', 'foot' or 'drop'; s: the blow, 0 to 1 (a pistol's bullet .45, a rifle's .55, buckshot .8 and
 -- more, a step .3); left: what her lungs hold, 0 to 1. Gives a moment of the voices (three weights each) and its loudness for the message, 0 to
 -- 1; nil when nobody would hear it. The same on every computer.
 -- Loudness three metres from her, the voices' slider as delivered (80 %): a pistol's bullet -32 LUFS, buckshot -27, the hardest blow -26; a step -38, a crate that stays -32; let fall
 -- from a hand's height -36, thrown -28. With half the air four decibels less, with a quarter seven.
 -- (moment, loudness at nothing and at the hardest, how it bends; from where a middle and a heavy one is heard)
 local PUSHED={hit={'puff',.2,1,1.23,.3,.7},foot={'sink',.3,1,1,.4,.7},drop={'slump',.15,.8,1.1,.35,.7}}
 function mmdhl.lifeVoices.Puff(how,s,left,response)
  s,left=clamp(tonumber(s) or 0,0,1),clamp(tonumber(left) or 1,0,1)
  local P=PUSHED[how] or PUSHED.hit
  if not (s>0 and left>=.08) then return nil end
  -- The caller already scaled the impact for the chosen reaction strength.
  -- Use that strength to select the tier, but scale the resulting level just once.
  local level=clamp(tonumber(response) or 1,0,1)
  local base=level>0 and min(1,s/level) or 0
  local loud=(P[2]+(P[3]-P[2])*base^P[4])*left^.6*level
  -- (life_voice.lua plays these at .12+.88 of what the message says, in fifteenths.)
  local said=(loud-.12)/.88
  if said<.034 then return nil end
  local heavy=s*left^.5
  return P[1]..(heavy>=P[6] and 3 or heavy>=P[5] and 2 or 1),min(1,said)
 end
 if CLIENT then
  -- Verify the actual mounted clip once before the first start. A partially mounted
  -- archive can still contain its probe. Failed lookups may succeed after a remount.
  function mmdhl.lifeVoices.Available(clip)
   if not clip.present then clip.present=file.Exists('sound/'..clip.path,'GAME') end
   return clip.present
  end
  -- Breath. life_voice.lua says who and when (the natives know when a chest begins to move); this is how it is heard. A sound on an entity
  -- lies at its feet, a metre and a half from whoever leans over her; breath comes from her mouth and is nobody's business from further away.
  -- Loudness is what one hears right at the mouth with the slider where it is delivered, against one's own running step (-41 LUFS):
  --   at ease: -55, all of it within 35 cm of her mouth, nothing past 60 cm;
  --   getting her breath back (wind 1; life_voice.lua lets it go within ten seconds): -39, at arm's length -45, at two metres -55, then nothing;
  --   hurt or dying: -45, nothing past a metre and a half; unconscious (hurt 2): two decibels less, through a slack mouth.
  local A={EASE=.04,WIND=.25,HURT=.12,EASE_REACH=31,WIND_REACH=130,HURT_REACH=84,LEVEL=54,DELIVERED=45,REST=1.5}
  mmdhl.lifeVoices.AIR=A
  local last,before,headOf={},{},setmetatable({},{__mode='k'})
  -- Breaths play at a world-space mouth on their own path. Stop only
  -- the one outstanding stroke, even when this carrier has just changed.
  function mmdhl.lifeVoices.StopBreath(r)
   if not A.who or r and A.who~=(r.instance or r.ent) then return end
   if A.path and CurTime()<A.till then pcall(EmitSound,A.path,A.at,0,CHAN_AUTO,0,A.LEVEL,4,A.pitch,0) end
   A.who,A.till,A.path,A.at,A.pitch=nil,nil,nil,nil,nil
  end
  -- Where her mouth is: the head's bone and a little up it; without one, her eyes.
  function A.Mouth(ent)
   local h=headOf[ent] local model=ent:GetModel()
   if not h or h.model~=model then h={model=model,bone=ent:LookupBone('ValveBiped.Bip01_Head1') or false} headOf[ent]=h end
   local m=h.bone and ent:GetBoneMatrix(h.bone)
   return m and m:GetTranslation()+m:GetForward()*3 or ent:EyePos()
  end
  local function part(loud,reach,d) return loud*clamp((reach-d)/(reach*.4),0,1) end
  -- How loud a breath is, 0 to 1, d units from the mouth, before the engine takes its own for the distance.
  function A.Loud(wind,hurt,d,idle,effort)
   idle=idle or setting('breath_idle',100)/100
   effort=effort or setting('breath_effort',100)/100
   return max(part(A.EASE*idle,A.EASE_REACH,d),part(A.WIND*wind*effort,A.WIND_REACH,d),part(A.HURT*hurt,A.HURT_REACH,d))
  end
  -- One stroke of a chest: way 'in' or 'out'; wind 0 (at ease) to 1 (has just run); hurt 0 to 1, 2 for somebody unconscious; depth 0 to 1; seconds the stroke lasts; at: her
  -- mouth, if the caller knows it. Gain follows the stage. True when it sounds.
  function mmdhl.lifeVoices.Breathe(ent,voice,way,wind,hurt,depth,seconds,at,gain)
   local v=voices() local slider=setting('breath_sound',A.DELIVERED)
   if not v or not v.Takes or slider<=0 or not IsValid(ent) then return false end
   local now=CurTime()
   -- The carrier can change from NPC to ragdoll in the middle of one breath. Only a different
   -- character waits the extra silence between speakers.
   local r=mmdhl.life and mmdhl.life.here and mmdhl.life.here[ent]
   if r and (r.covered or r.stillChest or r.terminal or r.state=='dead' or r.state=='under') then return false end
   local owner=r and r.instance or ent
   if A.who and now<A.till+(A.who==owner and -.05 or A.REST) then return false end
   local me=LocalPlayer()
   if ent==me and not me:ShouldDrawLocalPlayer() then return false end
   at=at or A.Mouth(ent)
   if bit.band(util.PointContents(at),CONTENTS_WATER)~=0 then return false end   -- nobody breathes there
   local gone=(hurt or 0)>1.5
   wind,hurt=clamp(wind or 0,0,1),gone and .8 or clamp(hurt or 0,0,1)
   local loud=A.Loud(wind,hurt,EyePos():Distance(at))*(.6+.4*clamp(depth or .5,0,1))*slider/A.DELIVERED*clamp(gain or 1,0,1)
   if loud<=.004 then return false end
   seconds=max(.2,seconds or 1)
   -- Account for the actual playback speed. A caught breath has room only for a short intake;
   -- a long pause after a stroke is silent. The shallow takes are reserved for a slack mouth.
   local pitch=clamp(floor((v.Throat and v.Throat(voice) or 1)*(96+pick(7))+.5),50,200)
   local short=seconds*pitch/100<.59
   local moment=way..(gone and '4' or short and '2' or hurt>.5 and '3' or wind>.12 and '2' or '1')
   local list=v.Takes(voice,moment) if not list or #list==0 then return false end
   -- A take as long as the stroke, not the one before, nor rather the one before that; the first times rather one that the engine has been handed.
   local n,known=#list,NLSounds.Known
   local from,best,which=pick(n),1e9,nil
   for i=1,n do
    local k=(from+i)%n+1 local c=list[k]
    local fraction=c.seconds*100/(seconds*pitch)
    local off=abs(fraction-.85)+4*max(0,fraction-1)+(last[moment]==c.path and 9 or before[moment]==c.path and .3 or 0)+(known and not known(c.path) and .15 or 0)
    if off<best-.12 and c.seconds*100<=min(200,floor(pitch*1.10))*(seconds+.045) then best,which=off,k end
   end
   if not which then return false end
   local clip=list[which]
   -- Fit a near miss at a small pitch cost. Leave a tiny catch silent if even that would ring
   -- across the following stroke. Do not consume the take on a miss.
   if clip.seconds*100>pitch*seconds then pitch=min(200,floor(pitch*1.10),math.ceil(clip.seconds*100/seconds)) end
   if clip.seconds*100/pitch>seconds+.045 then return false end
   if not mmdhl.lifeVoices.Available(clip) then return false end
   local ok,issued=pcall(EmitSound,clip.path,at,0,CHAN_AUTO,min(1,loud*(.86+.28*unit())),A.LEVEL,0,pitch,0)
   if not ok or issued==false then return false end
   before[moment],last[moment]=last[moment],clip.path
   A.who,A.till=owner,now+clip.seconds*100/pitch
   A.path,A.at,A.pitch=clip.path,at,pitch
   return true
  end
 end
end
