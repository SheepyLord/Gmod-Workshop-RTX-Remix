-- Server-only choices on the existing Life actor. An NPC and its temporary
-- carrier always refer to the same mind. No timer or entity registry here.
local Life=mmdhl.life
local K,B,D=Life.model,Life.body,Life.drown
local R={} Life.rest=R
local max,min,floor=math.max,math.min,math.floor
local function finite(x,lo,hi)
 if type(x)=='number' and x==x and x>=lo and x<=hi then return x end
end

function R.NPC(p)
 local ent=p.ent
 if ent:IsNPC() then return ent end
 local a=mmdhl.active
 if a and a.LinkedNPC then
  local npc=a.LinkedNPC(ent)
  if IsValid(npc) then return npc end
 end
 if p.kind=='body' and IsValid(p.npc) then return p.npc end
end

function R.Independent(p)
 local ent=p.ent
 if not (p.kind=='ragdoll' and IsValid(ent) and ent:IsRagdoll()) or R.NPC(p) then return false end
 if ent.MMDHLStandsIn or ent.MMDHLCorpse or ent:GetNW2Int('MMDHLFormerGeneration',0)>0 then return false end
 if ent.GetNW2String and ent:GetNW2String('MMDHLActiveKind','')=='npc' then return false end
 return not mmdhl.CharacterKind or mmdhl.CharacterKind(ent)=='ragdoll'
end

-- Eight low bits describe the accepted choice. The remaining 23 bits change
-- with the binding or choice, including a trip away from the very same entity.
local function code(p)
 local m=p.m
 local choice=p.rest=='lifeless' and 0 or K.STATE[m.state]
 if m.manualSleep then choice=choice+8 end
 if m.manualPassive then choice=choice+16 end
 if m.terminal then choice=choice+32 end
 if p.kind=='npc' or p.kind=='body' then choice=choice+64 end
 if m.plan and m.state~='dead' then choice=choice+128 end
 return choice
end
function R.Publish(p)
 local v=code(p)
 if p.selection and p.selection%256==v and p.selectedAt==p.generation
    and p.selectedRole==p.kind and p.selectedDrive==p.driven and p.selectedNPC==p.npc then return end
 Life.choiceNumber=(Life.choiceNumber or 0)%Life.EPISODES+1
 p.selection=Life.choiceNumber*256+v
 p.selectedAt,p.selectedRole,p.selectedDrive,p.selectedNPC=p.generation,p.kind,p.driven,p.npc
 p.ent:SetNW2Int(Life.CHOICE,p.selection)
end
-- Removal is deferred until the end of the frame. The old binding may
-- still own its accepted injury, but it cannot take a new grip or choice.
function R.Selectable(ent)
 return IsValid(ent) and not (ent.IsMarkedForDeletion and ent:IsMarkedForDeletion())
end
function R.Current(p,token)
 local ent=p.ent
 if not (R.Selectable(ent) and Life.cast[ent]==p and Life.Serves(p.kind)) then return false end
 if token and (token~=p.selection or token%256~=code(p)) then return false end
 if p.generation and ent:GetNW2Int('MMDHLGeneration',p.generation)~=p.generation then return false end
 local asset=ent.MMDHLLocalAsset or ent.GetNW2String and ent:GetNW2String('MMDHLAsset','')
 if asset and asset~='' and asset~=p.asset then return false end
 if ent:GetNW2Bool('MMDHLActiveDriven',p.driven==true)~=(p.driven==true) then return false end
 if p.kind=='body' then
  -- A carrier's own generation can survive a change of its source.
  -- A detached controller cannot fall back to the last registered NPC.
  local npc,active=p.npc,mmdhl.active
  if not R.Selectable(npc) or active and active.LinkedNPC and active.LinkedNPC(ent)~=npc then return false end
  local source=ent:GetNW2Int('MMDHLFormerGeneration',0)
  if source>0 and npc:GetNW2Int('MMDHLGeneration',0)~=source then return false end
 end
 if mmdhl.CharacterKind then
  local kind,of,hidden=mmdhl.CharacterKind(ent)
  if kind~=p.kind or hidden or kind=='body' and of~=p.npc then return false end
 end
 return true
