-- Active ragdolls in the game (ADR 0303, ADR 0305, ADR 0307): on by default since ADR 0578. The arithmetic is active_model.lua,
-- the body shapes are active_body.lua, the world a body is in is active_world.lua, a character's weapon and what its
-- hands do are active_weapon.lua (each client moves the fingers: active_hands.lua); this drives Model Hotloader
-- ragdolls and living NPCs with them, on the game's own server (single player, or the listen server's host).
--
-- One switch, the server's mmdhl_active_ragdoll (1 by default, replicated). While it is 0 nothing here runs: no hook
-- (but a client's one-off read of the value at its first entity), no timer, no net message, the engine's module
-- (nldelirium, the package's delirium-physics part) is not even loaded, and no ragdoll, NPC or bone is touched. On, two hooks
-- wait for the first character that can be hit; with it the module is loaded and the others are put in place (awake), and half
-- a minute after the last one has gone they are taken off again. For the characters spawned from then on:
--  * a living Model Hotloader NPC (a citizen, a Combine soldier) carries body shapes while it plays its own
--    animation and something moves near it (the nearest few to a player): props meet its limbs instead of its box. A shot, a blast, a blow, a
--    prop that hits or pushes it, a player who runs into it or the physics gun hand it to the engine: a ragdoll of
--    its carrier takes its place in its pose, the NPC itself waits hidden and frozen where the body is, and the
--    engine moves the body: it staggers, steps to keep its balance, is pulled about, falls and catches itself.
--    Steady on its feet again, its picture goes over to the pose its animation has and the NPC is put back; gone
--    down, it lies as the game's own ragdoll until it is helped back up; killed (hits on the body are the NPC's), the
--    body plays out its fall and is the game's ragdoll for good;
--  * a Model Hotloader ragdoll a player picks Stand up on (Character > Physics) stands up, keeps its balance
--    and reacts the same way until it is put down or killed.
-- The engine moves a body with its own physics, on a patch of ground sampled round the body with traces and between
-- boxes laid on the walls, the frozen props and the glass round it (active_world.lua). The ragdoll
-- that shows the body is placed where the engine has it each tick, with its motion and its collisions off, so
-- Source's joints and the Dynamic Ragdoll Collision Joint leave it alone while it is the engine's (one system at a
-- time per body). What the game's physics has to say comes through the body's shapes: 18 colliders that go where
-- the body goes, and whose every push by a prop, a player or another body is handed on to the engine.
-- Off again: every body is let go as it is, every waiting NPC put back, every shape removed, the hooks go and the
-- engine closes.
include('mmdhl/active_model.lua')
local M=mmdhl.active if not M then return end
local switch=CreateConVar('mmdhl_active_ragdoll','1',FCVAR_ARCHIVE+FCVAR_REPLICATED,'Active ragdolls (Delirium Physics), Model Hotloader characters: living NPCs stagger, keep their balance, fall and get up when hit, and a ragdoll can be brought to life (1 on, 0 off)',0,1)
M.active=false
-- The settings (active_ui.lua shows them): the server's, replicated, which its host changes.
-- {console variable, default, min, max, help}
M.SETTINGS={
 {'mmdhl_active_ragdoll_npcs','2',0,2,'Active ragdolls: which hits hand a living Model Hotloader NPC to the engine (0 none, 1 only the hit that kills it, 2 every hit)'},
 {'mmdhl_active_ragdoll_min_damage','0',0,200,'Active ragdolls: a hit that does less damage than this leaves a living NPC to its animation'},
 {'mmdhl_active_ragdoll_strength','100',10,300,'Active ragdolls: the muscles\' strength, percent'},
 {'mmdhl_active_ragdoll_force','100',0,300,'Active ragdolls: how hard hits push, percent'},
 {'mmdhl_active_ragdoll_knockdown','35',0,95,'Active ragdolls: a living NPC with less than this share of its health left goes down when hit, percent'},
 {'mmdhl_active_ragdoll_getup','2',0.5,30,'Active ragdolls: how long a living character lies still before it gets up, seconds'},
 {'mmdhl_active_ragdoll_max','6',1,16,'Active ragdolls: the most bodies the engine moves at once; a hit past it leaves the NPC to its animation'},
 {'mmdhl_active_ragdoll_corpse_time','30',0,600,'Active ragdolls: how long a killed NPC\'s body stays once it lies still, seconds, when the game keeps no corpses (0 keeps it)'},
 {'mmdhl_active_ragdoll_health','100',0,1000,'Active ragdolls: the health of a ragdoll brought to life (0: it cannot be killed)'},
 {'mmdhl_active_ragdoll_headshots','1',0,1,'Active ragdolls: 1 makes a shot to the head a kill'},
 {'mmdhl_active_ragdoll_step_limit','1',0,1,'Active ragdolls: 1 lets a push it cannot step out of in a few steps take a character down, as the engine\'s own game does; 0 keeps it stepping'},
 {'mmdhl_active_ragdoll_reactions','0',0,511,'Active ragdolls: the engine\'s extra reactions, added up (1 arms windmill, 2 curl up, 4 curl when shot at, 8 look at the hit, 16 ledges, 32 smart fall, 64 dodge, 128 walls, 256 arms out)'},
 {'mmdhl_active_ragdoll_debug','0',0,1,'Active ragdolls: 1 prints what each driven body does to the server\'s console'},
 {'mmdhl_active_ragdoll_shapes','8',0,32,'Active ragdolls: how many living characters, the nearest to a player, carry body shapes while nothing has touched them (0: none; they keep the game\'s box until they react)'},
 {'mmdhl_active_ragdoll_shape_range','1500',100,10000,'Active ragdolls: how far from a player a living character still carries body shapes, units'},
 {'mmdhl_active_ragdoll_touch','15',0,500,'Active ragdolls: how hard a prop must push a living character\'s body shapes to start a reaction, newton seconds (0: never)'},
 {'mmdhl_active_ragdoll_shove','250',0,2000,'Active ragdolls: how fast a player must run into a living character to shove it, units a second (0: never)'},
 {'mmdhl_active_ragdoll_impact','100',0,500,'Damage from falls and active body collisions, percent (0 disables this damage)'},
 {'mmdhl_active_ragdoll_physgun','1',0,1,'Active ragdolls: 1 has the physics gun pull a living character by the part aimed at; 0 leaves the gun as the game has it'},
 {'mmdhl_active_ragdoll_pull','100',10,500,'Active ragdolls: how hard the physics gun pulls, percent'},
 {'mmdhl_active_ragdoll_blend','0.35',0,2,'Active ragdolls: how long a character\'s picture takes from the engine\'s pose back to its animation when the two are a usual step apart, seconds; nearer poses take less, further ones more (0: at once)'},
 {'mmdhl_active_ragdoll_walls','1',0,1,'Active ragdolls: 1 has walls, pillars, doors and frozen props stop a body the engine moves; 0 leaves it the ground alone'},
 {'mmdhl_active_ragdoll_glass','100',0,500,'Active ragdolls: how hard a body the engine moves hits glass and other things that break, percent (0: it never breaks them)'},
 {'mmdhl_active_ragdoll_variety','1',0,1,'Active ragdolls: 1 varies the reactions with the weapon, the character and the moment; 0 answers every hit of a kind the same way'},
 {'mmdhl_active_ragdoll_near_miss','1',0,2,'Active ragdolls: shots that pass close by (0 nothing, 1 a character the engine moves flinches, 2 a living NPC a player shoots past is handed to the engine too)'},
 {'mmdhl_active_ragdoll_weapons','1',0,2,'Active ragdolls: the weapon of a character the engine moves (0 always kept in its hand, 1 a big one dropped at the first hit and a small one after a few, 2 always dropped)'},
 {'mmdhl_active_ragdoll_aim','1',0,2,'Active ragdolls: a staggering character that kept a gun one hand can point (0 only looks at who hit it, 1 points the gun there, 2 also fires it)'},
 {'mmdhl_active_ragdoll_fingers','1',0,1,'Active ragdolls: 1 moves the fingers of living characters and of bodies the engine moves (a grip on a weapon, spread to break a fall, limp when down)'},
 {'mmdhl_active_ragdoll_linger','5',0,60,'Active ragdolls: how long a character the engine moves stays in its hands after an ordinary hit before it is handed back to its animation, seconds; a harder hit and less health make it longer (0: as soon as it stands steady)'},
 {'mmdhl_active_ragdoll_wounded','20',0,95,'Active ragdolls: a character with less than this share of its health left that goes down stays down, wounded, percent (0: every character gets up again)'},
 {'mmdhl_active_ragdoll_limbs','1',0,1,'Active ragdolls: 1 has a hit in an arm or a leg weaken that limb for the rest of the character\'s life (an arm hangs, a leg gives way; with a leg too weak to carry it a character stays down); 0 leaves every limb its strength'},
 {'mmdhl_active_ragdoll_swim','1',0,1,'Active ragdolls: 1 has a character in deep water tread water and swim to where it can stand; 0 leaves it to float'},
 {'mmdhl_active_ragdoll_flinch','0',0,60,'Active ragdolls: 0 hands a living character to the engine at every hit that counts; above it, a hit for less than this share of its full health only makes it flinch on its own animation, percent (a burst of such hits, or a harder one, still hands it over)'},
 {'mmdhl_active_ragdoll_drive','1',0,1,'Active ragdolls: 1 has the game\'s own physics move a body the engine drives, so the map, props and the physics gun meet it as they meet any ragdoll; 0 places it where the engine has it, as before'},
 {'mmdhl_active_ragdoll_leg_self_collision','2',0,2,'Leg contacts use 0 for off, 1 for Source collision pairs, and 2 for the Delirium balance solver'},
 {'mmdhl_active_ragdoll_hostile','1',0,1,'Active ragdolls: 1 has a hostile character want the nearest player from the moment it is there until one of the two is dead (it remembers him, closes in, attacks, is soon up again); 0 leaves it to the game\'s own AI'},
 {'mmdhl_active_ragdoll_push','100',0,100,'Movement, view sway and slowdown from nearby hostile ground attacks, percent (0 disables these effects, damage unchanged)'},
 {'mmdhl_active_ragdoll_struggle','60',0,100,'How much a character struggles while the physics gun carries it, percent (0: it only hangs)'},
 {'mmdhl_active_ragdoll_fatigue_delay','3',0,60,'Seconds before a held limb or a suspended or pinned body starts to tire'},
 {'mmdhl_active_ragdoll_fatigue_time','5',0,60,'Seconds for loaded limbs to relax while grounded legs keep stepping (zero disables fatigue)'},
 {'mmdhl_active_ragdoll_face','1',0,1,'Add facial reactions to active ragdolls'},
 {'mmdhl_active_ragdoll_face_strength','100',0,100,'Overall facial reaction strength, percent'},
 {'mmdhl_active_ragdoll_attention_arc','110',30,165,'How far to either side a player can attract attention. A tracked player can move slightly beyond this angle.'},
 {'mmdhl_active_ragdoll_head_yaw','62',0,85,'Maximum head turn to either side.'},
 {'mmdhl_active_ragdoll_head_pitch','30',0,55,'Maximum head tilt up or down.'},
 {'mmdhl_active_ragdoll_look_speed','85',10,180,'Maximum head movement in degrees per second.'},
 {'mmdhl_active_ragdoll_body_follow','35',0,100,'How much of a large sideways or vertical look the upper body follows.'},
 {'mmdhl_active_ragdoll_ground_writhe','55',0,100,'Strength of small limb movements while down. Zero lets the body rest.'},
 {'mmdhl_active_ragdoll_idle','1',0,1,'Quiet expressions, breathing and attention to nearby players on living characters'},
 {'mmdhl_active_ragdoll_pain_time','28',0,45,'Typical duration of the softer pained expression after a bullet hit, seconds'},
 {'mmdhl_active_ragdoll_hit_hold','1.4',0,4,'Additional seconds to sustain the peak of a hit expression'},
 {'mmdhl_active_ragdoll_face_hit_style','0',0,4,'Hit expression (0 dynamic, 1 wince, 2 grit teeth, 3 gasp, 4 shout)'},
 {'mmdhl_active_ragdoll_face_pain','100',0,100,'Pain expression strength, percent'},
 {'mmdhl_active_ragdoll_face_strain','100',0,100,'Strain expression strength, percent'},
 {'mmdhl_active_ragdoll_face_fear','100',0,100,'Fear expression strength, percent'},
 {'mmdhl_active_ragdoll_face_effort','100',0,100,'Get-up effort expression strength, percent'},
 {'mmdhl_active_ragdoll_face_dying','100',0,100,'Dying expression strength, percent'},
 {'mmdhl_active_ragdoll_eyes','1',0,1,'Track eye targets during active ragdoll reactions'},
 {'mmdhl_active_ragdoll_eye_range','900',0,4000,'Maximum eye tracking distance in Source units'},
 {'mmdhl_active_ragdoll_eye_horizontal','0.6',0,2,'Side-to-side eye travel multiplier'},
 {'mmdhl_active_ragdoll_eye_vertical','0.6',0,2,'Up and down eye travel multiplier'},
 {'mmdhl_active_ragdoll_eye_moveback','0.06',-.25,1,'Eye bone retreat at full deflection, in Source units'},
 {'mmdhl_active_ragdoll_eye_speed','55',5,240,'Maximum gaze movement in degrees per second'},
 {'mmdhl_active_ragdoll_eye_hold','1.5',0,8,'Minimum seconds before switching between nearby players'},
 {'mmdhl_active_ragdoll_face_eeer','0',0,1,'Allow EEER facial animation between hits on managed characters'},
}
local settingVars={mmdhl_active_ragdoll=switch}
for _,d in ipairs(M.SETTINGS) do settingVars[d[1]]=CreateConVar(d[1],d[2],FCVAR_ARCHIVE+FCVAR_REPLICATED,d[5],d[3],d[4]) end
-- The game keeps every archived console variable's value (cfg/server.vdf), changed or not, so a new default never
-- reaches a server that ran the old one. Once per server (mmdhl_active_ragdoll_defaults, archived), a setting still
-- at an old default moves to the new one: the flinch's share 12 (ADR 0310) to 0 (ADR 0321). A value set after that
-- stays, and so does one that was never the default.
M.DEFAULTS_VERSION=5
M.OLD_DEFAULTS={
 {'mmdhl_active_ragdoll_flinch','12','0',1},
 {'mmdhl_active_ragdoll_face_eeer','1','0',2},
 {'mmdhl_active_ragdoll_pain_time','14','28',2},
 {'mmdhl_active_ragdoll_leg_self_collision','0','2',4},
 -- (On by default, ADR 0578: a 0 the game had only kept was never anybody's word.)
 {'mmdhl_active_ragdoll','0','1',5},
}
if SERVER then
 local version=CreateConVar('mmdhl_active_ragdoll_defaults','0',FCVAR_ARCHIVE,'Active ragdolls: the version of the defaults the settings were moved to (set by the game)',0,100)
 local previous=tonumber(version:GetString()) or 0
 if previous<M.DEFAULTS_VERSION then
  for _,d in ipairs(M.OLD_DEFAULTS) do
   local c=settingVars[d[1]]
   if previous<d[4] and c and tonumber(c:GetString())==tonumber(d[2]) then
    RunConsoleCommand(d[1],d[3])
    -- (Whoever had tried it and switched it off is told, once: nobody can tell that 0 from the old default. The host's client says it in the chat.)
    if d[1]=='mmdhl_active_ragdoll' then
     SetGlobal2Bool('MMDHLActiveMoved',true)
     print('[Model Hotloader active] Active ragdolls are on by default from now on. mmdhl_active_ragdoll 0 switches them off, and stays.')
    end
   end
  end
  -- Version two compared the literal "14" and still advanced its bookmark
  -- when the settings slider had archived the old default as "14.000000".
  if previous==2 and settingVars.mmdhl_active_ragdoll_pain_time:GetString()=='14.000000' then
   RunConsoleCommand('mmdhl_active_ragdoll_pain_time','28')
  end
  RunConsoleCommand('mmdhl_active_ragdoll_defaults',tostring(M.DEFAULTS_VERSION))
 end
end
local function setting(name,default) local c=settingVars['mmdhl_active_ragdoll_'..name] local v=c and tonumber(c:GetString()) return v or default end
M.Setting=setting

-- Whether a ragdoll may be driven at all: a Model Hotloader carrier's 18-body prop_ragdoll.
function M.Carrier(ent)
 -- (Remove leaves it valid until the next tick.)
 return IsValid(ent) and not (ent.IsMarkedForDeletion and ent:IsMarkedForDeletion())
  and ent:GetClass()=='prop_ragdoll' and mmdhl.IsMMD(ent)
  and (SERVER and ent:GetPhysicsObjectCount() or (mmdhl.CarrierBodyCount and mmdhl.CarrierBodyCount(ent) or ent:GetNW2Int('MMDHLNativeBodyCount',0)))==18
  and not ent:GetNW2Bool('MMDHLPhysicsTestCopy',false) and not ent:GetNW2Bool('MMDHLPhysicsModelPreview',false)
end
-- One character menu (life_ui.lua). The property IDs remain the transport for
-- the two controller operations. A Life request has its own receiver.
local function target(ent,ply)
 if not IsValid(ent) or ent:IsPlayer() or ent:EntIndex()<=0 or not mmdhl.IsMMD(ent)
  or ent:GetNW2Bool('MMDHLPhysicsTestCopy',false) or ent:GetNW2Bool('MMDHLPhysicsModelPreview',false)
  or ent:GetNW2Bool('MMDHLActiveTaken',false) or ent:GetNW2Bool('MMDHLNoDraw',false)
  or ent:GetNW2Bool('MMDVMDNPCDancing',false) then return end
 if properties.CanBeTargeted and not properties.CanBeTargeted(ent,ply) then return end
 local kind
 if mmdhl.CharacterKind then kind=mmdhl.CharacterKind(ent) elseif ent:IsRagdoll() then kind='ragdoll' end
 if kind=='npc' or kind=='body' or kind=='ragdoll' or kind=='corpse' then return kind end
end
M.MenuTarget=target
local function allowed(ent,ply,key)
 if SERVER and (not IsValid(ply) or mmdhl.OwnsEntity and not mmdhl.OwnsEntity(ply,ent)) then return false end
 if ent.CPPICanTool and ent:CPPICanTool(ply,key)==false then return false end
 if mmdhl.CanEdit then return mmdhl.CanEdit(ply,ent,key) end
 return gamemode.Call('CanProperty',ply,key,ent)~=false
end
M.MenuAllowed=allowed
function M.MenuRunning()
 if SERVER then return M.active end
 return GetGlobal2String('MMDHLActiveStatus','')=='on'
end
-- The controller admits entities spawned after activation. A creation ID
-- describes that lifetime even if the same entity changes its model.
M.MENU_EXISTING='MMDHLActiveExisting'
function M.BeforeActivation(ent)
 if SERVER then return M.Existing and M.Existing(ent) or false end
 local created=ent:GetNW2Int(M.MENU_EXISTING,-1)
 return created>=0 and created==ent:GetCreationID()
end
local function selection(ent)
 local life=mmdhl.life
 return life and life.active and life.Selection and life.Selection(ent) or nil
end
-- A server record can change before the next network publication. Compare the
-- live actor as well as the last selection, including its NPC if it has one.
local function accepted(ent,ply,s,independent)
 local life=mmdhl.life
 local p=life.cast and life.cast[ent]
 local rest=life.rest
 return p and rest and rest.Current(p,s.token) and life.MayAsk(ply,ent)
  and (not independent or rest.Independent(p)) and rest.MayChange(p,ply)
end
function M.ControllerOption(ent,ply)
 if not M.MenuRunning() then return nil,'off' end
 if target(ent,ply)~='ragdoll' or not M.Carrier(ent) then return nil,'rig' end
 if ent.MMDHLStandsIn or ent.MMDHLCorpse or ent:GetNW2Int('MMDHLFormerGeneration',0)>0
  or SERVER and M.LinkedNPC and IsValid(M.LinkedNPC(ent)) then return nil,'rig' end
 local role=ent:GetNW2String('MMDHLActiveKind','')
 local driven=ent:GetNW2Bool('MMDHLActiveDriven',false)
 if role~=(driven and 'dummy' or '') then return nil,'rig' end
 local s,life=selection(ent),mmdhl.life
 if s and s.npc or not s and life and life.Serves and life.Serves('ragdoll') then return nil,'wait' end
 if not allowed(ent,ply,'mmdhl_active') or s and (CLIENT and not allowed(ent,ply,'mmdhl_life')
  or SERVER and not accepted(ent,ply,s,true)) then return nil,'denied' end
 if driven then return 'rest' end
 if M.BeforeActivation(ent) then return nil,'existing' end
 if s and s.state~='awake' then return nil,'wake' end
 return 'wake'
end
local nextUse=setmetatable({},{__mode='k'})
local function ready(ply)
 if not IsValid(ply) or (nextUse[ply] or 0)>CurTime() then return false end
 nextUse[ply]=CurTime()+.25
 return true
end
function M.RegisterProperties()
 if M.propertiesRegistered or not properties then return end
 M.propertiesRegistered=true
 local L=mmdhl.L or function(k) return k end
 local function register(verb,label,icon,order)
  local id='mmdhl_active_'..verb
  local property={MenuLabel=label,Order=order,MenuIcon='icon16/'..icon..'.png'}
  function property:Filter(ent,ply)
   -- The fallback applies only when the character menu is absent.
   return not M.HasCharacterMenu and M.ControllerOption(ent,ply)==verb
  end
  function property:Action(ent)
   if M.HasCharacterMenu or not self:Filter(ent,LocalPlayer()) then return end
   local s=selection(ent)
   M.RequestController(ent,verb,ent:GetNW2Int('MMDHLGeneration',0),s and s.token or 0)
  end
  function property:Receive(bits,ply)
   -- GMod passes the length of the whole property message, including its name.
   -- The old entity-only message cannot identify a binding.
   if bits~=(#id+1)*8+MAX_EDICT_BITS+64 or not ready(ply) then return end
   local ent,generation,token=net.ReadEntity(),net.ReadUInt(32),net.ReadUInt(32)
   if generation==0 or not IsValid(ent) or generation~=ent:GetNW2Int('MMDHLGeneration',0)
    or M.ControllerOption(ent,ply)~=verb then return end
   local s=selection(ent)
   if token~=(s and s.token or 0) then return end
   if verb=='wake' then M.Wake(ent,ply) else M.Rest(ent) end
  end
  properties.Add(id,property)
  return property
 end
 local wake=register('wake',CLIENT and L'active.property.wake' or 'Bring to life','user_go',1451)
 local rest=register('rest',CLIENT and L'active.property.rest' or 'Put down','user_delete',1452)
 function M.RequestController(ent,verb,generation,token)
  if not CLIENT or (verb~='wake' and verb~='rest') or not IsValid(ent) or generation~=ent:GetNW2Int('MMDHLGeneration',0)
   or M.ControllerOption(ent,LocalPlayer())~=verb then return end
  local s=selection(ent)
  if token~=(s and s.token or 0) then return end
  local property=verb=='wake' and wake or rest
  property:MsgStart() net.WriteEntity(ent) net.WriteUInt(generation,32) net.WriteUInt(token,32) property:MsgEnd()
 end
end

-- Only requested by a developer opening Diagnostics. The reply contains a
-- short joint readout, never an arbitrary query or a command for the client.
M.MENU_REPORT='mmdhl_character_report'
if SERVER then
 util.AddNetworkString(M.MENU_REPORT)
 net.Receive(M.MENU_REPORT,function(bits,ply)
  if bits~=MAX_EDICT_BITS+80 or not ready(ply) or not (ply:IsListenServerHost() or ply:IsAdmin() or game.SinglePlayer()) then return end
  local ent,generation,token,serial=net.ReadEntity(),net.ReadUInt(32),net.ReadUInt(32),net.ReadUInt(16)
  if generation==0 or not target(ent,ply) or generation~=ent:GetNW2Int('MMDHLGeneration',0) then return end
  local s,life=selection(ent),mmdhl.life
  if not s or token==0 or token~=s.token or not accepted(ent,ply,s,false) then return end
  local report=life.StrainReport and life.StrainReport(ent)
  net.Start(M.MENU_REPORT) net.WriteUInt(serial,16)
  net.WriteString(type(report)=='string' and report:sub(1,220) or '') net.Send(ply)
 end)
end
-- The waiting NPC follows its body so that AI can still aim at it. Moving
-- that invisible actor can fire animation events in either realm, even with
-- Life's sound replacements off. Leave speech, injuries and impacts alone.
function M.HiddenStep(d)
 local e=d.Entity
 if not IsValid(e) or not e:IsNPC() or not e:GetNW2Bool('MMDHLActiveTaken',false) then return end
 local path=string.lower(d.SoundName or ''):gsub('\\','/')
 local event=string.lower(d.OriginalSoundName or '')
 if path:find('/footsteps/',1,true) or path:find('.footstep',1,true) or event:find('.footstep',1,true)
    or path:find('npc/combine_soldier/gear%d+%.wav$') then return false end
end
if SERVER then AddCSLuaFile('mmdhl/active_face.lua') end
if CLIENT then
 -- The client only shows: the right-click entries (registered when the switch first goes on) and the settings. And
 -- while this player pulls a character with the physics gun, the wheel is the pull's length (as it is for a prop the
 -- gun holds), not the next weapon.
 local lockedView,lastFree,localGrip
 local function clearView()
  lockedView=nil lastFree=nil localGrip=nil
 end
 local function lockGunView(cmd,view,complete)
  local ply=LocalPlayer()
  if not IsValid(ply) or not ply:GetNW2Bool('MMDHLActivePulling',false) then clearView() return false end
  local target=ply:GetNW2Entity('MMDHLActiveGripTarget')
  if target~=localGrip then clearView() localGrip=target end
  local held=cmd:KeyDown(IN_ATTACK) and cmd:KeyDown(IN_USE)
  -- InputMouseApply can run before the command contains its buttons. Only a
  -- completed command ends a lock. Remember the last freely rendered direction.
  if not held and (complete or not (lockedView or (ply:KeyDown(IN_ATTACK) and ply:KeyDown(IN_USE)))) then
   if complete then lockedView=nil lastFree=cmd.GetViewAngles and cmd:GetViewAngles() or ply:EyeAngles() end
   return false
  end
  if not lockedView then
   local a=view or (ply:GetNW2Bool('MMDHLActiveRotating',false) and ply:GetNW2Angle('MMDHLActiveGripView')) or lastFree or ply:EyeAngles()
   lockedView=Angle(a.p,a.y,a.r)
  end
  cmd:SetViewAngles(lockedView)
  return true
 end
 local function renderLock(ply)
  return lockedView and IsValid(ply) and ply:GetNW2Bool('MMDHLActivePulling',false) and ply==LocalPlayer()
 end
 local function lockCamera(ply,pos,angles,fov,znear,zfar)
  if not renderLock(ply) or ply:GetViewEntity()~=ply then return end
  -- Use the normal first-person view's origin, FOV and clipping planes. The
  -- rendered orientation and the prediction command use the same capture.
  local view=GAMEMODE:CalcView(ply,pos,Angle(lockedView.p,lockedView.y,lockedView.r),fov,znear,zfar) or {}
  view.angles=Angle(lockedView.p,lockedView.y,lockedView.r)
  return view
 end
 local gripMaterial
 local drawBeams=GetConVar('physgun_drawbeams')
 local function exclusiveBeam(ply,weapon,on)
  if not IsValid(ply) or not ply:GetNW2Bool('MMDHLActivePulling',false) then return end
  local ent=ply:GetNW2Entity('MMDHLActiveGripTarget')
  if not on or not IsValid(ent) or not IsValid(weapon) or (drawBeams and not drawBeams:GetBool()) then return false end
  local index=ply:GetNW2Int('MMDHLActiveGripBone',0)
  local point=ply:GetNW2Vector('MMDHLActiveGripPoint',vector_origin)
  local bone=ent:TranslatePhysBoneToBone(index)
  local matrix=bone and bone>=0 and ent:GetBoneMatrix(bone)
  if not matrix then return false end
  local tip=LocalToWorld(point,angle_zero,matrix:GetTranslation(),matrix:GetAngles())
  local model=ply==LocalPlayer() and not ply:ShouldDrawLocalPlayer() and ply:GetViewModel() or weapon
  local attachment=IsValid(model) and model:LookupAttachment('muzzle') or 0
  local muzzle=IsValid(model) and model:GetAttachment(attachment>0 and attachment or 1)
  local start=muzzle and muzzle.Pos or ply:GetShootPos()
  local col=ply:GetWeaponColor()
  gripMaterial=gripMaterial or Material('sprites/physbeam')
  render.SetMaterial(gripMaterial)
  render.DrawBeam(start,tip,2,0,start:Distance(tip)/128,Color(col.x*255,col.y*255,col.z*255))
  -- Sandbox records the halo here. Supply the confirmed target and suppress
  -- the engine's second beam to whatever its retry trace happens to cross.
  if GAMEMODE.DrawPhysgunBeam then GAMEMODE:DrawPhysgunBeam(ply,weapon,on,ent,index,point) end
  return false
 end
 local function bind(ply,name,pressed)
  if name=='+use' and pressed~=false and ply:GetNW2Bool('MMDHLActivePulling',false) and ply:KeyDown(IN_ATTACK) then
   localGrip=ply:GetNW2Entity('MMDHLActiveGripTarget')
   local view=ply:EyeAngles()
   lockedView=lockedView or Angle(view.p,view.y,view.r)
  end
  if ply:GetNW2Bool('MMDHLActivePulling',false) and (name:find('invnext',1,true) or name:find('invprev',1,true)) then return true end
 end
 function M.SetActive(on)
  on=on==true
  if on==M.active then return end
  M.active=on
  if on then
   hook.Add('EntityEmitSound','MMDHL.Active',M.HiddenStep)
   M.RegisterProperties() hook.Add('PlayerBindPress','MMDHL.Active',bind)
   hook.Add('InputMouseApply','MMDHL.Active',function(cmd,x,y,view)
    if lockGunView(cmd,view) then cmd:SetMouseX(x) cmd:SetMouseY(y) return true end
   end)
   hook.Add('CreateMove','MMDHL.Active',function(cmd) lockGunView(cmd,nil,true) end)
   hook.Add('CalcView','MMDHL.Active',lockCamera)
   hook.Add('PreRender','MMDHL.Active',function()
    local ply=LocalPlayer()
    if renderLock(ply) and ply:GetViewEntity()==ply then
     local a=ply:EyeAngles()
     if math.abs(math.AngleDifference(a.p,lockedView.p))+math.abs(math.AngleDifference(a.y,lockedView.y))>.01 then ply:SetEyeAngles(lockedView) end
    end
   end)
   hook.Add('PhysgunPickup','MMDHL.Active',function(ply) if IsValid(ply) and ply:GetNW2Bool('MMDHLActivePulling',false) then return false end end)
   hook.Add('DrawPhysgunBeam','MMDHL.Active',exclusiveBeam)
  else
   hook.Remove('EntityEmitSound','MMDHL.Active')
   clearView() hook.Remove('PreRender','MMDHL.Active')
   hook.Remove('CalcView','MMDHL.Active') hook.Remove('PhysgunPickup','MMDHL.Active') hook.Remove('DrawPhysgunBeam','MMDHL.Active')
   hook.Remove('PlayerBindPress','MMDHL.Active') hook.Remove('InputMouseApply','MMDHL.Active') hook.Remove('CreateMove','MMDHL.Active')
  end
  -- The fingers of the characters near this player (active_hands.lua).
  if M.Hands then M.Hands.SetActive(on) end
  if M.Face then M.Face.SetActive(on) end
 end
 include('mmdhl/active_hands.lua')
 include('mmdhl/active_face.lua')
 -- (One that is hit while it runs goes on where one sees it, with the switch off too: the server's ragdolls of the dead.)
 include('mmdhl/active_glide.lua')
 -- A replicated value runs no change callback on a client: the server says so, and the value is read once the
 -- client has it (the first entity).
 -- (On: its right-click entries. The rest of it, a client's hooks, only while the server has somebody to move: K.wake.)
 local function heard(on,awake)
  if on then M.RegisterProperties() end
  M.SetActive(on and awake)
 end
 net.Receive('mmdhl_active',function() local on=net.ReadBool() heard(on,net.ReadBool()) end)
 local function first()
  heard(switch:GetBool(),GetGlobal2Bool('MMDHLActiveAwake',false))
  -- (It was off and is on now, by the new default: whose game it is hears so once, and where the switch is.)
  if not M.saidMoved and GetGlobal2Bool('MMDHLActiveMoved',false) and mmdhl.HostsServer and mmdhl.HostsServer() then
   M.saidMoved=true
   chat.AddText(string.format(mmdhl.L'active.moved',mmdhl.L'common.external_models',mmdhl.L'ui.tab.physics',mmdhl.L'physics.subtab.active'))
  end
 end
 -- (Looked at again a little later: at a guest's first entity the server's word may not have come yet.)
 hook.Add('InitPostEntity','MMDHL.Active',function() hook.Remove('InitPostEntity','MMDHL.Active') first() timer.Simple(5,first) end)
 if IsValid(LocalPlayer()) then first() end
 return
end

-- The server ------------------------------------------------------------------------------------------------------
include('mmdhl/sv_active.lua')
