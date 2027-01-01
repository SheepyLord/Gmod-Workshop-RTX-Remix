# active.lua

The shared file loads the settings and the client controls. On the server it continues in [sv_active.lua](sv_active.lua.md). The server sends only the shared file and its client dependencies to guests.

The native balance and shot tasks control standing movement, including foot placement under a level physics gun. A downed character uses small limb movements from its landing pose. The server claims a physgun target for the duration of a trigger press. The client holds the view steady while Use and mouse input rotate the selected limb.

The Dynamic Active Ragdoll in the game
([ADR 0303](../../../../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md), its second round,
[ADR 0305](../../../../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md), and its third,
[ADR 0307](../../../../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)):
on by default since ADR 0578, Model Hotloader characters only, on the game's own server (single player, or the host
of a listen server). The arithmetic is [active_model.lua](active_model.lua.md), the body shapes are
[active_body.lua](active_body.lua.md), the world a body is in is [active_world.lua](active_world.lua.md), a
character's weapon and what its hands do are [active_weapon.lua](active_weapon.lua.md) (the three are the server's
alone, included past this file's client part; they share its settings, its debug line and the module through
`M.server`), and each client moves the fingers with [active_hands.lua](active_hands.lua.md), included in the client
part; the engine is the module `nldelirium` (the package's `delirium-physics` part,
[delirium/native](../../../../../delirium/native/README.md)). The add-on's autorun includes this file in both realms
after `anatomy.lua`.