end

-- Use the same owner checks on both ends. A CPPI or gamemode veto on either
-- side of the handoff wins even if the other side accepts this property.
local function permitted(ply,ent,property)
 if mmdhl.OwnsEntity and not mmdhl.OwnsEntity(ply,ent) then return false end
 if mmdhl.CanEdit then
  if not mmdhl.CanEdit(ply,ent,property) then return false end
 elseif gamemode.Call('CanProperty',ply,property,ent)==false then return false end
 return not ent.CPPICanTool or ent:CPPICanTool(ply,property)~=false
end
function R.MayChange(p,ply)
 local ent,npc,token=p.ent,R.NPC(p),p.selection
 if p.dancing or ent:IsPlayer() or ent:EntIndex()<=0 or ent:GetNW2Bool('MMDVMDNPCDancing',false)
   or ent:GetNW2Bool('MMDHLPhysicsTestCopy',false) or ent:GetNW2Bool('MMDHLPhysicsModelPreview',false) then return false end
 if properties and properties.CanBeTargeted and not properties.CanBeTargeted(ent,ply) then return false end
 if not permitted(ply,ent,'mmdhl_life') then return false end
 if (npc or p.driven) and not permitted(ply,ent,'mmdhl_active') then return false end
 if npc and npc~=ent and (not permitted(ply,npc,'mmdhl_life') or not permitted(ply,npc,'mmdhl_active')) then return false end
 -- A permission callback can remove or replace either half of the pair.
 return p.ent==ent and R.Current(p,token) and R.NPC(p)==npc
end

-- Copies carry scalar reserves and remaining simulation time. The duplicator
-- can supply arbitrary data. Never copy a callback, helper, entity, absolute
-- clock, gesture, transient posture, controller, token or damage object.
local reserves={'tired','vigour','sore','wound','felt','ache','effort','air'}
function R.Snapshot(p,now,internal)
 -- A real copy can be requested before this tick's damage callback.
 -- Internal saves also happen inside damage resolution.
 if not internal and R.ResolveDamage then R.ResolveDamage(p,now) end
 local m=p.m
 local d={version=2,seed=m.seed,asset=p.asset,temper=p.ownTemper,voice=p.ownVoice,rest=p.rest,
  manualSleep=m.manualSleep,manualPassive=m.manualPassive,terminal=m.terminal,
  processed=p.processed,headRng=m.headRng,headHits=m.headHits,woundFor=m.woundFor}
 if m.harm then d.harm=m.harm*math.exp(-max(0,now-(m.harmAt or now))/K.HARM_FADES) end
 if m.faint and m.state=='out' then d.faint=K.Clamp(m.outTill-now,0,60) end
 for _,k in ipairs(reserves) do d[k]=m[k] end
 if D.Save then d.water=D.Save(m,now) end
 return d
end
function R.Restore(p,now)
 local m,d=p.m,p.want.saved
 if not d or d.asset~=p.asset then return end
 for _,k in ipairs(reserves) do m[k]=finite(d[k],0,1) or m[k] end
 m.woundFor=finite(d.woundFor,1,120) or m.woundFor
 m.discomfort=m.ache
 m.harm,m.harmAt=finite(d.harm,0,1e8),now
 p.processed=finite(d.processed,0,1e8)
 m.headRng=d.headRng and finite(d.headRng,1,2147483646) and floor(d.headRng) or nil
 m.headHits=d.headHits and finite(d.headHits,0,2147483646) and floor(d.headHits) or nil
 if p.kind=='ragdoll' and m.state=='dead' then
  m.terminal=d.terminal==true or nil
  return
 end
 if p.rest=='lifeless' then return end
 m.manualSleep=d.manualSleep==true and d.rest=='asleep' or nil
 if D.Restore and istable(d.water) then D.Restore(m,d.water,now) end
 local faint=finite(d.faint,0,60)
 if d.rest=='passive' and d.manualPassive==true then
  m.manualPassive,m.passive,m.water=true,true,nil
  m.awake,m.fading=0,.7 p.rest='passive'
  K.SetState(m,now,'going')
 elseif m.manualSleep or faint then
  m.awake=0 p.rest=m.manualSleep and 'asleep' or 'awake'
  if faint then
   K.SetState(m,now,'out') m.outTill=now+faint
   m.faint={settled=true,at=now-1,span=1,awake=0,interest=0}
  else K.SetState(m,now,'asleep') m.drowsy=1 end
 -- Somebody who had drowned is unconscious as well (D.Restore), and lies in her carrier until she comes round.
 elseif m.water and m.water.gone then m.awake=0
 else return end
 K.Drop(m) K.LookAway(m,now,0)
 if p.kind=='npc' or p.kind=='body' or p.driven then p.restoreCarrier=true end
