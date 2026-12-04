-- The Dynamic Active Ragdoll beside Enhanced Entity Animation and Expression Response (EEER, Workshop 3667904171), on
-- a server that has it (ADR 0325). The server's, and only while the switch is on: active.lua includes this file,
-- keeps its wrappers in place and takes them away when the switch goes off. Where EEER is not, nothing here does
-- anything.
--
-- EEER gives living NPCs, and the ragdolls the game makes of them, faces, eyes, fingers and motion of their own. Two
-- of its ways meet this feature's:
--  * a character the engine moves waits hidden, and EEER's faces for its hits went to the NPC nobody sees: active.lua
--    puts what changes on the NPC's face on its body (its face function, for every add-on that gives faces);
--  * a corpse the engine moves as it dies is told to add-ons (active.lua's died runs CreateEntityRagdoll), so EEER
--    takes it for its own, and its death motion, its stiffness, its twitches, its masses and damping, its velocity
--    clamp and its collision filter acted on the body in every physics step the engine moved it. While the engine has
--    a body, EEER's support for it waits: the functions that start that support are wrapped here and do nothing for
--    such a body, and EEER's own check every half second gives the body its support once the engine has let it go
--    (its faces, grips, twitches and the rest, as on any corpse of its). Its death motion and stiffness are never
--    started for such a body (E.Dying): the engine's dying was that.
-- EEER's code is not changed: its functions are global, and its own code calls them by those names.
local M=mmdhl.active if not (M and SERVER) then return end
local E=M.EEER or {} M.EEER=E

-- EEER's functions that start its support for a ragdoll, its body the first argument; the hook of its velocity
-- clamp; the table and function of its wound grab (a pull on a corpse's hands at each hit).
E.FUNCTIONS={'RPE_RegisterSpawnedRagdollSupport','RPE_ApplyRagdollPhysTable','RPE_StartDeathStiffController','RPE_RegisterRagdollCollisionFilter'}
E.CLAMP_EVENT,E.CLAMP_NAME='CreateEntityRagdoll','RPE_VelClamp_Register'
local held={} -- what is wrapped: name -> {EEER's own, the wrapper}

function E.Present() return isfunction(RPE_RegisterSpawnedRagdollSupport) and isfunction(RPE_ConfirmRagdollOrigin) end
local written=setmetatable({},{__mode='k'})
function E.Written(ent) return written[ent] end
-- EEER leases a waiting NPC's face for its expression and exposes its ragdoll reaction separately.
function E.FaceBusy(ent)
 if not IsValid(ent) then return false end
 local living=RPE_LIVING_FACE
 if living and living.leases and living.leases[ent] then return true end
 local rag=RPE_PASSIVE_REACTION and RPE_PASSIVE_REACTION.states
 return rag and rag[ent] and rag[ent].face~=nil or false
end
local function engineHas(rag) return IsValid(rag) and M.EngineHas~=nil and M.EngineHas(rag) end

-- Wraps what is not wrapped yet (EEER may load after the switch goes on, and may define its functions again on a
-- reload). Returns whether EEER is there.
function E.Wrap()
 if not E.Present() then return false end
 for _,name in ipairs(E.FUNCTIONS) do
  local f=_G[name]
  if isfunction(f) and not (held[name] and held[name][2]==f) then
   local w=function(rag,...) if engineHas(rag) then return false end return f(rag,...) end
   held[name]={f,w} _G[name]=w
  end
 end
 -- EEER normally writes both the eye target and the eye bones in this function. For a
 -- living active body, pass its world aim to the same smoothed writer as the gun and look.
 local tracking=apply_eye_tracking
 if isfunction(tracking) and not (held.apply_eye_tracking and held.apply_eye_tracking[2]==tracking) then
  local where=debug.getinfo(tracking,'S')
  if where and (where.short_src or ''):find('ragdoll_pain_expression_transition_sv.lua',1,true) then
   local function gaze(ent,cache,state,now)
    local st=M.Driven and M.Driven()[ent]
    local c=M.Characters and M.Characters()[ent]
    local living=c and not M.Waiting(ent) and ent:Health()>0
    if (not st and not living) or (st and (st.dead or st.kind=='corpse')) or M.Setting('face',1)==0 or M.Setting('eyes',1)==0 then
     if c and c.eyeControl then M.Face.ReleaseEyes(c.eyeControl) c.eyeControl=nil end
     return tracking(ent,cache,state,now)
    end
    local at=state.overrideLookPos and now<(state.overrideLookUntil or 0) and state.overrideLookPos
    if not at and IsValid(state.target) then at=state.target:EyePos() end
    if state.overrideControlActive then
     local id=ent:LookupAttachment('eyes')
     local att=id and id>0 and ent:GetAttachment(id)
     if att then
      local yaw=math.rad(20*math.Clamp(state.overrideControlL or 0,-1,1))
      local up=math.rad(15*math.Clamp(state.overrideControlU or 0,-1,1))
      at=LocalToWorld(Vector(128,128*math.tan(yaw),128*math.tan(up)/math.cos(yaw)),angle_zero,att.Pos,att.Ang)
     end
    end
    if living then
     -- The visible NPC and its stand-in share the same travel and speed limits. EEER still
     -- chooses who to look at. Its direct bone offsets can put a flat PMX iris behind the sclera.
     local eyes=c.eyeControl or {ent=ent,livingEyes=true,eeerOffset=isvector(state.eyeVec) and Vector(state.eyeVec) or nil}
     c.eyeControl=eyes eyes.updated=now eyes.externalAt=now
     local origin=ent:EyePos() local range=M.Setting('eye_range',900)
     if not isvector(at) or range<=0 or at:DistToSqr(origin)>range*range then at=nil end
     M.Face.Eyes(eyes,now,M.Face.ExternalTarget(eyes,now,at,origin))
    else st.eeerGaze=at or nil st.eeerGazeAt=now end
   end
   held.apply_eye_tracking={tracking,gaze} apply_eye_tracking=gaze
  end
 end
 -- Remember custom flex names that EEER actually writes. A carrier may expose clothing
 -- controls beside its facial flexes; copying all its weights onto the body changes its outfit.
 local setter=RPE_SetExpressionFlex
 if isfunction(setter) and not (held.RPE_SetExpressionFlex and held.RPE_SetExpressionFlex[2]==setter) then
  local function note(ent,index,value,...)
   local result=setter(ent,index,value,...)
   if IsValid(ent) and (engineHas(ent) or (M.Characters and M.Characters()[ent])) then
    written[ent]=written[ent] or {}
    local actual=ent.GetFlexWeight and ent:GetFlexWeight(index) or value or 0
    written[ent][index]=math.abs(actual)>.04 and CurTime() or nil
   end
   return result
  end
  held.RPE_SetExpressionFlex={setter,note} RPE_SetExpressionFlex=note
 end
 local grab=istable(RPE_WOUND_GRAB) and RPE_WOUND_GRAB.trigger
 if isfunction(grab) and not (held.grab and held.grab[2]==grab) then
  local w=function(rag,...) if engineHas(rag) then return end return grab(rag,...) end
  held.grab={grab,w} RPE_WOUND_GRAB.trigger=w
 end
 local hooks=hook.GetTable()[E.CLAMP_EVENT]
 local clamp=hooks and hooks[E.CLAMP_NAME]
 if isfunction(clamp) and not (held.clamp and held.clamp[2]==clamp) then
  local w=function(ent,rag,...) if engineHas(rag) then return end return clamp(ent,rag,...) end
  held.clamp={clamp,w} hook.Add(E.CLAMP_EVENT,E.CLAMP_NAME,w)
 end
 return true
end
-- EEER's own functions back, where they are still the wrappers.
function E.Unwrap()
 written=setmetatable({},{__mode='k'})
 for name,pair in pairs(held) do
  if name=='clamp' then
   local hooks=hook.GetTable()[E.CLAMP_EVENT]
   if hooks and hooks[E.CLAMP_NAME]==pair[2] then hook.Add(E.CLAMP_EVENT,E.CLAMP_NAME,pair[1]) end
  elseif name=='grab' then
   if istable(RPE_WOUND_GRAB) and RPE_WOUND_GRAB.trigger==pair[2] then RPE_WOUND_GRAB.trigger=pair[1] end
  elseif _G[name]==pair[2] then _G[name]=pair[1] end
  held[name]=nil
 end
end
function E.Wrapped() local n=0 for _ in pairs(held) do n=n+1 end return n end
-- A corpse the engine moves as it dies, before add-ons are told of it: EEER's own marks that its death motion, its
-- activity's continuation and its stiffness are done.
function E.Dying(rag)
 if not (E.Present() and IsValid(rag)) then return end
 rag.RPE_ActivityContinuationConsidered=true rag.RPE_DeathMotionConsidered=true rag.RPE_DeathStiffStarted=true
end
return E