- **The switch:** the server's `mmdhl_active_ragdoll` (1 by default since ADR 0578, archived, replicated). While it is 0 nothing
  here runs: no hook (but a client's one-off read of the value at its first entity), no timer, no net message, no
  entity class, the module is not loaded, and no ragdoll, NPC or bone is touched. On, it sleeps until there is somebody it could
  move: two server hooks (`MMDHLActorCreated`, `OnEntityCreated`), the controller properties, nothing else, and the module is still not
  loaded. The first character known to it (`manage`) wakes it (`M.WakeSoon`): 0.05 s after her spawn the module's file is loaded, in the
  next frame `K.wake` opens the engine and puts the hooks in place, so neither the spawn nor the first hit pays for it (offline: 0.5 to 3 ms
  for the file, 0.6 to 10 ms to open). `M.Wake` on a ragdoll wakes it at once (`M.WakeNow`). Half a minute (`M.SLEEPS`) after the last
  character and the last body have gone it sleeps again (`M.Sleep`, asked every 3 s by the tick), the engine left open. `K.wake` loads the module
  (`util.IsBinaryModuleInstalled`, `require` in a `pcall`; a module without the second and the third round's
  functions, as a game not started again after an update still has, or one that does not open, is refused with a word for the settings page and
  one plain line on the console, and everybody falls and dies as the game has it; without a module, as on a dedicated server or without the
  package, there is not even that),
  opens the engine, registers the shapes' class, adds the server hooks, all under the name `MMDHL.Active`
  (`Tick`, `EntityTakeDamage`, `PostEntityTakeDamage`, `OnNPCKilled`, `EntityRemoved`, `OnEntityCreated`,
  `ShouldCollide`, `PhysgunPickup`, `OnPhysgunReload`, `StartCommand`, `GravGunPunt`, `GravGunPickupAllowed`,
  `AllowPlayerPickup`, `PreCleanupMap`, `ShutDown`, and from the third round `EntityFireBullets`), registers the two
  property transports and tells the clients (`mmdhl_active`, two bools: on, and awake; the global bool `MMDHLActiveAwake` for whoever joins later).
  A client has its own hooks (the physics gun's view and beam, `PlayerBindPress` for the wheel during a pull, the fingers' `Think`,
  `MMDHL.ActiveHands`) only while the server is awake. The
  server's word on how that went is the global string `MMDHLActiveStatus`: `on`, `off`, `no_module`, or the reason
  the engine did not start, which the settings page shows. Off again: every body is let go as it is, every waiting
  NPC put back, every shape removed and every box put back into the physics, the hooks go, the engine's bodies are
  freed and it is closed. The module itself never raises a Lua error: it answers `false, text`, and a fault inside
  the engine ends one body; an error in one body's tick ends that body (`bail`), not the tick. An engine whose
  step fails ten times in a row is said once, and all of it goes off with the reason as its status.
- **Settings:** `M.SETTINGS`, the server's (archived, replicated; [active_ui.lua](active_ui.lua.md) shows them):
  `mmdhl_active_ragdoll_npcs` (2: every hit hands a living NPC over; 1 only the hit that kills it; 0 none),
  `_min_damage` (0), `_strength` (100 %), `_force` (100 %), `_knockdown` (35 % of its health: below it a hit
  takes a character down), `_getup` (2 s lying still), `_max` (6 bodies at once), `_corpse_time` (30 s),
  `_health` (100, a ragdoll brought to life), `_headshots` (1), `_step_limit` (1), `_reactions` (0, the engine's
  extra reactions as bits), `_debug` (0), and from the second round `_shapes` (8 living characters, the nearest to
  a player, carry body shapes), `_shape_range` (1500 units), `_touch` (15 N s: what a prop must lose to a
  character's shapes to start a reaction), `_shove` (250 units a second: how fast a player must run into it),
  `_impact` (100 %: damage from falls and active body collisions), `_physgun` (1), `_pull` (100 %) and
  `_blend` (0.35 s back to its animation for poses a usual step apart; nearer ones take less, further ones more),
  and from the third round `_walls` (1: walls stop a body), `_glass` (100 %: how hard a body hits what breaks),
  `_variety` (1: reactions by the weapon, the character and the moment), `_near_miss` (1: a body the engine moves
  flinches at shots that pass it; 2 also takes a living NPC a player shoots past; 0 nothing), `_weapons` (1: a held
  weapon is kept or dropped by its size; 0 always kept, 2 always dropped), `_aim` (1: a kept gun is pointed at who
  hit it; 2 also fired; 0 it looks at no one) and `_fingers` (1). `_hostile` (1: [active_will.lua](active_will.lua.md)) and
  `_push` (100 %: movement, view sway and slowdown during a nearby hostile ground attack).
- **Asked by others:** `M.Has(ent)` (a body is this file's in any way, until it is left as a corpse), `M.Hostile(ent)`, `M.Shove(player,
  direction, strength)`, `M.HandBack(npc, why)`. A hostile ground attack can use `M.Shove` on a nearby
  player. Setting `_push` to zero suppresses its movement effects and leaves combat damage unchanged.
  Standing on a body never triggers a forced shove or a collision bypass. A body whose NPC was killed carries `MMDHLKilled` = {`at`, `by`, `part` (0 to 17),
  `amount`, `head`, `blast`, `speed`, `running`, and, once it lies, `left`: whether the hand on the wound is her left one}; it goes when nothing has moved or touched it for `_corpse_time` seconds, by the life
  layer's `Still` where that has it, and never before that layer's `Stage` says that she is dead (4): one who lies there and has not died is
  not tidied away. A body that stands in for a living NPC carries `MMDHLStandsIn`, which the game's quick save keeps: after a quick load nobody knows it any more,
  and [seen.lua](seen.lua.md) takes it away and shows her. Past `M.DEAD_MOST` (24) bodies the one that has been dead the longest makes room.
- **The server's time** (`K.clock`, `K.room`, `K.thin`). A tick has to be done before the next one is due; where it is not, the game runs those it owes in one
  picture, up to half a second of them. Twenty in a fight at 120 ticks a second, six of them in the engine's hands: 8.5 ms a tick of the 8.3 there are, 60 ticks and
  0.74 s a picture (run r3g; 0.09 s with the switch off). So a body more is taken only while this file's tick, that body counted in, keeps under `M.TICK_SHARE` (a quarter)
  of a tick, by what bodies have cost so far on this computer (`K.unit`), and none for two seconds after the server was behind: fewer ticks in half a second of the
  clock than there should have been (`M.IN_TIME`; slow motion counted out, a menu or a load left out). While it is behind, or this file takes more than its share, one
  body goes every half second (two when it is far behind), the one farthest from every player: to its animation the short way when it is on its feet, to the ground as the game's own ragdoll
  otherwise, one that is dead to whoever has the dead. Never one that somebody holds or looks at from near (150 inches), nor the last. `_max` (6) stays the upper end.
- **Nothing past all reason** (`K.sane`, `K.look`, `K.lookAll`, `K.onto`). The game removes an entity one of whose parts goes or spins past its limits ("Crazy angular
  velocity ... Removing!"), and with it a character. The place of a hit on any of a character's ragdolls is put onto her when the damage names one off her (the game pushes
  the part at that place: a lever of its length), and what a part has more than 2,500 degrees or 900 inches a second (against all of her) is taken back, not a number becomes
  rest: at once after every hit, in every tick for three seconds after one, and while she is dying (until the life layer's fourth stage) as long as anything is
  made fast to her, that thing included (an add-on that welds a dying soldier's gun to the hand and lets it fire on pushes our light hands with 2,000 a shot).
- **Which part a deadly hit met** (`K.partOf`): of one who was still herself her body is made in that very tick, and a line meets it in the pose its model is spawned in;
  the game's own hitbox group for the shot says it (`LastHitGroup`), and of that group's parts the one whose middle is nearest.
- **Ready before the first hit** (`K.prepare`, one character each half second while she stands about): the engine's body for a character of her kind,
  and once a session an agent made and let go, which has the engine's own code read from the disk (offline 5 ms at the first body, 1 ms after).
- **A body that lies and never comes to rest**, a limb caught between two things, waits no longer than `M.RESTLESS` (4 s) past its time.
- **Old defaults** (`M.DEFAULTS_VERSION`, `M.OLD_DEFAULTS`, `mmdhl_active_ragdoll_defaults`): the game keeps every
  archived console variable's value whether or not it was changed, so a new default does not reach a game that ran
  the old one. Once per server, at load, a setting still at an old default is moved to the new one (the flinch's
  share, 12 in the fourth round, to 0; the switch itself, 0 until ADR 0578, to 1 with version 5, and whose game it is reads one line in the chat, once, that it is on now
  and where the switch is (`MMDHLActiveMoved`, `mmdhl.active.moved`); [ADR 0321](../../../../../docs/decisions/0321-active-ragdolls-every-hit-the-engines-and-a-gun-that-holds-a-character-on-its-feet.md)), and the version is kept; a value set after that stays.
- **Whose characters:** only the citizens and Combine soldiers spawned while the switch is on are the engine's to
  take (the user's limit for the second round): `OnEntityCreated` looks at each new NPC 0.3 and 1.5 seconds later,
  once the Hotloader has made it its own, and keeps a record of it (`M.Characters()`). What stood in the map before
  stays as the game has it. An eligible independent ragdoll can request balance from Character → Physics.
- **A body in the engine:** `bodyFor` makes one per carrier (rig key): `M.Bind`, the skeleton with its arms hanging
  (`M.StandSkeleton`), and the module's `Body`, tried again with the fit's ankles lower or higher until the
  engine's soles are the model's (`M.NextDrop`; with debug on the console says by how much), and what each of the
  18 shapes weighs (`Masses`).
- **One system at a time per body.** A character is, at any moment, one of:
  - its own animation (a living NPC), with body shapes that follow its bones (`shadow`) when it is among the
    nearest to a player and something that moves by the game's physics, or that somebody carries, is within `M.PROPS_NEAR` (300) inches
    of it, or a fast one that could be there before the next look (`M.PROPS_FAR`, 900) (looked at twice a second, `K.propsNear`; for `M.PROPS_KEEP`
    seconds after; not a gun that falls, nor another body of this file's). They are told where to be thirty times a second (`M.FOLLOW`), not in every tick. Its box is out of the physics meanwhile (the box still
    answers traces, blocks players and moves the NPC). Otherwise the shapes are parked, nothing is moved for them, and the box is the game's
    again; back in use they are put where the bones are (`B.Resume`), not swept there;
  - the engine's (`engage`): a ragdoll of its carrier shows it, placed each tick where the engine has the body
    (`N.Step`, `N.Pose`), with its motion and its own collisions off (traces still find it) and kept awake (the
    game sends a ragdoll's pose to the clients only while one of its bodies is awake); what the game's physics has
    to say comes through its shapes (`plain`): each tick what the physics did to them goes to the engine as pushes
    (`B.Read`, `N.Feel`), and they are sent after the pose shown (`N.Drive`, `B.Send`);
  - the game's own ragdoll (`down`): a body that has gone down and lies slow for 0.3 s (`M.Decide`: `down`) is
    let go to Source's physics as it is, its agent freed and its place among the driven bodies with it, its shapes
    parked; the Dynamic Ragdoll Collision Joint may have it. So a lying character has its model's own shape on the
    floor and its own joints (the engine's body is 21 capsules the size of a person's: lying, a head or a chest sat
    in the floor and the joints rested where the engine's limits let them).
- **The world a body is in:** its own, read by [active_world.lua](active_world.lua.md): a 25 by 25 grid of ground
  heights round the hips (cells of 10 units; a sample that meets nothing is a drop), sampled again when the hips
  leave the patch's middle or its height band, at most every 0.15 s, and at least every 2 s (`M.PatchStale`); the
  walls round it as boxes, taken every 0.1 s while it moves and every 0.5 s while it stands; what it is about to
  break; deep water. Everything that moves meets the body's shapes instead.
- **Where a living character stands** (`takeNPC`, `before`, `risen`, `stance`): a Model Hotloader NPC's soles are a
  little over the ground in its animation (2.2 units measured), and the engine stands a body on the ground itself,
  so in the second round every takeover dropped the body and every hand-back popped the NPC up. Now the gap under
  its lower sole is measured at the takeover (the lowest point of its feet's hulls as they are in its pose, over
  the ground under it; `M.Lift`) and the engine's ground is raised by it under that body
  (`W.Raise`): all of it while the body is upright, none of it once it lies (`M.LiftShare`, a step at a time), again
  when it stands up. The engine stands with its hips 1.4 units ahead of its ankles and a citizen's animation with
  them 4 ahead, so the trunk went 3 units back in the first half second of every takeover: now the engine is told
  to lean by the difference (`M.StanceLean`, `leanNow`: the engine's lean message, told again every half second
  while the body reacts, since a shot's reaction drops it). The NPC is put back by its feet (`seat`: the middle of
  its animation's feet where the middle of the body's feet is; by its hips it stood 3 units behind its own feet
  after every takeover), where its own box rests on the ground (`M.STAND_OVER`, not an inch over it). And a
  standing body's feet are kept where they stand (the module's planted feet, `N.Switches`): left to themselves
  they crept backward a third of an inch a second, and the body with them.
- **Hits:** `EntityTakeDamage` reads the kind (`M.Kind`), the place and the force. `react` turns them into the
  engine's reaction: a shot (`N.Shot` with the push `M.ShotPush` and the engine's health figure `M.EngineHealth`),
  a blast (`N.Explosion`, `M.Blast`), a blow (`N.Melee`), a shock (`N.Tase`), fire (`N.Fire`), a crushing prop
  (`N.Push`, unless the hit came through the shapes, whose push the engine has already). Health 0 is a kill: a
  killing shot has the engine's own dying fall, anything else drops the body limp at once (`limp`). A body that
  lies as the game's ragdoll takes no hit from the map (the game calls every bump a crushing one).
- **Varied reactions** (the setting `_variety`): a shot is answered by the engine's set for its weapon, from the
  hit's ammunition and damage type (`M.ShotSet`: a shotgun's, a sniper's, a rifle's or a hand cannon's, any
  other), and a weak character's by the weak set of the same; each character has traits drawn when it is first
  seen (`manage`: one citizen in three is weak, citizens are timid and cower from a blow, some dive when shot at
  twice); each fresh agent has the engine's extra reactions of the setting and each of the others by chance
  (`afresh`, `M.ReactionBits`); a shock lasts as long as it was strong (`M.ShockSeconds`); fire is told once and
  its end when neither the body nor its NPC burns any more; a fall faster than 6 m/s is braced for (`N.HighFall`);
  hit hard beside a real drop, a character may go over the edge the way it was pushed (`overEdge`, `M.LedgeAhead`,
  the module's staged fall, whose heading is in the world's own axes: `M.FallHeading`); and a character lies as
  long as it is hurt before it gets up (`M.GetUpWait`, drawn when it goes down). Off: every hit of a kind gets the
  same answer, as in the second round.
- **Shots that pass close, things thrown** (`fired`, `nearMisses`, `takeNear`, `incoming`): every shot fired is
  kept until the tick (`EntityFireBullets`, at most 32 a tick). A body in the engine's hands that one passes within
  75 units of its chest, and did not hit, flinches and looks (the module's `Near`; a diver dives at the second),
  and knows who shot; with `_near_miss` at 2 a living NPC a player shoots past is taken for it. A prop of 2 kg or
  more that comes at a body faster than 220 units a second is looked at, and a nimble character ducks (`N.Thrown`).
- **Weapons and hands:** [active_weapon.lua](active_weapon.lua.md). The NPC's weapon goes with the body (`G.Take`
  at the takeover, `G.Back` at the hand-back), falls at the events `react`, `down` and `died` raise (`G.Event`),
  the body looks at who hit it and points a kept gun there (`G.Aim`, each tick), and what the hands do is said to
  the clients (`G.OwnHands` twice a second for the characters on their own animation, `G.BodyHands` each tick for a
  body).
- **What touches the shapes** (`touches`, `hurt`, `shoves`): what a prop loses to a living character's shapes
  along its own way adds up and fades (`M.TouchImpulse`, `M.Touch`); at the `_touch` setting the engine takes the
  character, with what the props lost for a push (a prop that stood still lost nothing: a character that walks
  into a crate is its animation's affair). A thing that hits a character's shapes costs it health by the speed the
  thing itself came at (`M.ImpactDamage`), once per meeting by its hardest touch, as a crushing hit by whoever
  threw it. A player who runs into a living character at the `_shove` speed or faster shoves it: the engine takes
  it with the push of the run (`M.Meets`, `M.Shove`; by the player's velocity of the tick before).
- **Living NPCs:** `takeNPC` creates a `prop_ragdoll` of the NPC's model in its pose (`GetBoneMatrix`), gives it
  the character's look and drawn model (`mmdhl.InheritCorpse`, as a corpse gets them), hands it to the engine
  balancing with the character's shapes (made here if it carried none), and leaves the NPC not solid, frozen
  (`COND_NPC_FREEZE`; a thaw left over from before is taken away first, or the freeze ends with its next thought and it goes on
  fighting beside its body), its middle kept near the body's hips (`follow`: moved when the hips have gone
  `M.NPC_FOLLOW`, 3 units, from where it waits, not every tick), and hidden a tenth of a second later
  (`MMDHLActiveTaken`); the damage is marked `DMG_REMOVENORAGDOLL`, so a waiting NPC never leaves a second body.
  The body begins with the speed the NPC's legs had (`K.pace`): the game says 0 for the velocity of one that walks or runs, its
  `GetMoveVelocity` says what it does. All 18 bodies are told that speed after they are let go to move (a pinned body takes no motion),
  so one that is hit while it runs goes on for two or three steps instead of stopping dead.
  Not taken: a dancer of the Advanced MMD Animation Player, a posed proxy, one an add-on refuses with the hook
  `MMDHLActiveCanTake(npc, why)` (why: `gun`, `hit`, `push`, `other`; it is asked often, twice a second for each character for its shapes and its face, and
  the question alone means nothing: answer it quickly and do nothing else), one in a map's own scene (`NPC_STATE_SCRIPT`), one whom prop protection keeps from
  the player who shoots or runs into it (`K.mayHurt`: `CPPICanDamage`; its own hook may come after this one), one past the most bodies at once, and one more
  than the server has time for (below). A hit that somebody
  else takes away is not answered; one that is refused outright is forgotten with the next. The physics gun asks prop
  protection first (`K.gunMay`: `CPPICanPhysgun`, `PhysgunDisabled`), and the body has the NPC's creator and owner, and what is persistent (Sandbox's `sbox_persist`) stays where it is. The hit's reaction comes in `PostEntityTakeDamage`,
  when the game has said how much health is left. A hit on the stand-in body is passed on to the NPC
  (`ScaleNPCDamage` by where the hit landed, then `TakeDamageInfo`; the fifth round below): its health is the NPC's. Killed
  (`OnNPCKilled`), the body is the corpse: the pending hit is reacted to as a kill, its shapes go on with the body,
  `CreateEntityRagdoll` is run for add-ons, and the NPC goes a tenth of a second later; at rest the corpse is
  Source's ragdoll again, removed after the corpse time when the game keeps no corpses. One killed while the beam has it
  hangs from it by the same point while its strength goes (`dyingHeld`, about a second, or until the trigger is let go of);
  then the game's own gun has the corpse. Add-ons hear
  `MMDHLActiveTaken(npc, body)` and `MMDHLActiveReturned(npc, why)`.
  Every hook is run apart (`ask`): a mistake in another add-on's function is printed once and ends nothing here. When the
  way out of a body fails itself, the body is struck off and its character shown again (`leave`).
- **What cannot go on as it is** (`bail`, [active_ways.lua](active_ways.lua.md)): never a jump. A character that stands goes over
  to its animation in a picture that moves, one that lies, falls or is off its feet lies as the game's ragdoll and gets up later.
  A get-up that is blocked or fails is tried again, for as long as it takes; the NPC is not stood up where it lies.
- **Calm again** (`calmAgain`): one that stood calm before the hit and has no enemy is put back into that state before it may
  move. The hit makes an NPC alert, and the first thing an alert one does is to turn the way the game finds reasonable, 20 to
  140 degrees in a fifth of a second. One whom an enemy hit is left alert.
- **Back to its animation** (`goBack`, `handBack`, `seat`): steady on its feet (`M.Decide`: `handback`), the NPC is
  stood where the body stands, facing as its hips face (`M.Facing`), moved so that the feet of its animation are
  the body's; the body's picture then goes from the engine's pose to the pose the frozen NPC has there (`M.Blend`,
  phase `return`), for as long as the two poses are apart (`M.PoseApart`, `M.BlendTime`: the `_blend` time for
  poses 8 units or 45 degrees apart, from 0.4 to 2.5 times it; the user's request of 2026-12-02), and only then
  is the NPC unfrozen, shown and given its drawn model back (`MMDHLFormerActor`), the body hidden and removed 0.3 s
  later. So nothing jumps when the two change places. Hit, pushed or pulled on its way back, the engine has it
  again from where its picture is (`resume`). How long it stands steady before all this follows its last hit
  (`M.SettleTime`: longer after a hard one and with little health left).
  **The pose the picture goes to is read once, where the NPC has waited, in its own frame** (`ownPose`:
  `WorldToLocal` of each bone under the 18 bodies), and both the place it is seated at and the pose it has there
  are worked out from that (`seat`: `LocalToWorld` at the new place and facing). The pose is the server's to say,
  and for a while after a move it is not the pose of where the NPC is: the server keeps an animating entity's
  bones for a tenth of a second and does not make them again when the entity is moved (read after `SetPos`, as
  until the first run of the package as built, the picture went to a pose 4 units from where the NPC then stood
  and jumped there at the hand-back), and it holds a foot the animation has planted to its place in the world,
  letting go of it slowly (read an eighth of a second after the move, one foot was still 3 units off). So the
  waiting NPC is not moved every tick (`follow`: by steps of `M.NPC_FOLLOW`, `st.npcAt`), and one that was moved
  less than `M.NPC_SETTLED` (0.6 s) ago is held still until then (`goBack` is asked again each tick while
  `M.Decide` says `handback`); a steady body's NPC has stood that long as a rule. The body is its NPC's own to the
  game's traces (`rag:SetOwner(npc)`, as its shapes are): the server sets an NPC's feet on what is under them, and
  the waiting NPC had stepped onto the body that stands in for it (a foot 16 units up in its pose, the round's
  fifth PoC run). A corpse is nobody's.
- **Ragdolls** use Character → Physics → Stand up or Put down on a compatible 18-body `prop_ragdoll`.
  The [character menu](life_ui.lua.md) uses `mmdhl_active_wake` and `mmdhl_active_rest` as property transports.
  The server rechecks ownership, property and tool permission, carrier and operation. It compares the
  32-bit binding generation and 32-bit Life selection after the entity against the current actor.
  The selection is zero with Life off. An older entity-only message cannot identify a binding.
  On activation the server records which entities already existed. The menu uses their creation ID
  in `MMDHLActiveExisting` to disable a new takeover. A new binding on the same entity keeps that
  limit. A different occupant of the same index ignores a stale marker. The server checks its own
  membership table before accepting any request.
  A ragdoll brought to life (`dummy`) has the health of the setting and shapes of its own; one that
  lies on the ground gets up at once, one that stands or hangs is the balance's. A shot to its head kills it when
  the setting says so; put down or dead it goes limp and is let go when it lies slow.
- **Getting up** (`lying`, `rise`, `risen`): a living character that has lain slow and unheld for its get-up wait
  (`M.DecideDown`; the wait is its own, `st.getup`) and does not lie in deep water is taken by the engine again as
  it lies, on the ground itself, and gets up by the engine's own get-up motion, from its front or from its back
  (the module's `GetUp`, with the pose it lies in). When the motion is over (`State`, `rising`) the body gets a
  fresh agent (`N.Renew`) standing where it stands, on the highest ground under its hips and its feet, raised by
  its lift again; it balances, held by the chest for its first 0.4 s (`M.STEADY_TIME`), and the picture is faded
  from the motion's last pose to the engine's for as long as the two are apart (a quarter second for poses a usual
  step apart). A body the module has no motion for is helped
  up by a leash on its chest, as in the first round. A get-up that does not come to its end is given up: a living
  NPC is stood where it lies, a ragdoll lies on and tries again; with no place among the driven bodies a character
  lies on and tries again a second later.
- **The physics gun** (`physgun`, `startPull`, `pulled`): the gun does not hold an engine-driven body. Fired at a
  living character (which the engine then takes) or at a driven body, it pulls the part the beam hit toward the
  beam's end with a spring (`N.Drag`), for as long as the player fires; the wheel is the beam's length
  (`StartCommand`; the client keeps the wheel from changing weapons meanwhile), the gun's other button ties the
  part where it is, and reloading the gun at the body unties it. A pulled or tied body is never handed back or let
  go. A body that lies as the game's ragdoll is the gun's as any ragdoll is. The gravity gun's punt is a push; a
  driven body is not picked up by hand or by the gravity gun.
- **For add-ons and tests:** `M.TakeNPC(npc)` hands a living NPC over with no hit, `M.HandBack(npc, why)` puts a
  waiting NPC back at once and takes its shapes off (the Advanced MMD Animation Player calls it before a dance
  starts), `M.Manage(npc)`, `M.Waiting(npc)`, `M.Characters()`, `M.Driven()`, `M.Release(ent)`,
  `M.ReleaseAll(why)`, and `M.Profile(true)`, which adds up the seconds each part of the tick takes.

## The fourth round

[ADR 0310](../../../../../docs/decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md): a ragdoll the game's physics moves, states that last, water, and four of the proposals.

- **The driven body.** With `mmdhl_active_ragdoll_drive` at 1 a body the engine moves is a simulated ragdoll
  ([active_drive.lua](active_drive.lua.md)): `engage` calls `D.Begin` and parks the character's shapes, the tick
  calls `D.Before` before the step and `D.After` after it, and `disengage`, `loose` and the hand-back call `D.End`.
  A get-up's clip and the blend back to the animation are poses the bodies are led to (`D.After` with the pose,
  `D.Sync(st, false)`); `risen` has the engine take the game's bodies again once the blend is over. The module must
  have `Host`, `Sync` and `Lead`, or the switch stays off with the older module's message.
- **A get-up that something blocks** (`st.blockedAt`): while the bodies stay `M.RISE_BLOCKED` units from the clip's
  pose for `M.RISE_BLOCKED_FOR` seconds the get-up is stopped, the body lies `M.RISE_AGAIN` longer and tries again;
  after `M.RISE_TRIES` a living character is stood where it lies and a ragdoll brought to life lies on.
- **What a body meets** (`met`): the game's `PhysicsCollide` for a driven body's 18 bodies (`D.touches`). The map
  met by the hips, the spine, the chest or the head at a fall's speed hurts (`M.FallDamage`); a prop or another
  ragdoll hurts by its weight and speed, as a hit on a shape does. The game's own crushing and falling damage on a
  driven body is refused: it counted a limb's swing as a fall.
- **Lingering** (`mmdhl_active_ragdoll_linger`): `react` sets `st.linger` (`M.Linger`: by the hit and by what the
  character has left) and gives the engine's shot reaction that long a hand on the wound (`M.WoundHold`);
  `M.Decide` hands a character back only when it has stood steady that long.
- **Hurt limbs** (`mmdhl_active_ragdoll_limbs`): `injure` adds to the limb of the body part the hit met (the fifth
  round below; until then the body nearest the hit) (`M.LIMB_OF_BODY`, `M.Injure`), kept in the character's own record for its life (`c.hurt`), and `tellHurt` tells
  the engine again every `M.HURT_EVERY` seconds (it forgets an injury when a behaviour starts).
- **On the ground** (`floor`, the phase `floor`): a living driven body that goes down stays the engine's. One that
  went down hurt (`wentDownHurt`) or stays down (`staysDown`: less than `mmdhl_active_ragdoll_wounded` of its
  health left, or a leg that does not carry it, `M.LegsOut`) is told the engine's injured-on-the-ground with its
  wound and who hit it, for `M.FloorTime`; then it gets up, or, staying down, rests as the game's ragdoll for
  `M.RestTime` and stirs again (`lying`). Hit again on the ground it is busy with that hit. (What it does there is its
  own muscles' now: "Alive" below.)
- **The physics gun** on a driven body ([ADR 0321](../../../../../docs/decisions/0321-active-ragdolls-every-hit-the-engines-and-a-gun-that-holds-a-character-on-its-feet.md)): the game's physics
  holds the point aimed at on the beam's end (`st.drag.body`, the point in that body's frame, the beam's end;
  `D.After` does the holding), and what the character does in that hold goes by whether it is on its feet. The
  fourth round's first hold had every body hang, and a standing character dropped to the ground the moment the gun
  took it; a spring led at a walk, the first answer to that, left the point a body's length from the beam.
  - **on its feet** (`onItsFeet`: in the phase `react`, the engine balancing, its hips between `M.GUN_UP` and
    `M.GUN_LIFTED` of standing height) it keeps its balance (`gunHold`; `st.drag.stand`): nothing of the engine's is
    stopped. The point is taken to the beam's end no faster than `M.GUN_STAND_MOST` inches a second
    (`st.drag.most`). Held still it stands; drawn along it leans and steps after the beam; when the beam goes
    faster than it can, it loses its feet. Along the ground the point is on the beam's end; up and down it is the
    engine's (`st.drag.free`: the hold sets the point's velocity along the ground and leaves the engine's word for
    the rest), until the beam's end has been raised or lowered since the gun took the character (`st.drag.z0`) by
    more than a band (`M.GunRise`; `M.GUN_BAND` inches, or `M.GUN_BAND_REACH` of the beam's length): from then on
    the point goes up or down by what is over the band, from where it was when the beam went beyond
    (`st.drag.zAt`), and back within the band it is the engine's again.
  - **the body held** (`gunBody`): the one aimed at, but never the hips, the engine's root: the body over them has
    the point then, standing or carried. While the gun has it, it weighs `D.GRIP_SHARE` of the character (`D.Grip`,
    put back by `unpull`'s `D.Ungrip`), so that the game's joints draw the body after it;
    A character taken by its hips is held by the body over them, at the same point: the hips are the engine's
    root, and a point held off them turns the whole character over;
  - its own muscles have it whenever something holds it off its feet or until it is exhausted, the gun or not (`hangs`):
    a tie, a tool's freeze. Every way out of a hold ends them, and the tick watches that nobody hangs from nothing;
  - **off its feet** it is carried (`gunCarry`): `D.Held` hands it to its own muscles (`st.carried`, "Alive" below), the point is
    on the beam's end in height too, and it keeps the slower pace until it has caught up with the beam's end
    (`st.drag.easeAt`; within `M.GUN_CAUGHT` inches, or `M.GUN_EASE` seconds on). A body taken where it lay or while
    it got up is carried from the start; a limp one, dying or put down, is held the same way and the engine is told
    nothing;
  - `gunMode` looks every tick, after the engine's word: a character off its feet (not balancing, its hips under
    `M.DOWN_UPRIGHT` or over `M.GUN_LIFTED`, 1.3 of standing height: a living character stands at up to 1.17) for
    `M.GUN_OFF` seconds is carried (not in the first `M.GUN_GRACE`
    seconds of a takeover: one taken as it crouched stands up first); a carried one that could stand
    (`standable`: its hips between `M.GUN_STAND_LOW` and `M.GUN_STAND_HIGH`, its trunk upright, `st.trunk`, and
    slow) for `M.GUN_ON` seconds, no sooner than `M.GUN_AGAIN` after it was taken off its feet, gets a fresh agent
    on its feet as one that got up does (`gunStand`, `risen`) and keeps its balance again. One that falls again
    within `M.GUN_FAILED` seconds has failed, and after `M.GUN_TRIES` failures it is carried until the gun lets go;
  - let go, a character on its feet stands on and is handed back when it has stood steady; a carried one that could
    stand finds its feet (`st.standNow`, `risen`), and one that could not breaks its fall.
  The gun's other button freezes the body the gun has (`st.frozen`); the trigger that made the tie, still held,
  does not take the body again (`st.tiedBy`, until it is let go: without it a tie lasted a tick); reload frees it, a
  punt is the game's own.
- **Water** (`wet`, `lying`): a living character that stands in deep water is handed to the engine, and a body that
  rests in deep water is the engine's again; [active_world.lua](active_world.lua.md) does the swimming.
- **A flinch** (`flinch`, `flinching`, `unflinch`; `mmdhl_active_ragdoll_flinch`, 0 by default: every hit that
  counts hands the character to the engine, and a flinch is the player's choice,
  [ADR 0321](../../../../../docs/decisions/0321-active-ragdolls-every-hit-the-engines-and-a-gun-that-holds-a-character-on-its-feet.md)): with the setting over 0, a shot on a living character
  that `M.Flinches` calls light is not a takeover. Its spine's and head's bones (`M.FLINCH_BONES`) are turned on the
  server (`ManipulateBoneAngles`) about the level axis across the hit's way and, for a hit to one side, the upright
  one, each by its share of `M.FlinchLean` and `M.FLINCH_TWIST` over `M.FlinchCourse`; each bone's two axes are
  taken in its own frame as its animation has it at the hit. A character that is taken over, removed or left when
  the switch goes off has its bones put back.
- **Shapes ahead of the bones** (`idle`): a character's shapes are put ahead of its bones by what the NPC has moved
  since its hips' bone last changed (`M.ShapeLead`).
- **Vehicles** (`vehicles`, `brace`): ten times a second, for every vehicle over `M.CAR_SPEED` (the list is taken
  again each second): a driven body in its way (`M.CarHits`) braces at it (`braceForImpact`), and with every hit
  taking a character over (`mmdhl_active_ragdoll_npcs` 2) a living one is handed to the engine `M.CAR_TAKE` before
  the hit and braces. A brace nothing came of ends with the character finding its stance again.

## The fifth round

[ADR 0325](../../../../../docs/decisions/0325-active-ragdolls-arms-at-rest-hands-that-close-hits-where-they-land-and-eeer.md):
the user's report of 2026-12-03 (arms "always trying to keep straight", "the palm is always open", "too weak and quite
easy to lose balance", damage "too less", "struggle too hard on the ground and keeps rolling") and their add-on EEER.
The arms at rest are the engine's module's (`Engine::rest_arms`), the hands' states [active_model.lua](active_model.lua.md)'s.

- **Where a hit lands** (`hitBody`, `hitGroup`): `takeDamage` puts a shot or a blow on a body in the body part its
  line meets (a trace of `M.HIT_TRACE` inches each way along the hit's direction through where it landed, against
  that body alone, `MASK_SHOT`), the nearest part where there is no line or it meets none; it is kept for the
  reaction (`st.hitBody`, `st.hitBodyAt`), whose `injure` weakens that part's limb; the hit that takes a character
  over lands on the NPC, and `react` traces its line through the body that now stands in the NPC's pose. The hit group passed to
  `ScaleNPCDamage` is the one the model's own hitboxes give that part's bone (read once per model: as a shot on the
  NPC itself has it; `HITGROUP_GENERIC` for a model with none, as the NPC's box is), or `M.HitGroup` where they give
  that bone none (a collarbone is the chest). A ragdoll brought to life is killed by a shot whose line meets its head.
- **The face** (`face`, every tick of a driven body and of one that lies as the game's ragdoll): what changes on a
  waiting NPC's face (its morphs, `mmdhl.GetMorphWeight`) by more than `M.FACE_CHANGE` is put on its body's
  (`mmdhl.SetMorphWeight`), at most every `M.FACE_EVERY` seconds, against what the body was given at the takeover.
  EEER's faces for a hit, a scene's or any other add-on's go to the body that is seen.
- **Beside EEER** ([active_eeer.lua](active_eeer.lua.md)): the tick keeps its wrappers in place every two seconds,
  `died` marks a corpse the engine moves as it dies (`E.Dying`) before it runs `CreateEntityRagdoll`, and switching
  off takes them away (`E.Unwrap`). `M.EngineHas(ent)` says whether the engine moves a body now.
- The impact record a meeting keeps is `keeper.met` (until this round `keeper.hurt`, the name a driven body keeps its
  hurt limbs under).

## The duplicator and saves

[ADR 0378](../../../../../docs/decisions/0378-copies-of-what-the-active-ragdoll-has-are-the-games-own.md): a copy (GMod's
Duplicator tool, a save) is of the game's own character, not of what the engine does with it at that moment. Two
wrappers, put in once when the file loads (`M.duplicatorHooked`), after the Model Hotloader's own in persistence.lua,
and doing nothing while the switch is off:

- `duplicator.GetAllConstrainedEntitiesAndConstraints`: the body that stands in for a living NPC (`DoNotDuplicate`, so
  a save holds the character once) is copied as that NPC (`M.CopiedAs`), which waits under the body's hips. Before, a
  copy of the body the player sees was empty, and the tool pasted nothing.
- `duplicator.CopyEntTable` (`M.CleanCopy`): a body the engine has is copied with its bodies loose and with the gravity
  they had before the engine (`st.keep`), not frozen or floating as the engine holds them; and the face, eyes and
  turned chest of a body or a living character go into the copy as they were before the face module wrote them
  (`F.CopyOwn` in [active_face.lua](active_face.lua.md)).

`died` clears the body's `DoNotDuplicate` when it becomes its NPC's corpse: from then on it is copied and saved as any
ragdoll.

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md)
(a made-up game and a recorder in place of the module).

## Alive

The round of 2026-12-24: a character should look as if it felt what happens to it. Weight and timing before activity:
"held too active, too light" and "keeps rolling" were the user's words on earlier rounds.

- **One actor, two movers.** Where the engine has no word the body moves by its own muscles
  ([active_muscles.lua](active_muscles.lua.md), `st.muscle`) and the engine leaves it out of its steps (the module's
  `Pause`): carried by the physics gun (`gunCarry`, `D.Held`), lying (`floor`, `D.FloorMotion`; a body that rests as the
  game's own ragdoll and is hit, `lying`), dying (`D.After` in the phase `limp`). Back to the engine it gets a fresh agent
  in its pose; one that is set down or let go where it can stand (`gunStand`, `st.standNow`) gets the one that stands it,
  before anything is asked of the old one. A dying body is let go by its own motion, not by the engine's word.
- **Nothing of its own pushes it** ([active_drive.lua](active_drive.lua.md)'s `D.NeckWant`,
  [active_muscles.lua](active_muscles.lua.md)'s `U.Arms`). The engine holds head and arms itself and braces them against the
  chest; a head turned past the module left the chest with the engine's half of it, tick after tick. A character touched
  without any force walked 299 units and at 66 ticks always fell, only because it looked at who had touched it. Head and
  arms now go through the module's `Lead`: 20 and 36 units, no fall. This was the largest part of what looked unstable
  and too light: a pistol's shot in the arm took a citizen down in 7 of 8 runs, now in 3 of 10, by a draw.
- **A hit has a beginning and an end** ([active_acts.lua](active_acts.lua.md)): the jolt (`react` calls `A.Jolt`), the
  engine's reaction, the coda, and the way back limb by limb (`M.BlendStaged`). Whether it takes a character down is drawn by
  the share of its health it took and what it has left (`M.GivesWay`, `M.LegHolds`): a moment later its legs give
  (`A.GiveWay`). A stagger without a stand between does not go on for ever (`A.Stagger`).
- **A thing on its head** (`A.Bonk`): it ducks, puts both hands over its head, rubs it and looks who did it.
- **Its shoulders** ([active_body.lua](active_body.lua.md), `M.SHOULDERS`): a moved NPC's joints hold arms that hang, and that
  go up to what holds it. Before, every takeover began 20 degrees outside its shoulders' range.
- **Where it hurts** (`st.woundSpot`: the place, in that body's frame, and the body) is kept for the hand that goes there.
- **What it tells**: `A.Tell` at each event, `A.Feed` for what lasts: the life layer and the hook `MMDHLActiveFeeling`.
- New setting: `mmdhl_active_ragdoll_struggle` (60 %).

## Repeated bodies in multiplayer

On a multiplayer client, the context menu checks the body count through
`CarrierBodyCount` when available. This keeps a repeated 18-body character selectable
if Source omits an unchanged count. Server checks still read its physics objects.

While the controller is awake, both realms suppress stock step sounds from an NPC that
has handed control to a body. This also works with Life sounds off. Other NPCs, voice
sounds and body impacts pass through.


## Developer diagnostics

`mmdhl_character_report` answers an authorized host or admin on request. The request names an entity,
its generation, the Life selection and a 16-bit request number. The reply echoes the number with at most
220 bytes from `Life.StrainReport`. The client discards stale replies. Requests share the controller
properties' per-player quarter-second interval. This channel has no idle timer or automatic traffic.