end
function R.Hold(p,action)
 local a=mmdhl.active
 if p.kind=='npc' or p.kind=='body' or p.driven then
  if not (a and a.HoldLife and a.HoldLife(p.ent,action)) then return false end
  p.carrierHold=action~='kill' or nil
 end
 return true
end
function R.Resume(p)
 local a=mmdhl.active
 p.resumeCarrier=a and a.ResumeLife and not a.ResumeLife(p.ent) or nil
 p.carrierHold=nil
 p.restoreCarrier=nil
end

-- Stop only the superseded plan. Physical holds, the health ledger and the
-- airway belong to the character through a change of rest or controller.
local function interrupt(p,now,action,trigger)
 local m=p.m
 if R.Cancel then R.Cancel(p,trigger) end
 -- Passive ends what she still wants to do, never the clock of a fatal injury.
 if action~='passive' then m.plan,m.dieAt=nil,nil end
 m.faint,m.outTill,m.puff,m.ongoingAt,m.ongoing,m.ongoingN=nil,nil,nil,nil,nil,nil
 m.spokeAt,m.spokeTill,m.spokeRank,m.spokeMoment=-100,-100,-1,nil
 m.fading,m.passive,m.manualPassive=0,nil,nil
 m.soundAgain,m.moveAgain=nil,nil
 K.Drop(m)
 if action~='faint' then K.LookAway(m,now,0) end
 p.neckOn,p.lifts,p.try,p.bout,p.reflexAt=nil,nil,nil,nil,nil
 p.directUntil,p.place,p.over,p.waitingTill=nil,nil,nil,nil
 if p.b.head then p.b.head[4]=0 end
 if Life.swimmers then Life.swimmers[p]=nil end
 if action=='kill' or action=='lifeless' then B.Rest(p.b)
 elseif B.ReleasePose and (action=='faint' or action=='sleep' or action=='passive') then
  B.ReleasePose(p.b,now,m,B.ResolvedPose and B.ResolvedPose(p.ent) or nil,.4,action)
 else
  if action=='wake' then B.Expire(p.b,now,m,true) end
  B.ReleaseIntent(p.b,now)
 end
 p.episode,p.cause=(p.episode or 0)+1,trigger or action
 p.nextAt,p.nextStep,p.sentWho=0,0,nil
end

-- Whoever is dying lets go now, by choice as by the damage threshold: no more acts of her own, the same end.
function R.LetGo(plan,now)
 plan.stage,plan.t2,plan.t3='lets',min(plan.t2,now),min(plan.t3,now)
 plan.nerve,plan.stiffAt,plan.release,plan.twitch,plan.awake=nil,nil,nil,0,0
end

