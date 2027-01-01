-- Voice regression tests under LuaJIT. Two isolated realms load the production Life modules,
-- the real body-sound adapter, picker and generated tables. Only the engine boundary is stubbed.
local scenario, folder, sounds = unpack(arg)
local failures, tests = 0, 0
local function check(value, message)
    tests = tests + 1
    if not value then
        failures = failures + 1
        print("FAIL " .. message)
    end
end
local function close(a, b, tolerance)
    return math.abs(a - b) < (tolerance or .00001)
end
local clock, listeners, nodes, wire, clips = 100, {}, {}, {}, {}
local guest, me = {valid=true}, {valid=true}
function guest:IsListenServerHost() return false end
function me:GetEyeTrace() return { Entity = self.target } end
function me:ShouldDrawLocalPlayer() return false end
local position = {}
position.__index = position
local function vec(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0},position) end
function position:Distance(p) return math.sqrt(self:DistToSqr(p)) end
function position:DistToSqr(p) return (self.x-p.x)^2 + (self.y-p.y)^2 + (self.z-p.z)^2 end
local function actor(index, class, x)
    local e={valid=true,class=class,index=index,pos=vec(x)}
    function e:GetPos() return self.pos end
    function e:WorldSpaceCenter() return self.pos end
    function e:EyePos() return self.pos end
    function e:LookupBone() end
    function e:GetClass() return self.class end
    function e:IsPlayer() return self.class=='player' end
    function e:IsNPC() return self.class:match('^npc_')~=nil end
    function e:EntIndex() return self.index end
    function e:GetCreationID() return self.born or self.index end
    function e:EmitSound(path,level,pitch,volume,channel)
        if self.error then error("device unavailable") end
        if self.failSound then return false end
        local c={ent=self,path=path,level=level,pitch=pitch,volume=volume,channel=channel}
        clips[#clips+1]=c
        self.latest=c
    end
    function e:StopSound(path) self.stopped=path end
    nodes[index]=e
    return e
end
local defaults = {
    voice=80, breath_sound=45, lips=1, stock_speech=0, stock_injury=1, body_sounds=1, body_volume=100,
    breath_idle=100, breath_effort=100, pain_volume=100, fear_volume=100, exertion_volume=100, social_volume=100,
    passive_volume=100, voiced_tired=1,
    voice_mix=1, voice_count=5, idle_frequency=100, reaction_frequency=100, idle_crowd=3,
}
local function realm(server)
    local e=setmetatable({SERVER=server,CLIENT=not server},{__index=_G})
    e._G=e
    local options, constants={},{}
    for name,value in pairs(defaults) do options[name]=value constants["mmdhl_life_"..name]=tostring(value) end
    e.options=options
    local Life={parts={},here={},active=true,Number=function(name) return options[name] or 0 end,
        DEFAULTS=constants, NET_ASK='ask', MOST_EVENTS=24, MOMENT_AT={}, MOMENTS={},BUBBLES={'few','string','burst','last'}}
    e.mmdhl={life=Life, native={LifeSpeak=function(instance,env,rate,seed,kind)
        e.lips={instance=instance,env=env,rate=rate,seed=seed,kind=kind}
    end},Characters=function() return {} end}
    local messages, hooks, receipts = {}, {}, {}
    e.messages,e.receipts=messages,receipts
    Life.Trace=function(ent,group,request,result,...)
        messages[#messages+1]={ent=ent,group=group,request=request,result=result,fields={...}}
    end
    e.math=setmetatable({Clamp=function(x,a,b) return math.min(b,math.max(a,x)) end,
        Rand=function(a,b) return a+(b-a)*math.random() end},{__index=math})
    e.LocalPlayer=function() return me end
    e.IsValid=function(x) return type(x)=='table' and x.valid end
    e.istable=function(x) return type(x)=='table' end
    e.isstring=function(x) return type(x)=='string' end
    e.isnumber=function(x) return type(x)=='number' end
    e.Vector,e.EyePos=vec,vec
    e.Entity=function(i) return nodes[i] end
    e.CurTime=function() return clock end
    e.RealTime=e.CurTime
    e.GetConVar=function() return nil end
    e.CHAN_VOICE,e.CHAN_AUTO,e.CONTENTS_WATER=2,0,32
    e.AddCSLuaFile=function() end
    e.bit=require('bit')
    local damage=1
    for tag in ('BLAST BLAST_SURFACE BULLET BUCKSHOT AIRBOAT SHOCK ENERGYBEAM CLUB SLASH BURN SLOWBURN PLASMA CRUSH VEHICLE FALL'):gmatch('%S+') do
        e['DMG_'..tag], damage=damage,damage*2
    end
    e.callbacks={}
    e.cvars={AddChangeCallback=function(name,fn,id)
        e.callbacks[name]=e.callbacks[name] or {}
        e.callbacks[name][id or 1]=fn
    end}
    function e.set(key,value)
        local name='mmdhl_life_'..key
        local before=options[key]
        options[key]=value
        for _,fn in pairs(e.callbacks[name] or {}) do fn(name,tostring(before),tostring(value)) end
    end
    e.hook={Add=function(name,id,f) hooks[name]=hooks[name] or {} hooks[name][id]=f end,
        Remove=function(name,id) if hooks[name] then hooks[name][id]=nil end end}
    function e.hook.Run(name,...)
        local list=hooks[name] or {}
        for _,id in ipairs(e.order or {'MMDHL.BodySound','MMDHL.Life'}) do
            if list[id] then
                local result=list[id](...)
                if result~=nil then return result end
            end
        end
    end
    e.timer={Simple=function(_,fn) fn() end,Create=function() end,Exists=function() return false end,Remove=function() end}
    e.util={JSONToTable=function(source) return type(source)=='table' and source or nil end,CRC=function() return '7' end,
        AddNetworkString=function() end,NetworkStringToID=function() return 7 end,PointContents=function() return 0 end}
    e.file={Exists=function(path) return not e.missing and path~=e.absent end,Read=function(path) return (e.files or {})[path] end}
    e.player={GetHumans=function() return listeners end}
    e.game={GetMap=function() return 'map' end,SinglePlayer=function() return #listeners==0 end,MountGMA=function() return not e.missing end}
    e.SoundDuration=function(path) return .8 end
    e.EmitSound=function(path,at,index,channel,volume,level,flags,pitch)
        clips[#clips+1]={path=path,at=at,index=index,channel=channel,volume=volume,level=level,flags=flags,pitch=pitch}
    end
    e.EmitSentence=e.EmitSound
    e.CreateSound=function(ent,path)
        local patch={}
        function patch:SetSoundLevel(level) self.level=level end
        function patch:PlayEx(volume,pitch)
            if e.audioError then error('unavailable') end
            if not e.audioFailure then ent:EmitSound(path,self.level,pitch,volume,2) self.active=true end
        end
        function patch:IsPlaying() return self.active==true end
        function patch:Stop()
            if self.active then ent:StopSound(path) end
            self.active=false
        end
        return patch
    end
    local writing,reading,nextField
    local function put(x,bits)
        assert(writing)
        if type(x)=='number' and bits then assert(x>=0 and x<2^bits and x==math.floor(x), 'integer field does not fit') end
        writing[#writing+1]=x
        writing.bits=writing.bits+(bits or 1)
    end
    local function get() local x=reading[nextField] nextField=nextField+1 return x end
    local function send() wire[#wire+1]=writing writing=nil end
    e.net={Start=function(name,unreliable) writing={name=name,bits=0,unreliable=unreliable} end,
        WriteUInt=put, WriteBool=put, WriteVector=put, ReadUInt=get, ReadBool=get, ReadVector=get,
        Receive=function(name,f) receipts[name]=f end, SendPAS=send, SendToServer=send, Broadcast=send}
    function e.receive(msg,ply)
        reading,nextField=msg,1
        assert(receipts[msg.name],msg.name)(msg.bits,ply)
        assert(nextField==#msg+1,'not all fields read')
    end
    function e.include(path)
        local f=path:match('^mmdhl/(.+)$')
        return setfenv(assert(loadfile(f and (folder..'/'..f) or (sounds..'/'..path:match('^nlsounds/(.+)$')))),e)()
    end
    e.NLSounds={Open=function() return not e.missing end}
    e.include('nlsounds/pick.lua')
    if scenario=='transit' then
        -- Load the real serializer, dispatcher and registration paths. Only engine
        -- bindings are simulated. Moods and gesture events cross the normal wire.
        function e.CreateConVar(name,value)
            local key=name:match('^mmdhl_life_(.+)$') or ''
            if options[key]==nil then options[key]=tonumber(value) end
        end
        e.CreateClientConVar=e.CreateConVar
        function e.GetConVar(name)
            local key=name:match('^mmdhl_life_(.+)$') or (name=='mmdhl_life' and '')
            if key and options[key]~=nil then return {GetString=function() return tostring(options[key]) end} end
        end
        e.ErrorNoHalt=error
        e.isfunction=function(value) return type(value)=='function' end
        e.isentity=function(value) return type(value)=='table' and value.EntIndex~=nil end
        e.hook.GetTable=function() return hooks end
        e.mmdhl.AnyCharacter=function() return false end
        e.mmdhl.native.SetLife=function() return true end
        e.mmdhl.native.LifeEvent=function() return true end
        e.mmdhl.native.LifeBody=function() return true end
        e.mmdhl.native.LifeMood=function() return true end
        e.net.WriteNormal,e.net.ReadNormal=put,get
        e.mmdhl.native.LifeHands=function() return true end
        e.net.Send=function(ply) writing.to=ply send() end
        e.include('mmdhl/life.lua')
        e.include('mmdhl/life_sound.lua')
        if server then Life.Go() end
        return e,Life
    end
    for _,n in ipairs({'life_model','life_body','life_last','life_drown'}) do e.include('mmdhl/'..n..'.lua') end
    -- The same six-bit moment IDs as life.lua, even where the sounds table includes local-only keys.
    local source=assert(io.open(folder..'/life.lua','r')) local text=source:read('*a') source:close()
    for n in text:match('Life%.MOMENTS%s*=%s*(%b{})'):gmatch("'([%w_]+)'") do
        Life.MOMENTS[#Life.MOMENTS+1]=n
        Life.MOMENT_AT[n]=#Life.MOMENTS
    end
    -- Life.Show reads the shared state-event map even for a voice-only event.
    -- Read the production table so this fixture cannot silently drift from the wire.
    Life.STATE_EVENTS={}
    local states=assert(text:match('Life%.STATE_EVENTS%s*=%s*(%b{})'),'state-event mapping missing')
    for name in states:gmatch('([%w_]+)%s*=%s*true') do Life.STATE_EVENTS[name]=true end
    assert(Life.STATE_EVENTS.hit and Life.STATE_EVENTS.press,'state-event map incomplete')
    if server then e.include('mmdhl/life_rest.lua') end
    e.include(server and 'mmdhl/life_server.lua' or 'mmdhl/life_voice.lua')
    e.include('mmdhl/life_sound.lua')
    if server then Life.Go() end
    return e,Life
end
math.randomseed(1827)
local sv,S=realm(true)
local cl,C=realm(false)
local K,V=S.model,C.voice
local function make(index,class,x)
    local ent=actor(index,class or 'npc_citizen',x or 40)
    local p={ent=ent,m=K.New(31,1,clock),voice='sakura',kind=ent:IsPlayer() and 'player' or 'npc'}
    local r={ent=ent,voice=p.voice,on=true,state='awake',kind='living',instance=index,moods={}}
    S.cast[ent]=p
    C.here[ent]=r
    sv.hook.Run('MMDHLCharacterAppeared',ent,{kind=p.kind})
    return ent,p,r
end
local function emit(ent,sound,sentence,index)
    local data={Entity=ent,SoundName=sound,OriginalSoundName=sentence or sound,SentenceIndex=sentence and (index or 1) or -1,
                SoundLevel=72,Pitch=103,Volume=.88,Channel=2}
    return sv.hook.Run('EntityEmitSound',data)
end
if scenario=='stock' then
    for _,order in ipairs({{'MMDHL.BodySound','MMDHL.Life'},{'MMDHL.Life','MMDHL.BodySound'}}) do
        sv.order=order
        local npc,p=make(15)
        check(emit(npc,'vo/npc/female01/whereisthekey.wav')==nil, 'unrecognized speech vanished, first hook '..order[1])
        check(emit(npc,'vo/npc/female01/hi01.wav')==nil, 'speech not opted into still vanished')
        local soldier=make(16,'npc_combine_s')
        check(emit(soldier,'invalid.wav','COMBINE_ALERT1',0)==nil, 'Combine radio erased')
        local cop=make(17,'npc_metropolice')
        check(emit(cop,'invalid.wav','METROPOLICE_ASSEMBLE1')==nil, 'metrocop sentence erased')
        local custom=make(18,'npc_custom')
        check(emit(custom,'invalid.wav','CUSTOM_SPEAK01')==nil, 'custom sentence erased')
        local player=make(19,'player')
        check(emit(player,'invalid.wav','CUSTOM_SPEAK01')==nil, 'player sentence erased')
        p.voice='none'
        check(emit(npc,'vo/npc/female01/hi01.wav')==nil, 'unassigned stock vanished')
        p.voice='sakura'
        local old=sv.mmdhl.lifeVoices.Clip
        sv.mmdhl.lifeVoices.Clip=function() return nil end
        check(emit(npc,'vo/npc/female01/pain01.wav')==nil,'no available replacement')
        sv.mmdhl.lifeVoices.Clip=old
        listeners={guest}
        sv.receive({name=sv.mmdhl.bodySound.NET_HERE,bits=0},guest)
        check(emit(npc,'vo/npc/female01/pain01.wav')==nil, 'only guest body archive present')
        listeners={}
    end
elseif scenario=='unassigned' then
    local ok,dice=pcall(V.Dice,nil,'tired')
    check(ok and type(dice)=='number','silent local corpse throws before eligibility check')
    local _,_,r=make(20)
    r.voice=nil
    check(V.Play(r,'tired',.4,0)==nil and #clips==0,'silent corpse played a vocalization')
    local t='models/mmd/abc123/same.mdl'
    local u='models/mmd/def456/same.mdl'
    local v='models/mmd/ffeedd/same.mdl'
    sv.files={
        ['eeer_injury_voice/assignments.json']={[t]={persona='sakura',at=20},[u]={persona='mio',at=5}},
        ['eeer_injury_voice/overrides.json']={[t]={bank='none'}},
        ['eeer_body_impact/skin_models.json']={[t]='bare',[u]='clothed'},
    }
    local L=sv.mmdhl.lifeVoices
    sv.mmdhl.bodySound.before={voice={},skin={},at={}} -- cache retained by a Lua refresh of the old adapter
    check(L.Before(t)=='none','manual silence lost')
    check(L.Override(t)=='none' and not L.Override(u) and not L.Override(v),'only exact manual entries are overrides')
    check(L.Before(u)=='mio','distinct model inherited another choice')
    check(L.Before(v)~='none','manual silence leaked')
    local _,a=sv.mmdhl.bodySound.Before(t)
    local _,b=sv.mmdhl.bodySound.Before(u)
    check(a=='bare' and b=='clothed','conflicting skin overrides collapsed')
elseif scenario=='priority' then
    local distant
    for i=1,6 do
        local ent,_,r=make(i,'npc_citizen',i*40)
        if i==6 then me.target=ent distant=ent end
        V.Play(r,i==6 and 'hurt3' or 'hum',1,4)
    end
    check(distant.latest~=nil, 'direct target suppressed by five bystanders')
    local n=0
    for i=1,6 do if nodes[i].latest and not nodes[i].stopped then n=n+1 end end
    check(n==5,'wrong channel cap '..n)

-- A valid lip duration is no proof of a sound start. Count the actual
    -- playback callback on both sides of the listener's channel limit.
    local available=cl.NLSounds.Open
    cl.include('nlsounds/play.lua')
    cl.NLSounds.Open=available
    for _,sample in ipairs({{'hurt2',960},{'hurt3',1100},{'startle',720},{'hum',540},{'hurt3',2200},{'hurt3',6200},{'hum',2800}}) do
        clock=clock+10 me.target=nil
        local reference,_,alone=make(8,'npc_citizen',sample[2])
        V.Play(alone,sample[1],1,4)
        local clip=reference.latest
        check(clip and alone.clip,'an open channel must still admit the unboosted performance')
        local projected=cl.NLSounds.Loss(clip.level,sample[2])+20*math.log10(clip.volume)
        for _,aim in ipairs({true,false}) do
            clock=clock+10 me.target=nil
            local incumbents={}
            for i=1,5 do
                local e,_,r=make(i,'npc_citizen',i*30)
                V.Play(r,'hurt3',1,4)
                check(e.latest and r.clip,'missing incumbent voice')
                incumbents[i]=r
            end
            local target,_,r=make(6,'npc_citizen',sample[2])
            if aim then me.target=target end
            local seconds=V.Play(r,sample[1],1,4)
            check(seconds and r.lipTill and r.lipTill>clock,'lost voice or muted lip track')
            local accepted=aim and projected>=cl.NLSounds.FAINT
            check((target.latest~=nil)==accepted,'focused admission '..sample[1]..' at '..sample[2])
            local count,cap=V.Budget()
            check(count==5 and cap==5,'voice budget overflow')
            if accepted then
                check(target.latest and target.latest.volume==clip.volume and target.latest.level==clip.level,'aim boosted the gain')
                check(r.clip and not incumbents[5].clip,'wrong channel yielded')
                local extra,_,q=make(7,'npc_citizen',20)
                V.Play(q,'hurt3',1,4)
                check(r.clip and V.Budget()==5,'nearby bystander cancelled the aimed performance')
                cl.set('voice_count',1)
                check(r.clip and V.Budget()==1,'focus protection lost on a live budget change')
                cl.set('voice_count',5)
            end
        end
    end
elseif scenario=='duration' then
    local ent,_,r=make(2)
    local id,moment,dice='sakura','hurt4',7
    local selected=cl.mmdhl.lifeVoices.Clip(id,moment,dice)
    local seconds=V.Play(r,moment,1,dice)
    check(ent.latest and ent.latest.path==selected.path, 'missing audio')
    check(close(seconds,selected.seconds*100/ent.latest.pitch), 'wrong real duration')
    check(close(#cl.lips.env/cl.lips.rate,seconds), 'envelope ends at different time')
    check(close(ent.latest.volume,.74*.8) and ent.latest.level==75, 'critical injury at release level')
    cl.options.voice_mix=0
    clock=clock+5
    V.Play(r,moment,1,dice)
    check(close(ent.latest.volume,.37*.8) and ent.latest.level==72, 'release mix unavailable')
elseif scenario=='repeat' then
    local m=K.New(222,1,clock)
    m.strain=.9
    for i,want in ipairs({1,1,.6,.4,.4}) do
        local cue,loud=K.Ongoing(m,clock)
        check(cue=='strain' and loud==want,'repeat factor '..i)
        clock=clock+12
    end
    clock=clock+25
    local cue,loud=K.Ongoing(m,clock)
    check(cue=='strain' and loud==1,'gap should reset repetitions')
    clock=clock+12 m.strain=.2 m.fear=.9
    cue,loud=K.Ongoing(m,clock)
    check(cue=='fear' and loud==1, 'category should reset repetitions')
    local first=K.New(123,1,0)
    check(K.MaySpeak(first,110,'hum',true),'idle should be possible')
    check(first.ownTill>=150 and first.ownTill<=200,'release own idle range')
    print('measured own idle delay '..(first.ownTill-110))
elseif scenario=='replacement' then
    local body=sv.mmdhl.bodySound
    local npc,p,r=make(1)
    listeners={guest}
    local greeting='*vo/npc/female01/hi01.wav'
    local injury=')vo/npc/female01/pain05.wav'
    sv.options.stock_speech=1
    check(not body.EveryVoice(),'a new listener has not verified the voice banks')
    sv.receive({name=body.NET_VOICE,bits=3,1,true},guest)
    check(not body.EveryVoice(),'ignore an earlier voice bank acknowledgement')
    cl.hook.Run('InitPostEntity')
    check(#wire==2,'separate capability acknowledgements')
    sv.receive(table.remove(wire,1),guest)
    check(not body.EveryVoice(),'body sounds alone do not imply voice access')
    sv.receive(table.remove(wire,1),guest)
    check(body.EveryVoice(true),'voice archives and sentence replay available')
    local function offer(ent,name,sentence)
        local before=#wire
        local muted=emit(ent,name,sentence)
        assert(muted==false and #wire==before+1,'no stock offer for '..tostring(sentence or name))
        local msg=table.remove(wire,1)
        check(msg.name==body.NET_VOICE and not msg.unreliable,'replacement must be reliable')
        for _,v in ipairs(msg) do check(type(v)~='string','no arbitrary file path over the network') end
        cl.receive(msg)
    end
    local function nextLine()
        clock=clock+6
        p.m.last,p.m.quietTill,p.m.ownTill,p.m.spokeTill={},-100,-100,-100
    end
    local draws,draw=0,sv.mmdhl.lifeVoices.Dice
    sv.mmdhl.lifeVoices.Dice=function(...) draws=draws+1 return draw(...) end
    offer(npc,greeting)
    check(#clips==1 and clips[1].path:find('/yes_',1,true),'one verified substitute')
    check(r.patch and r.patch:IsPlaying() and r.clipTill>clock,'live patch, not just an emit request')
    check(close(#cl.lips.env/cl.lips.rate,r.clipTill-clock),'replacement and lips share a deadline')
    check(emit(npc,greeting)==nil and #wire==0,'a cooldown cannot eat the original')
    check(draws==1,'a cooldown must not advance the voice bag')
    nextLine()
    local quiet,own,scaled=p.m.quietTill,p.m.ownTill,p.m.ownScaled
    local send=sv.net.SendPAS
    sv.net.SendPAS=function() error('unavailable') end
    check(not S.StockCry({Entity=npc,SoundName=greeting}),'declined offer leaves stock intact')
    sv.net.SendPAS=send
    check(p.m.quietTill==quiet and p.m.ownTill==own and p.m.ownScaled==scaled,'a failed transmission releases its reservation')
    nextLine()
    local emitted=#clips
    for _,fault in ipairs({'audioFailure','audioError','missing','muted','manual','offline'}) do
        cl.audioFailure=fault=='audioFailure'
        cl.audioError=fault=='audioError'
        cl.missing=fault=='missing'
        cl.options.voice=fault=='muted' and 0 or 80
        r.kind=fault=='manual' and 'posed' or 'living'
        r.on=fault~='offline'
        if cl.missing then
            for _,clip in ipairs(cl.NLSounds.Voices.Takes(r.voice,'yes')) do clip.present=nil end
        end
        offer(npc,greeting)
        emitted=emitted+1
        local got=clips[#clips]
        check(#clips==emitted and got.path==greeting,'replay once for '..fault)
        check(close(got.volume,.88,.003) and got.level==72 and got.pitch==103,'stock mix retained for '..fault)
        nextLine()
    end
    r.on=true
    local old=sv.net.SendPAS
    sv.net.SendPAS=function() error('channel unavailable') end
    check(emit(npc,greeting)==nil and #wire==0,'failed offer must keep original')
    sv.net.SendPAS=old
    nextLine()
    sv.options.stock_speech=2
    check(emit(npc,greeting)==false and #wire==0,'explicit stock silence')
    check(emit(npc,'vo/npc/female01/hi_unrecognized01.wav')==nil,'no substring-based suppression')
    sv.options.stock_speech=0
    nextLine()
    K.Do(p.m,clock+.14,{tag='cry',v='hurt3',vs=.91})
    offer(npc,injury)
    check(#p.m.queue==0 and p.m.spokeMoment=='hurt3','use the pending hit exactly once')
    check(clips[#clips].path:find('/hurt3_',1,true),'replace with actual hit tier')
    local count=#clips
    offer(npc,injury)
    check(#clips==count,'a coincident stock cry reuses the active injury')
    p.m.lungs=p.m.lungs or {}
    p.m.lungs.covered=true
    check(emit(npc,injury)==nil and #wire==0,'a covered airway cannot reuse dry speech')
    p.m.lungs.covered=false
    check(not K.MaySpeak(p.m,clock+.19,'hurt1'),'damage arriving after stock must not double play')
    nextLine()
    sv.options.stock_injury=0
    K.Do(p.m,clock+.1,{tag='cry',v='hurt2',vs=.41})
    check(emit(npc,injury)==nil and #wire==0 and #p.m.queue==0,'stock pain selected')
    sv.options.stock_injury=1
    nextLine()
    listeners[2]={valid=true,IsListenServerHost=function() return true end}
    K.Do(p.m,clock+.1,{tag='cry',v='hurt3',vs=.9})
    check(emit(npc,injury)==nil and #wire==0 and #p.m.queue==0,'unconfirmed host must also hear the original')
    listeners[2]=nil
    for i,pair in ipairs({{'npc_combine_s','COMBINE_DIE2'},{'npc_metropolice','METROPOLICE_PAIN0'},{'player','player/pl_pain4.wav'}}) do
        local e=make(i+6,pair[1])
        local sentence=pair[1]~='player' and pair[2] or nil
        local name=sentence and 'invalid.wav' or pair[2]
        cl.audioFailure=true
        offer(e,name,sentence)
        check(clips[#clips].path==pair[2],'restore the exact '..pair[1]..' sound')
        clock=clock+6
        cl.audioFailure=false
        offer(e,name,sentence)
        check(clips[#clips].path:find('/hurt',1,true),'verified '..pair[1]..' replacement')
        clock=clock+6
    end
    local fake=make(21,'npc_custom')
    sv.options.stock_speech=1
    check(emit(fake,greeting)==nil and emit(fake,injury)==nil and #wire==0,'custom NPCs remain independent')
    check(emit(npc,'ambient/vo/npc/female01/hi01.wav')==nil,'no partial path matching')
    check(emit(npc,'invalid.wav','COMBINE_PAIN0')==nil,'sentence must match the speaker')
    local mixed,other=realm(false)
    mixed.NLSounds.Open=function(name) return name=='bodies' end
    mixed.hook.Run('InitPostEntity')
    check(#wire==1 and wire[1].name==body.NET_HERE,'a guest with no voices never offers to substitute')
    check(#mixed.mmdhl.lifeVoices.List()==0,'guest list empty')
    wire={} nextLine()
    local oldCount=#clips
    check(emit(npc,greeting)==false and #wire==1,'offer before replacement')
    npc.born=991
    cl.receive(table.remove(wire,1))
    check(#clips==oldCount+1 and clips[#clips].path==greeting and clips[#clips].index==0,
          'an old offer cannot use a replacement actor at the same index')
elseif scenario=='transit' then
    -- A stock offer can overtake the ordinary event in Life's outbound queue.
    -- One guest already has the pain patch. The other must hear it or the original,
    -- exactly once. Exercise the shared wire format and both real client receivers.
    local remote,R=realm(false)
    local other={valid=true}
    listeners={guest,other}
    function guest:TestPVS() return true end
    other.TestPVS=guest.TestPVS
    for i,client in ipairs({cl,remote}) do
        client.hook.Run('InitPostEntity')
        sv.receive(table.remove(wire,1),listeners[i])
        sv.receive(table.remove(wire,1),listeners[i])
    end
    local function capture(client,life)
        local read=life.ReadEvent
        life.ReadEvent=function()
            local e=read()
            client.events[#client.events+1]=e
            return e
        end
    end
    capture(cl,C) capture(remote,R)
    local original=')vo/npc/female01/pain04.wav'
    for i,fault in ipairs({'none','denied','missing','muted','unavailable','send_failed','only_voice'}) do
        clock=clock+15
        local ent=actor(60+i,'npc_citizen',50)
        function ent:IsRagdoll() return false end
        local p={ent=ent,m=K.New(41,1,clock),kind='npc',voice='sakura'}
        S.cast[ent]=p
        local a,b=K.Pack(p.m,K.Moods(p.m),'living',false,false)
        a=a+S.STATE_MARK
        local who=K.PackWho(41,1,S.VoiceIndex(p.voice))
        local nw={[S.A]=a,[S.B]=b,[S.WHO]=who}
        function ent:GetNW2Int(key,default) return nw[key] or default end
        function ent:GetNW2Bool(_,default) return default end
        local function join(client,life)
            client.events={}
            local r={ent=ent,on=true,state='awake',kind='living',voice=p.voice,instance=60+i,
                     who=who,a=a,b=b,look=0,stage=1,locked=false,moods={}}
            life.here[ent]=r
            return r
        end
        local r,listener=join(cl,C),join(remote,R)
        local act={ev='hit',bone=5,dir=vec(1,0,0),s=.75,hands={'fist','rest'},air=.4,v='hurt3',vs=.83}
        if fault=='only_voice' then act={v='hurt3',vs=.83} end
        S.Show(p,act,clock)
        local dice=assert(p.lastVoiceDice)
        local booked=p.m.spokeTill
        -- An unrelated actor's same tier and dice must remain in the ordinary packet.
        local second=actor(80+i,'npc_citizen',90)
        local q={ent=second,m=K.New(42,1,clock),kind='npc',voice='sakura'}
        S.cast[second]=q
        local draw=sv.mmdhl.lifeVoices.Dice
        sv.mmdhl.lifeVoices.Dice=function() return dice end
        S.Show(q,{v='hurt3',vs=.83},clock)
        sv.mmdhl.lifeVoices.Dice=draw
        local eligible=fault~='unavailable' and fault~='send_failed'
        if eligible then R.voice.Play(listener,'hurt3',.83,dice,true) end
        local started=listener.patch
        cl.options.voice=fault=='muted' and 0 or 80
        cl.audioFailure=fault=='denied' or fault=='only_voice'
        cl.missing=fault=='missing'
        if cl.missing then
            for _,clip in ipairs(cl.NLSounds.Voices.Takes(r.voice,'hurt3')) do clip.present=nil end
        end
        if fault=='unavailable' then listeners[3]={valid=true,TestPVS=function() return false end} end
        local send=sv.net.SendPAS
        if fault=='send_failed' then sv.net.SendPAS=function() error('reliable send failed') end end
        local before=#clips
        local result=emit(ent,original)
        sv.net.SendPAS=send
        listeners[3]=nil
        S.Flush()
        check((result==false)==eligible,'suppress only when the offer was sent: '..fault)
        while #wire>0 do
            local message=table.remove(wire,1)
            if message.name==sv.mmdhl.bodySound.NET_VOICE then
                cl.receive(message)
                remote.receive(message)
            elseif message.to==guest then cl.receive(message)
            elseif message.to==other then remote.receive(message)
            else error('unexpected recipient') end
        end
        check(#clips-before==(eligible and 1 or 0),'one audible route: '..fault)
        if eligible then
            check(p.m.spokeTill==booked and p.lastVoiceDice==dice,'the reliable offer keeps the reservation')
            check(started and started:IsPlaying() and listener.patch==started,'guest retained its one active take: '..fault)
            if fault=='none' then
                check(r.patch and r.patch:IsPlaying() and close(ent.latest.volume,.8*.92*(.72+.28*12/15)),
                      'the queued hit keeps its selected strength')
            else
                check(clips[#clips].path==original and r.lipMoment=='words','fallback keeps original sound and lips: '..fault)
            end
        end
        for _,client in ipairs({cl,remote}) do
            local target,unrelated=0,0
            for _,e in ipairs(client.events) do
                if e.index==ent:EntIndex() and e.v~='words' then
                    target=target+1
                    check(not e.v and e.ev=='hit' and e.bone==5 and e.dir and e.dir.x==1 and e.phase=='awake' and close(e.air,.4)
                        and e.hands[1]=='fist' and e.hands[2]=='rest' and close(e.s,23/31),
                        'retain the nonvoice fields only: '..fault)
                elseif e.index==second:EntIndex() then
                    unrelated=unrelated+1
                    check(e.v=='hurt3' and e.dice==dice,'other actor retained its own voice')
                end
            end
            check(target==(fault=='only_voice' and 0 or 1) and unrelated==1,'ordinary event count: '..fault)
        end
    end

elseif scenario=='live_rates' then
    local actor,p,r=make(1)
    p.m=K.New(3,1,0)
    p.near=guest
    S.Company[guest]=6
    S.Show(p,{v='hum',own=true},clock)
    check(#sv.messages==1 and sv.messages[1].result=='crowd','one suppression reason per event')
    S.Company[guest]=1
    sv.set('idle_frequency',1)
    S.Show(p,{v='hum',own=true},clock)
    local pending=p.m.ownTill-clock
    check(pending>3900,'a deliberately infrequent sound')
    sv.set('idle_frequency',200)
    check(close(p.m.ownTill-clock,pending/200),'existing cooldown follows live setting')
    local _,q=make(2)
    q.near=guest
    q.m=K.New(5,1,0)
    S.Show(q,{v='hum',own=true},clock+18)
    check(q.m.spokeMoment=='hum','shared listener cooldown follows live setting')
    sv.set('reaction_frequency',1)
    p.m.plan={sayAt=clock+700}
    p.m.burnCry,p.m.criedAt=clock+400,clock+500
    p.m.moveAgain,p.m.ongoingAt,p.m.soundAgain=clock+5,clock+5,clock+400
    sv.set('reaction_frequency',200)
    check(close(p.m.plan.sayAt-clock,3.5) and close(p.m.burnCry-clock,2) and close(p.m.criedAt-clock,2.5),'remaining pauses scale once')
    check(close(p.m.ongoingAt-clock,2) and close(p.m.moveAgain-clock,5),'changing voice frequency leaves physical clock alone')
    r.mind=C.model.New(5,1,0)
    r.mind.plan={sayAt=clock+1400}
    cl.options.reaction_frequency=1
    V.Settings()
    cl.options.reaction_frequency=200
    V.Settings()
    check(close(r.mind.plan.sayAt-clock,7),'client-only body also follows a replicated live setting')
elseif scenario=='cadence' then
    local spans,counts={},{ }
    for _,rate in ipairs({0,1,50,100,150,200}) do
        sv.options.idle_frequency=rate
        sv.options.reaction_frequency=rate
        local m=K.New(100,1,0)
        local allowed=K.MaySpeak(m,clock,'hum',true)
        if rate==0 then
            check(not allowed,'unprompted voices off')
            check(K.MaySpeak(m,clock,'hurt3'),'direct injury survives idle off')
        else
            local d=m.ownTill-clock
            check(allowed and d>=4000/rate and d<=9000/rate,'frequency scales authentic idle window')
            spans[rate]=d*rate/100
            check(not K.MaySpeak(m,m.ownTill-.001,'hum',true),'idle delay enforced')
        end
        local n,motions,words=0,0,0
        for i=1,32 do
            local q=K.New(i*7,1,0)
            q.strain=.75
            for step=0,1199 do
                local cue,_,move,audible=K.Ongoing(q,step*.1)
                if cue and audible then n=n+1 end
                if cue and move then motions=motions+1 end
            end
            local p={t2=0,t3=180,part='chest'}
            q=K.New(i*43,1+i%7,0)
            q.state='dying'
            local previous
            for t=0,178,.1 do
                if t>=(p.sayAt or 0) then
                    S.last.Says(q,p,t)
                    local act=K.Due(q,t)
                    if act and act.v then
                        words=words+1
                        check(previous~=act.v,'no consecutive stage cue')
                        previous=act.v
                        local lo,hi=t<12 and 3 or t<35 and 6 or 10,t<12 and 5 or t<35 and 10 or 16
                        local scaled=(p.sayAt-t)*rate/100
                        check(scaled>=lo-.001 and scaled<=hi+.001,'declining voice gap')
                    end
                end
            end
        end
        print(string.format('rate %d, ongoing %d, motions %d, late %d',rate,n,motions,words))
        counts[rate]={n,words}
        check(motions>0,'a voice setting cannot switch physical reactions off')
        if rate==0 then check(n==0 and words==0,'sustained sounds off') end
    end
    for _,rate in ipairs({1,50,150,200}) do check(close(spans[rate],spans[100]),'same-seed idle cooldown matches the setting') end
    for _,i in ipairs({1,2}) do
        check(counts[50][i]<counts[100][i] and counts[100][i]<counts[150][i] and counts[150][i]<counts[200][i],'increasing audible opportunities')
    end
    local ent,p=make(21)
    p.near=guest
    sv.options.idle_frequency=100
    for _,n in ipairs({1,3,4,6}) do
        clock=clock+130
        p.m=K.New(n,1,0)
        S.Company[guest]=n
        S.Show(p,{v='hum',own=true},clock)
        check((p.m.spokeMoment=='hum')==(n<=3),'automatic crowd count '..n)
        p.m=K.New(n,1,0)
        S.Asks(p)
        S.Show(p,{v='yes'},clock)
        check(p.m.spokeMoment=='yes','direct answer in a crowd of '..n)
    end
    clock=clock+130
    sv.options.idle_crowd=0
    p.m=K.New(20,1,0)
    S.Company[guest]=20
    S.Show(p,{v='hum',own=true},clock)
    check(p.m.spokeMoment=='hum','explicitly lift the idle crowd restriction')
    local _,q=make(22)
    q.near=guest
    local function heard(t)
        q.m=K.New(42,1,0)
        S.Show(q,{v='hum',own=true},t)
        return q.m.spokeMoment=='hum'
    end
    check(not heard(clock+17.9) and heard(clock+35.1),'18-35s listener cooldown')
elseif scenario=='mix' then
    local ent,_,r=make(20)
    local levels={
        hurt1={.74,78}, hurt2={.83,80}, hurt3={.92,85}, hurt4={.74,75},
        startle={.79,72}, fear={.70,68}, effort={.70,72}, strain={.88,74},
        drop={.99,80}, land={.79,74}, cold={.88,74}, air={.88,74},
        cough={.70,72}, shiver={.69,66}, sigh={.70,68}, yawn={.55,66},
        hum={.55,66}, yes={.55,66}, laugh={.56,68}, oh={.56,68},
    }
    for moment,expected in pairs(levels) do
        for _,mode in ipairs({0,1}) do
            cl.options.voice_mix=mode
            local want=mode==1 and expected or nil
            local kind=cl.NLSounds.voiceData.kinds[moment]
            clock=clock+10
            local seconds=V.Play(r,moment,1,4)
            check(seconds and close(ent.latest.volume,.8*(want and want[1] or kind.gain)),moment..' gain in mode '..mode)
            check(ent.latest.level==(want and want[2] or kind.level),moment..' level in mode '..mode)
        end
    end
    local A=cl.mmdhl.lifeVoices.AIR
    check(V.AT_EASE==24 and V.BREATH_RANGE==100 and V.WIND_ENDS==10,'breath distance and recovery unchanged')
    check(close(A.Loud(0,0,10),.04) and close(A.Loud(1,0,10),.25),'release breathing mix')
    local groups={pain_volume='hurt4',fear_volume='fear',exertion_volume='strain',social_volume='yes',passive_volume='puff1'}
    for _,scale in ipairs({0,1,50,100,150,200}) do
        cl.options.breath_idle=scale
        check(close(A.Loud(0,0,10),.04*scale/100),'independent resting breath at '..scale)
        cl.options.breath_idle=0
        cl.options.breath_effort=scale
        check(close(A.Loud(1,0,10),.25*scale/100),'effort survives muted idle at '..scale)
        for name,moment in pairs(groups) do
            cl.options[name]=scale
            check(close(V.Volume(moment),.8*scale/100),name..' at '..scale)
            cl.options[name]=100
        end
    end
    local puff=cl.mmdhl.lifeVoices.Puff
    local low,soft=puff('hit',.24,.8,.5)
    local high,strong=puff('hit',.48,.8,1)
    check(low=='puff1' and high=='puff2' and soft<strong,'the half-strength response is audible at a lower tier')
    check(close(.12+.88*soft,(.12+.88*strong)*.5),'apply the response multiplier once')
    check(puff('hit',.0048,.8,.01)==nil,'minimum displaced air respects slider')
    local gains={}
    for i,s in ipairs({1,1,.6,.4}) do
        clock=clock+10
        V.Play(r,'strain',s,4)
        gains[i]=ent.latest.volume
    end
    check(close(gains[1],gains[2]) and gains[2]>gains[3] and gains[3]>gains[4],'event strength survives projection')
    print('repeated strain final gain '..table.concat(gains,', '))
elseif scenario=='lost_patch' then
    local ent,p,r=make(17)
    local injury=')vo/npc/female01/pain05.wav'
    local function offer()
        local n=#clips
        check(emit(ent,injury)==false,'server has a substitute')
        cl.receive(assert(table.remove(wire,1)))
        return #clips-n
    end
    check(offer()==1 and r.patch and r.patch:IsPlaying(),'first sound starts')
    clock=clock+.03
    check(offer()==0 and r.patch and r.patch:IsPlaying(),'no second start while the patch plays')
    r.patch:Stop()
    clock=clock+.04
    check(offer()==1 and r.patch and r.patch:IsPlaying(),'a stopped patch cannot mask a retry')
    if r.patch then r.patch:Stop() end
    clock=clock+.02
    cl.audioFailure=true
    local attempts=offer()
    check(attempts==1 and clips[#clips].path==injury and not r.patch,'retry failure restores the exact stock line')
    cl.audioFailure=false
    clock=clock+8
    -- A plain EmitSound has no live status. A later stock offer must only reuse a
    -- confirmed playing patch, even if another add-on swallowed the ordinary call.
    local create,issue=cl.CreateSound,ent.EmitSound
    cl.CreateSound=nil
    ent.EmitSound=function() end
    V.Play(r,'hurt3',.9,2)
    local clip=cl.mmdhl.lifeVoices.Clip(r.voice,'hurt3',2)
    K.Spoke(p.m,clock,'hurt3',clip.seconds*100/K.Pitch(2,clip))
    p.lastVoiceDice=2
    cl.CreateSound,ent.EmitSound=create,issue
    clock=clock+.02
    check(offer()==1 and r.patch and r.patch:IsPlaying(),'unconfirmed direct sound is not proof of playback')
elseif scenario=='audible_breath' then
    local closeEnt,_,idle=make(11,'npc_citizen',8)
    local farEnt,_,active=make(12,'npc_citizen',34)
    local requested
    cl.mmdhl.native.LifeBreath=function(i) requested=i return 21,1,0,1,1.3,1.8 end
    local function breath(idleVolume,effortVolume,speaking)
        clock=clock+10
        requested=nil
        idle.effort,active.effort=0,1
        cl.options.breath_idle,cl.options.breath_effort=idleVolume,effortVolume
        if speaking then V.Play(idle,'hum',.5,4,true) end
        local n=#clips
        V.Breaths()
        return requested,#clips-n
    end
    local which,n=breath(100,100)
    check(which==11 and n==1,'the nearest audible breather still wins')
    which,n=breath(0,100)
    check(which==12 and n==1,'a muted nearer character must not block effort')
    which,n=breath(100,100,true)
    check(which==12 and n==1,'a speaking character yields the breath slot')
    which,n=breath(0,0)
    check(not which and n==0,'silence requires no native breath sample')
    closeEnt.pos=vec(24)
    farEnt.pos=vec(100)
    which,n=breath(200,200)
    check(not which and n==0,'the two hard distance limits stay unchanged')
    closeEnt.pos,farEnt.pos=vec(19.3),vec(34)
    idle.state,idle.manualSleep,idle.restriction='asleep',true,2/3
    cl.mmdhl.native.LifeBreath=function(i) requested=i return 12,.74,0,1,1.3,1.8 end
    which,n=breath(20,100)
    check(which==12 and n==1,'a quiet sleeping stroke must not displace audible effort')
    which,n=breath(100,100)
    check(which==11 and n==1,'a nearby sleeper remains audible at ordinary levels')

elseif scenario=='aliases' then
    -- A physical recording can serve several moments. Exercise the actual delayed
    -- sequence rather than two consecutive calls for the same logical moment.
    local model,voices=sv.mmdhl.lifeVoices,sv.NLSounds.Voices
    local pairs,duplicates=0,0
    for _,voice in ipairs(model.List()) do
        for _,strength in ipairs({.54,.77}) do
            local actor={}
            for seed=1,200 do
                local m=K.New(137+seed,1+seed%7,0)
                K.Happen(m,100,'hit',strength,{kind='shot'})
                local previous
                while K.NextAct(m) and K.NextAct(m)<101.8 do
                    local t=K.NextAct(m)
                    local act=K.Due(m,t)
                    if act and act.v and K.MaySpeak(m,t,act.v,act.own) then
                        local d=model.Dice(voice.id,act.v,actor)
                        local clip=model.Clip(voice.id,act.v,d)
                        assert(clip and d>=0 and d<4096)
                        K.Spoke(m,t,act.v,clip.seconds*100/K.Pitch(d,clip))
                        if act.v=='strain' and previous then
                            pairs=pairs+1
                            if clip.path==previous then duplicates=duplicates+1 end
                        end
                        previous=clip.path
                    end
                end
            end
        end
    end
    check(pairs>8000 and duplicates==0,'adjacent physical aliases '..duplicates..' / '..pairs)
    print('hit-to-strain opportunities '..pairs..', repeated recordings '..duplicates)
    -- Two synthetic moments in the real picker allow exact exhaustion and isolation
    -- tests even after the recording set changes. Both refer to existing physical paths.
    local id='sakura'
    local data=sv.NLSounds.voiceData
    local function fixture(moment,keys)
        data.kinds[moment]={kind='cry',level=72,gain=.7}
        local rows={}
        for i,key in ipairs(keys) do rows[i]='100:###|'..key end
        data.clips[id][moment]=rows
        data.clips[data.list[1].timbre][moment]=nil
    end
    fixture('pair_a',{'hurt2_01','hurt2_02'})
    fixture('pair_b',{'hurt2_01','hurt2_02'})
    fixture('first_only',{'hurt2_01'})
    fixture('second_only',{'hurt2_02'})
    fixture('same_source',{'hurt2_01','hurt2_01'})
    local function draw(moment,owner)
        local n=model.Dice(id,moment,owner)
        local c=model.Clip(id,moment,n)
        return c and c.path
    end
    local first,second={},{}
    local a,b=draw('first_only',first),draw('second_only',first)
    check(a and b and a~=b,'fixture exposes two distinct files')
    -- CRC is fixed at 7 in this harness, hence the first of two is index 1
    -- (zero-based). The second actor cannot displace the first actor's memory.
    draw('second_only',first)
    draw('first_only',second)
    check(draw('pair_a',first)==a,'another actor must not erase the recent source')
    check(draw('pair_b',second)==b,'an unrelated actor must retain the prewarmed first take')
    -- Only B remains in the bag. It just played for another reason.
    draw('second_only',first)
    check(draw('pair_a',first)==a,'a saturated two-take pool can still avoid the just-heard file')
    check(draw('pair_a',first)==b,'the deferred source remains available on the next turn')
    check(draw('first_only',first)==a and draw('first_only',first)==a,'a singleton is still playable')
    check(draw('same_source',first)==a,'a fully aliased pool terminates')
    check(draw('missing',first)==nil and model.Dice(nil,'hurt2',first)>=0,'unknown and unassigned are safe')
    local weak=setmetatable({},{__mode='v'})
    for i=1,512 do
        local temporary={}
        weak[i]=temporary
        draw('pair_a',temporary)
    end
    collectgarbage('collect') collectgarbage('collect')
    check(not next(weak),'the picker cannot retain removed actors')

elseif scenario=='resize' then
    local pool={}
    local function begin(index,moment,patch)
        local ent,_,r=make(index,'npc_citizen',100+10*index)
        pool[index]=r
        return V.Play(r,moment,.8,0,patch)
    end
    local function count()
        local n=0
        for _,r in pairs(pool) do
            if r.clip and clock<r.clipTill and (not r.patch or r.patch:IsPlaying()) then n=n+1 end
        end
        return n
    end
    local focusCalls=0
    function me:GetEyeTrace() focusCalls=focusCalls+1 return {Entity=self.target} end
    cl.set('voice_count',5)
    check(focusCalls==0,'idle slider does not query the world')
    for i=1,5 do begin(i,'yawn',i==2) end
    local dropped=pool[2].patch
    check(count()==5 and focusCalls==0,'all five slots start without an aim trace')
    me.target=nodes[4]
    cl.set('voice_count',1)
    check(count()==1 and pool[4].clip,'shrink immediately while keeping the focused actor')
    check(not dropped:IsPlaying() and not pool[2].lipTill,'trim stops its audio and its matching lip animation')
    local ent,_,r=make(6,'npc_citizen',160)
    pool[6]=r me.target=ent
    V.Play(r,'hurt3',.8,0)
    check(count()==1 and r.clip and not pool[4].clip,'focused hit displaces the sole remaining yawn')
    V.Settings()
    check(count()==1,'settings pass does not replay evicted events')
    cl.set('voice_count',3)
    check(count()==1,'growing the limit never replays an evicted cue')
    begin(7,'hum') begin(8,'hurt2',true)
    check(count()==3,'new events can use the expanded budget')
    me.target=nil
    cl.set('voice_count',2)
    check(count()==2 and r.clip and pool[8].clip and not pool[7].clip,'retain the two most urgent available voices')
    local active,limit
    if V.Budget then active,limit=V.Budget() end
    check(active==2 and limit==2,'effective occupancy matches the control')
    if pool[8].patch then pool[8].patch:Stop() end
    begin(9,'yawn')
    check(count()==2 and pool[9].clip,'a stopped high-priority channel cannot block a new sound')
    clock=clock+20
    if V.Budget then active,limit=V.Budget() end
    check(active==0 and limit==2,'expired channels do not count')

elseif scenario=='selection' then
    local ent,_,r=make(18)
    local index=S.VoiceIndex(r.voice)
    check(index>0,'known voice')
    V.Play(r,'hurt4',1,0,true)
    local old=r.patch
    check(old and old:IsPlaying() and r.lipTill>clock,'playing before the selection changes')
    V.Dress(r,0)
    check(not old:IsPlaying() and not r.clip and not r.patch and not r.lipTill and not cl.lips.env,
          'No voice must end both the active sound and the mouth motion')
    V.Dress(r,index)
    clock=clock+10
    V.Play(r,'hurt3',1,1)
    V.Dress(r,index)
    check(r.clip and r.lipTill,'reapplying the same choice preserves the active take')
    local playing=r.patch
    V.Dress(r,index+1)
    check(not r.clip and not r.lipTill and (playing and not playing:IsPlaying() or ent.stopped),'a different voice releases the previous one')
    V.Words(r,80,12)
    local words=cl.lips
    V.Dress(r,0)
    check(r.lipMoment=='words' and cl.lips==words,'preserve original game speech when changing the reaction voice')
    V.Dress(r,index)
    cl.options.voice=0
    check(V.Sample(ent,r.voice,'tired'),'breath preview uses breath master with voices muted')
    check(not V.Sample(ent,r.voice,'hurt3'),'voice preview observes voice mute')
    cl.options.voice=80
    cl.options.breath_sound=0
    check(not V.Sample(ent,r.voice,'tired') and V.Sample(ent,r.voice,'hurt3'),'independent preview volumes')
elseif scenario=='lip_failures' then
    local ent,_,r=make(18)
    for _,fault in ipairs({'rejected','exception','nil_reason'}) do
        cl.mmdhl.native.LifeSpeak=function()
            if fault=='exception' then error('invalid envelope') end
            if fault=='nil_reason' then return nil,'missing instance' end
            return false
        end
        clock=clock+10
        local n=#clips
        local duration=V.Play(r,'hurt2',1,3,true)
        check(duration and #clips==n+1 and r.patch:IsPlaying(),'a lip failure cannot replay the original')
        check(not r.lipTill and not r.lipMoment,'no fictional lip deadline on '..fault)
        V.Words(r,80,12)
        check(not r.lipTill and not r.lipMoment,'a failed stock lip track is not marked active')
    end
elseif scenario=='old_banks' then
    -- The release archives can be present and even successfully mounted, while
    -- their reindexed paths would point at a different take on this listener.
    local probes,attempts=0,0
    cl.file.Exists=function(path,where)
        if where=='MOD' then return true end
        if path:find('sound/nlsounds/v2/',1,true)==1 then probes=probes+1 return false end
        return true
    end
    cl.game.MountGMA=function() attempts=attempts+1 return true end
    cl.include('nlsounds/play.lua')
    cl.hook.Run('InitPostEntity')
    check(probes>=3 and attempts>=3,'verify all three current probes even if old archives mounted')
    check(#V.Names()==0,'an old bank cannot advertise a current voice')
    check(#wire==1 and wire[1].name==sv.mmdhl.bodySound.NET_HERE,'body bank availability remains independent')
    listeners={guest}
    sv.receive(table.remove(wire,1),guest)
    local ent=make(12)
    sv.options.stock_speech=1
    check(emit(ent,'vo/npc/female01/hi01.wav')==nil and emit(ent,'vo/npc/female01/pain01.wav')==nil,
          'retain game speech and pain in mixed installations')
    check(not V.Sample(ent,'sakura','hurt2'),'no preview from outdated banks')
    local previous=realm(false)
    previous.NLSounds.Voices.BANK_VERSION=nil
    previous.hook.Run('InitPostEntity')
    check(#wire==1 and wire[1].name==sv.mmdhl.bodySound.NET_HERE,'an older pickup script cannot advertise v2')
    check(#previous.mmdhl.life.voice.Names()==0,'do not select from an earlier in-memory catalog')
elseif scenario=='nonverbal' then
    local voices=cl.NLSounds.Voices
    local actor,_,response=make(15)
    response.moods={strain=.8,tired=.8}
    local sampled=0
    for _,name in ipairs({'cries','women','men'}) do
        check(cl.NLSounds.bank.archives[name].probe:find('nlsounds/v2/',1,true)==1,'current bank probe '..name)
    end
    check(#voices.List()==40,'all forty identities are available')
    check(not cl.NLSounds.voiceData.speech and not cl.NLSounds.voiceData.speechGroups,'no selectable spoken recordings')
    check(not V.DialogueAvailable and not V.Sample(actor,'sakura','dialogue'),'no optional dialogue preview')
    for _,v in ipairs(voices.List()) do
        response.voice=v.id
        for _,moment in ipairs({'hurt1','hurt2','hurt3','hurt4','drop','winded'}) do
            local list=voices.Takes(v.id,moment)
            check(#list>=(moment=='winded' and 2 or 3),v.id..' needs enough distinct '..moment..' takes')
            local seen,previous={},nil
            for i=1,#list*2 do
                if i==#list+1 then seen={} end
                local cue=moment=='winded' and 'tired' or moment
                local dice=moment=='winded' and 4 or voices.Dice(v.id,moment)
                clock=clock+10
                local duration=V.Play(response,cue,.6,dice)
                local key=actor.latest and actor.latest.path
                local prefix='nlsounds/v2/'..v.id..'/'..moment..'_'
                check(duration and key and key:find(prefix,1,true)==1,'exact nonverbal identity and tier '..prefix)
                check(not seen[key] and previous~=key,'no repeat before the end of the rotation or at its boundary')
                check(close(#cl.lips.env/cl.lips.rate,duration),'full pitch-adjusted lip track')
                seen[key],previous=true,key
                sampled=sampled+1
            end
        end
    end
    print('nonverbal plays '..sampled)

elseif scenario=='winded' then
    local actor,_,r=make(33)
    for _,v in ipairs(cl.NLSounds.Voices.List()) do
        local take=cl.NLSounds.Voices.Clip(v.id,'winded',0)
        if take and take.path:find('/winded_',1,true) then r.voice=v.id break end
    end
    for _,state in ipairs({'awake','dying','going','out'}) do
        r.state=state
        for _,effort in ipairs({0,.85}) do
            clock=clock+10
            r.moods.strain,r.moods.tired=effort,effort
            local seconds=V.Play(r,'tired',.5,0)
            check(seconds and (actor.latest.path:find('/winded_',1,true)~=nil)==(state=='awake' and effort>0),'voiced effort eligibility: '..state..' '..effort)
        end
    end
    r.state='awake'
    cl.options.voiced_tired=0
    clock=clock+10
    V.Play(r,'tired',1,0)
    check(actor.latest.path:find('/tired_',1,true),'ordinary quiet breath remains selectable')
    cl.options.voiced_tired=1
    clock=clock+10
    V.Play(r,'tired',1,0)
    r.state='out'
    V.State(r)
    check(not r.clip and not r.lipTill,'voiced exertion stops on faint')

elseif scenario=='airway' then
    local actor,_,r=make(8,'npc_citizen',10)
    local function play(moment)
        clock=clock+10
        return V.Play(r,moment,.8,4,true)
    end
    r.covered=false
    V.State(r)
    check(play('hum') and r.lipTill,'active voice and lips')
    local patch=r.patch
    r.covered=true V.State(r)
    check(not patch:IsPlaying() and not r.clip and not r.lipTill,'submersion cancels without a wire-state change')
    for _,cue in ipairs({'hurt1','strain','laugh','puff2','air','cough','tired','last'}) do
        check(not play(cue),'no dry '..cue..' under water')
    end
    check(play('gulp'),'the underwater cue remains available')
    r.covered=false V.State(r)
    check(not r.clip and not r.lipTill,'an earlier gulp cannot outlast the covered interval')
    check(play('cough'),'airway clear')
    check(play('effort'),'new movement')
    r.manualSleep=true V.State(r)
    check(not r.clip and not r.lipTill and not play('effort'),'sleep excludes effort')
    check(play('puff1'),'the sleeping body can still expel air')
    r.manualSleep=false r.manualPassive=true r.state='going' V.State(r)
    check(not play('hum') and not play('tired'),'no voluntary sound on a manual passive actor')
    check(play('sink1'),'passive compression')
    r.manualPassive=false r.terminal=true r.state='dead' V.State(r)
    check(not play('cough') and not play('air') and not play('last'),'no automatic vocal drive on a terminal command')
    check(play('slump1'),'a terminal body can be compressed mechanically')
    r.terminal=false r.state='awake' V.State(r)
    check(not r.clip and not r.lipTill,'revival releases the displaced-air track')
    local measurements={}
    cl.mmdhl.native.LifeBreath=function() return 12,.8,0,.65,.6,.6 end
    cl.mmdhl.lifeVoices.Breathe=function(_,_,way,wind,hurt,depth,seconds,where,gain)
        measurements[#measurements+1]={wind=wind,gain=gain}
        return true
    end
    r.effort=.96
    local function nextStroke() clock=clock+1 V.Breaths() return measurements[#measurements] end
    local awake=nextStroke()
    r.restriction=.8
    local compressed=nextStroke()
    check(compressed.gain<awake.gain*.5 and compressed.gain>0,'real restriction softens the same cycle')
    r.stillChest=true V.State(r)
    nextStroke()
    check(#measurements==2,'a stopped chest cannot start another stroke')
    r.stillChest=false
    r.restriction=0 r.manualSleep=true r.state='asleep' V.State(r)
    local asleep=nextStroke()
    check(asleep and asleep.wind==0 and asleep.gain<awake.gain,'quiet sleep never sounds like swimming')
    check(math.abs(asleep.gain-.68)<.00001,'ordinary sleep keeps its quiet level')
    local last=asleep.gain
    for _,load in ipairs({1/3,2/3,.8,1}) do
        r.restriction=load
        local gain=nextStroke().gain
        check(gain>0 and gain<last,'sleeping breaths soften as chest restriction increases')
        if load==2/3 then
            -- Measured forward playback at 19.3 units, quietest variation,
            -- 0.74 stroke depth and the existing default listener settings.
            local level=.04*(31-19.3)/(31*.4)*(.6+.4*.74)*.86*gain
            check(level>=.016,'ordinary loaded breaths should survive mixer quantization')
        end
        last=gain
    end
    check(math.abs(last-.17)<.00001,'full restriction still fades a moving chest')
    r.restriction=0
    check(nextStroke().gain==asleep.gain,'a released load has no residual attenuation')
    local count=#measurements
    r.stillChest=true V.State(r) nextStroke()
    r.stillChest=false
    r.covered=true V.State(r) nextStroke()
    r.covered=false r.terminal=true V.State(r) nextStroke()
    check(#measurements==count,'no active breath on a stopped chest, under water or after terminal state')
elseif scenario=='breach' then
    local e,_,r=make(3)
    local wet=false
    cl.util.PointContents=function() return wet and cl.CONTENTS_WATER or 0 end
    for _,case in ipairs({'clear','fields_first','state_first','between','late','wet_again','changed','held','removed'}) do
        clock=clock+3
        V.Hush(r)
        r.state,r.covered,r.stillChest='under',true,true
        V.State(r)
        if case=='between' then r.state='awake' V.State(r) end
        local n=#clips
        check(not V.Play(r,'air',.72,3) and #clips==n,'early event waits for air '..case)
        if case=='fields_first' then r.covered=false V.State(r) end
        if case=='state_first' then r.state='awake' V.State(r) end
        if case=='changed' then r.instance=r.instance+1 end
        if case=='removed' then C.here[e]=nil end
        wet=case=='wet_again'
        clock=clock+(case=='late' and .35 or .1)
        r.state,r.covered,r.stillChest='awake',false,case=='held'
        V.State(r) V.State(r)
        local expected=case=='clear' or case=='fields_first' or case=='state_first' or case=='between'
        check(#clips==n+(expected and 1 or 0),'one fresh gasp on the current owner '..case)
        wet=false C.here[e]=r
    end
    r.state,r.covered,r.stillChest='under',true,true
    V.State(r)
    wet=true
    local n=#clips
    V.Play(r,'air',.72,3)
    wet=false
    r.state,r.covered,r.stillChest='awake',false,false
    V.State(r)
    check(#clips==n,'a cue observed with a submerged mouth cannot wait for a later breach')
elseif scenario=='reclaim' then
    local ent,_,r=make(1)
    local scripts,created={},0
    local original=cl.CreateSound
    cl.CHAN_VOICE2=7
    cl.sound={GetProperties=function(key) return scripts[key] end,Add=function(data)
        check(data.channel==7 and not scripts[data.name],'one registration on the secondary voice channel')
        scripts[data.name]=data
        created=created+1
    end}
    cl.CreateSound=function(actor,key)
        check(scripts[key] and scripts[key].sound:find('nlsounds/v2/',1,true)==1,'the approved file keeps a voice channel')
        return original(actor,scripts[key].sound)
    end
    check(V.Play(r,'hurt2',1,6,true),'checked playback')
    r.patch:Stop()
    V.Check(r)
    check(not r.clip and not r.patch and not r.lipTill and not cl.lips.env,'a stolen channel retires the mouth without a new sound')
    clock=clock+5
    local seconds=V.Play(r,'hurt2',1,5,true)
    local patch=r.patch
    function patch:FadeOut(d) self.faded=d self:Stop() end
    cl.options.pain_volume=0
    V.Check(r)
    check(patch.faded and patch.faded<.08 and not r.clip and r.lipTill,'mute fades the voice but retains deliberate lip timing')
    clock=clock+seconds+.01
    V.Check(r)
    check(not r.lipTill and not r.lipMoment and V.Budget()==0,'no expired reservation')
    cl.options.pain_volume=100
    clock=clock+2
    check(V.Play(r,'hurt1',1,3,true),'reacquire a slot')
    local later=r.clipTill
    clock=later+.001
    V.Check(r)
    check(not r.patch and not r.clip and V.Budget()==0,'the pitch-adjusted deadline releases the slot')
    local count=created
    check(V.Play(r,'hurt1',1,3) and r.patch and created==count,'the same take uses its checked channel again')
    V.Rest()
    check(not r.patch and not r.clip and V.Budget()==0,'shutdown clears all cues')
elseif scenario=='handover' then
    -- An NPC goes on in a body while it speaks. The sound stays with the NPC that began it, the body's record has the clip and
    -- the lips with the life (the fields life_client.lua carries over).
    local source=assert(io.open(folder..'/life_client.lua','rb')) local text=source:read('*a') source:close()
    local carried=loadstring('return '..assert(text:match('for _,k in ipairs%((%b{})%) do r%[k%]=old%[k%] end'),'the hand-over has moved'))()
    local mouth={}
    cl.mmdhl.native.LifeSpeak=function(instance,env) mouth[instance]=env or false return true end
    local breathes
    cl.mmdhl.native.LifeBreath=function(instance) breathes=instance return 12,1,0,1,1.3,1.8 end
    local index=100
    local function speaks(x)
        index=index+10
        local npc,_,r=make(index,'npc_citizen',x)
        check(V.Play(r,'hurt3',1,4) and r.patch and r.patch:IsPlaying() and r.lipTill>clock,'fixture: an NPC speaks')
        local body=actor(index+1,'prop_ragdoll',x)
        local b={ent=body,kind='driven',state='awake',instance=r.instance,moods={}}
        for _,k in ipairs(carried) do b[k]=r[k] end
        C.here[npc],C.here[body]=nil,b
        return npc,r,b,r.patch
    end
    local function others(n)
        local list={}
        for i=1,n do index=index+1 local _,_,r=make(index,'npc_citizen',200+i) V.Play(r,'hurt3',1,4) list[i]=r end
        return list
    end
    local function goesOn(b,patch,why) check(patch:IsPlaying() and b.clip and b.clipTill>clock and b.lipTill and mouth[b.instance],why) end
    local function ended(b,patch,why)
        check(not patch:IsPlaying(),why..': it is still heard')
        check(not b.clip and not b.clipTill,why..': the body waits for a clip that is over')
        check(not b.lipMoment and not b.lipTill and mouth[b.instance]==false,why..': its mouth goes on')
        for ent in pairs(C.here) do if C.here[ent]~=b then C.here[ent]=nil end end
        clock=clock+.3 breathes=nil V.Breaths()
        check(breathes==b.instance,why..': it does not breathe')
    end
    local function rest() V.Rest() for ent in pairs(C.here) do C.here[ent]=nil end clock=clock+20 end
    -- While it is heard it goes on, whoever else speaks and whatever the budget is set to beyond it.
    local npc,r,b,patch=speaks(10)
    others(2) V.Check(b) cl.set('voice_count',4)
    goesOn(b,patch,'a voice that goes on was cut')
    -- The NPC is removed. Another character speaks before the body's record is looked at again.
    npc.valid=false
    others(1)
    ended(b,patch,'the NPC is gone')
    rest() cl.set('voice_count',5)
    -- Fewer voices at once: the one of the body goes, whether the NPC's old record still counts as on or not.
    for _,on in ipairs({true,false}) do
        npc,r,b,patch=speaks(20)
        r.on=on or nil
        me.target=others(3)[1].ent
        cl.set('voice_count',1)
        ended(b,patch,'trimmed')
        me.target=nil rest() cl.set('voice_count',5)
    end
    -- A more urgent cry takes its channel.
    cl.set('voice_count',1)
    npc,r,b,patch=speaks(20)
    index=index+1 local target,_,urgent=make(index,'npc_citizen',30) me.target=target
    check(V.Play(urgent,'hurt3',1,0),'fixture: the cry of the one looked at')
    ended(b,patch,'preempted')
    me.target=nil rest() cl.set('voice_count',5)
elseif scenario=='solo_sleeper' then
    -- Alone with a half closed chest, a sleeper is chosen whenever the stroke it would play is over the mixer's floor.
    local _,_,r=make(11,'npc_citizen',12)
    r.state,r.manualSleep,r.restriction='asleep',true,.5
    local asked
    cl.mmdhl.native.LifeBreath=function(i) asked=i return 12,1,0,1,1.3,1.8 end
    local A=cl.mmdhl.lifeVoices.AIR
    local heard,silent=0,0
    for _,case in ipairs({{100,45},{44,45},{30,45},{24,45},{22,45},{18,45},{16,45},{15,45},{10,45},{100,19},{100,12},{100,10},{100,7},{100,6},{100,2},{0,45}}) do
        local idle,master=unpack(case)
        cl.options.breath_idle,cl.options.breath_sound=idle,master
        clock=clock+10 asked=nil
        local n=#clips
        V.Breaths()
        local loud=A.Loud(0,0,12,idle/100,1)*.68*(1-.75*.5^4)*master/A.DELIVERED
        local expected=loud>.004
        check((asked==11)==expected and #clips==n+(expected and 1 or 0),
              ('idle %d, breath %d: %.4f at the ear, %s'):format(idle,master,loud,asked and 'chosen' or 'passed over'))
        if expected then heard=heard+1 else silent=silent+1 end
    end
    check(heard>=8 and silent>=4,'the cases do not reach both sides of the floor')
elseif scenario=='visible_body' then
    -- An NPC that waits hidden behind its body says a line. The client may not have that NPC any more, or another entity under
    -- its number: the body speaks with its own voice all the same. Only the game's line, where it is needed, asks for the NPC.
    local B=sv.mmdhl.bodySound
    local line='vo/npc/female01/pain05.wav'
    local index=40
    local function offered(change)
        index=index+2 clock=clock+10
        local npc,body=actor(index,'npc_citizen',40),actor(index+1,'prop_ragdoll',40)
        local r={ent=body,voice='sakura',on=true,state='awake',kind='driven',instance=index,moods={}}
        C.here[body]=r
        local d={Entity=npc,SoundName=line,SoundLevel=72,Pitch=103,Volume=.88}
        local row,prefix,width,value=B.MatchStock(d)
        check(B.Offer(d,body,row,prefix,width,value,'hurt2',7,.8,false),'fixture: no offer')
        change(npc,body)
        cl.lips=nil
        cl.receive(table.remove(wire,1))
        return r,clips[#clips],npc,body
    end
    local away={
        known=function() end,
        gone=function(npc) nodes[npc.index]=nil end,
        removed=function(npc) npc.valid=false end,
        replaced=function(npc) npc.born=991 end,
    }
    for _,how in ipairs({'known','gone','removed','replaced'}) do
        local before=#clips
        local r,clip,_,body=offered(away[how])
        check(#clips==before+1 and clip.ent==body and clip.path:find('/hurt2_',1,true),'the NPC is '..how..': the body lost its own voice')
        check(r.patch and r.patch:IsPlaying() and r.lipTill and r.lipTill>clock and cl.lips and cl.lips.env,'the NPC is '..how..': no lips')
        -- Where its voice cannot start, the game's line is replayed: from the NPC if that is still the same one.
        before=#clips
        cl.audioFailure=true
        local npc
        r,clip,npc=offered(away[how])
        cl.audioFailure=false
        check(#clips==before+1 and clip.path==line and clip.index==(how=='known' and npc.index or 0),'the NPC is '..how..': the wrong source for the line of the game')
    end
    -- Another entity has the body's own number: it does not get the voice.
    local r,clip,npc=offered(function(_,body) body.born=77 end)
    check(not r.clip and not r.lipTill and clip.path==line and clip.index==npc.index,'an entity under the number of the body spoke for it')
elseif scenario=='interruption' then
    local original,_,a=make(1)
    local contender,_,b=make(2)
    cl.options.voice_count=1
    me.target=contender
    local seconds=V.Play(a,'hum',.5,5)
    local keep,initial,lipTill=a.clip,cl.lips,a.lipTill
    check(seconds and keep and #clips==1,'start the original')
    cl.options.pain_volume=0
    V.Play(a,'hurt3',1,0)
    check(a.clip==keep and not original.stopped and a.lipTill==lipTill and cl.lips==initial,'a muted category cannot cut off another one')
    cl.options.pain_volume=100
    cl.audioFailure=true
    local value=V.Play(b,'hurt3',1,0,true)
    check(not value and a.clip==keep and not original.stopped,'failed replacement cannot steal the last channel')
    value=V.Play(a,'hurt3',1,0,true)
    check(not value and a.clip==keep and not original.stopped and cl.lips==initial,'failure on the same actor preserves the playing cue')
    cl.audioFailure=false
    value=V.Play(b,'hurt3',1,0,true)
    check(value and b.patch and b.patch:IsPlaying() and not a.clip and original.stopped==keep,'preempt only after success')
    local patch=b.patch
    b.state='going'
    V.State(b)
    check(not b.patch and not patch:IsPlaying() and not b.lipTill,'handoff stops the active patch and its lips')
    V.Rest()
    check(not a.clip and not b.clip,'cleanup')
else
    error('unknown scenario: '..tostring(scenario))
end
assert(failures==0,failures..' of '..tests..' checks failed')
print('PASS '..scenario..' '..tests)
