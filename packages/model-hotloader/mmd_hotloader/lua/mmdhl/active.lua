-- Active ragdolls in the game (ADR 0303, ADR 0305, ADR 0307): off by default. The arithmetic is active_model.lua,
-- the body shapes are active_body.lua, the world a body is in is active_world.lua, a character's weapon and what its
-- hands do are active_weapon.lua (each client moves the fingers: active_hands.lua); this drives Model Hotloader
-- ragdolls and living NPCs with them, on the game's own server (single player, or the listen server's host).
--
-- One switch, the server's mmdhl_active_ragdoll (0 by default, replicated). While it is 0 nothing here runs: no hook
-- (but a client's one-off read of the value at its first entity), no timer, no net message, the engine's module
-- (nldelirium, the package's delirium-physics part) is not even loaded, and no ragdoll, NPC or bone is touched. On,
-- for the characters spawned from then on:
--  * a living Model Hotloader NPC (a citizen, a Combine soldier) carries body shapes while it plays its own
--    animation (the nearest few to a player): props meet its limbs instead of its box. A shot, a blast, a blow, a
--    prop that hits or pushes it, a player who runs into it or the physics gun hand it to the engine: a ragdoll of
--    its carrier takes its place in its pose, the NPC itself waits hidden and frozen where the body is, and the
--    engine moves the body: it staggers, steps to keep its balance, is pulled about, falls and catches itself.
--    Steady on its feet again, its picture goes over to the pose its animation has and the NPC is put back; gone
--    down, it lies as the game's own ragdoll until it is helped back up; killed (hits on the body are the NPC's), the
--    body plays out its fall and is the game's ragdoll for good;
--  * a Model Hotloader ragdoll a player picks Bring to life on (its right-click menu) stands up, keeps its balance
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
local switch=CreateConVar('mmdhl_active_ragdoll','0',FCVAR_ARCHIVE+FCVAR_REPLICATED,'Active ragdolls (Delirium Physics), Model Hotloader characters: living NPCs stagger, keep their balance, fall and get up when hit, and a ragdoll can be brought to life (1 on, 0 off)',0,1)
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
 {'mmdhl_active_ragdoll_impact','100',0,500,'Active ragdolls: how much things that hit a character\'s body shapes hurt it, percent (0: not at all)'},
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
local settingVars={}
for _,d in ipairs(M.SETTINGS) do settingVars[d[1]]=CreateConVar(d[1],d[2],FCVAR_ARCHIVE+FCVAR_REPLICATED,d[5],d[3],d[4]) end
-- The game keeps every archived console variable's value (cfg/server.vdf), changed or not, so a new default never
-- reaches a server that ran the old one. Once per server (mmdhl_active_ragdoll_defaults, archived), a setting still
-- at an old default moves to the new one: the flinch's share 12 (ADR 0310) to 0 (ADR 0321). A value set after that
-- stays, and so does one that was never the default.
M.DEFAULTS_VERSION=4
M.OLD_DEFAULTS={
 {'mmdhl_active_ragdoll_flinch','12','0',1},
 {'mmdhl_active_ragdoll_face_eeer','1','0',2},
 {'mmdhl_active_ragdoll_pain_time','14','28',2},
 {'mmdhl_active_ragdoll_leg_self_collision','0','2',4},
}
if SERVER then
 local version=CreateConVar('mmdhl_active_ragdoll_defaults','0',FCVAR_ARCHIVE,'Active ragdolls: the version of the defaults the settings were moved to (set by the game)',0,100)
 local previous=tonumber(version:GetString()) or 0
 if previous<M.DEFAULTS_VERSION then
  for _,d in ipairs(M.OLD_DEFAULTS) do
   local c=settingVars[d[1]]
   if previous<d[4] and c and tonumber(c:GetString())==tonumber(d[2]) then RunConsoleCommand(d[1],d[3]) end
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
 return IsValid(ent) and ent:GetClass()=='prop_ragdoll' and mmdhl.IsMMD(ent)
  and (SERVER and ent:GetPhysicsObjectCount() or ent:GetNW2Int('MMDHLNativeBodyCount',0))==18
  and not ent:GetNW2Bool('MMDHLPhysicsTestCopy',false) and not ent:GetNW2Bool('MMDHLPhysicsModelPreview',false)
end
-- The right-click menu's entries. Their filters read the switch, so nothing shows while it is off.
function M.RegisterProperties()
 if M.propertiesRegistered or not properties then return end
 M.propertiesRegistered=true
 local L=mmdhl.L or function(k) return k end
 -- The server's own word that the engine runs (the switch may be on with no engine installed).
 local function running() if SERVER then return M.active end return GetGlobal2String('MMDHLActiveStatus','')=='on' end
 local function may(ent,ply) return running() and M.Carrier(ent) and gamemode.Call('CanProperty',ply,'mmdhl_active',ent)~=false end
 properties.Add('mmdhl_active_wake',{MenuLabel=CLIENT and L'active.property.wake' or 'Bring to life',Order=1451,MenuIcon='icon16/user_go.png',
  Filter=function(_,ent,ply) return may(ent,ply) and not ent:GetNW2Bool('MMDHLActiveDriven',false) end,
  Action=function(self,ent) self:MsgStart() net.WriteEntity(ent) self:MsgEnd() end,
  Receive=function(_,_,ply) local ent=net.ReadEntity() if may(ent,ply) and M.Wake then M.Wake(ent,ply) end end})
 properties.Add('mmdhl_active_rest',{MenuLabel=CLIENT and L'active.property.rest' or 'Put down',Order=1452,MenuIcon='icon16/user_delete.png',
  Filter=function(_,ent,ply) return may(ent,ply) and ent:GetNW2Bool('MMDHLActiveDriven',false) and ent:GetNW2String('MMDHLActiveKind','')=='dummy' end,
  Action=function(self,ent) self:MsgStart() net.WriteEntity(ent) self:MsgEnd() end,
  Receive=function(_,_,ply) local ent=net.ReadEntity() if may(ent,ply) and M.Rest then M.Rest(ent) end end})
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
 -- A replicated value runs no change callback on a client: the server says so, and the value is read once the
 -- client has it (the first entity).
 net.Receive('mmdhl_active',function() M.SetActive(net.ReadBool()) end)
 hook.Add('InitPostEntity','MMDHL.Active',function() hook.Remove('InitPostEntity','MMDHL.Active') M.SetActive(switch:GetBool()) end)
 if IsValid(LocalPlayer()) then M.SetActive(switch:GetBool()) end
 return
end

-- The server ------------------------------------------------------------------------------------------------------
util.AddNetworkString('mmdhl_active')
include('mmdhl/active_body.lua')
local B=M.Bodies
local N                      -- the engine's module (nldelirium), once loaded
local actors={}              -- [the ragdoll that shows a character]=its state: the engine's (st.id), or lying as the game's ragdoll (phase 'down')
local byNPC={}               -- [a waiting NPC]=the state of the body that stands in for it
local chars={}               -- [a living NPC spawned while the switch is on]=its record
local bodies,binds={},{}     -- per carrier (rig key): the engine's body, and M.Bind
local driven=0               -- how many bodies the engine moves now
local pulling={}             -- [a player]=the state of the body the player pulls
local COND_FREEZE,COND_UNFREEZE=67,68
M.PATCH_REACH,M.PATCH_WALL,M.PATCH_EVERY=360,48,.15
M.RISE_SPEED,M.RISE_TIME,M.BLEND_TIME,M.LIMP_TIME,M.QUIET_TIME,M.LEAST_TIME,M.SETTLE_TIME=1.2,6,.25,12,.4,.8,.7
M.STEADY_TIME,M.STEADY_REACH,M.DOWN_TIME=.4,1.2,.3
-- How long after the last burn a character that is no longer on fire still counts as burning, seconds.
M.BURN_LEAST=1.5
-- The body shapes: the least change of velocity (units a second) and of spin (degrees a second) that counts as a
-- push, the fastest a shape is sent (units a second), and how far off its place it is put there instead (units).
M.FEEL_GATE,M.FEEL_TURN,M.SHAPE_SPEED,M.SHAPE_FAR=3,30,800,10
-- The physics gun's pull, for a body of the engine's own weight: newtons a metre and the most newtons. The engine's
-- playroom drags with 1500 and 1500; a player's gun should lift what the playroom's pointer only tugs at.
M.PULL,M.PULL_MOST,M.PULL_WHEEL=2500,2500,1.5
-- A driven body the gun takes is held by the game's physics at the point aimed at, which goes with the beam's end
-- (active_drive.lua's hold), and what the character does about it goes by whether it is on its feet. The user's
-- report of 2026-12-02 on the fourth round's first hold, which had every body hang: "can't stand and instantly
-- dropped to the ground [...] the leans, steps and resists behavior completely gone"; and their word the same day
-- on the first answer to it, a spring whose end was led at a walk: "the character should more closely be grabbed by
-- physics gun, which means that if the physics gun get moved too fast, the character can not keep up and could lost
-- balance. The character's physics gun active location should be more attached to the physics gun."
--  * On its feet (the engine balancing, its hips between M.GUN_UP and M.GUN_LIFTED of standing height over the
--    ground; higher, its feet are off the ground: a living character stands at up to 1.17 of the bind pose's
--    height, the lift of its ground and the engine's stance on top, and at 1.12 one set on its feet by the gun was
--    taken for lifted again and again, the run of the package as built) it keeps its balance: the point goes with
--    the beam, and the character leans and steps after it, and loses its feet when the beam goes faster than it can.
--  * Off them for M.GUN_OFF seconds, fallen or lifted, it is carried: it hangs from the body the gun has. (Not in
--    the first M.GUN_GRACE seconds of a takeover: a character taken as it crouched stands up first.)
-- The point is taken to the beam's end no faster than M.GUN_STAND_MOST inches a second while the character is on its
-- feet (a sprint, 5 m/s), and a carried one's at the hold's own most (active_drive.lua's D.HOLD_MOST); one just
-- taken off its feet keeps the slower pace until the point has caught up with the beam's end (within M.GUN_CAUGHT
-- inches, or M.GUN_EASE seconds on), so it is not whipped there as it goes limp. Against a made-up game with joints
-- (the module's tests) a body held that way stood while the beam was still, kept its feet with the point within 20
-- cm of the beam's end while the beam went at up to 2.5 m/s, and lost them at 3 m/s and more and at a flick of 2.5
-- m; with the hold's own most the same flick threw it, its chest at 16 m/s and its hips 0.9 m off the ground.
-- Along the ground the point is on the beam's end. Up and down a character on its feet is the engine's: it stands,
-- steps and stumbles at its own height, and the beam's end takes it up or down only by what that has been raised
-- or lowered since the gun took it beyond a band (M.GunRise: M.GUN_BAND inches, or M.GUN_BAND_REACH of the beam's
-- length when that is more: two and a half degrees of the gun), from where the point was when it went beyond.
-- Held at the beam's height, which stays as it is while the gun turns, a character drawn across a dip of 5 inches
-- was lifted off its feet and one drawn up a slope pressed into it (the PoC run of the first attached hold); held at
-- the height its standing pose gave the point, a character stood with its feet 3 inches off the ground and was
-- taken for lifted as it walked (the run of the package as built); and every tremble of the gun was a lift.
-- A carried body set down so that it could stand (its hips between M.GUN_STAND_LOW and M.GUN_STAND_HIGH of standing
-- height, its trunk upright: the head at least M.GUN_TRUNK of its distance over the hips, no faster than M.GUN_SLOW
-- inches a second) for M.GUN_ON seconds stands again, no sooner than M.GUN_AGAIN seconds after it was taken off its
-- feet; one that then fell again within M.GUN_FAILED seconds has failed, and after M.GUN_TRIES failures it is carried
-- until the gun lets go.
M.GUN_UP,M.GUN_LIFTED,M.GUN_OFF,M.GUN_GRACE=.75,1.3,.3,.5
M.GUN_STAND_MOST,M.GUN_CAUGHT,M.GUN_EASE=200,6,2
M.GUN_BAND,M.GUN_BAND_REACH=6,.045
M.GUN_STAND_LOW,M.GUN_STAND_HIGH,M.GUN_TRUNK,M.GUN_SLOW=.5,1.25,.85,45
M.GUN_ON,M.GUN_AGAIN,M.GUN_FAILED,M.GUN_TRIES=.4,1,1.5,2
-- How long after a thing last touched a character's shapes hard enough to hurt a new touch of the same thing is the
-- same meeting, seconds.
M.IMPACT_AGAIN=.4
local function say(st,fmt,...)
 if setting('debug',0)==0 then return end
 print(string.format('[Model Hotloader active] %s %s: '..fmt,st and st.kind or '-',st and IsValid(st.ent) and st.ent:EntIndex() or '-',...))
end
local function fail(what,err) ErrorNoHalt('[Model Hotloader active] '..what..': '..tostring(err)..'\n') end
local function status(text) SetGlobal2String('MMDHLActiveStatus',text) end
-- What active_world.lua and active_weapon.lua share with this file: the settings, the debug line, the error line,
-- and the engine's module once it is loaded (K.N).
local K={setting=setting,say=say,fail=fail} M.server=K
include('mmdhl/active_world.lua')
include('mmdhl/active_weapon.lua')
include('mmdhl/active_drive.lua')
include('mmdhl/active_eeer.lua')
include('mmdhl/active_face.lua')
local W,G,D,E,F=M.World,M.Guns,M.Drive,M.EEER,M.Face

local function load()
 if not N then
  if not util.IsBinaryModuleInstalled('nldelirium') then return false,'no_module' end
  local ok,err=pcall(require,'nldelirium')
  if not ok or not nldelirium then return false,'load: '..tostring(err) end
  N=nldelirium
 end
 K.N=N
 -- The shapes need what the module has from the second round on, the walls, the near misses and the pointed gun
 -- what it has from the third, the driven body what it has from the fourth.
 if not (N.Feel and N.Drive and N.Drag and N.Masses and N.Boxes and N.Near and N.Ease and N.Attacker and N.Dive and N.Host and N.Sync and N.Lead and N.Observe and N.AcceptLead and N.LegContacts) then
  return false,'the engine\'s module is an older one: start the game once more after the update'
 end
 -- Opened at every switch on: switching off closes the engine and frees what it held.
 local opened,why=N.Open()
 if not opened then return false,'open: '..tostring(why) end
 return true
end
-- The engine's own rule that a shot to the head kills stays off: a living NPC's health is the game's, and a ragdoll
-- brought to life is told so here (react). A standing body's feet are kept where they stand (the module's planted
-- feet): left to themselves they crept backward, a third of an inch a second, and the body with them (the user's
-- report of 2026-12-02: the body was behind the character).
local function applySwitches()
 if N then N.Switches(setting('step_limit',1)~=0,false,true,nil,true) end
end
-- Limp at once. The engine's relax task alone leaves a balancing body on its feet for seconds: its behaviours stop first.
local function limp(st)
 D.FloorMotion(st,false)
 N.Unleash(st.id,-1) N.Undrag(st.id) N.StopTask(st.id) N.Send(st.id,'stopAllBehaviours') N.Relax(st.id,-1,-1)
 -- (Nothing of the physics gun's carrying is left to undo: st.carried.)
 st.carried=nil
end
-- What a fresh agent is told of its character: its strength, the extra reactions it has this time (the setting's,
-- and with varied reactions each of the others by chance), and whether it dives when shot at twice.
local rolls={}
local function afresh(st)
 local id=st.id
 N.Strength(id,setting('strength',100)/100)
 local bits=setting('reactions',0)
 local vary=setting('variety',1)~=0
 if vary then for k=1,9 do rolls[k]=math.Rand(0,1) end bits=M.ReactionBits(bits,rolls) end
 if bits~=0 then N.Reactions(id,bits) end
 if vary and st.dodges then N.Dive(id,M.DIVE_GAP) end
 st.aiming=nil st.falling=nil st.water=nil st.waterAt=nil st.burning=nil st.burnHealth=nil st.staged=nil
 st.hurtNext=nil st.rolled=nil st.rolling=nil st.level=nil st.stairs=nil st.braceUntil=nil st.carried=nil
 st.lookNext=nil st.idleBreath=nil st.idleLook=nil st.idleTorso=nil st.idleBodyNext=nil st.nativeHitLook=nil st.neckYaw=nil st.neckUp=nil
end
-- A living character's body stands as its animation stood: leant that much forward (M.StanceLean), the way its hips
-- face now. Told again every half second while it reacts: a shot's reaction drops the lean, and with it told again
-- the hips are back within two seconds (the module's trial).
local function leanNow(st)
 local lean=st.lean if not (lean and st.id) then return end
 local a=st.bodies[0]:GetAngles()
 local yaw=M.Facing(st.bind,a.p,a.y,a.r)
 if yaw then lean.x,lean.y=math.cos(math.rad(yaw)),math.sin(math.rad(yaw)) end
 N.Send(st.id,string.format('leanInDirection leanAmount=%.3f applyAsForce=false dir=%.3f,%.3f,0',lean.amount,lean.x,lean.y))
 st.leanAt=CurTime()
end

-- A carrier's body in the engine, made once per rig.
local function bodyFor(rig)
 local key=rig.key
 if bodies[key]~=nil then return bodies[key] or nil,binds[key] end
 local bind,why=M.Bind(rig)
 if not bind then fail('carrier '..tostring(key),why) bodies[key]=false return nil end
 -- Fitted with its arms hanging: that is the pose its muscles hold when nothing else asks (M.StandSkeleton).
 local s=M.StandSkeleton(bind)
 -- The fit's ankles are lowered until the engine's soles are the model's (active_model.lua's M.NextDrop says why).
 local left,right=M.ElbowLimits(rig,'L_Forearm'),M.ElbowLimits(rig,'R_Forearm')
 local drop,id,scale,weight,low,dropBefore,offBefore=0
 for try=1,M.SOLE_TRIES do
  id,scale,weight,low=N.Body(s.parents,s.positions,s.rotations,s.parts,s.joints,s.physics,2,0,1,0,1,drop,left,right)
  if not id then fail('carrier '..tostring(key),scale) bodies[key]=false return nil end
  local off=(tonumber(low) or bind.sole)-bind.sole
  local next=try<M.SOLE_TRIES and M.NextDrop(drop,off,dropBefore,offBefore)
  bind.soleOff=off
  if not next then break end
  N.FreeBody(id)
  dropBefore,offBefore,drop=drop,off,next
 end
 bodies[key]=id binds[key]=bind bind.scale=scale bind.weight=weight bind.drop=drop
 -- What each of its 18 shapes weighs: the engine's parts that ride with that body.
 local masses={}
 if N.Masses(id,masses) then bind.masses=masses end
 say(nil,'carrier %s: scale %.2f, %.1f kg; the ankles fitted %.2f units lower, the soles %.2f from the model\'s (%s)',tostring(key):sub(1,8),scale or 1,weight or 0,drop,
  bind.soleOff or 0,bind.soleMeasured and 'its foot hulls' or 'its lowest foot bone')
 return id,bind
end

local flatNow,flatBefore,poseOut,stateOut,blendOut,seenOut,sendOut={},{},{},{},{},{},{}
local vec,ang=Vector(),Angle()
-- The 18 bodies' places into out[1..108]; false when one is missing.
local function readBodies(st,out)
 for i=0,17 do
  local p=st.bodies[i] if not IsValid(p) then return false end
  local pos,a=p:GetPos(),p:GetAngles() local k=i*6
  out[k+1],out[k+2],out[k+3],out[k+4],out[k+5],out[k+6]=pos.x,pos.y,pos.z,a.p,a.y,a.r
 end
 return true
end

-- Ground ----------------------------------------------------------------------------------------------------------
-- active_world.lua reads the world for a body: the patch of ground round it (sample), the ground's height under a
-- point and the thing that is the ground there (groundUnder), the walls, what breaks, deep water.
local sample,groundUnder=W.Sample,W.GroundUnder

-- Taking and letting go -------------------------------------------------------------------------------------------
local function mark(ent,kind)
 ent:SetNW2Bool('MMDHLActiveDriven',kind~=nil) ent:SetNW2String('MMDHLActiveKind',kind or '')
end
-- The stock gun retries denied traces while its trigger is down. Claim this
-- entire press, including the interval after a freeze or removal.
local claimedPress=setmetatable({},{__mode='k'})
local function claimGun(ply,st)
 pulling[ply]=st
 if st then claimedPress[ply]=st.ent end
 if not IsValid(ply) then return end
 if st then
  ply:SetNW2Int('MMDHLActiveGripBone',st.drag.grab)
  ply:SetNW2Vector('MMDHLActiveGripPoint',st.drag.at)
 end
 ply:SetNW2Entity('MMDHLActiveGripTarget',st and st.ent or NULL)
 ply:SetNW2Bool('MMDHLActivePulling',st~=nil)
 if not st then
  ply:SetNW2Bool('MMDHLActiveRotating',false)
  local weapon=ply:GetActiveWeapon()
  if not ply:Alive() or not ply:KeyDown(IN_ATTACK) or not IsValid(weapon) or weapon:GetClass()~='weapon_physgun' then claimedPress[ply]=nil end
 end
end
local function unpull(st,transfer)
 local d=st.drag
 if d then
  if pulling[d.ply]==st then claimGun(d.ply,nil) end
 end
 -- A driven body: the body the gun's other button froze (st.frozen) moves again, and a character that let itself
 -- be carried (st.carried: gunCarry told the engine so) no longer does. A limp one was never told, and is told
 -- nothing now: a dead body does not look for its feet.
 if st.frozen then local p=st.bodies[st.frozen] if IsValid(p) then p:EnableMotion(true) p:Wake() end end
 -- (And the body the gun held weighs what it did.)
 if st.host then D.Ungrip(st) end
 if not transfer then
  if st.host then D.Support(st,false) end
  st.holdAt=nil st.fatigue=nil st.gripFatigue=nil st.loadTime=nil st.loadTick=nil st.contactHang=nil st.planted=nil
  if st.carried and st.host and st.id and not st.dead and st.kind~='corpse' then D.Held(st,false) end
  st.carried=nil
 end
 st.drag=nil st.tie=nil st.held=nil st.frozen=nil st.tiedBy=nil
end
-- The engine's hold on a body ends; its state stays (a body that lies down keeps it).
local function disengage(st)
 unpull(st)
 -- A body the game's physics moved for the engine is the game's own again (active_drive.lua).
 if st.host then D.End(st) end
 st.externalPin=nil st.externalGrip=nil st.placedGrip=nil
 if st.id then if N then N.Free(st.id) end st.id=nil driven=math.max(driven-1,0) end
 if st.legMode==M.LEG_INTERNAL then D.ReleaseLegs(st) end
 if IsValid(st.ent) then st.ent.MMDHLActive=nil end
end
local function forget(st)
 D.Unwatch(st)
 F.Release(st)
 disengage(st)
 D.ReleaseLegs(st)
 if actors[st.ent]==st then actors[st.ent]=nil end
 E.Release(st.ent)
 if st.npc and byNPC[st.npc]==st then byNPC[st.npc]=nil end
 -- A living character's shapes are its own (they follow its animation again); a ragdoll's go with its state.
 if st.set and not st.char then B.Remove(st.set) end
 st.set=nil
end
-- The picture's bodies placed, not simulated: Source's hold on them ends here, and so does their own colliding (the
-- shapes do that), though traces still find them. Awake: the game sends a ragdoll's pose to the clients only while
-- one of its bodies is (a ragdoll that had gone to sleep where it lay got up on the server and lay on in the picture,
-- the second PoC run of round two).
local function fixed(st)
 for i=0,17 do local p=st.bodies[i] if IsValid(p) then p:EnableMotion(false) p:EnableCollisions(false) p:Wake() end end
end
-- And the game's physics' own again, moving as the engine had them. (A body the game's physics moved all along,
-- active_drive.lua's, moves as it moves.)
local function loose(st)
 if st.host then D.End(st) return end
 local moving=st.id and N and N.Motion(st.id,poseOut)
 for i=0,17 do
  local p=st.bodies[i]
  if IsValid(p) then
   p:EnableCollisions(true) p:EnableMotion(true)
   if moving then
    local k=i*6
    vec:SetUnpacked(poseOut[k+1],poseOut[k+2],poseOut[k+3]) p:SetVelocityInstantaneous(vec)
    vec:SetUnpacked(poseOut[k+4],poseOut[k+5],poseOut[k+6]) p:SetAngleVelocityInstantaneous(p:WorldToLocalVector(vec))
   end
   p:Wake()
  end
 end
end
-- Lets a body go as it is, for good: Source's ragdoll again, moving as the engine had it.
local function release(st,why)
 local ent=st.ent
 if IsValid(ent) then
  if st.id then loose(st) end
  mark(ent,nil)
  G.BodyHands(st,nil,CurTime(),true)
 end
 say(st,'let go (%s)',tostring(why))
 forget(st)
end
M.Release=function(ent,why) local st=actors[ent] if st then release(st,why or 'asked') end end

local function finishCorpse(st,grounded)
 D.FloorMotion(st,false)
 local rag=st.ent
 release(st,grounded and 'torso met the ground' or 'death handoff')
 if not IsValid(rag) then return end
 D.SettleCorpse(st,grounded)
 if grounded then D.GroundHandoff(st,CurTime()) end
 local keep=setting('corpse_time',30)
 if st.corpse and keep>0 and not GetConVar('ai_serverragdolls'):GetBool() then
  timer.Simple(keep,function() if IsValid(rag) and not actors[rag] then rag:Remove() end end)
 end
end
-- An agent of the engine for a state's body as it is now, and the body placed from then on. velocity: how the whole
-- body moves (a walking NPC's), else each body's own. lift: how far the engine's ground is raised under it from the
-- start (a living character's: M.Lift). Returns true, or false and why.
local function engage(st,velocity,lift)
 D.EndSettling(st.ent)
 if st.id then return true end
 if driven>=setting('max',6) then return false,'too many' end
 local ent=st.ent
 if not readBodies(st,flatNow) then return false,'a body is missing' end
 local dt=engine.TickInterval()
 for i=0,17 do
  local v=velocity or st.bodies[i]:GetVelocity() local k=i*6
  flatBefore[k+1],flatBefore[k+2],flatBefore[k+3]=flatNow[k+1]-v.x*dt,flatNow[k+2]-v.y*dt,flatNow[k+3]-v.z*dt
  flatBefore[k+4],flatBefore[k+5],flatBefore[k+6]=flatNow[k+4],flatNow[k+5],flatNow[k+6]
 end
 local id,why=N.Spawn(st.body,flatNow,flatBefore,dt,math.Rand(0,1))
 if not id then return false,why end
 st.id=id driven=driven+1
 st.hips=st.bodies[0]:GetPos()
 -- Its world is a new one: the ground, raised as it is to be, and the walls round it before its first step.
 st.raised=lift or 0 st.liftAt=nil
 st.tileCount=0 st.tilesAt=nil st.glass=nil st.under=nil st.speed=nil
 local ok,err=sample(st,st.hips.x,st.hips.y,st.hips.z,CurTime())
 if not ok then N.Free(id) st.id=nil driven=math.max(driven-1,0) return false,err end
 afresh(st)
 W.Tiles(st,CurTime(),velocity and velocity:Length() or 0)
 -- Source's hold on the bodies ends here; the Dynamic Ragdoll Collision Joint lets go of a body it had.
 if mmdhl.anatomy and mmdhl.anatomy.Untrack then mmdhl.anatomy.Untrack(ent) end
 E.Claim(ent)
 D.LegContacts(st,D.LegMode())
 ent.MMDHLActive=true
 if D.On() then
  -- The game's physics moves the body from here (active_drive.lua), and the body's own bodies do the colliding:
  -- shapes are for a character that plays its animation.
  local hosted,err=D.Begin(st)
  if not hosted then N.Free(id) st.id=nil driven=math.max(driven-1,0) ent.MMDHLActive=nil D.ReleaseLegs(st) E.Release(ent) return false,err end
  if st.set then B.Park(st.set,true) end
 else
  fixed(st)
  if st.set then st.set.centres=nil B.SetMode(st.set,'plain') B.Park(st.set,false) end
 end
 return true
end
-- The body's shapes: a living character's own if it carries some, else made here.
local function shape(st,owner,existing)
 if st.host then
  -- A body the game's physics moves collides by itself: a living character's shapes wait, out of the physics, for
  -- its animation to have it again.
  if existing then B.Park(existing,true) end
  return existing
 end
 local set=existing
 if not set then
  local why
  set,why=B.Make(owner,st.rig,st.bind.masses,function(i) local p=st.bodies[i] return p:GetPos(),p:GetAngles() end)
  if not set then say(st,'no shapes: %s',tostring(why)) return nil end
 end
 st.set=set set.centres=nil
 B.SetMode(set,'plain') B.Park(set,false)
 return set
end

-- Hands a ragdoll to the engine as it is now. kind: 'npc', 'dummy' or 'corpse'. lift: a living character's (M.Lift);
-- traits: its record (weak, timid, dodges). Returns its state or nil, reason.
local function take(ent,kind,velocity,lift,traits)
 if actors[ent] then return actors[ent] end
 if not M.Carrier(ent) then return nil,'not a carrier' end
 local rig=mmdhl.GetRig(ent) if not istable(rig) then return nil,'no rig' end
 local body,bind=bodyFor(rig) if not body then return nil,'no body' end
 local st={ent=ent,kind=kind,phase='react',bodies={},bind=bind,body=body,rig=rig,born=CurTime(),phaseAt=CurTime(),lift=lift}
 if traits then st.weak,st.timid,st.dodges,st.lean,st.hurt=traits.weak,traits.timid,traits.dodges,traits.lean,traits.hurt end
 for i=0,17 do st.bodies[i]=ent:GetPhysicsObjectNum(i) end
 local ok,why=engage(st,velocity,lift)
 if not ok then return nil,why end
 actors[ent]=st
 mark(ent,kind)
 if setting('debug',0)~=0 and N.Pose(st.id,poseOut) then
  -- How far the engine's pose is from the bodies it was taken from.
  local far,turned,which=0,0,0
  for i=0,17 do
   local k=i*6
   far=math.max(far,math.sqrt((poseOut[k+1]-flatNow[k+1])^2+(poseOut[k+2]-flatNow[k+2])^2+(poseOut[k+3]-flatNow[k+3])^2))
   local ax,ay,az,aw=M.AngleQuat(poseOut[k+4],poseOut[k+5],poseOut[k+6]) local bx,by,bz,bw=M.AngleQuat(flatNow[k+4],flatNow[k+5],flatNow[k+6])
   local t=2*math.deg(math.acos(math.min(math.abs(ax*bx+ay*by+az*bz+aw*bw),1)))
   if t>turned then turned,which=t,i end
  end
  local span=N.Ease(st.id)
  say(st,'taken (%s), scale %.2f; the engine\'s pose is at most %.2f units and %.1f degrees (%s) off the bodies; it eases into its own stance in %.2f s; the ground under it is raised %.2f; %d wall tiles',
   kind,bind.scale or 1,far,turned,M.BODIES[which],span or 0,st.raised or 0,st.tileCount or 0)
 end
 return st
end
-- A fallen body that lies slow is the game's own ragdoll until it gets up: its own shape on the floor and its own
-- joints (and the Dynamic Ragdoll Collision Joint, where that is on). The engine's agent ends; its place among the
-- driven bodies is free.
-- How much of its health a character has left (0 to 1).
local function healthShare(st)
 local npc=st.npc
 if npc and IsValid(npc) then local full=npc:GetMaxHealth() return full>0 and math.Clamp(npc:Health()/full,0,1) or 1 end
 if st.full and st.full>0 then return math.Clamp((st.health or 0)/st.full,0,1) end
 return 1
end
-- Round four: a hurt limb, and a character that stays down ----------------------------------------------------------
-- A hit in an arm or a leg weakens it (M.Injure), for as long as the character lives: a living NPC's limbs are its
-- record's (st.hurt is chars[npc].hurt), so a later takeover finds them as they were left.
local function injure(st,limb,amount)
 local hurt=st.hurt if not hurt then hurt={} st.hurt=hurt end
 local full=st.npc and IsValid(st.npc) and st.npc:GetMaxHealth() or st.full or 0
 local to=M.Injure(hurt[limb],amount,full>0 and full or 100)
 if to==hurt[limb] then return end
 hurt[limb]=to st.hurtNext=nil
 say(st,'its %s is hurt: %.2f',limb,to)
end
-- The engine is told of every hurt limb, again every M.HURT_EVERY seconds: its word for it is lost when a reaction
-- starts in the same step (a reaction begins by stopping everything), and a fresh agent has no hurt limb at all.
M.HURT_EVERY=.5
local function tellHurt(st,now)
 local hurt=st.hurt
 if not (hurt and st.id) or now<(st.hurtNext or 0) then return end
 st.hurtNext=now+M.HURT_EVERY
 for _,limb in ipairs(M.LIMBS) do
  local amount=hurt[limb]
  if amount and amount>0 then N.Send(st.id,string.format('injury mask=%s amount=%.2f',limb,amount)) end
 end
end
-- Whether a character that is down stays down: too little of its health left (the setting), or a leg that does not
-- carry it. And whether it went down hurt (under the knock-down share).
local function staysDown(st)
 if st.kind=='corpse' or st.dead then return false end
 local share=setting('wounded',20)/100
 return (share>0 and healthShare(st)<share) or (setting('limbs',1)~=0 and M.LegsOut(st.hurt))
end
local function wentDownHurt(st) return healthShare(st)<setting('knockdown',35)/100 end
local function down(st,now)
 local grounded=false
 if st.id and not st.host and not st.held and st.faceHitAt and not st.dead and st.kind~='corpse' and readBodies(st,flatNow) then
  local gap=M.SupportGap(st.bind,st.rig,flatNow,groundUnder,'trunk')
  grounded=gap and gap<=1.5
 end
 -- A weapon it still holds falls from its hand (unless weapons are always kept), and it looks at no one.
 G.Event(st,'down') G.Aim(st)
 loose(st)
 disengage(st)
 if st.set then B.Park(st.set,true) end
 D.Watch(st)
 if grounded then D.SettleHandoff(st,true) D.GroundHandoff(st,now) end
 st.phase='down' st.phaseAt=now st.quietAt=nil st.blendAt=nil st.steadyUntil=nil
 st.stirAt=nil st.stirUntil=nil st.stillUntil=nil st.writhePose=nil st.floorQuietAt=nil st.looseHit=nil
 -- How long it lies before it gets up: longer the worse it is hurt, and not the same every time.
 st.getup=setting('variety',1)~=0 and M.GetUpWait(setting('getup',2),healthShare(st),math.Rand(0,1)) or nil
 local A=mmdhl.anatomy
 if A and A.active and A.Track then A.Track(st.ent) end
 G.BodyHands(st,nil,now,true)
 say(st,'down: the game\'s own ragdoll')
end

-- Writhe from the actual landing pose. Source supports the trunk against the
-- floor while short, low-amplitude movements bend only the free limbs.
local function stir(st,now)
 st.stirAt=now st.stirUntil=now+M.STIR st.stillUntil=nil
 D.WrithePose(st)
end
local function lieStill(st,now)
 st.stirUntil=nil st.writhePose=nil st.stillUntil=now+M.StirGap(math.Rand(0,1))
end
local function floor(st,now)
 local stays,hurt=staysDown(st),wentDownHurt(st)
 st.phase='floor' st.phaseAt=now st.quietAt=nil st.blendAt=nil st.steadyUntil=nil st.hurtNext=nil
 st.stirUntil=nil st.stillUntil=nil
 st.floorFor=M.FloorTime(st.getup or M.GetUpWait(setting('getup',2),healthShare(st),math.Rand(0,1)),hurt,stays,math.Rand(0,1))
 -- One that swam ashore and lies in the shallows does not lie there long: its head is under.
 if st.waded and now-st.waded<M.WADE_SOON and not stays then st.floorFor=math.min(st.floorFor,M.WADE_UP) end
 if st.rolling then N.Send(st.id,'rollDownStairs start=false') end
 st.waded=nil st.rolling=nil st.braceUntil=nil
 N.StopTask(st.id) N.Send(st.id,'stopAllBehaviours')
 D.FloorMotion(st,true)
 G.Event(st,'down') G.Aim(st)
 if stays or hurt or (st.faceHitAt and now-st.faceHitAt<3) then stir(st,now) end
 say(st,'on the ground%s for %.1f s%s',(stays or hurt) and ', hurt,' or '',st.floorFor,stays and ': it stays down' or '')
end
-- Each tick on the ground: a stir ends in lying still, and lying still in the next stir.
local function onFloor(st,now)
 if st.phase~='floor' or not st.id then return end
 if st.stirUntil and now>=st.stirUntil then lieStill(st,now)
 elseif st.stillUntil and now>=st.stillUntil then stir(st,now) end
end

-- Hits ------------------------------------------------------------------------------------------------------------
local resume
-- Hit hard beside a drop, a character goes over the edge the way it was pushed: the engine's staged fall, asked for
-- only at a real edge (M.LedgeAhead).
local function overEdge(st,way)
 if not (st.heights and st.patch) then return end
 local l=math.sqrt(way.x*way.x+way.y*way.y) if l<.3 then return end
 local dx,dy=way.x/l,way.y/l
 local hips=st.hips
 local ground=groundUnder(hips.x,hips.y,hips.z) if not ground then return end
 if not M.LedgeAhead(st.heights,st.patch,hips.x,hips.y,ground,dx,dy) then return end
 if N.FallDown(st.id,M.FallHeading(dx,dy)) then st.staged=true say(st,'beside a drop: it goes over the edge') end
end
-- The engine's reaction to a hit. health: what the character has left on the engine's scale (0 a kill). shaped: the
-- hit came through the body's shapes, whose push the engine has already. bits, ammo: the hit's damage type and the
-- name of its ammunition, where the game says them.
-- With varied reactions (the setting) a shot is answered by the engine's set for its weapon, and a weak character's
-- by the weak set of the same (M.ShotSet); a blow is a timid character's or a fighter's; a shock lasts as long as it
-- was strong; and hit hard beside a drop a character may go over the edge.
local hitBody
-- The attacker and the eyes share a single target across a burst and across
-- the NPC/body handoff. Hands can still reach the wound independently.
local lookPlaces={}
local function lookTick(st,now,started)
 local look=st.look
 if not (look and st.id) then return end
 local at=F.FocusPoint(st,now)
 if not at or st.dead or st.kind=='corpse' then
  st.look=nil st.hitHeadPoint=nil
  if look.told and not st.aiming then N.Attacker(st.id,nil) end
  if st.nativeHitLook then N.Send(st.id,'headLook start=false') st.nativeHitLook=nil end
  return
 end
 st.hitHeadPoint=at
 if st.aiming or now<(st.lookNext or 0) then return end
 st.lookNext=now+M.LOOK_EVERY
 local by=look.by
 local hips=IsValid(by) and by:WorldSpaceCenter() or at
 for k=0,3 do
  local f=k/3
  lookPlaces[k*3+1],lookPlaces[k*3+2],lookPlaces[k*3+3]=hips.x+(at.x-hips.x)*f,hips.y+(at.y-hips.y)*f,hips.z+(at.z-hips.z)*f
 end
 N.Attacker(st.id,lookPlaces,false) look.told=true
 if not st.host and st.phase=='react' and (started or st.nativeHitLook) then
  local target=at*(.0254/(st.bind.scale or 1))
  local start=(st.nativeHitLook and not started) and '' or ' start=true'
  st.nativeHitLook=N.Send(st.id,string.format('headLook%s pos=%.4f,%.4f,%.4f stiffness=10 damping=1.5 alwaysLook=true',start,target.x,target.y,target.z))
 end
end
local function startLook(st,attacker,from,now)
 st.look=F.RememberFocus(st,now,attacker,from)
 N.Override(st.id,'shot','useHeadLook',0)
 st.lookNext=nil lookTick(st,now)
 return st.hitHeadPoint or from
end
local function react(st,kind,pos,force,amount,attacker,health,shaped,bits,ammo,carrierDamage)
 local id=st.id if not id then return end
 if kind~='shot' then st.shotMotion=nil end
 if st.phase=='return' then resume(st) end
 -- A get-up holds every part on its motion: it ends before the engine is told of the hit.
 if st.phase=='rise' and st.clip then N.GetUpStop(id) st.clip=nil end
 local scale=setting('force',100)/100
 local vary=setting('variety',1)~=0
 local now=CurTime()
 if st.idleBreath or st.idleLook or st.idleTorso then F.EndBodyIdle(st,N) end
 st.hitAt=now st.hitAmount=amount
 F.Hit(st,now,amount,kind,attacker)
 -- The seconds it then stands steady before it is handed back: by how hard the hit was and how much it has left.
 st.settle=M.SettleTime(M.SETTLE_TIME,amount,health/200)
 -- And the seconds it stays in the engine's hands at all (M.Linger; the longest of its hits' counts).
 if health>0 then st.linger=math.max(M.Linger(setting('linger',5),amount,healthShare(st)),st.lingerLeft and st.lingerLeft-now or 0) st.lingerLeft=now+st.linger end
 -- A hit in an arm or a leg weakens the limb.
 if health>0 and amount>0 and (kind=='shot' or kind=='blow' or kind=='crush') and readBodies(st,flatNow) then
  -- (The hit that takes a character over landed on the NPC: its body stands where the NPC stood, and the shot's line
  -- is traced through that.)
  local body=(st.hitBodyAt==now and st.hitBody) or ((kind=='shot' or kind=='blow') and hitBody(st,pos,force:GetNormalized())) or M.NearestBody(flatNow,pos.x,pos.y,pos.z)
  local limb=M.LIMB_OF_BODY[body]
  if limb and setting('limbs',1)~=0 then injure(st,limb,amount) end
  st.woundBody=body
 end
 -- Who did it: the character looks there, and points a gun it kept (active_weapon.lua).
 if st.npc and IsValid(attacker) and attacker~=st.npc and (attacker:IsPlayer() or attacker:IsNPC()) then st.threat=attacker st.threatAt=now end
 local shotDir,shotPush
 if kind=='shot' then
  shotDir=force:GetNormalized()
  if shotDir:LengthSqr()<.5 then shotDir=IsValid(attacker) and (pos-attacker:EyePos()):GetNormalized() or Vector(1,0,0) end
  shotPush=bit.band(bits or 0,M.DMG.PREVENT_PHYSICS_FORCE)~=0 and 0 or M.ShotPush(force:Length(),amount,scale)
  if carrierDamage and carrierDamage:GetDamageForce():LengthSqr()<.001 then shotPush=0 end
  if st.host then st.sourceShotAt=now end
  if st.host and st.supported then
   local body=(st.hitBodyAt==now and st.hitBody) or (health>0 and st.woundBody) or hitBody(st,pos,shotDir)
   D.BulletImpulse(st,body,shotDir,shotPush,carrierDamage)
   shotPush=0
  end
 end
 if health>0 and st.phase=='floor' and st.floorMotion and not st.held then
  -- Keep the ordinary physics impact. Restarting a standing shot or melee task
  -- on a prone skeleton turns it toward the attacker before it can lie down.
  if not st.stirUntil then stir(st,now) end
  st.floorFor=math.max(st.floorFor or 0,now-st.phaseAt+M.STIR+.2)
  if st.gun then G.Event(st,'hit') end
  st.quietAt=nil
  return
 end
 local way,set
 if kind=='shot' then
  local dir=shotDir
  local from=pos-dir*40
  set=vary and M.ShotSet(bits,amount,ammo,st.weak) or (amount>=30 and 'POWERFUL_WEAPON' or '*')
  -- Its hand stays on the wound for nearly as long as it lingers (the engine's own count is 3 seconds).
  if st.linger and st.linger>0 then N.Override(id,'shot','grabHoldTime',M.WoundHold(st.linger)) end
  -- A moving wrist is a poor IK target for the other arm. Its shot still delivers
  -- the impulse and injury while the previous reach releases.
  st.handGuard=st.woundBody==7 or st.woundBody==11
  N.Override(id,'shot','reachForWound',st.handGuard and 0 or 1)
  if health>0 then startLook(st,attacker,pos-dir*400,now) end
  -- While freely balancing, the native shot task owns both the impulse and
  -- the resulting stagger. The resting or suspended body takes it in Source.
  local part,why=N.Shot(id,from.x,from.y,from.z,dir.x,dir.y,dir.z,health,shotPush,set,0)
  if not part then say(st,'shot: %s',tostring(why)) else
   if st.host and not st.supported then
    D.WatchShot(st,dir,shotPush)
    if carrierDamage then
     carrierDamage:SetDamageForce(vector_origin)
     carrierDamage:SetDamageType(bit.bor(carrierDamage:GetDamageType(),M.DMG.PREVENT_PHYSICS_FORCE))
    end
   end
   st.wound=part
   local body=M.BODY_OF_PART[part]
   if not st.handGuard and (body==7 or body==11) then
    st.handGuard=true N.Override(id,'shot','reachForWound',0)
   end
   if st.handGuard then N.Send(id,'shot reachForWound=false') end
  end
  way=dir
 elseif kind=='blast' then
  local radius,speed=M.Blast(amount,pos:Distance(st.hips),scale)
  N.Explosion(id,pos.x,pos.y,pos.z,radius,speed)
 elseif kind=='blow' then
  local dir=force:GetNormalized() if dir:LengthSqr()<.5 then dir=(st.hips-pos):GetNormalized() end
  local ns=M.BlowImpulse(force:Length(),amount,scale)
  local head=IsValid(attacker) and attacker:EyePos() or pos-dir*40
  if health>0 then
   head=startLook(st,attacker,pos-dir*200,now)
  end
  N.Melee(id,pos.x,pos.y,pos.z,dir.x*ns,dir.y*ns,dir.z*ns,head.x,head.y,head.z,vary and st.timid==true)
  way=dir
 elseif kind=='shock' then
  N.Tase(id,vary and M.ShockSeconds(amount) or 1.5)
 elseif kind=='fire' then
  -- Told again only as its health changes: left burning it writhes on by itself. (after: when the fire is out.)
  if not st.burning or math.abs((st.burnHealth or 0)-health)>=10 then N.Fire(id,true,health) st.burnHealth=health end
  st.burning=now
 elseif kind=='crush' and not shaped then
  local dir=force:GetNormalized()
  if dir:LengthSqr()>.5 then local ns=M.BlowImpulse(force:Length(),amount,scale) N.Push(id,pos.x,pos.y,pos.z,dir.x*ns,dir.y*ns,dir.z*ns) way=dir end
 end
 if health>0 and (kind=='shot' or kind=='blow') and st.look and not st.host then
  st.lookNext=nil lookTick(st,now,true)
 end
 -- What becomes of the weapon it holds (active_weapon.lua): a blast takes it as a fall does.
 if st.gun then
  local arm=(kind=='shot' or kind=='blow') and readBodies(st,flatNow) and M.ArmHit(flatNow,pos.x,pos.y,pos.z)
  G.Event(st,kind=='shock' and 'shock' or kind=='blast' and 'down' or 'hit',arm)
 end
 if health<=0 then
  -- The hit has already supplied its impulse. End the wound reach and balance motors on death.
  limp(st)
  st.deadAt=st.deadAt or now
  -- (A body that dies in the gun's hold is let go as it is: its dying is not stopped for a balance.)
  st.carried=nil
  unpull(st)
  N.Dead(id,true)
  if st.host then D.Support(st,true) end
  if st.phase~='limp' then st.phase='limp' st.phaseAt=now st.quietAt=nil end
 elseif st.phase=='rise' then
  -- Hit while it was being helped up: it reacts to the hit, and gets up again later.
  N.Unleash(id,-1) st.phase='react' st.phaseAt=now
  if st.host then D.Sync(st,true) end
 elseif st.phase=='floor' then
  -- Hit as it lay wounded: it reacts, and is busy with itself again when the reaction is over (after).
  st.phase='react' st.phaseAt=now
 elseif vary and way and amount>=M.LEDGE_HIT and st.phase=='react' and not st.staged and math.Rand(0,1)<M.LEDGE_CHANCE then
  overEdge(st,way)
 end
 say(st,'hit: %s%s, damage %.0f, force %.0f, health %.0f, %.0f units from the hips',kind,set and ' ('..set..')' or '',amount,force:Length(),health,pos:Distance(st.hips))
end
M.React=react
local function damagePlace(st,dmg)
 local hips=st.hips or st.bodies[0]:GetPos()
 local pos=dmg:GetDamagePosition()
 if pos:IsZero() or pos:DistToSqr(hips)>250000 then
  local inflictor=dmg:GetInflictor()
  pos=IsValid(inflictor) and inflictor:GetPos():DistToSqr(hips)<4000000 and inflictor:WorldSpaceCenter() or hips
 end
 return pos
end

-- Living NPCs -----------------------------------------------------------------------------------------------------
-- Only the characters spawned while the switch is on are the engine's to take (the user's limit for this round):
-- what stood in the map before stays as the game has it.
local existing=setmetatable({},{__mode='k'})
local function manage(npc)
 if existing[npc] then return false end
 if chars[npc] or not (IsValid(npc) and npc:IsNPC() and mmdhl.IsMMD(npc)) then return chars[npc]~=nil end
 local class=npc:GetClass() if class~='npc_citizen' and class~='npc_combine_s' then return false end
 -- What kind of character it is, drawn once: a weak one goes down sooner, a timid one cowers from a blow, a nimble
 -- one dives when shot at twice (a soldier more often than a citizen).
 local citizen=class=='npc_citizen'
 chars[npc]={npc=npc,felt=0,timid=citizen,weak=math.Rand(0,1)<(citizen and M.WEAK_SHARE or M.WEAK_SHARE*.3),
  dodges=math.Rand(0,1)<(citizen and M.DIVE_SHARE or M.DIVE_SHARE*2),hurt={}}
 if setting('npcs',2)>0 then E.Claim(npc) end
 return true
end
M.Manage=function(npc) return M.active and manage(npc) or false end
local function created(ent)
 if not (IsValid(ent) and ent:IsNPC()) then return end
 -- The Hotloader makes it its own a moment after the game made it.
 for _,wait in ipairs({.3,1.5}) do timer.Simple(wait,function() if M.active and IsValid(ent) then manage(ent) end end) end
end
local function takeable(npc)
 if not (chars[npc] and npc:IsNPC() and mmdhl.IsMMD(npc)) then return false end
 if npc:Health()<=0 or byNPC[npc] or IsValid(npc:GetParent()) then return false end
 -- A dancer keeps dancing (the Advanced MMD Animation Player moves it; its own table says so from the tick the dance
 -- starts, its networked flag a tick later), and a character posed by hand stays posed.
 if npc:GetNW2Bool('MMDVMDNPCDancing',false) or npc.MMDVMDNPCProxy then return false end
 if MMDVMDNPC and istable(MMDVMDNPC.Playbacks) and MMDVMDNPC.Playbacks[npc] then return false end
 if hook.Run('MMDHLActiveCanTake',npc)==false then return false end
 return true
end
-- Body shapes for a character that plays its own animation: shadows on its bones, and its box out of the physics
-- (the box still answers traces, blocks players and moves the NPC).
local function dropShapes(c)
 if c.set then B.Remove(c.set) c.set=nil end
 local npc=c.npc
 if c.hull~=nil and IsValid(npc) then local hull=npc:GetPhysicsObject() if IsValid(hull) then hull:EnableCollisions(c.hull) end end
 c.hull=nil
end
-- The bones of a living character's 18 bodies, looked up once; false when it has not all of them.
local function bonesOf(c)
 if c.bones then return true end
 local bones={}
 for i=0,17 do bones[i]=c.npc:LookupBone('ValveBiped.Bip01_'..M.BODIES[i]) if not bones[i] then return false end end
 c.bones=bones
 return true
end
local function boneOf(c,i)
 local m=c.npc:GetBoneMatrix(c.bones[i])
 if m then return m:GetTranslation(),m:GetAngles() end
 return c.npc:GetBonePosition(c.bones[i])
end
local function giveShapes(c)
 local npc=c.npc
 local rig=mmdhl.GetRig(npc) if not istable(rig) then c.noShapes=true return end
 local why
 rig,why=B.NPCPhysics(c,rig)
 if not rig then say(nil,'cannot fit NPC collision shapes: %s',tostring(why)) c.noShapes=true return end
 local body,bind=bodyFor(rig) if not body then c.noShapes=true return end
 if not bonesOf(c) then c.noShapes=true return end
 local set,why=B.Make(npc,rig,bind.masses,function(i) return boneOf(c,i) end)
 if not set then c.noShapes=true say(nil,'no shapes for NPC %d: %s',npc:EntIndex(),tostring(why)) return end
 B.SetMode(set,'shadow')
 c.set=set c.weight=bind.weight
 local hull=npc:GetPhysicsObject()
 if IsValid(hull) then c.hull=hull:IsCollisionEnabled() hull:EnableCollisions(false) end
end
local function pickShapes()
 local most,range=setting('shapes',8),setting('shape_range',1500)
 local players=player.GetAll()
 local list={}
 for npc,c in pairs(chars) do
  if not IsValid(npc) then chars[npc]=nil if c.set then B.Remove(c.set) end
  elseif not byNPC[npc] then
   if most>0 and not c.noShapes and takeable(npc) then
    local pos,near=npc:GetPos(),math.huge
    for _,p in ipairs(players) do local d=p:GetPos():DistToSqr(pos) if d<near then near=d end end
    list[#list+1]={c,math.sqrt(near),c.set~=nil}
   elseif c.set then dropShapes(c) end
  end
 end
 local keep=M.PickShapes(list,most,range)
 for _,e in ipairs(list) do
  local c=e[1]
  if keep[c] and not c.set then giveShapes(c) elseif not keep[c] and c.set then dropShapes(c) end
 end
end

local function hideNPC(st)
 local npc=st.npc if not IsValid(npc) then return end
 npc:SetNoDraw(true) npc:DrawShadow(false)
end
local function takeNPC(c)
 local npc=c.npc
 local rig=mmdhl.GetRig(npc) if not istable(rig) then return nil,'no rig' end
 if driven>=setting('max',6) then return nil,'too many' end
 local visual=rig local why
 rig,why=B.NPCPhysics(c,visual) if not rig then return nil,why end
 local rag=ents.Create('prop_ragdoll') if not IsValid(rag) then return nil,'no entity' end
 rag:SetModel(rig.model or npc:GetModel()) rag:SetPos(npc:GetPos()) rag:SetAngles(npc:GetAngles()) rag:SetSkin(npc:GetSkin())
 for _,g in ipairs(npc:GetBodyGroups() or {}) do rag:SetBodygroup(g.id,npc:GetBodygroup(g.id)) end
 rag.DoNotDuplicate=true
 rag:Spawn() rag:Activate()
 if rag:GetPhysicsObjectCount()~=18 then rag:Remove() return nil,'not 18 bodies' end
 local velocity=npc:GetVelocity()
 -- Place the entire new carrier before any limb can collide with another
 -- limb still at its spawn pose. Seed physical and native motion from the NPC.
 for i=0,17 do
  local p=rag:GetPhysicsObjectNum(i)
  p:EnableMotion(false) p:EnableCollisions(false)
 end
 for i=0,17 do
  local p=rag:GetPhysicsObjectNum(i)
  local bone=rag:TranslatePhysBoneToBone(i)
  if rig~=visual then bone=npc:LookupBone(rag:GetBoneName(bone)) or bone end
  local matrix=npc:GetBoneMatrix(bone)
  if matrix then p:SetPos(matrix:GetTranslation(),true) p:SetAngles(matrix:GetAngles())
  else local pos,a=npc:GetBonePosition(bone) if pos then p:SetPos(pos,true) p:SetAngles(a) end end
  p:SetVelocityInstantaneous(velocity) p:SetAngleVelocityInstantaneous(vector_origin)
 end
 -- Carry the gaze angles, not the old entity's bone/PMX ownership records.
 local eyes=c.eyeControl
 local gazeYaw,gazeUp=eyes and eyes.eyeYaw,eyes and eyes.eyeUp
 -- A flinching NPC hands over its underlying face, not its transient hit weights.
 if c.hitFace then F.ReleaseLiving(c) end
 if c.eyeControl then F.ReleaseEyes(c.eyeControl) c.eyeControl=nil end
 -- The character's look and its drawn model go to the body as they go to a corpse (actors.lua).
 if mmdhl.InheritCorpse then mmdhl.InheritCorpse(npc,rag) end
 rag:SetNW2Int('MMDHLCollisionFlags',npc:GetNW2Int('MMDHLCollisionFlags',mmdhl.CollideDefault or 0))
 rag:SetNW2String('MMDHLSecondaryBackend',npc:GetNW2String('MMDHLSecondaryBackend','reference'))
 rag:SetNW2Int('MMDHLNativeBodyCount',rag:GetPhysicsObjectCount())
 if rig~=visual then
  rag:SetNW2String('MMDHLRig',rig.key) rag.MMDHLBoundRig=rig
  if rag.MMDOptions then rag.MMDOptions.rigManifest=rig rag.MMDOptions.physicsOverrides=rig.physicsOverrides end
 end
 -- How far over the ground its lower sole is in its animation: the engine's ground is raised by that under it
 -- (M.Lift), so the body stands where the character stood. The sole: the lowest point of its feet's hulls as they
 -- are now (by the ankle alone a foot that is pitched in its animation read up to 1.3 units too high, and the body
 -- stood in the air: the first PoC run of the round); the ankle less its height over the sole where a rig has none.
 local lift
 local _,bind=bodyFor(rig)
 if D.On() then
  if bind and velocity:LengthSqr()<16^2 then D.SeatStandingFeet(rag,rig,bind) end
  D.FitSpawnArms(rag,rig)
 end
 if bind then
  local hulls=B.Shapes(rig)
  local low
  for _,i in ipairs({14,17}) do
   local p=rag:GetPhysicsObjectNum(i)
   local at,turn=p:GetPos(),p:GetAngles()
   if hulls then
    for _,point in ipairs(hulls[i].points) do local v=LocalToWorld(point,angle_zero,at,turn) if not low or v.z<low.z then low=v end end
   elseif not low or at.z-bind.ankle<low.z then low=Vector(at.x,at.y,at.z-bind.ankle) end
  end
  local ground=groundUnder(low.x,low.y,low.z+bind.ankle)
  lift=M.Lift(ground and low.z-ground or nil,bind.sole)
  -- And how far ahead of its ankles its hips are, the way it faces: the engine leans as much (M.StanceLean).
  local hips,l,r=rag:GetPhysicsObjectNum(0):GetPos(),rag:GetPhysicsObjectNum(14):GetPos(),rag:GetPhysicsObjectNum(17):GetPos()
  local yaw=math.rad(npc:GetAngles().y)
  local fx,fy=math.cos(yaw),math.sin(yaw)
  local amount=M.StanceLean((hips.x-(l.x+r.x)*.5)*fx+(hips.y-(l.y+r.y)*.5)*fy)
  c.lean=amount>0 and {amount=amount,x=fx,y=fy} or nil
 end
 local st,why=take(rag,'npc',velocity,lift,c)
 if not st then rag:Remove() return nil,why end
 if setting('debug',0)~=0 then
  local head,hips,foot=rag:GetPhysicsObjectNum(3):GetPos(),rag:GetPhysicsObjectNum(0):GetPos(),rag:GetPhysicsObjectNum(14):GetPos()
  say(st,'an NPC moving at %.0f: head %.0f over the hips, the hips %.0f over a foot (the bind pose: %.0f, %.0f)',velocity:Length(),head.z-hips.z,hips.z-foot.z,
   st.bind.frames[3][3]-st.bind.frames[0][3],st.bind.hips)
 end
 st.npc=npc st.char=c st.faceCue=c.lastCue st.look=c.hitFocus byNPC[npc]=st st.npcAt=CurTime()
 st.eyeYaw,st.eyeUp,st.eyeTime=gazeYaw,gazeUp,st.npcAt
 -- The body is its NPC's own to the game's traces (an entity's traces pass what it owns, as they pass its shapes):
 -- the server sets an NPC's feet on what is under them, and the waiting NPC's would step onto the body that stands
 -- in for it (a foot 16 units up in the pose its picture then went back to: the round's fifth PoC run).
 rag:SetOwner(npc)
 -- The weapon it holds goes with the body (active_weapon.lua).
 G.Take(st)
 -- Its shapes go where the engine has the body now; one without any gets them here. What props had pushed into
 -- them just before goes on to the engine's body.
 c.set=shape(st,npc,c.set) c.weight=st.bind.weight
 if c.push and c.pushAt and CurTime()-(c.feltAt or 0)<.3 then
  local j=c.push*.0254
  N.Push(st.id,c.pushAt.x,c.pushAt.y,c.pushAt.z,j.x,j.y,j.z)
 end
 c.push=nil c.pushAt=nil c.felt=0
 st.was={solid=npc:IsSolid(),move=npc:GetMoveType(),nodraw=npc:GetNoDraw()}
 npc:SetNotSolid(true) npc:SetMoveType(MOVETYPE_NONE) npc:SetCondition(COND_FREEZE)
 npc:SetNW2Bool('MMDHLActiveTaken',true)
 -- Hidden a moment later: the drawn model is handed to the body when the body reaches the client, and an NPC
 -- hidden before that would have it torn down first (instances.lua).
 timer.Simple(.1,function() if byNPC[npc]==st then hideNPC(st) end end)
 N.Balance(st.id) leanNow(st)
 hook.Run('MMDHLActiveTaken',npc,rag)
 return st
end
-- Where a waiting NPC is put for its body as it is: under the hips, on the ground as its own box rests there
-- (M.STAND_OVER; an inch over it, as in the second round, it stayed an inch up until it next walked), facing as the
-- hips face.
local function stance(st)
 local npc=st.npc
 local at=st.bodies[0]:GetPos()
 local a=st.bodies[0]:GetAngles()
 local yaw=M.Facing(st.bind,a.p,a.y,a.r) or npc:GetAngles().y
 local z=groundUnder(at.x,at.y,at.z) or at.z-st.bind.hips-st.bind.ankle-(st.raised or 0)
 return at.x,at.y,z+M.STAND_OVER,yaw
end
-- The waiting NPC keeps its middle near its body's hips (what aims at the NPC aims at the body): moved when the hips
-- have gone M.NPC_FOLLOW from where it waits, not every tick, and not while its way back waits for it to have
-- stood still (goBack asks every tick). st.npcAt: when it was last moved.
-- Its pose is the server's to say, and for M.NPC_SETTLED seconds after a move it is not the pose of where the NPC
-- is: the server keeps an animating entity's bones for a tenth of a second and does not make them again when the
-- entity is moved, and it holds a foot the animation has planted to its place in the world, letting go of it
-- slowly (2.9 of 3.3 units were left after 0.135 s, none after 0.7).
M.NPC_FOLLOW,M.NPC_SETTLED=3,.6
local function follow(st,npc,x,y,z,now)
 if st.holdNPC and now-st.holdNPC<=2*engine.TickInterval()+.001 then return end
 vec:SetUnpacked(x,y,z)
 if npc:GetPos():DistToSqr(vec)>M.NPC_FOLLOW*M.NPC_FOLLOW then npc:SetPos(vec) st.npcAt=now end
end
-- The waiting NPC's own pose in its own frame: the place and the angles of the bone under each of the 18 bodies,
-- as the server has them where the NPC is: read where it has waited, before it is moved. It waits frozen, so this
-- is the pose it is seen in wherever it is then put. (Read after the move, as it was until the first run of the
-- package as built, the bones were those of where it had waited: the picture went to a pose 4 units from where the
-- NPC then stood, 2 up and 3.5 aside, and jumped there at the hand-back. Read an eighth of a second after the
-- move, as the second such run had it, one foot was still 3 units off.)
local function ownPose(st)
 local npc,rag=st.npc,st.ent
 local at,turn=npc:GetPos(),npc:GetAngles()
 local own=st.own or {} st.own=own
 for i=0,17 do
  local m=npc:GetBoneMatrix(rag:TranslatePhysBoneToBone(i))
  if not m then return nil end
  local p,a=WorldToLocal(m:GetTranslation(),m:GetAngles(),at,turn)
  local k=i*6
  own[k+1],own[k+2],own[k+3],own[k+4],own[k+5],own[k+6]=p.x,p.y,p.z,a.p,a.y,a.r
 end
 return own
end
-- Puts the waiting NPC where its body stands: there (stance), and so that the middle of its animation's feet is the
-- middle of the body's feet. By its hips, as in the second round, an NPC whose animation has its hips further ahead
-- of its feet than the engine stands was put back that much behind its own feet, every time (3 units in the PoC:
-- the user's "the NPC's reaction target are all a bit backward"). to: a table for the pose it has there (108
-- numbers). Returns whether its pose could be read (without it, it stands under the body's hips).
local function seat(st,to)
 local npc=st.npc
 local x,y,z,yaw=stance(st)
 local own=IsValid(st.ent) and ownPose(st) or nil
 local at,turn=Vector(x,y,z),Angle(0,yaw,0)
 local l,r=st.bodies[14],st.bodies[17]
 if own and IsValid(l) and IsValid(r) then
  -- (Its feet are bodies 14 and 17: numbers 85, 86 and 103, 104 of its pose.)
  local feet=LocalToWorld(Vector((own[85]+own[103])*.5,(own[86]+own[104])*.5,0),angle_zero,vector_origin,turn)
  local a,b=l:GetPos(),r:GetPos()
  local nx,ny=(a.x+b.x)*.5-feet.x,(a.y+b.y)*.5-feet.y
  if (nx-x)^2+(ny-y)^2<900 then at.x,at.y=nx,ny end
 end
 npc:SetPos(at) npc:SetAngles(turn) st.npcAt=CurTime()
 if not own then return false end
 if to then
  for i=0,17 do
   local k=i*6
   vec:SetUnpacked(own[k+1],own[k+2],own[k+3]) ang:SetUnpacked(own[k+4],own[k+5],own[k+6])
   local p,a=LocalToWorld(vec,ang,at,turn)
   to[k+1],to[k+2],to[k+3],to[k+4],to[k+5],to[k+6]=p.x,p.y,p.z,a.p,a.y,a.r
  end
 end
 return true
end
-- Puts the NPC back where the body stands and ends the body. placed: the NPC stands there already (its picture has
-- just gone over to its pose).
local function handBack(st,why,placed)
 local npc,rag=st.npc,st.ent
 if st.npc and byNPC[st.npc]==st then byNPC[st.npc]=nil end
 local c=st.char
 if c then
  c.nextIdleCheck=0
  if IsValid(npc) and st.eyeYaw and setting('eyes',1)~=0 and setting('face',1)~=0 then
   c.eyeControl={ent=npc,livingEyes=true,eyeYaw=st.eyeYaw,eyeUp=st.eyeUp,eyeTime=CurTime(),updated=CurTime()}
  end
 end
 if IsValid(npc) then
  if not placed and IsValid(rag) then
   seat(st)
  elseif not placed then
   -- Its body is gone (a tool removed it): it stands on the ground under where it waited, which under a body that
   -- lay was below the floor.
   local p=npc:GetPos()
   local z=groundUnder(p.x,p.y,p.z+st.bind.hips+st.bind.ankle)
   if z and z+M.STAND_OVER>p.z then npc:SetPos(Vector(p.x,p.y,z+M.STAND_OVER)) end
  end
  npc:SetNotSolid(not st.was.solid) npc:SetMoveType(st.was.move)
  npc:SetNoDraw(st.was.nodraw) npc:DrawShadow(true)
  -- Its weapon is its own again, or lies where it fell (active_weapon.lua), and its hands are its own.
  G.Back(st)
  if c then G.OwnHands(c,npc) end
  npc:SetNW2Bool('MMDHLActiveTaken',false)
  -- The drawn model goes back the way it came (instances.lua hands it from a former actor). The body stops naming
  -- the NPC as its own former actor and is hidden, or the two would hand the model to and fro until the body goes,
  -- and whichever had it last would decide: after a short takeover the NPC stayed unseen (the fifth PoC run).
  if IsValid(rag) then
   rag:SetNW2Entity('MMDHLFormerActor',NULL) rag:SetNoDraw(true) rag:DrawShadow(false)
   npc:SetNW2Entity('MMDHLFormerActor',rag) npc:SetNW2Int('MMDHLFormerGeneration',rag:GetNW2Int('MMDHLGeneration',0))
  end
  npc:SetCondition(COND_UNFREEZE)
  -- Its shapes follow its animation again (the next choice of who carries shapes may take them away). One taken
  -- before it carried any has the body's.
  if c and c.set then
   if bonesOf(c) then
    B.SetMode(c.set,'shadow') B.Park(c.set,false)
    local hull=npc:GetPhysicsObject() if IsValid(hull) then if c.hull==nil then c.hull=hull:IsCollisionEnabled() end hull:EnableCollisions(false) end
   else B.Remove(c.set) c.set=nil end
  end
  hook.Run('MMDHLActiveReturned',npc,why)
 elseif c and c.set then B.Remove(c.set) c.set=nil end
 st.npc=nil
 say(st,'handed back (%s)',tostring(why))
 forget(st)
 if IsValid(rag) then
  mark(rag,nil)
  rag:SetNotSolid(true)
  -- Removed a moment later: the client takes the drawn model over from it first.
  timer.Simple(.3,function() if IsValid(rag) then rag:Remove() end end)
 end
end
-- Steady on its feet: before the NPC is put back, its picture goes from the pose the engine has to the pose the
-- NPC's own animation has where it will stand, so that nothing jumps when the two change places (the user's report
-- of 2026-12-02: "teleports back to the original source engine pose when it ends"). The NPC waits frozen, so the
-- pose it has there is the pose it will be seen in.
-- That pose is read once, where the NPC has waited, and placed where it will stand (seat, ownPose). An NPC that was
-- moved a moment ago does not have the pose of where it is yet (follow): it is held still, and this is asked again
-- every tick until it has stood for M.NPC_SETTLED seconds. A steady body's NPC has, as a rule: it follows by steps.
local function goBack(st,now)
 local npc=st.npc
 local seconds=setting('blend',.35)
 if not IsValid(npc) or seconds<=0 then handBack(st,'steady') return end
 if now-(st.npcAt or 0)<M.NPC_SETTLED then st.holdNPC=now return end
 local to=st.returnTo or {} st.returnTo=to
 if not seat(st,to) then handBack(st,'steady',true) return end
 local from=st.returnFrom or {} st.returnFrom=from
 for k=1,108 do from[k]=poseOut[k] end
 -- For as long as the two poses are apart (M.BlendTime; the user's request of 2026-12-02): a character that stands
 -- as its animation does is back in a moment, one that leans or has an arm out takes its time.
 local far,turn=M.PoseApart(from,to)
 st.phase='return' st.phaseAt=now st.returnFor=M.BlendTime(far,turn,seconds)
 -- (A driven body is taken to the blended pose by the game's physics; the engine no longer has its parts from it.)
 D.Sync(st,false)
 say(st,'its picture goes back to its animation in %.2f s (%.1f units and %.0f degrees apart)',st.returnFor,far,turn)
end
-- A body on its way back that is hit, pulled or pushed again: the engine has it from where its picture is.
function resume(st)
 if st.phase~='return' or not st.id then return end
 -- (A driven body: from where the game's physics has it.)
 local pose=st.host and readBodies(st,flatNow) and flatNow or st.shown
 local ok=pose and N.Renew(st.id,pose,math.Rand(0,1))
 if ok then afresh(st) end
 if st.host then st.sync=false D.Sync(st,true) end
 N.Balance(st.id) leanNow(st)
 st.phase='react' st.phaseAt=CurTime() st.hitAt=CurTime() st.quietAt=nil
 if st.set then st.set.centres=nil end
end
-- The NPC of a driven body died: the body is its corpse now.
local function died(st)
 F.Release(st)
 local npc,rag=st.npc,st.ent
 -- The weapon it still holds falls from the body's hand (before the game's own death code looks for one to drop).
 G.Event(st,'dead') st.gun=nil
 if st.npc and byNPC[st.npc]==st then byNPC[st.npc]=nil end
 st.npc=nil st.kind='corpse' st.threat=nil
 -- (A corpse is nobody's.)
 if IsValid(rag) then rag:SetOwner(NULL) end
 -- Its shapes go on with the body until that is let go: the NPC goes in a moment, and what it owns with it.
 local c=st.char st.char=nil
 if c then if IsValid(npc) then chars[npc]=nil end if c.set and c.set~=st.set then B.Remove(c.set) end c.set=nil end
 if st.set and IsValid(rag) then B.Rehome(st.set,rag,npc) end
 -- The game says an NPC died before it says the hit landed: the hit that killed it is reacted to here.
 local pending=st.pending st.pending=nil
 if pending and st.id then react(st,pending.kind,pending.pos,pending.force,pending.amount,pending.attacker,0,pending.shaped,pending.bits,pending.ammo,pending.carrierDamage) end
 if IsValid(rag) then
  rag:SetNW2String('MMDHLActiveKind','corpse')
  -- It is a body of the game's like any other from here, and the duplicator and saves copy it (ADR 0378): only while
  -- it stood in for a living NPC was it left to the NPC.
  rag.DoNotDuplicate=nil
  -- (Its dying is the engine's: EEER's own death motion and stiffness are not started for it.)
  if st.id then E.Dying(rag) end
  -- What the game tells add-ons when an NPC leaves a body (the bodygroup destruction marks it, the Hotloader binds it).
  if IsValid(npc) then hook.Run('CreateEntityRagdoll',npc,rag) end
  rag:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
  st.corpse=true
 end
 -- It leaves no body of its own (its damage was marked so) and would wait hidden: it goes, once the game's own
 -- death code has run.
 if IsValid(npc) then SafeRemoveEntityDelayed(npc,.1) end
 if st.id then
  -- Killed by something the body did not react to (poison, a script): limp.
  if st.phase~='limp' then limp(st) st.phase='limp' st.phaseAt=CurTime() st.quietAt=nil end
  N.Dead(st.id,true)
  if st.host then D.Support(st,true) end
  say(st,'its NPC died')
 else
  -- It lay as the game's ragdoll already: that is its corpse.
  say(st,'its NPC died as it lay')
  local keep=setting('corpse_time',30)
  if keep>0 and IsValid(rag) and not GetConVar('ai_serverragdolls'):GetBool() then
   timer.Simple(keep,function() if IsValid(rag) and not actors[rag] then rag:Remove() end end)
  end
  if IsValid(rag) then mark(rag,nil) G.BodyHands(st,nil,CurTime(),true) end
  forget(st)
 end
end

-- Getting up ------------------------------------------------------------------------------------------------------
-- A character that lies and lives gets up by a motion: Half-Life 2's characters have none for it, so it is the
-- engine's playroom's own, from its front or from its back as it lies, made for the body it is played on with its
-- hands and feet planted (the module's GetUp; its learned get-up, getup.net, brought none of 48 lying bodies of ours
-- to its feet, and being drawn up by the chest, the first round's way, looked like a puppet lifted: it is only what
-- is left when a body has no such motion). The engine takes the body again as it lies and holds every part on the
-- motion (rise); when it is over the body gets a fresh agent standing where it stands, and the picture is faded from
-- the motion's last pose to that one (risen). The fresh agent is what makes it stay up: the engine's balance does
-- not hold a body it has already lost (the module's Renew: 3 of 24 helped-up bodies stayed up without, 23 with). For
-- its first moment the fresh agent is held by the chest where it stands (45 of 48 stayed up without the hold, 48
-- with).
local function rise(st,now)
 D.FloorMotion(st,false)
 if not st.id then
  -- (On the ground itself: a living character's lift comes back when it stands, risen.)
  local ok,why=engage(st,nil,0)
  if not ok then
   -- No place among the driven bodies now: it lies on and tries again a second later.
   st.quietAt=now-math.max((st.getup or setting('getup',2))-1,0)
   say(st,'cannot get up yet: %s',tostring(why))
   return
  end
 end
 local id=st.id local bind=st.bind
 local hips=st.bodies[0]:GetPos()
 local traced=groundUnder(hips.x,hips.y,hips.z)
 local ground=traced or hips.z
 st.lift=0
 if (st.raised or 0)~=0 then W.Raise(st,0) end
 N.StopTask(id) N.Send(id,'stopAllBehaviours')
 st.phase='rise' st.phaseAt=now st.riseGround=ground st.quietAt=nil
 -- By the engine's own get-up motion for how it lies, where the module has one: from the pose the body lies in as
 -- the game has it (a fresh agent's first steps pull a lying pose into the engine's own joints).
 local seconds,clip=N.GetUp(id,readBodies(st,flatNow) and flatNow or nil,traced)
 if seconds then
  -- (A clip holds every part: the engine moves by itself, and a driven body is taken to where the clip has it.)
  if st.host then st.sync=false end
  st.clip=true st.riseFor=seconds
  say(st,'getting up from its %s (%.1f s)',clip==1 and 'back' or 'front',seconds)
  return
 end
 say(st,'no get-up motion (%s): helped up by its chest',tostring(clip))
 local chest=bind.frames[2][3]-bind.sole
 local anchor=Vector(hips.x,hips.y,ground+chest+2)
 local at=st.bodies[2]:GetPos()
 N.Leash(id,10,at.x,at.y,at.z,anchor.x,anchor.y,anchor.z,at:Distance(anchor))
 st.clip=nil st.riseFrom=at:Distance(anchor) st.riseAnchor=anchor
end
local function risen(st,keepGrip)
 local id,bind,now=st.id,st.bind,CurTime()
 -- On the ground under where it hangs now, not where it lay: drawn up beside a kerb, a body stood at the height of
 -- the lower side had its feet in the higher one, and the engine threw it 9 inches up (the packaged PoC run). The
 -- highest of the ground under its hips and under each foot, so that no foot starts inside a step.
 local ground=groundUnder(poseOut[1],poseOut[2],poseOut[3]) or st.riseGround or poseOut[3]-bind.hips-bind.ankle
 local yaw=M.Facing(bind,poseOut[4],poseOut[5],poseOut[6]) or st.ent:GetAngles().y
 -- A recovered body stands on the map until animation takes over again.
 st.lift=0
 if (st.raised or 0)~=0 then W.Raise(st,0) end
 M.Place(bind,bind.stand,poseOut[1],poseOut[2],ground,yaw,flatNow)
 M.SeatRise(bind,st.rig,flatNow,groundUnder,1)
 local ok,why=N.Renew(id,flatNow,math.Rand(0,1))
 -- (A fresh agent moves by itself, as one that got up by a clip did.)
 if st.host and (ok or st.clip) then st.sync=false end
 if not ok then
  -- No fresh agent: the balance is tried on the body as it hangs.
  say(st,'renew: %s',tostring(why)) N.Unleash(id,-1)
  D.Sync(st,true)
 else
  -- The picture goes from the hanging pose to the standing one, for as long as the two are apart (M.BlendTime).
  local from=st.blendFrom or {} st.blendFrom=from
  for k=1,108 do from[k]=poseOut[k] end
  st.blendAt=now
  local far,turn=M.PoseApart(from,flatNow)
  st.blendFor=M.BlendTime(far,turn,M.BLEND_TIME)
  afresh(st)
  if not keepGrip then unpull(st) end
  -- A driven body is taken to the standing pose while the picture goes there, and the game's physics has the say
  -- again once it is there.
  D.Sync(st,now+st.blendFor)
 end
 N.Balance(id) leanNow(st)
 if ok then
  -- Held by the chest where it stands while the balance finds its feet (before: the tick lets go).
  local k=2*6
  N.Leash(id,10,flatNow[k+1],flatNow[k+2],flatNow[k+3],flatNow[k+1],flatNow[k+2],flatNow[k+3],M.STEADY_REACH)
  st.steadyUntil=now+M.STEADY_TIME
 end
 st.phase='react' st.phaseAt=now st.hitAt=now st.quietAt=nil st.clip=nil
 say(st,'on its feet')
 return ok
end
function M.Wake(ent,ply)
 if not (M.active and N and not existing[ent] and M.Carrier(ent)) then return false end
 if actors[ent] then return true end
 local st,why=take(ent,'dummy')
 if not st then
  if IsValid(ply) then ply:ChatPrint('[Model Hotloader] '..tostring(why)) end
  return false
 end
 shape(st,ent)
 st.health=setting('health',100) st.full=st.health
 -- One that lies on the ground gets up by the get-up motion at once; one that stands or hangs (posed, held up,
 -- dropped) is the balance's.
 local hips=st.bodies[0]:GetPos()
 local ground=groundUnder(hips.x,hips.y,hips.z)
 if ground and (hips.z-ground)/math.max(st.bind.hips+st.bind.ankle,1)<M.DOWN_UPRIGHT then rise(st,CurTime()) else N.Balance(st.id) end
 hook.Run('MMDHLActiveWoken',ent,ply)
 return true
end
function M.Rest(ent)
 local st=actors[ent] if not (st and st.kind=='dummy') then return false end
 if not st.id then
  -- It lies as the game's ragdoll already: it only stops getting up.
  mark(ent,nil) forget(st)
  return true
 end
 limp(st) unpull(st)
 st.phase='limp' st.phaseAt=CurTime() st.quietAt=nil st.rested=true
 return true
end

-- The physics gun -------------------------------------------------------------------------------------------------
-- A placed body (the rounds before the fourth, mmdhl_active_ragdoll_drive 0) has nothing for the gun to hold: the
-- gun pulls the engine's part it is aimed at toward the beam's end with a spring, as the engine's own playroom
-- drags a character, for as long as the player keeps firing.
-- A driven body is the game's own physics', and the gun holds it by the body it is aimed at, as it holds any
-- ragdoll: the point aimed at goes with the beam's end (active_drive.lua's hold; st.drag.body, .at, .to, .most), and
-- the rest of the body is drawn along by the game's own joints with the weight the engine's parts have. What the
-- character does meanwhile goes by whether it is on its feet:
--  * on its feet it keeps its balance (gunHold; st.drag.stand): held still it stands, drawn along it leans and
--    steps after the beam, and when the beam goes faster than it can it loses its feet;
--  * off its feet, lifted, fallen or taken where it lay, it lets itself be carried and hangs (gunCarry; D.Held,
--    st.carried);
--  * and a carried one that is set down so that it could stand gets a fresh agent on its feet, as one that got up
--    does, and keeps its balance again (gunStand).
-- Which of the two it is is looked at every tick after the engine's word (gunMode).
-- Either way the wheel is the beam's length, and the gun's other button leaves the part where it is (a driven
-- body's is frozen, as the gun freezes a prop) until the body is taken again or the player reloads the gun at it. A
-- body that lies as the game's ragdoll is the gun's as any ragdoll is.
local function onItsFeet(st)
 local up=st.upright or 1
 return st.phase=='react' and not st.swim and not st.rolling and st.onFeet~=false and up>=M.GUN_UP and up<=M.GUN_LIFTED
end
-- Whether a carried body is where it could stand (st.upright, st.trunk and st.speed are the last tick's).
local function standable(st,release,stepping)
 if st.phase~='react' or st.swim or st.dead then return false end
 local up,trunk,speed=st.upright or 0,st.trunk or 0,st.speed or 0
 local surface
 if release or stepping then
  -- A carried agent or a stepping foot can briefly leave the native balance state.
  local hip,head=st.bodies[0],st.bodies[3]
  if not IsValid(hip) or not IsValid(head) then return false end
  local at=hip:GetPos();surface=groundUnder(at.x,at.y,at.z)
  if not surface then return false end
  up=(at.z-surface)/math.max(1,st.bind.hips+st.bind.ankle)
  local spine=head:GetPos()-at
  trunk=spine.z/math.max(spine:Length(),1) speed=hip:GetVelocity():Length()
 end
 local d=st.drag
 if release and stepping and d and d.stand and d.free and not d.view and up>=M.GUN_STAND_LOW and up<=M.GUN_STAND_HIGH and trunk>=.58 then
  -- A release between two foot samples, or in the blend just after a verified
  -- set-down, keeps that support while the hips are still over the floor.
  if (d.footAt and CurTime()-d.footAt<=.20) or (st.planted and d.stoodAt and CurTime()-d.stoodAt<=.6) then
   return true,surface,not st.planted and not st.onFeet
  end
 end
 if up<(release and .43 or M.GUN_STAND_LOW) or up>M.GUN_STAND_HIGH
  or trunk<((release or stepping) and .58 or M.GUN_TRUNK) or speed>(stepping and M.GUN_STAND_MOST or M.GUN_SLOW) then return false end
 -- A dangling body can pass through standing height as the player lifts it. Its soles,
 -- including a heel on a step, must actually be within reach of a supporting surface.
 if not readBodies(st,flatNow) then return false end
 local _,left,right=M.SupportGap(st.bind,st.rig,flatNow,groundUnder,true)
 if not left or not right then
  -- Earlier rigs may have no foot hull. Use their fitted ankle-to-sole height.
  local function ankleGap(i)
   local k=i*6 local z=groundUnder(flatNow[k+1],flatNow[k+2],flatNow[k+3])
   return z and flatNow[k+3]-st.bind.ankle-z
  end
  left=left or ankleGap(14) right=right or ankleGap(17)
  if not stepping and (not left or not right) then return false end
 end
 if stepping then
  local reach=math.max(3,st.bind.ankle*.95)+math.max(0,st.raised or 0)
  -- Once walking, a planted foot can be replaced by the other one within a
  -- step. Either sole can bear weight while its partner crosses a curb.
  if d and d.stand and d.free then
   reach=math.max(reach,math.min(10,st.bind.hips*.24))
   if d.footAt and up<=1.18 and speed<110 then reach=math.max(reach,st.bind.hips*.4) end
  end
  if (left and left>=-4 and left<=reach) or (right and right>=-4 and right<=reach) then return true,surface end
  -- A level upper-body grip can keep the hips at standing height even if a
  -- failed recovery step tucked both knees. The floor is still in leg reach.
  -- This is only available after the same grip established a foothold.
  local gap=math.min(left or math.huge,right or math.huge)
  if d and d.stand and d.free and not d.view and d.footAt and d.body and d.body<12
   and up>=.62 and up<=1.18 and speed<110 and gap>reach and gap<st.bind.hips*.85 then
   return true,surface,true
  end
  return false,surface
 end
 local low=math.min(left,right)
 return low>=-3 and low<=2 and math.max(left,right)<=math.max(4,st.bind.hips*.15)
end
-- Both the clicked point and the angular target belong to the same physics bone,
-- including the pelvis. The rest of the ragdoll follows through its joints.
local function gunBody(st,d)
 if st.host then D.Grip(st,d.grab) end
 return d.grab
end
local function rememberGrip(d,body)
 local view=d.ply:EyeAngles()
 local a=body:GetAngles()
 d.pickYaw=view.y d.lastView=Angle(view.p,view.y,view.r)
 d.relative=Angle(a.p,math.AngleDifference(a.y,view.y),a.r)
 d.angle=Angle(a.p,a.y,a.r)
end
-- On its feet: the game's physics has the point, at a pace the character has a chance at, and the character has its
-- balance: nothing of the engine's is stopped.
local function gunHold(st,d,now)
 if st.carried then D.Held(st,false) st.carried=nil end
 local b=gunBody(st,d)
 d.body,d.stand,d.most,d.easeAt,d.modeAt,d.offAt,d.onAt=b,true,M.GUN_STAND_MOST,nil,now,nil,nil
 -- Up and down it is the engine's (st.drag.free) until the beam's end goes beyond the band (pulled), counted from the
 -- beam's height in the first tick.
 d.free,d.z0,d.zAt=true,nil,nil
 d.standHeight=nil d.groundZ=nil d.footAt=nil d.footCheck=nil
 if not d.view then st.contactHang=nil end
end
-- Off its feet: the game's physics has the point, and the character hangs from it.
local function gunCarry(st,d,now)
 -- (Just taken off its feet, the point keeps the slower pace until it has caught up with the beam's end: pulled.)
 if d.stand then d.easeAt=now else d.easeAt,d.most=nil,nil end
 d.body,d.stand,d.modeAt,d.offAt,d.onAt,d.free,d.zAt=gunBody(st,d),nil,now,nil,nil,nil,nil
 -- (A limp body, dying or put down, hangs as it is: the engine is told nothing.)
 if st.phase~='limp' then
  if (st.fatigue or 0)<1 and not st.carried then D.Held(st,true) end
  st.carried=true
 end
end
local function startPull(st,ply,at,physBone)
 if not st.id then return false end
 D.FloorMotion(st,false)
 st.shotMotion=nil
 if st.drag and st.drag.ply==ply then return true end
 if st.phase=='return' then resume(st) end
 local began=st.holdAt or CurTime()
 unpull(st,st.held==true)
 local pos=at or st.hips
 if st.host then
  if not readBodies(st,flatNow) then unpull(st) return false end
  local i=physBone and st.bodies[physBone] and physBone or M.NearestBody(flatNow,pos.x,pos.y,pos.z)
  local p=st.bodies[i]
  local d={ply=ply,reach=math.Clamp(ply:EyePos():Distance(pos),30,4000),grab=i,at=p:WorldToLocal(pos),to=Vector(pos)}
  rememberGrip(d,p)
  st.drag=d st.held=true st.holdAt=began
  claimGun(ply,st)
  if st.steadyUntil then st.steadyUntil=nil N.Unleash(st.id,-1) end
  local lay=st.phase=='rise' or st.phase=='floor'
  if lay then
   if st.clip then N.GetUpStop(st.id) st.clip=nil end
   N.Unleash(st.id,-1) st.phase='react' st.phaseAt=CurTime()
   D.Sync(st,true)
  end
  if not lay and ((onItsFeet(st) and (st.fatigue or 0)<1) or standable(st,false,true)) then gunHold(st,d,CurTime()) say(st,'held by its %s: it keeps its feet',M.BODIES[d.body])
  else gunCarry(st,d,CurTime()) say(st,'held by its %s: carried',M.BODIES[d.body]) end
  return true
 end
 local k=setting('pull',100)/100
 local part=N.Drag(st.id,pos.x,pos.y,pos.z,nil,pos.x,pos.y,pos.z,M.PULL*k,M.PULL_MOST*k)
 if not part then unpull(st) return false end
 local grab=physBone and st.bodies[physBone] and physBone or M.BODY_OF_PART[part]
 st.drag={ply=ply,reach=math.Clamp(ply:EyePos():Distance(pos),30,4000),part=part,grab=grab,at=st.bodies[grab]:WorldToLocal(pos)}
 rememberGrip(st.drag,st.bodies[grab])
 st.held=true st.holdAt=began
 claimGun(ply,st)
 -- The hold that steadies a character just helped up ends here.
 if st.steadyUntil then st.steadyUntil=nil N.Unleash(st.id,-1) end
 if st.phase=='rise' then
  if st.clip then N.GetUpStop(st.id) st.clip=nil end
  N.Unleash(st.id,-1) st.phase='react' st.phaseAt=CurTime()
 end
 say(st,'pulled by its part %d',part)
 return true
end
-- A placed body normally uses Delirium's spring. Rotation, an airborne hold or a pin needs
-- a physical pivot. Hand just this hold to Source, then return to the selected drive mode.
local function physicalGrip(st,d,now)
 if not d.part then return true end
 local hulls=st.set
 if hulls then B.Park(hulls,true) end
 loose(st)
 local ok,why=D.Begin(st)
 if not ok then
  fixed(st) if hulls then B.Park(hulls,false) end
  say(st,'physics gun pivot: %s',tostring(why)) return false
 end
 N.Undrag(st.id) d.part=nil st.placedGrip=true
 if onItsFeet(st) and (st.fatigue or 0)<1 then gunHold(st,d,now) else gunCarry(st,d,now) end
 return true
end
local function dropPull(st,now)
 local d=st.drag
 if d and d.part then N.Undrag(st.id) end
 if st.externalPin then
  unpull(st,true) st.held=true st.holdAt=st.holdAt or now
  return
 end
 local placed=st.placedGrip st.placedGrip=nil
 local stepping,needsPlant
 if d and d.stand and (d.walking or st.planted) and d.free and not d.view then
  local supported,_,reaching=standable(st,true,true)
  stepping,needsPlant=supported,reaching
 end
 if stepping then
  -- Time spent still under the beam is not time spent fallen. Let the next
  -- physical steps establish the released body's balance.
  st.quietAt=now
  if not st.onFeet then N.Balance(st.id) end
 end
 if (st.fatigue or 0)>=1 and not st.dead and st.kind~='corpse' then
  if stepping or standable(st,true) then
   st.standNow=needsPlant or (not stepping and not st.planted)
   st.quietAt=now
   say(st,'released exhausted on supporting feet: trying balance')
  else
   down(st,now)
   say(st,'released exhausted without footing: falling under game physics')
   return
  end
 end
 if placed then
  -- Sample the real bodies before resuming the engine's free step.
  D.Support(st,true) D.Before(st,now)
 elseif d and d.body and not d.stand and st.host and standable(st) then st.standNow=true end
 unpull(st)
 if placed and st.id then
  D.End(st) fixed(st)
  if st.set then B.Park(st.set,false) st.set.centres=nil end
 end
 st.hitAt=now
end
local function fatigue(st,now)
 if not st.held or not st.holdAt or st.dead or st.kind=='corpse' then return end
 local delay,duration=setting('fatigue_delay',3),setting('fatigue_time',5)
 local walking=st.drag and st.drag.walking and not st.externalPin and not st.frozen
 local dt=math.max(0,now-(st.loadTick or st.holdAt))
 st.loadTick=now
 -- A supported step can tire the held arm. Time carrying body weight tires
 -- the legs, and the feet start recovering as soon as they bear weight again.
 st.loadTime=math.max(0,(st.loadTime or 0)+(walking and -dt or dt))
 st.gripFatigue=M.HoldFatigue(now-st.holdAt,delay,duration)
 local value=M.HoldFatigue(st.loadTime,delay,duration)
 local was=st.fatigue or 0
 if value~=was then
  st.fatigue=value
  if was==0 then say(st,'physics gun resistance is fading') end
  -- Resistance is applied to the physical limbs in Drive.After. The axial muscles keep their strength.
  if value==1 then
   if st.drag and st.drag.body and st.drag.stand and not walking then gunCarry(st,st.drag,now) end
   D.Held(st,true)
   say(st,'exhausted: limbs resting, neck supported')
  elseif was==1 then
   N.StopTask(st.id)
   if st.carried then D.Held(st,true) else N.Balance(st.id) end
  end
 end
end
local function pulled(st,now)
 local d=st.drag
 if d then
  local ply=d.ply
  local gun=IsValid(ply) and ply:Alive() and ply:GetActiveWeapon()
  if gun and IsValid(gun) and gun:GetClass()=='weapon_physgun' and ply:KeyDown(IN_ATTACK) and setting('physgun',1)~=0 then
   local view=d.view or ply:EyeAngles()
   if not d.view then d.lastView=view end
   local ray=d.view and view:Forward() or ply:GetAimVector()
   local to=ply:EyePos()+ray*d.reach
   local right=ply:KeyDown(IN_ATTACK2)
   local yaw=view.y
   d.angle.p,d.angle.y,d.angle.r=d.relative.p,d.relative.y+yaw,d.relative.r
   if d.part and (d.grab>=12 or (st.fatigue or 0)>0 or d.view or math.abs(math.AngleDifference(yaw,d.pickYaw))>.05 or right or (st.fatigue or 0)>=1 or
     (st.onFeet~=nil and not onItsFeet(st) and now-st.born>=M.GUN_GRACE)) then physicalGrip(st,d,now) end
   if d.part then
    local k=setting('pull',100)/100
    N.Drag(st.id,to.x,to.y,to.z,nil,nil,nil,nil,M.PULL*k,M.PULL_MOST*k)
   elseif d.stand then
    -- Up and down a character on its feet is the engine's, and the beam's end takes it up or down only by what that
    -- has been raised or lowered since the gun took it beyond the band, from where the point was when it went beyond.
    d.z0=d.z0 or to.z
    local rise=M.GunRise(to.z-d.z0,math.max(M.GUN_BAND,d.reach*M.GUN_BAND_REACH))
    if rise==0 then d.free,d.zAt=true,nil
    else
     if not d.zAt then local p=st.bodies[d.body] d.zAt=IsValid(p) and p:LocalToWorld(d.at).z or to.z end
     d.free=nil to.z=d.zAt+rise
    end
   elseif d.easeAt then
    -- Just taken off its feet: the point is drawn no faster than before until it has caught up with the beam.
    local p=st.bodies[d.body]
    if not IsValid(p) or now-d.easeAt>=M.GUN_EASE or to:Distance(p:LocalToWorld(d.at))<=M.GUN_CAUGHT then d.easeAt,d.most=nil,nil end
   end
   d.to=to
   if d.body then
    if now>=(d.footCheck or 0) then
     d.footCheck=now+.06
     local planted,ground,reaching=standable(st,false,true)
     if planted then d.footAt=now d.groundZ=ground end
     d.reachStepAt=reaching and (d.reachStepAt or now) or nil
    end
    d.walking=d.stand and d.free and not d.view and d.footAt and now-d.footAt<M.GUN_OFF+.06 or false
    if d.walking then st.contactHang=nil end
   end
   st.hitAt=now
   -- The gun's other button: tied there (a driven body's held body is frozen where it is).
   if right and not d.right then
    if pulling[ply]==st then claimGun(ply,nil) end
    if d.body then
     D.Ungrip(st)
     local p=st.bodies[d.body]
     if IsValid(p) then p:SetVelocityInstantaneous(vector_origin) p:SetAngleVelocityInstantaneous(vector_origin) p:EnableMotion(false) end
     st.frozen=d.body
    end
    st.drag=nil st.tie=to
    -- (The trigger is still held: the gun does not take the body again until it has been let go, as the game's
    -- gun does not take again what it has just frozen. Without this a tie lasted one tick.)
    st.tiedBy=ply
    say(st,'tied')
   end
   d.right=right
  else
   dropPull(st,now)
  end
 elseif st.tie then
  st.hitAt=now
  local by=st.tiedBy
  if by and not (IsValid(by) and by:KeyDown(IN_ATTACK)) then claimedPress[by]=nil st.tiedBy=nil end
 end
end
-- A carried body on its feet again: a fresh agent standing where it hangs (risen), held by the gun as one that
-- never left its feet. In the tick's second half: risen works from this tick's pose.
local function gunStand(st,now)
 local d=st.drag
 D.Support(st,false)
 if st.carried then D.Held(st,false) st.carried=nil end
 if not risen(st,true) then gunCarry(st,d,now) return end
 gunHold(st,d,now) d.stoodAt=now
 say(st,'set on its feet: held by its %s',M.BODIES[d.body])
end
-- Which hold the gun has on a driven body, each tick after the engine's word.
local function gunMode(st,now)
 local d=st.drag
 if not d.body then return end
 if d.walking and st.blendAt and d.stoodAt and now-d.stoodAt<math.min(.7,(st.blendFor or 0)+.12) then return end
 if d.walking then
  d.offAt=nil
  if d.reachStepAt and now-d.reachStepAt>.18 and now>=(d.replantAfter or 0) and now-(st.faceHitAt or -100)>.7 then
   d.reachStepAt=nil d.replantAfter=now+1
   gunStand(st,now)
   return
  end
  -- The finite push-recovery task can give up after several steps even with
  -- a sole on the ground. Re-engage balance in the current physical pose.
  if st.onFeet==false and now>=(d.balanceAfter or 0) and now-(st.faceHitAt or -100)>.7 then
   d.balanceAfter=now+.3
   N.Balance(st.id)
  end
  return
 end
 if (st.fatigue or 0)>=1 then
  if now<(d.plantNext or 0) then return end
  d.plantNext=now+.08
  local seated=not d.view and not st.externalPin and not st.frozen and standable(st,true)
  if seated then
   d.plantAt=d.plantAt or now
   if not st.planted and now-d.plantAt>=.24 and now>=(d.retryPlant or 0) then
    st.planted=true st.contactHang=nil
    gunStand(st,now)
    if not d.stand then st.planted=nil d.retryPlant=now+1 end
   end
  else
   d.plantAt=nil
   -- Give the feet time to meet the planted pose while the get-up blends.
   if st.planted and (d.view or now-(d.stoodAt or 0)>.45) then
    st.planted=nil gunCarry(st,d,now)
    D.Held(st,true)
    D.Support(st,true) d.retryPlant=now+.65
   end
  end
  return
 end
 if d.stand then
  local up=st.upright or 1
  if (st.onFeet and up>=M.DOWN_UPRIGHT and up<=M.GUN_LIFTED) or now-(st.born or 0)<M.GUN_GRACE then d.offAt=nil return end
  d.offAt=d.offAt or now
  if now-d.offAt<M.GUN_OFF then return end
  if d.stoodAt and now-d.stoodAt<M.GUN_FAILED then d.failed=(d.failed or 0)+1 end
  gunCarry(st,d,now)
  say(st,'off its feet: carried by its %s',M.BODIES[d.body])
 else
  if not d.view and (d.failed or 0)<M.GUN_TRIES and now-d.modeAt>=M.GUN_AGAIN and standable(st) then d.onAt=d.onAt or now else d.onAt=nil end
  if d.onAt and now-d.onAt>=M.GUN_ON then gunStand(st,now) end
 end
end
local function physgun(ply,ent)
 if setting('physgun',1)==0 then
  if pulling[ply] then dropPull(pulling[ply],CurTime()) end
  claimedPress[ply]=nil return
 end
 if pulling[ply] or ent.MMDHLActivePart then return false end
 local st=actors[ent]
 local claimed=claimedPress[ply]
 if claimed and (ent~=claimed or (st and not st.dead and st.kind~='corpse')) then return false end
 if st then
  if not st.id then return end
  if st.dead or st.kind=='corpse' then finishCorpse(st,false) return end
  if st.tiedBy==ply or (st.drag and st.drag.ply~=ply) or (IsValid(st.stockHolder) and st.stockHolder~=ply) then return false end
  local tr=ply:GetEyeTrace()
  startPull(st,ply,tr.Entity==ent and tr.HitPos or nil,tr.Entity==ent and tr.PhysicsBone or nil)
  return false
 end
 if byNPC[ent] then return false end
 local c=chars[ent]
 if c and takeable(ent) then
  local tr=ply:GetEyeTrace()
  local taken=takeNPC(c)
  if taken then
   local at=tr.Entity==ent and tr.HitPos or nil
   local bone
   if at then
    -- The animated NPC answered with its box. Now trace the same beam against
    -- the visible ragdoll so a hand in front of the torso is actually selected.
    local depth=math.max(32,(taken.bind.hips+taken.bind.ankle)*2)
    local hit=util.TraceLine({start=ply:EyePos(),endpos=at+ply:GetAimVector()*depth,mask=MASK_SHOT,ignoreworld=true,
     filter=function(e) return e==taken.ent end,output={}})
    if hit.Entity==taken.ent and taken.bodies[hit.PhysicsBone] then at,bone=hit.HitPos,hit.PhysicsBone end
   end
   startPull(taken,ply,at,bone) return false
  end
 end
end
-- A loose tracked character is held by the stock gun. IsPlayerHolding can describe only
-- one physics object on a multi-body ragdoll. Keep the successful pickup until its matching drop.
local function stockPickup(ply,ent)
 if claimedPress[ply]==ent then claimedPress[ply]=nil end
 D.EndSettling(ent)
 local st=actors[ent]
 if st then st.stockHolder=ply st.stockReleasedAt=nil st.quietAt=nil end
end
local function stockDrop(ply,ent)
 local st=actors[ent]
 if st and st.stockHolder==ply then st.stockHolder=nil st.stockReleasedAt=nil st.quietAt=nil end
end
local function stockHeld(st,now)
 local holder=st.stockHolder
 if not holder then return false end
 local gun=IsValid(holder) and holder:Alive() and holder:GetActiveWeapon()
 if IsValid(gun) and gun:GetClass()=='weapon_physgun' then
  if holder:KeyDown(IN_ATTACK) or st.ent:IsPlayerHolding() then st.stockReleasedAt=nil
  else st.stockReleasedAt=st.stockReleasedAt or now end
  if not st.stockReleasedAt or now-st.stockReleasedAt<.3 then return true end
 end
 st.stockHolder=nil st.stockReleasedAt=nil
 return false
end
local wheelSpeed=GetConVar('physgun_wheelspeed')
local rotationSpeed=GetConVar('physgun_rotation_sensitivity')
local function command(ply,cmd)
 if claimedPress[ply] and cmd.KeyDown and not cmd:KeyDown(IN_ATTACK) then claimedPress[ply]=nil end
 local st=pulling[ply] if not st then return end
 local d=st.drag if not d or d.ply~=ply then pulling[ply]=nil return end
 local wheel=cmd:GetMouseWheel()
 if wheel~=0 then d.reach=math.Clamp(d.reach+wheel*(wheelSpeed and wheelSpeed:GetFloat() or 10)*M.PULL_WHEEL,30,4000) end
 if not (cmd.KeyDown and cmd:KeyDown(IN_ATTACK) and cmd:KeyDown(IN_USE)) then
  if d.view then ply:SetNW2Bool('MMDHLActiveRotating',false) end
  d.view=nil
  if cmd.GetViewAngles then d.lastView=cmd:GetViewAngles() end
  return
 end
 if not d.view then
  d.view=d.lastView
  ply:SetNW2Angle('MMDHLActiveGripView',d.view)
  ply:SetNW2Bool('MMDHLActiveRotating',true)
 end
 cmd:SetViewAngles(d.view)
 local dx,dy=cmd:GetMouseX(),cmd:GetMouseY()
 if dx==0 and dy==0 then return end
 if not d.adjusted then say(st,'rotating %s with the physics gun',M.BODIES[d.grab]) end
 d.adjusted=true
 local speed=rotationSpeed and rotationSpeed:GetFloat() or .05
 if ply.GetInfoNum then speed=ply:GetInfoNum('physgun_rotation_sensitivity',speed) end
 d.relative=M.GunMouse(d.relative,dx,dy,speed)
end
local function reload(_,ply)
 local tr=ply:GetEyeTrace()
 local st=actors[tr.Entity]
 if st and st.tie and st.id then
  if not st.frozen then N.Undrag(st.id) end
  dropPull(st,CurTime()) say(st,'untied')
 end
end
local function punt(ply,ent)
 D.EndSettling(ent)
 local st=actors[ent] if not (st and st.id) then return end
 if st.phase=='return' then resume(st) end
 -- (A driven body takes the gravity gun's punt as any ragdoll does, and the engine has it from the game.)
 if st.host then st.hitAt=CurTime() return end
 local tr=ply:GetEyeTrace() local at=tr.Entity==ent and tr.HitPos or st.hips
 st.shotMotion=nil
 local dir=ply:GetAimVector() local ns=90*setting('force',100)/100
 N.Push(st.id,at.x,at.y,at.z,dir.x*ns,dir.y*ns,dir.z*ns) st.hitAt=CurTime()
end
-- Not picked up by hand or by the gravity gun while the engine has it (the use key; VR's hands ask the same
-- question): its bodies are placed, not simulated.
local function pickup(_,ent) local st=actors[ent] if st and st.id then return false end end

-- What touches the shapes -----------------------------------------------------------------------------------------
-- A player who runs into a living character that plays its own animation shoves it (the user's choice of
-- 2026-12-02): the engine takes it with the push of the run. A player's velocity is the one of the tick before: in
-- the tick they meet, the NPC's box has stopped the player already.
local function shove(c,ply,speed,was,now)
 c.shovedAt=now
 local push=M.Shove(speed,setting('shove',250),setting('force',100)/100)
 if not push then return end
 local st=takeNPC(c)
 if not st then return end
 local dir=Vector(was.x,was.y,0) dir:Normalize()
 local at=st.bodies[2]:GetPos()
 N.Push(st.id,at.x,at.y,at.z,dir.x*push,dir.y*push,dir.z*push)
 st.hitAt=now
 say(st,'shoved by a player at %.0f: %.0f N s',speed,push)
end
local function shoves(now)
 local least=setting('shove',250)
 if least<=0 then return end
 for _,ply in ipairs(player.GetAll()) do
  local v=ply:GetVelocity() local was=ply.MMDHLActiveVelocity or v
  ply.MMDHLActiveVelocity=v
  if was.x*was.x+was.y*was.y>=least*least and ply:Alive() and ply:GetMoveType()==MOVETYPE_WALK then
   local p=ply:GetPos()
   for npc,c in pairs(chars) do
    if IsValid(npc) and not byNPC[npc] and (c.shovedAt or 0)+1<now then
     local q=npc:GetPos()
     local closing=M.Meets(p.x,p.y,p.z,was.x,was.y,q.x,q.y,q.z,16,16,3,60)
     if closing and closing>=least and takeable(npc) then shove(c,ply,closing,was,now) end
    end
   end
  end
 end
end
-- What the shapes' collisions said since the last tick. A character that plays its own animation adds up what
-- props push into it and is handed to the engine at a hard enough touch; and whatever hits a character's shapes
-- hard enough hurts it (its box is out of the physics, so the game no longer says so itself).
local impactTarget
local function impactHit(target,d)
 local previous=impactTarget
 impactTarget=target
 local ok,err=pcall(target.TakeDamageInfo,target,d)
 impactTarget=previous
 if not ok then fail('an impact',err) end
end
local weak={__mode='k'}
local function impactShare(keeper,other,amount,now)
 local met=keeper.met if not met then met=setmetatable({},weak) keeper.met=met end
 local m=met[other]
 if m and m.at+M.IMPACT_AGAIN>now then
  m.at=now
  if amount<m.amount+1 then return 0 end
  amount,m.amount=amount-m.amount,amount
 else met[other]={at=now,amount=amount} end
 return amount
end
local function hurt(owner,c,st,t,scale,now,keeper)
 if t.other:IsPlayer() or t.other:IsNPC() or t.other.MMDHLActivePart then return end
 local target=st and st.ent or owner
 if not IsValid(target) or (st and (st.dead or st.corpse)) then return end
 local weight=(st and st.bind.weight) or (c and c.weight) or 50
 -- Use the incoming prop speed or the tracked body closing on it, bounded by the reported collision speed.
 local amount=M.ImpactDamage(math.min(t.speed,math.max(t.was:Length(),t.own or 0)),t.mass,weight,scale)
 if amount<1 then return end
 -- Once per meeting, by its hardest touch: a thing touches several shapes at once and for several ticks, a hand a
 -- tick before the chest, and the character it hurts may change faces meanwhile (the NPC, then the body that stands
 -- in for it). The shapes are the same ones throughout.
 keeper=keeper or t.set
 -- (Kept as `met`: until the fifth round it was kept as `hurt`, the name a driven body keeps its hurt limbs under.)
 amount=impactShare(keeper,t.other,amount,now)
 if amount<1 then return end
 local d=DamageInfo()
 local attacker=t.other.GetPhysicsAttacker and t.other:GetPhysicsAttacker(5)
 if not IsValid(attacker) and t.other:IsVehicle() then attacker=t.other:GetDriver() end
 d:SetDamage(amount) d:SetDamageType(t.other:IsVehicle() and bit.bor(DMG_CRUSH,DMG_VEHICLE) or DMG_CRUSH)
 d:SetAttacker(IsValid(attacker) and attacker or t.other) d:SetInflictor(t.other)
 d:SetDamagePosition(t.pos) d:SetDamageForce(t.was*t.mass)
 impactHit(target,d)
end
local function touches(now)
 local list=B.touches
 local n=#list if n==0 then return end
 local touch,scale=setting('touch',15),setting('impact',100)/100
 local debugTouches=setting('debug',0)~=0
 for k=1,n do
  local t=list[k] list[k]=nil
  local set,other=t.set,t.other
  local owner=set.owner
  if not set.gone and IsValid(owner) and IsValid(other) and t.mass>0 then
   local c=chars[owner]
   local st=byNPC[owner] or actors[owner]
   if debugTouches then
    say(st,'touch: shape %d (%s) by %s of %.0f kg at %.0f, its velocity %.0f %.0f %.0f -> %.0f %.0f %.0f',t.index,tostring(set.want),other:GetClass(),t.mass,t.speed,
     t.was.x,t.was.y,t.was.z,t.now.x,t.now.y,t.now.z)
   end
   if c and not st and touch>0 then
    local lost=M.TouchImpulse(t.mass,t.was.x,t.was.y,t.was.z,t.now.x,t.now.y,t.now.z)
    if lost>0 then
     c.felt=M.Touch(c.felt,now-(c.feltAt or now),lost)
     -- What the prop lost is what the body is owed, should the engine take it.
     if c.push and now-(c.feltAt or 0)<.3 then c.push:Add((t.was-t.now)*t.mass) else c.push=(t.was-t.now)*t.mass end
     c.feltAt=now c.pushAt=t.pos
     if c.felt>=touch then c.take=true end
    end
   end
   if scale>0 then hurt(owner,c,st,t,scale,now) end
  end
 end
 for npc,c in pairs(chars) do
  if c.take then
   c.take=nil
   if IsValid(npc) and not byNPC[npc] and takeable(npc) then
    local felt=c.felt
    local st=takeNPC(c)
    if st then st.hitAt=now say(st,'touched hard enough: %.1f N s',felt) end
   end
  end
 end
end
-- A single landing can be reported by several limbs, by the game and by the engine.
-- Charge the strongest contact once, including a harder contact later in the same landing.
local function strike(st,speed,floor,pos,other,now,scale)
 if st.dead or st.corpse or scale<=0 then return end
 local full=IsValid(st.npc) and st.npc:GetMaxHealth() or st.full or 0
 local amount=M.FallDamage(speed,full,scale)
 local paid=now-(st.fellAt or -math.huge)<M.FALL_AGAIN and st.fellDamage or 0
 if amount-paid<1 then return end
 st.fellAt,st.fellDamage=now,amount
 local d=DamageInfo()
 local by=IsValid(other) and other or (game.GetWorld and game.GetWorld() or NULL)
 d:SetAttacker(by) d:SetInflictor(by) d:SetDamage(amount-paid) d:SetDamageType(floor and DMG_FALL or DMG_CRUSH)
 d:SetDamagePosition(pos) d:SetDamageForce(vector_origin)
 say(st,'impact at %.0f units/s: %.1f damage',speed,amount-paid)
 impactHit(st.ent,d)
end
local function met(now)
 local scale=setting('impact',100)/100
 for _,st in pairs(actors) do
  local t=st.contact st.contact=nil
  if t then strike(st,t.own,t.floor,t.pos,t.other,now,scale) end
 end
 local list=D.touches
 for k=1,#list do
  local t=list[k] list[k]=nil
  local st=t.st
  if actors[st.ent]==st and IsValid(t.other) and t.mass>0 then
   local lost=M.TouchImpulse(t.mass,t.was.x,t.was.y,t.was.z,t.now.x,t.now.y,t.now.z)
   if st.id and lost>=M.MET_LEAST then
    st.hitAt=now st.felt=lost
    if st.phase=='return' then resume(st) end
   end
   if scale>0 then hurt(st.ent,st.char,st,t,scale,now,st) end
  end
 end
end
-- Retain the incoming whole-body velocity until the impact is resolved. This also covers a
-- landing on the sampled world in drive 0, and a loose ragdoll with no PhysicsCollide event.
local function travel(st,v,now,pose)
 local was=st.travel
 st.travel=v
 if st.drag or st.inWater or st.dead or st.corpse or st.phase=='rise' or st.ent:IsPlayerHolding() then st.fast=nil return end
 if was and was:Length()>M.FALL_SPEED and (not st.fast or was:Length()>st.fast:Length()) then st.fast=was end
 local fast=st.fast
 if not fast then return end
 local along=v:Dot(fast)/fast:Length()
 if along>fast:Length()-80 then return end
 st.fast=nil
 local scale=setting('impact',100)/100
 if scale<=0 then return end
 if not pose then if not readBodies(st,flatNow) then return end pose=flatNow end
 local hit,floor=W.ImpactSurface(st,pose,fast)
 if hit then strike(st,hit,floor,Vector(pose[1],pose[2],pose[3]),nil,now,scale) end
end
-- What the hands of the characters that play their own animation do (active_weapon.lua), for the clients.
local function ownHands()
 for npc,c in pairs(chars) do if IsValid(npc) and not byNPC[npc] then G.OwnHands(c,npc) end end
end
-- The characters that play their own animation: who carries shapes and what their hands do (chosen twice a second),
-- the shapes on their bones, what touched them, and who ran into them.
-- A living character that stands in deep water on its animation (it walked in, it was put there): the engine takes
-- it, and it swims.
local function wet()
 if not D.On() or setting('swim',1)==0 then return end
 for npc,c in pairs(chars) do
  if IsValid(npc) and not byNPC[npc] and W.DeepWater(npc:WorldSpaceCenter(),npc:OBBMaxs().z*.55) and takeable(npc) then
   local st=takeNPC(c)
   if st then st.hitAt=CurTime() say(st,'it stood in deep water') end
  end
 end
end
-- Vehicles. With the game's physics moving a body, a vehicle that hits it hits a ragdoll, and what that does to the
-- body the engine is told like every other push. What is added here is what comes before: a character the engine
-- moves that a vehicle is about to hit (M.CarHits) braces, its arms out at the vehicle and its eyes on it, and a
-- living one in a vehicle's way is handed to the engine just before the hit, so it is hit as a body and not as a
-- box that only loses health. A brace that nothing comes of ends by itself (before).
local cars,carsAt={},0
local function brace(st,p,now)
 st.bracedAt=now st.braceUntil=now+M.CAR_AHEAD+.4
 local k=.0254/(st.bind.scale or 1)
 N.Send(st.id,string.format('braceForImpact start=true pos=%.3f,%.3f,%.3f look=%.3f,%.3f,%.3f',p.x*k,p.y*k,p.z*k,p.x*k,p.y*k,(p.z+20)*k))
 st.hitAt=now st.quietAt=nil
end
local function vehicles(now)
 if now<(M.nextCars or 0) then return end
 M.nextCars=now+.1
 if now>=carsAt then
  carsAt=now+1
  for k in pairs(cars) do cars[k]=nil end
  for _,e in ipairs(ents.GetAll()) do if e:IsVehicle() and not IsValid(e:GetParent()) then cars[#cars+1]=e end end
 end
 for _,car in ipairs(cars) do
  local v=IsValid(car) and car:GetVelocity()
  if v and v.x*v.x+v.y*v.y>=M.CAR_SPEED*M.CAR_SPEED then
   local p=car:WorldSpaceCenter()
   local lo,hi=car:OBBMins(),car:OBBMaxs()
   local reach=math.min(hi.x-lo.x,hi.y-lo.y)*.5+18
   local tall=(hi.z-lo.z)*.5+40
   for _,st in pairs(actors) do
    local at=st.hips
    if st.id and st.host and st.phase=='react' and at and not st.swim and now>=(st.bracedAt or -10)+M.CAR_AGAIN
     and math.abs(at.z-p.z)<tall and M.CarHits(at.x-p.x,at.y-p.y,v.x,v.y,reach) then
     brace(st,p,now) say(st,'a vehicle comes at it: it braces')
    end
   end
   if D.On() and setting('npcs',2)==2 then
    for npc,c in pairs(chars) do
     if IsValid(npc) and not byNPC[npc] then
      local at=npc:WorldSpaceCenter()
      local t=math.abs(at.z-p.z)<tall and M.CarHits(at.x-p.x,at.y-p.y,v.x,v.y,reach)
      if t and t<=M.CAR_TAKE and takeable(npc) then
       local st=takeNPC(c)
       if st then brace(st,p,now) say(st,'a vehicle is about to hit it: it is the engine\'s, and braces') end
      end
     end
    end
   end
  end
 end
end
local led=Vector()
local function idle(now)
 if now>=(M.nextPick or 0) then M.nextPick=now+.5 pickShapes() ownHands() wet() end
 vehicles(now)
 local dt=engine.TickInterval()
 for npc,c in pairs(chars) do
  if c.set and IsValid(npc) and not byNPC[npc] then
   B.Work(c.set)
   -- How far the NPC has moved since its bones were last made: its hips' bone is where it was until they are
   -- made again.
   local m=npc:GetBoneMatrix(c.bones[0])
   local hips,here=m and m:GetTranslation(),npc:GetPos()
   local was=c.boneAt
   if hips and not (was and hips.x==was.x and hips.y==was.y and hips.z==was.z) then c.boneAt,c.boneFrom=hips,here end
   local lead
   if c.boneFrom then
    local dx,dy,dz=M.ShapeLead(here.x-c.boneFrom.x,here.y-c.boneFrom.y,here.z-c.boneFrom.z)
    if dx~=0 or dy~=0 or dz~=0 then led:SetUnpacked(dx,dy,dz) lead=led end
   end
   B.Follow(c.set,npc,c.bones,dt,lead)
  end
 end
 touches(now)
 shoves(now)
end

-- Shots that pass close, things thrown -------------------------------------------------------------------------------
-- Every shot fired is kept until the tick (the game's hook for a shot says where it starts and where it goes, before
-- it lands). A character the engine moves that it passes close by, and did not hit, flinches and looks, and one
-- shot at twice may dive (the module's Near and Dive); with the setting at 2 a living NPC a player shoots past is
-- handed to the engine for it.
M.SHOTS_MOST,M.NEAR_RANGE,M.NEAR_AFTER_HIT,M.NEAR_TAKE=32,6000,.05,.6
local shots,shotCount={},0
function M.ForgetShots() shotCount=0 end
local function fired(ent,data)
 if shotCount>=M.SHOTS_MOST or setting('near_miss',1)==0 then return end
 local src,dir=data.Src,data.Dir
 if not (src and dir) then return end
 shotCount=shotCount+1
 local s=shots[shotCount] if not s then s={src=Vector(),dir=Vector()} shots[shotCount]=s end
 s.src:Set(src) s.dir:Set(dir) s.dir:Normalize()
 s.by=IsValid(data.Attacker) and data.Attacker or ent
end
-- A player's shot passed a living character close by (the setting at 2): the engine takes it, and it flinches. Not
-- one the shot hit: that one is the engine's already by the time the tick comes.
local function takeNear(src,dir,now)
 for npc,c in pairs(chars) do
  if IsValid(npc) and not byNPC[npc] and (c.nearAt or -1)+1<now then
   local p=npc:WorldSpaceCenter()
   local d,along=M.PassBy(src.x,src.y,src.z,dir.x,dir.y,dir.z,p.x,p.y,p.z)
   if d and d<M.NEAR_MISS*M.NEAR_TAKE and along<M.NEAR_RANGE and takeable(npc) then
    c.nearAt=now
    local st=takeNPC(c)
    if st then
     st.hitAt=now st.nearAt=now
     N.Near(st.id,src.x,src.y,src.z,dir.x,dir.y,dir.z)
     say(st,'a shot passed %.0f units by: taken',d)
    end
   end
  end
 end
end
local function nearMisses(now)
 local n=shotCount if n==0 then return end
 shotCount=0
 local mode=setting('near_miss',1)
 for k=1,n do
  local s=shots[k]
  local src,dir,by=s.src,s.dir,s.by
  s.by=nil
  for ent,st in pairs(actors) do
   -- Not its own shot, and not the shot that hit it (the hit is told to the engine as a hit).
   if st.id and st.phase=='react' and st.kind~='corpse' and st.nearAt~=now and by~=ent and by~=st.npc and now-(st.hitAt or -1)>M.NEAR_AFTER_HIT then
    local chest=st.bodies[2]
    if IsValid(chest) then
     local p=chest:GetPos()
     local d,along=M.PassBy(src.x,src.y,src.z,dir.x,dir.y,dir.z,p.x,p.y,p.z)
     if d and d<M.NEAR_MISS and along<M.NEAR_RANGE and N.Near(st.id,src.x,src.y,src.z,dir.x,dir.y,dir.z) then
      st.nearAt=now st.hitAt=now
      if st.npc and IsValid(by) and (by:IsPlayer() or by:IsNPC()) then st.threat=by st.threatAt=now end
      say(st,'a shot passed %.0f units by',d)
     end
    end
   end
  end
  if mode>=2 and IsValid(by) and by:IsPlayer() then takeNear(src,dir,now) end
 end
end
-- A thing thrown at a character: it looks at it, and a nimble one ducks (the module's Thrown).
local function incoming(st,now)
 if now<(st.lookAt or 0) then return end
 st.lookAt=now+M.THROWN_EVERY
 local chest=st.bodies[2] if not IsValid(chest) then return end
 local c=chest:GetPos()
 for _,e in ipairs(ents.FindInSphere(c,M.THROWN_REACH)) do
  if e~=st.ent and e:GetMoveType()==MOVETYPE_VPHYSICS and not e.MMDHLActivePart and not e:IsRagdoll() and not e:IsWeapon() then
   local p=e:GetPhysicsObject()
   if IsValid(p) and p:IsMotionEnabled() and p:GetMass()>=M.THROWN_MASS then
    local v=p:GetVelocity()
    local speed=v:Length()
    if speed>=M.THROWN_SPEED then
     local at=e:WorldSpaceCenter()
     local d,along=M.PassBy(at.x,at.y,at.z,v.x/speed,v.y/speed,v.z/speed,c.x,c.y,c.z)
     if d and d<M.THROWN_NEAR and along/speed<M.THROWN_TIME then
      N.Thrown(st.id,at.x,at.y,at.z,v.x,v.y,v.z,true,st.dodges==true)
      st.lookAt=now+M.THROWN_AGAIN
      say(st,'a %s comes at it at %.0f',e:GetClass(),speed)
      return
     end
    end
   end
  end
 end
end

-- The tick --------------------------------------------------------------------------------------------------------
local decide={}
-- For tests: M.Profile(true) starts adding up the seconds each part of the tick takes, M.Profile() returns them.
local prof
function M.Profile(on) if on==true then prof={before=0,step=0,pose=0,place=0,state=0,idle=0,ticks=0} elseif on==false then prof=nil end return prof end
local function options()
 decide.settle,decide.least,decide.rise,decide.limp,decide.quiet,decide.down=M.SETTLE_TIME,M.LEAST_TIME,M.RISE_TIME,M.LIMP_TIME,M.QUIET_TIME,M.DOWN_TIME
 return decide
end
-- A regular Source/tool freeze can also pin a joint without starting our beam.
-- The tool retains ownership of the pin. Only the release of the last support ends fatigue.
local function frozenJoints(st,now)
 if not st.host then return end
 local pinned
 for i=0,17 do
  local p=st.bodies[i]
  if i~=st.frozen and IsValid(p) and not p:IsMotionEnabled() then pinned=true break end
 end
 local was=st.externalPin or st.externalGrip
 st.externalPin=pinned
 st.externalGrip=not st.drag and not st.tie and (stockHeld(st,now) or st.ent:IsPlayerHolding()) or nil
 if (pinned or st.externalGrip) and not st.held then
  D.FloorMotion(st,false)
  if st.phase=='return' then resume(st) end
  if st.phase=='rise' then
   if st.clip then N.GetUpStop(st.id) st.clip=nil end
   N.Unleash(st.id,-1) st.phase='react' D.Sync(st,true)
  end
  st.held=true st.holdAt=now
 elseif was and not pinned and not st.externalGrip and not st.drag and not st.tie then dropPull(st,now) end
end
local function before(st,now)
 if st.phase=='limp' and (st.dead or st.kind=='corpse') then
  local low=readBodies(st,flatNow) and M.SupportGap(st.bind,st.rig,flatNow,groundUnder,'trunk')
  local grounded=low and low<=1.5
  if grounded or now-(st.deadAt or st.phaseAt)>=1.1 then finishCorpse(st,grounded) return end
  if st.host then D.Before(st,now) end
  return
 end
 local hips=st.hips
 if (M.PatchStale(st.patch,hips.x,hips.y,hips.z,now) and now-(st.patch and st.patch.at or 0)>=M.PATCH_EVERY) then
  local ok,why=sample(st,hips.x,hips.y,hips.z,now)
  if not ok then say(st,'ground: %s',tostring(why)) end
 end
 -- Stop the standing task on torso contact, even if its own fall timer is
 -- still running. A standing heel or a body held in midair cannot qualify.
 if not st.held and not st.swim and not st.dead and st.kind~='corpse' and now>=(st.floorCheck or 0) then
  if st.host and st.phase=='floor' and not st.floorMotion then D.FloorMotion(st,true) end
  if (st.phase=='react' and st.faceHitAt and now-st.faceHitAt<math.max(4,st.linger or 0) and (st.upright or 1)<M.DOWN_UPRIGHT) or st.floorMotion then
   st.floorCheck=now+.08
   local gap=readBodies(st,flatNow) and M.SupportGap(st.bind,st.rig,flatNow,groundUnder,'trunk')
   if gap and gap<=1.5 then
    if st.phase=='react' then
     if not st.host then down(st,now) return end
     floor(st,now)
    end
    st.floorContact=true
   elseif gap and gap>7 and st.floorMotion and st.floorContact and st.bodies[0]:GetVelocity():LengthSqr()>100 then
    D.FloorMotion(st,false) st.phase='react' st.phaseAt=now st.floorFor=nil N.CatchFall(st.id)
   end
  end
 end
 -- The lift of a living character's ground: all of it while it is upright, none of it once it lies (M.LiftShare).
 if st.lift and now>=(st.liftAt or 0) then
  local want=(st.phase=='rise' or st.phase=='limp') and 0 or st.lift*M.LiftShare(st.upright)
  local to=M.LiftNext(st.raised or 0,want)
  if to then st.liftAt=now+M.LIFT_EVERY W.Raise(st,to) end
 end
 -- What it is about to break, then the walls round it (taken more often while it moves), deep water, a thing
 -- thrown at it, and who it looks at (active_world.lua, active_weapon.lua).
 W.Glass(st,now,engine.TickInterval())
 local speed=st.speed or 0
 if not st.tilesAt or now-st.tilesAt>=(speed>W.MOVING and W.EVERY or W.EVERY_STILL) then W.Tiles(st,now,speed) end
 W.Water(st,now)
 W.Swim(st,now)
 W.Stairs(st,now,st.onFeet)
 -- A brace that nothing came of: it stands as before.
 if st.braceUntil and now>=st.braceUntil then
  st.braceUntil=nil
  if st.onFeet and st.phase=='react' then N.Balance(st.id) leanNow(st) end
 end
 if st.lean and st.phase=='react' and now-(st.leanAt or 0)>=M.LEAN_EVERY then leanNow(st) end
 if st.phase=='react' and st.kind~='corpse' and setting('variety',1)~=0 then incoming(st,now) end
 F.BodyIdle(st,N,now)
 G.Aim(st,now)
 lookTick(st,now)
 if st.steadyUntil and now>=st.steadyUntil then st.steadyUntil=nil N.Unleash(st.id,-1) end
 frozenJoints(st,now)
 if not st.id then return end
 fatigue(st,now)
 pulled(st,now)
 if not st.id then return end
 if st.held and st.host then D.Support(st,st.carried==true or st.contactHang==true or st.externalGrip==true or st.externalPin==true or st.frozen~=nil or (st.drag and st.drag.view and not st.planted) or ((st.fatigue or 0)>=1 and not st.planted)) end
 if st.phase=='rise' and not st.clip then
  -- Helped up by its chest: the leash shortens until the chest is at standing height (the engine takes no leash of
  -- no length).
  local left=math.max(st.riseFrom-(now-st.phaseAt)*M.RISE_SPEED/.0254,1)
  N.Leash(st.id,10,nil,nil,nil,nil,nil,nil,left)
 end
 -- A body the game's physics moves: as it left the body, the engine has it now (active_drive.lua).
 if st.host and IsValid(st.bodies[0]) then st.hostVelocity=st.bodies[0]:GetVelocity() end
 if st.host then
  local ok,why=D.Before(st,now)
  if not ok then release(st,'physics sync: '..tostring(why)) return end
 end
 tellHurt(st,now)
 -- Whether it is not handed back at all: a leg that does not carry it.
 st.stay=(setting('limbs',1)~=0 and M.LegsOut(st.hurt)) or nil
 -- What the game's physics did to the body's shapes since the last tick is the engine's body's now.
 local set=st.set
 if set and not B.Whole(set) then st.set=nil set=nil end
 -- Parked proxy shapes report zero frames. A hosted actor already read its real physics
 -- objects above; feeding the proxies back would overwrite its measured pose and mass centres.
 if set and not st.host and not set.parked then
  B.Work(set)
  local centres=B.Centres(set) if centres then N.Centres(st.id,centres) end
  local total=N.Feel(st.id,B.Read(set,seenOut),M.FEEL_GATE,M.FEEL_TURN)
  if total and total>2 then st.hitAt=now st.felt=total if st.phase=='return' then resume(st) end end
 end
end
-- The visible body follows its waiting NPC's expressions. Corrections have a short lease on
-- the morphs they use, including during the final moments before the body is released.
M.DYING_FACE=3
local mood={}
local function eyeTarget(st,now,range)
 local d=st.drag
 if d and IsValid(d.ply) then return d.ply:EyePos() end
 local focus=F.FocusPoint(st,now)
 if focus then return focus end
 local visitor=st.idleFace and F.AttentionPoint(st)
 if visitor then return visitor end
 local external
 if setting('face_eeer',0)~=0 and E.Present() then
  local npc=st.npc
  local t=now-(st.eeerGazeAt or -math.huge)<.35 and st.eeerGaze or (IsValid(npc) and npc.MMDEyeTarget)
  local origin=st.hips or st.bodies[3]:GetPos()
  local tracked=isvector(t) and not t:IsZero() and t:DistToSqr(origin)<=range*range
  external=F.ExternalTarget(st,now,tracked and t or nil,origin)
 end
 if external then return external end
 if st.idleFace then return F.AttentionPoint(st) end
 return F.Someone(st,range,now)
end
local function face(st,now)
 if not mmdhl.GetMorphs then return end
 local dead=st.dead or st.kind=='corpse'
 if dead then
  st.deadAt=st.deadAt or now
  if now-st.deadAt>M.DYING_FACE then F.Release(st) return end
 end
 local on=setting('face',1)~=0
 -- (Each worked out only when it is due: M.FACE_EVERY, M.EYES_EVERY.)
 if now>=(st.faceNext or 0) then
  local m,p,fade
  if on then
   mood.phase,mood.dead,mood.held,mood.carried=st.phase,dead,st.held==true or IsValid(st.stockHolder),st.carried==true
   mood.pull=0
   if mood.held then
    local hips=st.bodies[0]
    if IsValid(hips) then mood.pull=math.min(1,hips:GetVelocity():Length()/180) end
    local d=st.drag
    if d and d.body and d.to and IsValid(st.bodies[d.body]) then
     local gap=d.to:Distance(st.bodies[d.body]:LocalToWorld(d.at))
     mood.pull=math.max(mood.pull,math.min(1,gap/math.max(st.bind.hips*.35,1)))
    end
   end
   mood.hit,mood.amount,mood.hurt=st.faceHitAt and now-st.faceHitAt or 99,st.faceHitAmount or 0,1-healthShare(st)
   m,p=M.FaceMood(mood)
   st.idleFace=setting('idle',1)~=0 and not dead and st.phase=='react' and not st.held and not st.aiming and not st.swim
   if st.idleFace and (not m or m=='pain') then F.Attention(st,now) end
   fade=st.phase=='return' and 1-math.min(1,(now-(st.phaseAt or now))/math.max(st.returnFor or .35,.01)) or 1
  end
  F.Tick(st,now,m,p,fade or 0)
 end
 if setting('eyes',1)==0 or not on or dead then st.gazePoint=nil F.ReleaseEyes(st)
 elseif now>=(st.eyesNext or 0) then
  local range=setting('eye_range',900)
  local at=range>0 and eyeTarget(st,now,range) or nil
  local head=st.bodies[3]
  if at and (not IsValid(head) or head:GetPos():DistToSqr(at)>range*range) then at=nil end
  st.gazePoint=at F.Eyes(st,now,at)
 end
end
local function after(st,now,o)
 local ent=st.ent
 local t0=prof and SysTime()
 face(st,now)
 onFloor(st,now)
 if st.supported then
  if not readBodies(st,poseOut) then release(st,'a supported body went') return end
 elseif not N.Pose(st.id,poseOut) then release(st,'no pose') return end
 local shown=poseOut
 if st.phase=='return' then
  local k=(now-st.phaseAt)/math.max(st.returnFor or .35,.01)
  if k>=1 then handBack(st,'steady',true) return end
  shown=M.Blend(st.returnFrom,st.returnTo,k*k*(3-2*k),blendOut)
  local kept=st.shown or {} st.shown=kept
  for n=1,108 do kept[n]=shown[n] end
 elseif st.blendAt then
  -- Just helped up: the picture is between the pose it hung in and the pose the engine has.
  local k=(now-st.blendAt)/math.max(st.blendFor or M.BLEND_TIME,.01)
  if k>=1 then st.blendAt=nil else shown=M.Blend(st.blendFrom,poseOut,k*k*(3-2*k),blendOut) end
 end
 local gettingUp=st.phase=='rise' and st.clip
 if gettingUp then
  -- Ease in from the exact pose that lay on the map. Keep swing feet free while a knee or hand supports the body.
  M.SeatRise(st.bind,st.rig,shown,groundUnder,math.Clamp((now-st.phaseAt)/.25,0,1))
  if setting('debug',0)~=0 and now>=(st.solesAt or 0) and readBodies(st,flatNow) then
   st.solesAt=now+.25
   local _,left,right=M.SupportGap(st.bind,st.rig,flatNow,groundUnder,true)
   if left and right then say(st,'get-up soles above map: left %.2f, right %.2f units',left,right) end
  end
 end
 if st.host then
  -- The game's physics takes the body there: each of its bodies is given its motion for the game's next step.
  if not D.After(st,engine.TickInterval(),(gettingUp or shown~=poseOut) and shown or nil) then release(st,'no lead') return end
 else
  for i=0,17 do
   local p=st.bodies[i]
   if not IsValid(p) then release(st,'a body went') return end
   local k=i*6
   vec:SetUnpacked(shown[k+1],shown[k+2],shown[k+3]) ang:SetUnpacked(shown[k+4],shown[k+5],shown[k+6])
   -- Placed with its motion off: Source passes the new place on to the bones and the clients as it is. Something may
   -- have set a body moving since (a tool that unfreezes what it touches): it is placed, not simulated.
   if p:IsMotionEnabled() then p:EnableMotion(false) end
   p:SetPos(vec,true) p:SetAngles(ang)
   if p:IsAsleep() then p:Wake() end
  end
  -- The shapes go where the picture is.
  local set=st.set
  if set and not set.gone and N.Drive(st.id,sendOut,engine.TickInterval(),shown~=poseOut and shown or nil,M.SHAPE_SPEED,M.SHAPE_FAR) then
   B.Send(set,sendOut,shown)
  end
 end
 local t1=prof and SysTime()
 st.hips:SetUnpacked(poseOut[1],poseOut[2],poseOut[3])
 local npc=st.npc
 if npc then
  -- The waiting NPC keeps its middle where the body's hips are (what aims at the NPC aims at the body), so one whose
  -- body lies has its feet under the floor: it is frozen, not solid and not seen.
  if not IsValid(npc) then st.npc=nil
  elseif st.phase~='return' then follow(st,npc,poseOut[1],poseOut[2],poseOut[3]-st.bind.hips-st.bind.ankle,now) end
 end
 if not N.State(st.id,stateOut,setting('getup',2)) then release(st,'no state') return end
 local ground=st.riseGround
 st.under=nil
 if st.phase=='rise' or st.kind=='npc' or st.kind=='dummy' then
  local z,under=groundUnder(poseOut[1],poseOut[2],poseOut[3])
  if st.patch and z then
   ground=z
   -- A thing that breaks is the ground under it (a glass roof): what falls on it may go through (active_world.lua).
   if under and W.Breaks(under) then st.under,st.underZ=under,z end
  end
 end
 st.upright=ground and (poseOut[3]-ground)/math.max(st.bind.hips+st.bind.ankle,1) or 0
 local S=M.S
 st.onFeet=stateOut[S.balancing]~=0 and stateOut[S.fallen]==0
 st.speed=math.sqrt(stateOut[S.velX]^2+stateOut[S.velY]^2+stateOut[S.velZ]^2)
 -- How upright its trunk is: how much of the way from its hips to its head is upward.
 local hx,hy,hz=poseOut[19]-poseOut[1],poseOut[20]-poseOut[2],poseOut[21]-poseOut[3]
 st.trunk=hz/math.max(math.sqrt(hx*hx+hy*hy+hz*hz),1)
 travel(st,st.host and st.hostVelocity or Vector(stateOut[S.velX],stateOut[S.velY],stateOut[S.velZ]),now,poseOut)
 if actors[ent]~=st or not st.id then return end
 -- The physics gun's hold on a driven body: pulled on its feet, carried off them (gunMode); and one let go where it
 -- could stand finds its feet.
 if st.host and st.drag then gunMode(st,now)
 elseif st.standNow and st.phase=='react' and not st.dead then risen(st) end
 st.standNow=nil
 -- A long fall: the engine braces for the landing (once a fall).
 if st.phase=='react' and setting('variety',1)~=0 then
  local vz=stateOut[S.velZ]
  if not st.falling and vz<-M.HIGH_FALL then st.falling=true N.HighFall(st.id) elseif st.falling and vz>-M.HIGH_FALL*.25 then st.falling=nil end
 end
 -- The fire is out (neither the body nor its NPC burns, and nothing has burnt it for a moment): the engine's own
 -- end of it, a character that sinks down.
 if st.burning and now-st.burning>=M.BURN_LEAST and not (ent:IsOnFire() or (npc and IsValid(npc) and npc:IsOnFire())) then
  st.burning=nil st.burnHealth=nil N.Fire(st.id,false)
 end
 -- What its hands do, for the clients (active_weapon.lua).
 G.BodyHands(st,stateOut,now,false)
 -- A driven body that gets up and is kept from where the clip has it (M.RISE_BLOCKED).
 if st.host and st.phase=='rise' and st.clip then
  -- (In water the game's physics slows every body: a get-up there is behind its clip without anything in its way.)
  if (st.gameFar or 0)>=M.RISE_BLOCKED*(st.inWater and M.RISE_WET or 1) then st.blockedAt=st.blockedAt or now else st.blockedAt=nil end
 else st.blockedAt=nil end
 local what=M.Decide(st,stateOut,now,o)
 if prof then local t2=SysTime() prof.place=prof.place+(t1-t0) prof.state=prof.state+(t2-t1) end
 if what=='fault' then fail('a body',N.Broken(st.id)) if st.npc then handBack(st,'fault') else release(st,'fault') end
 elseif what=='release' then
  if st.dead or st.kind=='corpse' then finishCorpse(st,false) else release(st,'at rest') end
 elseif what=='down' then
  -- A driven body that lives stays the engine's on the ground (floor); a placed one, a corpse and one put down
  -- lie as the game's own ragdoll.
  if st.host and st.kind~='corpse' and not st.rested and not st.dead then floor(st,now) else down(st,now) end
 elseif what=='floor_done' then
  if staysDown(st) then
   -- It rests, as the game's own ragdoll, and stirs again later.
   down(st,now)
   st.getup=M.RestTime(math.Rand(0,1)) st.stir=true
   say(st,'it rests for %.1f s',st.getup)
  else st.stir=nil rise(st,now) end
 elseif what=='handback' then goBack(st,now)
 elseif what=='risen' then st.riseTries=nil risen(st)
 elseif what=='rise_blocked' then
  -- Something is in the way of its get-up: it lies down again and tries later, each time after a longer wait.
  if st.clip then N.GetUpStop(st.id) st.clip=nil end
  st.blockedAt=nil st.riseTries=(st.riseTries or 0)+1
  if st.npc and st.riseTries>=M.RISE_TRIES then handBack(st,'helped up')
  else
   down(st,now)
   st.getup=(st.getup or setting('getup',2))+M.RISE_AGAIN*st.riseTries
   say(st,'something is in the way of its get-up (try %d): it lies down again for %.1f s',st.riseTries,st.getup)
  end
 elseif what=='rise_failed' then
  -- It did not come up: a living NPC is stood where it lies, a ragdoll brought to life lies on.
  if st.clip then N.GetUpStop(st.id) st.clip=nil end
  if st.npc then handBack(st,'helped up') else N.Unleash(st.id,-1) down(st,now) say(st,'stayed down') end
 end
 -- For reports: a body's first ticks, and whenever it is fast.
 if setting('debug',0)~=0 and actors[ent]==st and st.id then
  st.ticks=(st.ticks or 0)+1
  local S=M.S local speed=math.sqrt(stateOut[S.velX]^2+stateOut[S.velY]^2+stateOut[S.velZ]^2)
  if st.ticks<=10 or (speed>300 and st.ticks%10==0) then
   say(st,'tick %d: speed %.0f, hips %.0f %.0f %.0f, up %.2f, felt %.1f, phase %s%s',st.ticks,speed,poseOut[1],poseOut[2],poseOut[3],st.upright or 0,st.felt or 0,st.phase,
    st.host and string.format('; the game changed %.1f N s and kept a body %.2f from its place or its joint; seated %.2f',st.gameFelt or 0,st.gameFar or 0,
     N.Seated and N.Seated(st.id) or 0) or '')
  end
 end
end
-- A body that lies as the game's own ragdoll: its NPC stays with it, and a living one gets up when it has lain slow.
local function lying(st,now)
 local hips=st.bodies[0]
 if not IsValid(hips) then forget(st) return end
 face(st,now)
 local at=hips:GetPos()
 travel(st,hips:GetVelocity(),now)
 if actors[st.ent]~=st then return end
 local npc=st.npc
 if npc then
  if not IsValid(npc) then st.npc=nil
  else follow(st,npc,at.x,at.y,at.z-st.bind.hips-st.bind.ankle,now) end
 end
 if st.rested or st.dead then return end
 if stockHeld(st,now) or st.ent:IsPlayerHolding() then st.quietAt=nil st.stirUntil=nil st.writhePose=nil st.floorQuietAt=nil return end
 for i=0,17 do
  local p=st.bodies[i]
  if IsValid(p) and not p:IsMotionEnabled() then st.quietAt=nil st.stirUntil=nil st.writhePose=nil st.floorQuietAt=nil return end
 end
 if st.faceHitAt and now-st.faceHitAt<M.STIR+1.5 then
  if st.looseHit~=st.faceHitAt then
   local gap=readBodies(st,flatNow) and M.SupportGap(st.bind,st.rig,flatNow,groundUnder,'trunk')
   if gap and gap<=1.5 then
    st.looseHit=st.faceHitAt st.stirAt=now st.stirUntil=now+M.STIR D.WrithePose(st)
   end
  end
 end
 if st.stirUntil and now<st.stirUntil then D.FloorStep(st,engine.TickInterval()) else st.writhePose=nil end
 local ent=st.ent
 -- (st.getup: its own wait, drawn when it went down.)
 local wait=st.getup or setting('getup',2)
 if M.DecideDown(st,hips:GetVelocity():Length(),now,wait,ent:IsPlayerHolding()) then
  -- Nobody stands up in deep water. A driven body is the engine's again there and swims (active_world.lua); a
  -- placed one lies on, and is looked at again in a second.
  if W.DeepWater(at,st.bind.hips+st.bind.ankle) then
   if D.On() and setting('swim',1)~=0 and not st.dead then
    local ok=engage(st,nil,0)
    if ok then st.phase='react' st.phaseAt=now st.hitAt=now st.quietAt=nil return end
   end
   st.quietAt=now-wait+1
   return
  end
  if D.On() and staysDown(st) then
   -- One that stays down stirs: the engine takes it again where it lies, and it is busy with itself for a spell.
   local ok,why=engage(st,nil,0)
   if not ok then st.quietAt=now-wait+1 say(st,'cannot stir yet: %s',tostring(why)) return end
   floor(st,now)
   return
  end
  st.stir=nil
  rise(st,now)
 end
end
-- A body whose tick failed: its NPC is put back, or it is let go as it is.
local function bail(st)
 if st.npc and IsValid(st.npc) then handBack(st,'error') else release(st,'error') end
end
-- A light hit on a living character that is not in the engine's hands: it flinches and its animation goes on
-- (active_model.lua's M.Flinches says when). Its trunk's bones are turned on top of the animation, on the server, so
-- every player sees it: about the level axis that tips the trunk the way the hit went, and about the upright one for
-- a hit to one side. Returns whether the hit was flinched off.
local function unflinch(c,npc)
 local f=c.flinch c.flinch=nil
 if not (f and IsValid(npc)) then return end
 for _,b in ipairs(f.bones) do npc:ManipulateBoneAngles(b[1],angle_zero) end
end
local function flinch(c,npc,dmg,amount,now)
 local limit=setting('flinch',0)/100
 if limit<=0 then return false end
 local full=math.max(npc:GetMaxHealth(),1)
 local sum=M.FlinchDecay(c.light or 0,now-(c.lightAt or now))
 c.light,c.lightAt=sum+amount,now
 if not M.Flinches(amount,sum,npc:Health(),full,limit) then return false end
 local dir=dmg:GetDamageForce() dir.z=0
 if dir:LengthSqr()<1e-6 then
  local by=dmg:GetAttacker()
  if IsValid(by) then dir=npc:WorldSpaceCenter()-by:WorldSpaceCenter() dir.z=0 end
 end
 if dir:LengthSqr()<1e-6 then return false end
 dir:Normalize()
 local arm=dmg:GetDamagePosition()-npc:WorldSpaceCenter()
 local side=dmg:GetDamagePosition():IsZero() and 0 or math.Clamp((arm.x*dir.y-arm.y*dir.x)/M.FLINCH_ARM,-1,1)
 unflinch(c,npc)
 -- Each bone's two axes in its own frame, as its animation has it now: the lean's (level, across the hit's way)
 -- and the upright one.
 local lean,bones=Vector(-dir.y,dir.x,0),{}
 for _,b in ipairs(M.FLINCH_BONES) do
  local bone=npc:LookupBone('ValveBiped.Bip01_'..b[1])
  local m=bone and npc:GetBoneMatrix(bone)
  if m then
   local a=m:GetAngles()
   bones[#bones+1]={bone,b[2],WorldToLocal(lean,angle_zero,vector_origin,a),WorldToLocal(vector_up,angle_zero,vector_origin,a)}
  end
 end
 if #bones==0 then return false end
 c.flinch={at=now,lean=M.FlinchLean(amount/full,limit),twist=side*M.FLINCH_TWIST,bones=bones}
 return true
end
local turned=Angle()
local function flinching(now)
 for npc,c in pairs(chars) do
  if c.eyeControl and (not IsValid(npc) or byNPC[npc] or now-c.eyeControl.updated>1.5 or setting('eyes',1)==0 or setting('face',1)==0) then
   F.ReleaseEyes(c.eyeControl) c.eyeControl=nil
  end
  if not byNPC[npc] and IsValid(npc) and npc:Health()>0 and setting('npcs',2)>0 then
   if now>=(c.nextIdleCheck or 0) then F.Living(c,npc,now,takeable(npc)) end
  elseif c.hitFace then F.ReleaseLiving(c) end
  local f=c.flinch
  if f then
   local t=now-f.at
   if not IsValid(npc) or t>=M.FlinchTime() or byNPC[npc] then unflinch(c,npc)
   else
    local k=M.FlinchCourse(t)
    for _,b in ipairs(f.bones) do
     turned:Zero()
     turned:RotateAroundAxis(b[3],f.lean*k*b[2])
     turned:RotateAroundAxis(b[4],f.twist*k*b[2])
     npc:ManipulateBoneAngles(b[1],turned)
    end
   end
  end
 end
end

local eeerNext=0
local function tick()
 if not N then return end
 local now=CurTime() local o=options()
 D.SettleTick(now)
 if now>=eeerNext then eeerNext=now+2 E.Wrap() end
 local t0=prof and SysTime()
 idle(now)
 met(now)
 nearMisses(now)
 flinching(now)
 local ta=prof and SysTime()
 for ent,st in pairs(actors) do
  if not IsValid(ent) then forget(st)
  else
   if st.legCheckAt and now>=st.legCheckAt then D.LegContacts(st,D.LegMode()) end
   if st.id then local ok,err=pcall(before,st,now) if not ok then fail('a body',err) bail(st) end end
  end
 end
 local t1=prof and SysTime()
 local stepped,why=N.Step(engine.TickInterval())
 if stepped==false then fail('the step',why) end
 if prof then local t2=SysTime() prof.idle=prof.idle+(ta-t0) prof.before=prof.before+(t1-ta) prof.step=prof.step+(t2-t1) prof.ticks=prof.ticks+1 end
 for ent,st in pairs(actors) do
  if IsValid(ent) then
   local ok,err
   if st.id then ok,err=pcall(after,st,now,o) else ok,err=pcall(lying,st,now) end
   if not ok then fail('a body',err) if actors[ent]==st then bail(st) end end
  end
 end
end

-- Whether the engine moves a body now (active_eeer.lua: EEER's support for it waits until it has let it go).
function M.EngineHas(ent) local st=actors[ent] return st~=nil and st.id~=nil end

-- Hooks -----------------------------------------------------------------------------------------------------------
-- Where on a body a hit landed, for the game's scaling (ScaleNPCDamage) and for the limb it weakens: the body part a
-- shot's line meets (a short trace along it through the place it hit, against this body alone); the part nearest
-- that place where there is no line or it meets none. Until the fifth round it was always the nearest part: an arm
-- that hung by the trunk took shots in the chest, and a thigh shots in the belly.
local traced={}
function hitBody(st,pos,dir)
 local ent=st.ent
 if dir and dir:LengthSqr()>.5 and IsValid(ent) then
  local tr=util.TraceLine({start=pos-dir*M.HIT_TRACE,endpos=pos+dir*M.HIT_TRACE,mask=MASK_SHOT,ignoreworld=true,
   filter=function(e) return e==ent end,output=traced})
  if tr.Entity==ent and tr.PhysicsBone then
   local p=ent:GetPhysicsObjectNum(tr.PhysicsBone)
   if p then for i=0,17 do if st.bodies[i]==p then return i end end end
  end
 end
 if not readBodies(st,flatNow) then return 2 end
 return M.NearestBody(flatNow,pos.x,pos.y,pos.z)
end
-- The hit group of a body part: the one the model's own hitboxes give its bone, as a shot on the NPC itself has it
-- (a model with no hitboxes at all: generic, as the NPC's box is); M.HitGroup where they give that bone none.
local groupsOf={}
local function hitGroup(ent,body)
 local model=ent:GetModel()
 local g=groupsOf[model]
 if g==nil then
  -- (An entity that cannot be asked, as in the module's tests: by the part.)
  if not ent.GetHitBoxCount then return M.HitGroup(body) end
  g={n=ent:GetHitBoxCount(0) or 0}
  for h=0,g.n-1 do
   local bone,group=ent:GetHitBoxBone(h,0),ent:GetHitBoxHitGroup(h,0)
   if bone and group and g[bone]==nil then g[bone]=group end
  end
  groupsOf[model]=g
 end
 if g.n==0 then return HITGROUP_GENERIC end
 return g[ent:TranslatePhysBoneToBone(body)] or M.HitGroup(body)
end
-- The name of a hit's ammunition, where the game says one.
local function ammoOf(dmg)
 local id=dmg.GetAmmoType and dmg:GetAmmoType() or -1
 return id and id>=0 and game.GetAmmoName(id) or nil
end
local function takeDamage(target,dmg)
 if D.IsSettling(target) and dmg:GetDamage()>0 then
  local kind=M.Kind(dmg:GetDamageType())
  local by=dmg:GetInflictor()
  if (kind~='crush' and kind~='fall') or (IsValid(by) and not by:IsWorld() and by~=target) then D.EndSettling(target) end
 end
 if target.MMDHLActivePart then return true end
 local st=actors[target]
 local shaped=impactTarget==target
 if st then
  -- A hit on a body. A living NPC's body passes it on to the NPC, whose health it is.
  local kind=M.Kind(dmg:GetDamageType()) if not kind then return end
  -- A body the game's physics moves for the engine takes the game's word for every bump too, against the map and
  -- against what it meets: what a meeting does to the character is worked out from the meeting itself (met), and
  -- that hit comes marked.
  if (st.host or not st.id) and not shaped and (kind=='crush' or kind=='fall') then
   local by=dmg:GetInflictor()
   if st.host or not IsValid(by) or by:IsWorld() or by==target then return true end
   local amount=impactShare(st,by,dmg:GetDamage()*setting('impact',100)/100,CurTime())
   if amount<1 then return true end
   dmg:SetDamage(amount)
  end
  local pos=damagePlace(st,dmg)
  local npc=st.npc
  -- (The part a shot met is kept for its reaction: the limb it weakens.)
  if kind=='shot' or kind=='blow' then st.hitBody=hitBody(st,pos,dmg:GetDamageForce():GetNormalized()) st.hitBodyAt=CurTime() end
  if npc and IsValid(npc) then
   if kind=='shot' then hook.Run('ScaleNPCDamage',npc,hitGroup(target,st.hitBody),dmg) end
   st.pending={kind=kind,pos=pos,force=dmg:GetDamageForce(),amount=dmg:GetDamage(),attacker=dmg:GetAttacker(),shaped=shaped,bits=dmg:GetDamageType(),ammo=ammoOf(dmg),carrierDamage=dmg}
   st.passing=true npc:TakeDamageInfo(dmg) st.passing=nil
   -- The NPC took it (PostEntityTakeDamage reacted) or refused it (god mode, a scripted NPC): then no reaction.
   st.pending=nil
  elseif st.kind=='dummy' and st.phase~='limp' and not st.dead then
   local amount=dmg:GetDamage()
   local health=200
   if st.full>0 then
    st.health=math.max(0,st.health-amount)
    if kind=='shot' and setting('headshots',1)~=0 then
     if st.hitBody==3 then st.health=0 end
    end
    health=M.EngineHealth(st.health,st.full,setting('knockdown',35)/100)
    if st.health==0 then st.dead=true end
   end
   if st.id then react(st,kind,pos,dmg:GetDamageForce(),amount,dmg:GetAttacker(),health,shaped,dmg:GetDamageType(),ammoOf(dmg),dmg)
   elseif health<=0 then
    -- Killed as it lay: it is the game's ragdoll already, and stays one.
    mark(target,nil) forget(st)
   else F.Hit(st,CurTime(),amount,kind,dmg:GetAttacker()) st.quietAt=nil end
  elseif st.phase=='limp' and st.id then
   react(st,kind,pos,dmg:GetDamageForce(),dmg:GetDamage(),dmg:GetAttacker(),0,shaped,dmg:GetDamageType(),ammoOf(dmg),dmg)
  end
  return
 end
 local waiting=byNPC[target]
 if waiting then
  -- A waiting NPC never leaves a body of its own: the driven one is its body.
  dmg:SetDamageType(bit.bor(dmg:GetDamageType(),DMG_REMOVENORAGDOLL))
  if not waiting.pending then
   -- Hurt directly (fire on it, a trigger): the body reacts at its middle.
   local kind=M.Kind(dmg:GetDamageType())
   if kind then waiting.pending={kind=kind,pos=damagePlace(waiting,dmg),force=dmg:GetDamageForce(),amount=dmg:GetDamage(),attacker=dmg:GetAttacker(),bits=dmg:GetDamageType(),ammo=ammoOf(dmg)} end
  end
  return
 end
 local mode=setting('npcs',2)
 if mode==0 or not target:IsNPC() or not takeable(target) then return end
 local kind=M.Kind(dmg:GetDamageType()) if not kind then return end
 local amount=dmg:GetDamage()
 if amount<setting('min_damage',0) or amount<=0 then return end
 if mode==1 and amount<target:Health() then return end
 local c=chars[target]
 if c and kind=='shot' and flinch(c,target,dmg,amount,CurTime()) then return end
 if c then unflinch(c,target) end
 local taken,why=takeNPC(chars[target])
 if not taken then say(nil,'an NPC stays on its animation: %s',tostring(why)) return end
 taken.pending={kind=kind,pos=dmg:GetDamagePosition(),force=dmg:GetDamageForce(),amount=amount,attacker=dmg:GetAttacker(),shaped=shaped,bits=dmg:GetDamageType(),ammo=ammoOf(dmg)}
 if taken.pending.pos:IsZero() then taken.pending.pos=taken.hips end
 dmg:SetDamageType(bit.bor(dmg:GetDamageType(),DMG_REMOVENORAGDOLL))
end
local function tookDamage(target,dmg,took)
 local st=byNPC[target]
 if not st then
  local c=chars[target]
  if c and took and target:Health()>0 and dmg:GetDamage()>0 and M.Kind(dmg:GetDamageType()) and setting('npcs',2)>0
   and setting('face',1)~=0 and takeable(target) then
   c.nextIdleCheck=0 c.hitFace=c.hitFace or {ent=target,char=c}
   F.Hit(c.hitFace,CurTime(),dmg:GetDamage(),M.Kind(dmg:GetDamageType()),dmg:GetAttacker())
  end
  return
 end
 local pending=st.pending st.pending=nil
 if not pending then return end
 if not took and target:Health()>0 then return end
 if not st.id then F.Hit(st,CurTime(),pending.amount,pending.kind,pending.attacker) st.quietAt=nil return end
 local health=M.EngineHealth(target:Health(),target:GetMaxHealth(),setting('knockdown',35)/100)
 react(st,pending.kind,pending.pos,pending.force,pending.amount,pending.attacker,health,pending.shaped,pending.bits,pending.ammo,pending.carrierDamage)
end
local function killed(npc)
 local st=byNPC[npc]
 if st then died(st) return end
 local c=chars[npc]
 if c then
  if c.hitFace then F.ReleaseLiving(c) end
  if c.eyeControl then F.ReleaseEyes(c.eyeControl) end
  dropShapes(c) chars[npc]=nil
 end
end
local function removed(ent)
 D.EndSettling(ent)
 local st=byNPC[ent]
 if st then
  -- The NPC went without dying (undone, cleaned up): its body goes with it.
  byNPC[ent]=nil st.npc=nil
  local c=st.char st.char=nil
  if c then chars[ent]=nil c.set=nil end
  local rag=st.ent forget(st)
  if IsValid(rag) then rag:Remove() end
  return
 end
 local c=chars[ent]
 if c then chars[ent]=nil c.set=nil return end
 st=actors[ent]
 if st then
  -- Its place among the driven bodies goes with it (the state no longer names the entity below).
  local npc=st.npc
  actors[ent]=nil
  if st.id then if N then N.Free(st.id) end st.id=nil driven=math.max(driven-1,0) end
  unpull(st)
  st.ent=NULL
  if npc and IsValid(npc) then handBack(st,'its body was removed') else forget(st) end
 end
end

local function releaseAll(why)
 D.ClearSettling()
 for _,st in pairs(actors) do
  if st.npc and IsValid(st.npc) then handBack(st,why) elseif IsValid(st.ent) then release(st,why) else forget(st) end
 end
 for k in pairs(actors) do actors[k]=nil end
 for k in pairs(byNPC) do byNPC[k]=nil end
 for npc,c in pairs(chars) do
  if c.hitFace then F.ReleaseLiving(c) end
  if c.eyeControl then F.ReleaseEyes(c.eyeControl) end
  dropShapes(c)
  unflinch(c,npc)
  if IsValid(npc) and (c.hands or 0)~=0 then npc:SetNW2Int('MMDHLActiveHands',0) end
  chars[npc]=nil
 end
 for ply in pairs(pulling) do claimGun(ply,nil) end
 for ply in pairs(claimedPress) do claimedPress[ply]=nil end
 D.RestorePendingLegs()
 driven=0 M.ForgetShots()
end
M.ReleaseAll=releaseAll
function M.Driven() return actors end
function M.Characters() return chars end
function M.Waiting(npc) return byNPC[npc]~=nil end
-- Puts a waiting NPC back where its body is, now, and takes its shapes off: for an add-on that needs the NPC itself
-- (the Advanced MMD Animation Player before a dance starts, which gives a dancer shapes of its own). True when it
-- was waiting.
function M.HandBack(npc,why)
 local st=byNPC[npc]
 if st then handBack(st,why or 'asked') end
 local c=chars[npc]
 if c and c.set then dropShapes(c) end
 return st~=nil
end
-- Hands a living Model Hotloader NPC to the engine with no hit (for add-ons, and for tests). True when it was taken.
function M.TakeNPC(npc)
 if not (M.active and N and IsValid(npc) and npc:IsNPC()) then return false end
 manage(npc)
 if not takeable(npc) then return false end
 return takeNPC(chars[npc])~=nil
end

-- The duplicator and saves (ADR 0378) ------------------------------------------------------------------------------
-- A copy is of the game's own character, not of what the engine does with it at the moment. The body that stands in
-- for a living NPC (takeNPC) is never copied itself (DoNotDuplicate: a save holds the character once, as its NPC), and
-- a copy of it, the body the player sees and aims the tool at, is a copy of that NPC, which waits under the body's
-- hips. A body the engine has is copied loose and with the gravity it had: the engine holds its bodies placed, or
-- moves them through the game's physics without gravity, and a copy pasted so stayed frozen or floated in the air
-- (the user's report of 2026-12-08). A character's face, eyes and turned chest are copied as they were before the face
-- module wrote them (F.CopyOwn). With the switch off nothing of this runs.
local function copiedAs(ent)
 local st=actors[ent] local npc=st and st.npc
 if IsValid(npc) and byNPC[npc]==st then return npc end
end
local function cleanCopy(ent,data)
 local st=actors[ent]
 if st and st.id and istable(data.PhysicsObjects) then
  local objects=table.Copy(data.PhysicsObjects) data.PhysicsObjects=objects
  for i,o in pairs(objects) do
   if istable(o) then
    o.Frozen=nil
    local k=st.host and st.keep and st.keep[i]
    if k then o.NoGrav=(not k.gravity) or nil end
   end
  end
 end
 local c=chars[ent]
 F.CopyOwn(ent,data,{st or false,c and c.hitFace or false,c and c.eyeControl or false})
end
M.CopiedAs,M.CleanCopy=copiedAs,cleanCopy
-- Put in once (a reloaded file finds them in place); each call goes on to what this file has now. After the Model
-- Hotloader's own (persistence.lua), so a copy has its state first.
if istable(duplicator) and not M.duplicatorHooked then
 M.duplicatorHooked=true
 local walk,copy=duplicator.GetAllConstrainedEntitiesAndConstraints,duplicator.CopyEntTable
 duplicator.GetAllConstrainedEntitiesAndConstraints=function(ent,...)
  if M.active and M.CopiedAs and IsValid(ent) then ent=M.CopiedAs(ent) or ent end
  return walk(ent,...)
 end
 duplicator.CopyEntTable=function(ent,...)
  local data=copy(ent,...)
  if M.active and M.CleanCopy and istable(data) and IsValid(ent) then M.CleanCopy(ent,data) end
  return data
 end
end

-- The switch ------------------------------------------------------------------------------------------------------
local HOOKS={
 {'MMDHLActorCreated',function(npc) manage(npc) end},
 {'Tick',tick},{'EntityTakeDamage',takeDamage},{'PostEntityTakeDamage',tookDamage},{'OnNPCKilled',killed},
 {'EntityRemoved',removed},{'OnEntityCreated',created},{'ShouldCollide',B.ShouldCollide},{'EntityFireBullets',fired},
 {'PhysgunPickup',physgun},{'OnPhysgunPickup',stockPickup},{'PhysgunDrop',stockDrop},{'OnPhysgunReload',reload},{'StartCommand',command},{'GravGunPunt',punt},
 {'GravGunPickupAllowed',pickup},{'AllowPlayerPickup',pickup},
 {'PreCleanupMap',function() releaseAll('cleanup') end},{'ShutDown',function() releaseAll('shutdown') end},
}
function M.SetActive(on)
 on=on==true
 if on==M.active then return end
 if on then
  local ok,why=load()
  if not ok then
   status(why)
   if why~='no_module' then fail('the engine',why) end
   return
  end
  for ent in pairs(existing) do existing[ent]=nil end
  for _,ent in ipairs(ents.GetAll()) do if ent:IsNPC() or ent:IsRagdoll() then existing[ent]=true end end
  M.active=true
  E.Wrap()
  applySwitches()
  B.Register()
  for _,h in ipairs(HOOKS) do hook.Add(h[1],'MMDHL.Active',h[2]) end
  M.RegisterProperties()
  status('on')
 else
  M.active=false
  releaseAll('switched off')
  E.Unwrap()
  for _,h in ipairs(HOOKS) do hook.Remove(h[1],'MMDHL.Active') end
  for key,id in pairs(bodies) do if id and N then N.FreeBody(id) end bodies[key]=nil binds[key]=nil end
  B.Forget()
  if N then N.Close() end
  status('off')
 end
 net.Start('mmdhl_active') net.WriteBool(M.active) net.Broadcast()
end
cvars.AddChangeCallback('mmdhl_active_ragdoll',function(_,_,value) M.SetActive((tonumber(value) or 0)~=0) end,'MMDHL.Active')
cvars.AddChangeCallback('mmdhl_active_ragdoll_leg_self_collision',function()
 if not M.active then return end
 local mode=D.LegMode()
 for _,st in pairs(actors) do
  D.LegContacts(st,mode)
  if not st.id and mode==M.LEG_INTERNAL then D.ReleaseLegs(st) end
 end
end,'MMDHL.Active')
for _,name in ipairs({'mmdhl_active_ragdoll_step_limit','mmdhl_active_ragdoll_headshots'}) do
 cvars.AddChangeCallback(name,function() if M.active then applySwitches() end end,'MMDHL.Active')
end
if switch:GetBool() then M.SetActive(true) end