function R.Change(p,action,now,trigger)
 if not R.Current(p) or p.dancing then return false end
 if not R.SettleChoice(p,now,trigger=='head') then return false end
 local m,ent=p.m,p.ent
 local npc=R.NPC(p)
 local independent=R.Independent(p)
 if not independent and not (npc and npc:Health()>0 and (p.kind=='body' or p.kind=='npc')) then return false end
 if action=='kill' then
  if not independent or p.rest=='lifeless' or m.state=='dead' or not R.Hold(p,'kill') then return false end
  interrupt(p,now,action)
  m.terminal,m.awake,m.held,m.water,m.underFor=true,0,0,nil,0
  K.SetState(m,now,'dead') p.rest='dead'
 elseif action=='wake' then
  if p.rest=='lifeless' or m.plan or m.state=='dead' or m.water and m.water.gone then return false end
  if not (m.manualSleep or m.passive or m.state=='asleep' or m.state=='out') then return false end
  interrupt(p,now,action)
  m.manualSleep=nil p.rest='awake'
  if m.state=='going' then K.SetState(m,now,'out') end
  local act=K.Happen(m,now,'wake',.5)
  if act then act.v=nil act.tag='wake' K.Do(m,now,act) end
  R.Resume(p)
 elseif action=='sleep' or action=='faint' or action=='passive' then
  if m.state=='dead' or p.rest=='lifeless' or m.plan and action~='passive' then return false end
  if action=='sleep' and m.manualSleep and m.state=='asleep' or action=='passive' and (m.manualPassive or m.plan and m.passive) then return false end
  if action=='faint' and (m.passive or m.state=='out' or m.state=='going' or m.state=='dying') then return false end
  if not R.Hold(p,trigger or action) then return false end
  interrupt(p,now,action,trigger)
  if action=='sleep' then
   m.manualSleep,m.drowsy=true,1 p.rest='asleep'
   K.SetState(m,now,'asleep')
  elseif action=='passive' then
   m.manualSleep,m.passive=nil,true
   if m.plan then R.LetGo(m.plan,now) else m.manualPassive,p.rest=true,'passive' end
   -- Cancel the old rescue clock. The air, displaced volume and swim
   -- reserve are still this actor's when active movement is restored.
   m.water,m.held,m.underFor=nil,0,0
   if p.drowns then p.drowns=nil Life.Told('MMDHLDrown',ent,nil,0) end
   m.awake,m.fading=0,.7
   K.SetState(m,now,'going')
  else
   K.Happen(m,now,'faint',.7)
  end
 else return false end
 if action~='wake' and action~='faint' then K.Do(m,now,{tag='passive',hands={'limp','limp'}}) end
 if action~='wake' then p.resumeCarrier=nil end
 R.Publish(p) Life.Store(p)
 if action=='faint' or action=='wake' then Life.Told('MMDHLLifeFeeling',ent,action,action=='wake' and .5 or .7) end
 if Life.Trace then Life.Trace(ent,'state',action,'accepted','episode',p.episode,'linked',npc~=nil,'damage',m.harm or 0) end
 return true
end

-- Eligibility and the single roll belong to the accepted damage callback,
-- after the original game or Life has decided whether this is a fatal hit.
function R.HeadAmount(p,amount)
 if not (isnumber(amount) and amount>0 and amount<math.huge) then return false end
 local a=mmdhl.active
 return p.kind~='npc' or not (a and a.Setting) or amount>=a.Setting('min_damage',0)
end
function Life.HeadFaint(p,now,amount)
 if not p or not R.Current(p) or p.still or p.dancing or p.rest=='lifeless' then return false end
 if not R.HeadAmount(p,amount) then return false end
 local m=p.m
 if m.state~='awake' or m.plan or m.terminal or m.manualSleep or m.passive then return false end
 local npc=R.NPC(p)
 if npc and npc:Health()<=0 or not npc and not R.Independent(p) then return false end
 local active=mmdhl.active
 if npc and (not active or not active.HoldLife or active.active==false or active.Setting and active.Setting('npcs',2)~=2) then return false end
 local percent=Life.Number('head_faint')
 local yes,roll=K.HeadRoll(m,percent)
 local accepted=yes and R.Change(p,'faint',now,'head')
 if Life.Trace then Life.Trace(p.ent,'state','head',accepted and 'fainted' or yes and 'blocked' or 'remained',
  'hits',m.headHits,'roll',roll,'chance',percent,'seed',m.seed) end
 return accepted
end
