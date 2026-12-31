-- Opt-in event diagnostics. No polling, network receiver, file writes or per-actor
-- state while disabled. The ring holds scalar values only, never entity references.
local Life=mmdhl.life
local realm=SERVER and 'server' or 'client'
local command=SERVER and 'mmdhl_life_trace_sv' or 'mmdhl_life_trace'
local limit=384
local recording
Life.Trace=nil

local function scalar(v)
 local t=type(v)
 if t=='boolean' then return v end
 if t=='number' and v==v and v~=math.huge and v~=-math.huge then return v end
 if t=='string' then
  if v:find('^nlsounds/[%w%._/-]+$') and not v:find('..',1,true) then return v:sub(1,100) end
  if #v<=64 and v:find('^[%w%._%-]+$') then return v end
  return '[omitted]'
 end
end
local function state(ent)
 local p=SERVER and Life.cast and Life.cast[ent] or CLIENT and Life.here and Life.here[ent]
 local owned=Life.Owns(ent)
 if not p then return owned and 'pending' or 'other',nil end
 local locked=p.locked or p.posedFace or p.face or p.posed or p.kind=='posed'
 local dance=p.dancing or p.kind=='dance'
 local who=not owned and 'other' or dance and 'animation' or locked and 'manual' or 'life'
 return who,p.m and p.m.state or p.state or p.kind,p
end
local function record(ent,domain,request,result,...)
 local t=recording
 if not t then return end
 local id=IsValid(ent) and ent.EntIndex and ent:EntIndex() or nil
 if t.filter and id~=t.filter then return end
 local who,phase
 if id then who,phase=state(ent) end
 domain=scalar(domain) or 'life'
 request=scalar(request) or 'event'
 result=scalar(result) or 'unknown'
 local key=domain..'.'..request..'.'..result
 if not t.counts[key] and t.keys>=limit then key='other' end
 if not t.counts[key] then t.keys=t.keys+1 end
 t.counts[key]=(t.counts[key] or 0)+1
 t.total=t.total+1
 local item={time=CurTime(),serial=t.total,id=id,owner=who,state=phase,domain=domain,request=request,result=result}
 local fields={}
 for i=1,math.min(select('#',...)-1,31),2 do
  local k=select(i,...)
  if type(k)=='string' and k:find('^%w[%w_]*$') and #k<=40 then fields[k]=scalar(select(i+1,...)) end
 end
 if next(fields) then item.fields=fields end
 t.buffer[(t.total-1)%limit+1]=item
end
local function values(items,names)
 local out={}
 if items then for _,k in ipairs(names) do out[k]=scalar(items[k]) end end
 return out
end
local function snapshot(ent)
 local who,phase,p=state(ent)
 local s={id=ent:EntIndex(),owner=who,state=phase,stage=Life.Stage(ent),life=Life.Owns(ent)}
 if not p then return s end
 s.control=values(p,{'kind','on','locked','posed','posedFace','posedEyes','eyes','dancing','driven','frozen','rest',
  'still','over','place','lastNear','nextStep','nextAt','failed','voice','voiceAt','clip','clipTill','lipMoment','lipTill','grips','hitAt'})
 if SERVER then
  s.body=values(p.b,{'on','next','at','untilAt'})
  local m=p.m
  s.mind=values(m,{'seed','temper','stateAt','awake','vigour','fear','pain','effort','sore','wound','hostile','composure',
   'passive','harm','nextIdle','criedAt','burnCry','burns','lookAgain',
   'manualSleep','manualPassive','terminal','outTill','discomfort','ache','tired','hitBone','headHits'})
  s.binding=values(p,{'generation','episode','selection','processed','cause'})
  s.look=values(m and m.look,{'kind','interest','since','untill','strong'})
  s.plan=values(m and m.plan,{'stage','quiet','quietStrength','t2','t3','t4','sayAt','stillAt'})
  s.nearby=Life.Company and p.near and Life.Company[p.near] or 0
  s.held=Life.Held and Life.Held(ent) or false
  s.sleeping=not Life.going or p.still==true or p.nextAt and p.nextAt>CurTime()+Life.EASY or false
  if ent:IsRagdoll() and ent.GetPhysicsObjectCount then
   local live,asleep,pinned=0,0,0
   for i=0,ent:GetPhysicsObjectCount()-1 do
    local b=ent:GetPhysicsObjectNum(i)
    if IsValid(b) then
     live=live+1
     if b:IsAsleep() then asleep=asleep+1 end
     if not b:IsMotionEnabled() then pinned=pinned+1 end
    end
   end
   s.physical={bodies=live,asleep=asleep,pinned=pinned}
  end
 else
  local native=mmdhl.native
  if not (p.on and p.instance) then s.status=p.failed and 'failed' or 'inactive'
  elseif not (native and native.LifeInfo) then s.status='no_native'
  else
   -- The optional second argument requests the native shape selection and reasons.
   local ok,info=pcall(native.LifeInfo,p.instance,true)
   if ok and type(info)=='table' then
    info.error=info.error and info.error~='' and 'native_error' or nil
    info.wet=nil
    s.native=info
   else s.status='native_error' end
  end
 end
 return s
