-- MIT. Every sound of glass, client only. The package's own clips (nlsounds) where they are, else the game's: a break has
-- layers by the size of what came out, pieces tick or ring by their weight when they land, a foot crunches on what lies there.
-- Nothing runs while nothing breaks.
local A={received=0,played=0,culled=0,limited=0,last={},tokens=10,stamp=0,frame=-1,frameCount=0,breaks={}}
NLGlass.Sounds=A
-- How loud, in percent of what each sound is made for. Until 2026-12-24 this was a switch: who had it off keeps their silence.
A.setting=CreateClientConVar("rtx_glass_sounds","100",true,false,"Sounds of glass, percent",0,100)
do
    local was=CreateClientConVar("rtx_glass_debris_sounds","1",true,false,"Obsolete: rtx_glass_sounds",0,1)
    if not was:GetBool() then RunConsoleCommand("rtx_glass_sounds","0") RunConsoleCommand("rtx_glass_debris_sounds","1") end
end
local function loud() return math.Clamp(A.setting:GetFloat()/100,0,1) end
local REACH=1536
-- What plays while the package's clips do not have a moment: files of the game, how far they carry, how loud and at which pitch.
local own={
    crack={"physics/glass/glass_impact_bullet",4,75,0.8,100},strain={"physics/glass/glass_strain",4,68,0.5,100},
    break_small={"physics/glass/glass_cup_break",2,74,0.9,104},break_medium={"physics/glass/glass_sheet_break",3,80,1,100},
    break_large={"physics/glass/glass_largesheet_break",3,86,1,96},shatter={"physics/glass/glass_sheet_break",3,82,1,122},
    tick={"physics/glass/glass_impact_soft",3,60,0.3,128},ring={"physics/glass/glass_impact_hard",3,62,0.45,104},
    burst={"physics/glass/glass_cup_break",2,66,0.5,112},step={"physics/glass/glass_sheet_step",4,62,0.5,104},
    again={"physics/glass/glass_sheet_break",3,72,0.45,116},
}
local function audible(at,reach)
    local eye=EyePos()
    local x,y,z=at.x-eye.x,at.y-eye.y,at.z-eye.z
    return x*x+y*y+z*z<=reach*reach
end
-- strength 0 to 1, pitch in percent, volume 0 to 1. Answers whether anything was played.
function A.Play(name,at,strength,pitch,volume,dice)
    local share=loud()
    if share==0 then return false end
    strength,pitch,volume=math.Clamp(strength or 0.5,0,1),pitch or 100,(volume or 1)*share
    dice=dice or math.random(0,9999)
    local package=NLSounds
    if package and package.Play then
        local seconds,why=package.Play("glass."..name,at,strength,pitch,volume,dice)
        if seconds or why~="none" then return seconds~=nil end
    end
    local s=own[name]
    if not s or not audible(at,name=="break_large" and 6000 or name=="break_medium" and 4000 or 2200) then return false end
    sound.Play(s[1]..(dice%s[2]+1)..".wav",at,s[3],math.Clamp(s[5]*pitch/100+dice%7-3,40,220),math.Clamp(s[4]*(0.35+0.65*strength)*volume,0.02,1))
    return true
end
local function later(seconds,name,at,strength,pitch,volume)
    timer.Simple(seconds,function() A.Play(name,at,strength,pitch,volume) end)