end

function Life.TraceReport(id)
 local t=recording
 if not id and t then id=t.filter end
 local r={realm=realm,time=CurTime(),enabled=Life.Trace==record,active=Life.active==true,
  actors={},settings={},events={},counts={},total=t and t.total or 0}
 for key in pairs(Life.DEFAULTS) do
  local c=GetConVar(key)
  if c then r.settings[key]=tonumber(c:GetString()) end
 end
 local active=mmdhl.active
 for _,d in ipairs(active and active.SETTINGS or {}) do
  local c=GetConVar(d[1])
  if c then r.settings[d[1]]=tonumber(c:GetString()) end
 end
 if t then
  r.since=t.since
  for k,v in pairs(t.counts) do r.counts[k]=v end
  for n=math.max(1,t.total-limit+1),t.total do
   local e=t.buffer[(n-1)%limit+1]
   if not id or e.id==id then r.events[#r.events+1]=e end
  end
 end
 if id then
  local ent=Entity(id)
  if IsValid(ent) then r.actors[1]=snapshot(ent) else r.status='unavailable' end
 else
  for ent in pairs((SERVER and Life.cast or Life.here) or {}) do
   if IsValid(ent) then r.actors[#r.actors+1]=snapshot(ent) end
  end
  table.sort(r.actors,function(a,b) return a.id<b.id end)
 end
 return r
end
local function trace(ply,_,args)
 if SERVER and IsValid(ply) and not ply:IsListenServerHost() then return end
 local action=args[1] or 'show'
 local id=tonumber(args[2])
 if args[2] and (not id or id%1~=0 or math.abs(id)>8191) then
  print(command..' expects an entity index') return
 end
 if action=='on' then
  recording={buffer={},counts={},total=0,keys=0,since=CurTime(),filter=id}
  Life.Trace=record
 elseif action=='off' then
  Life.Trace=nil
 elseif action=='clear' then
  Life.Trace=nil recording=nil
 elseif action=='show' or action=='save' then
  local r=Life.TraceReport(id)
  if action=='show' then
   print('[Life] '..realm..' '..r.total..' events captured, '..#r.actors..' matching actors')
   print(util.TableToJSON(r.counts) or '{}')
   for _,actor in ipairs(r.actors) do print(util.TableToJSON(actor) or '{}') end
   for i=math.max(1,#r.events-7),#r.events do print(util.TableToJSON(r.events[i]) or '{}') end
  else
   local json=util.TableToJSON(r,true)
   if not json then print('[Life] could not serialize trace') return end
   file.CreateDir('mmd_hotloader')
   local name='mmd_hotloader/life_trace_'..realm..'.json'
   file.Write(name,json)
   print('[Life] '..(file.Read(name,'DATA')==json and 'saved ' or 'write failed ')..name)
  end
  return
 else
  print(command..' on [entity index] | off | show [index] | save [index] | clear') return
 end
 print('[Life] '..realm..' '..action..(id and ' '..id or ''))
end
concommand.Add(command,trace,nil,'Local Life event diagnostics. Use on, off, show, save or clear.')