end
-- A pane gives way: the blow, the crash by how much came out, the deep push of a large sheet, the last tinkles. Many panes in
-- one moment (a blast down a street) do not all sound: four in a tenth of a second, the nearest hits first come.
function A.Break(pieces,point,impact,def,whole)
    local area=0 for _,piece in ipairs(pieces) do area=area+(piece.area or NLGlass.Fracture.Area(piece.poly)) end
    local now,recent=CurTime(),A.breaks
    for i=#recent,1,-1 do if now-recent[i]>0.1 or now<recent[i] then table.remove(recent,i) end end
    if #recent>=4 then return end
    recent[#recent+1]=now
    local dice=impact.seed%9973
    local tempered=def.kind=="tempered" and whole
    if impact.kind=="sharp" then A.Play("crack",point,0.7,100,0.8,dice) end
    if tempered then
        local size=math.Clamp(area/9000,0,1)
        A.Play("shatter",point,size,104-8*size,1,dice)
        if NLSounds and NLSounds.Has and NLSounds.Has("glass.curtain") then later(0.12,"curtain",point,size,104-8*size) return end
        later(0.16,"pour",point,size,100-6*size)
        later(0.75,"settle",point,size)
        return
    end
    local name,strength
    if area<800 then name,strength="break_small",area/800
    elseif area<4000 then name,strength="break_medium",(area-800)/3200
    else name,strength="break_large",math.min(1,(area-4000)/12000) end
    A.Play(name,point,strength,106-10*strength,1,dice)
    if area>1500 then A.Play("body",point,math.min(1,area/12000),108-16*math.min(1,area/12000),0.9,dice) end
    if not (NLSounds and NLSounds.Has and NLSounds.Has("glass.settle")) then
        if area>2500 then later(0.09+dice%5*0.012,"again",point,0.6) end
    else later(0.5+dice%4*0.06,"settle",point,math.min(1,area/6000)) end
end
function A.Crack(point,impact,def)
    A.Play("crack",point,math.Clamp(impact.energy/450000,0.25,1),impact.kind=="sharp" and 104 or 88,1,impact.seed%9973)
end
-- A shard lets go of its frame, by itself or struck; its landing is heard by itself.
function A.Fall(point,seed,area)
    local size=math.Clamp((area or 60)/400,0,1)
    if NLSounds and NLSounds.Has and NLSounds.Has("glass.frame") then A.Play("frame",point,.2+.8*size,125-40*size,1,seed%9973)
    else A.Play("crack",point,0.2,96,0.5,seed%9973) end
end
function A.Strain(point,def)
    A.Play("strain",point,0.5,math.Clamp(112-NLGlass.Fracture.Area(def.outline)/900,80,112),0.8)
end
-- What the native world heard since the last frame: a piece that landed (1), broke again (2) or fell into water (3).
function A.Drain(api)
    if not api.ReadSounds then return end
    local events=api.ReadSounds()
    if type(events)~="table" then return end
    local now=CurTime()
    A.tokens=math.min(10,A.tokens+math.max(0,now-A.stamp)*9) A.stamp=now -- the ear follows eight or nine a second
    local frame=FrameNumber()
    if A.frame~=frame then A.frame,A.frameCount=frame,0 end
    for _,e in ipairs(events) do
        A.received=A.received+1
        local id,p,speed,mass,kind=e[1],e[2],e[3],e[4],e[5]
        local at=Vector(p[1],p[2],p[3])
        if loud()==0 or not audible(at,REACH) then A.culled=A.culled+1
        elseif A.frameCount>=2 or A.tokens<1 or now-(A.last[id] or -100)<0.15 or kind==2 and math.abs(now-(A.lastBurst or -9))<0.22 then A.limited=A.limited+1
        else
            local played
            local strength=math.Clamp((speed-60)/440,0,1)
            if kind==3 then
                if RTXWater and RTXWater.Touch then RTXWater.Touch(at,math.Clamp(math.sqrt(mass)*4,0.5,6),speed) end
                if NLSounds and NLSounds.Has and NLSounds.Has("water.drip") then played=NLSounds.Play("water.drip",at,strength,100,loud())
                else sound.Play("ambient/water/water_splash1.wav",at,60,130,math.Clamp(0.12+speed/1200,0.12,0.5)*loud()) played=true end
            elseif kind==2 then A.lastBurst=now played=A.Play("burst",at,math.Clamp(mass/2+strength*0.5,0,1),math.Clamp(118-mass*14,84,118))
            elseif mass<0.03 then played=A.Play("tick",at,strength,math.Clamp(132-mass*1400,90,132))
            else played=A.Play("ring",at,strength,math.Clamp(120-20*math.log10(mass/0.03),78,120)) end
            A.tokens=A.tokens-1 A.frameCount=A.frameCount+1 A.last[id]=now
            if played then A.played=A.played+1 end
        end
    end
    -- Bounded lifetime of per-piece rate entries, even with an infinite debris lifetime.
    if now>(A.prune or 0) then
        for id,t in pairs(A.last) do if now-t>1 then A.last[id]=nil end end
        A.prune=now+1
    end
end
-- Feet on broken glass. lies(x, y, z) says whether any lies there; asked only for who walks near it, twice a second or so.
local walkers=setmetatable({},{__mode="k"})
function A.Walk(lies)
    local now=CurTime()
    if now<(A.nextWalk or 0) and now>(A.nextWalk or 0)-1 or loud()==0 then return end
    A.nextWalk=now+0.05
    for _,ply in ipairs(player.GetAll()) do
        if IsValid(ply) and ply:Alive() and ply:OnGround() and audible(ply:GetPos(),900) then
            local at,velocity=ply:GetPos(),ply:GetVelocity()
            local speed=math.sqrt(velocity.x^2+velocity.y^2)
            local w=walkers[ply]
            if not w then w={at.x,at.y,0,0} walkers[ply]=w end
            local dx,dy=at.x-w[1],at.y-w[2]
            local gone=math.sqrt(dx*dx+dy*dy)
            w[1],w[2]=at.x,at.y
            if speed<60 or gone>200 then w[3]=0
            else
                w[3]=w[3]+gone
                local stride=speed>250 and 90 or 62
                if w[3]>=stride and now>=w[4] then
                    w[3]=0
                    if lies(at.x,at.y,at.z,ply) then
                        w[4]=now+0.18
                        A.Play("step",at,math.Clamp((speed-60)/340,0.2,1),96+ply:EntIndex()%9)
                    end
                end
            end
        end
    end
end
-- Loose glass (debris_grains.lua): a foot goes into it, something is pushed or dragged through it, a bullet or a blast throws it up.
local function many(count) return math.Clamp(math.log(math.max(1,count/5))/math.log(40),0,1) end -- 5 are the least, 200 the most one tells apart
local function has(name) return NLSounds~=nil and NLSounds.Has~=nil and NLSounds.Has("glass."..name) end
function A.Kick(at,count)
    if has("kick") then A.Play("kick",at,many(count)) else A.Play("step",at,.3+.7*many(count),104) end
end
function A.Spray(at,count,blast)
    if has("spray") then A.Play("spray",at,blast and .9 or math.Clamp(.2+many(count)*.4,.2,.6)) else A.Play("burst",at,many(count),110) end
end
local ploughs=setmetatable({},{__mode="k"})
function A.Plough(ent,rate,mass,at) -- rate: dice a second; 0 ends it
    if has("plough") and NLSounds.Loop and loud()>0 then
        local loop=ploughs[ent]
        if rate<=0 then if loop then loop:Stop() ploughs[ent]=nil end return end
        if not loop then loop=NLSounds.Loop("glass.plough",ent) ploughs[ent]=loop end
        if loop then loop:Set(math.Clamp(rate/400,0,1)*loud(),mass and (mass<30 and 100 or mass<120 and 80 or 70) or 80) end
    elseif rate>40 and at then A.Kick(at,rate*.25) end
end
function A.Clear()
    A.last={} A.breaks={} A.nextWalk=0 A.received=0 A.played=0 A.culled=0 A.limited=0 A.tokens=10 A.lastBurst=nil A.stamp=CurTime() A.frame=-1
end
return A
