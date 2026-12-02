# active.lua

The Dynamic Active Ragdoll in the game
([ADR 0303](../../../../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)): experimental, off by
default, Model Hotloader characters only, on the game's own server (single player, or the host of a listen server).
The arithmetic is [active_model.lua](active_model.lua.md); the engine is the module `nldelirium` (the package's
`delirium-physics` part, [delirium/native](../../../../../delirium/native/README.md)). The add-on's autorun includes
this file in both realms after `anatomy.lua`.

- **The switch:** the server's `mmdhl_active_ragdoll` (0 by default, archived, replicated). While it is 0 nothing
  here runs: no hook (but a client's one-off read of the value at its first entity), no timer, no net message, the
  module is not loaded, and no ragdoll, NPC or bone is touched. On, `M.SetActive` loads the module
  (`util.IsBinaryModuleInstalled`, `require` in a `pcall`), opens the engine, adds twelve server hooks, all under the
  name `MMDHL.Active` (`Tick`, `EntityTakeDamage`, `PostEntityTakeDamage`, `OnNPCKilled`, `EntityRemoved`,
  `OnPhysgunPickup`, `PhysgunDrop`, `OnPhysgunFreeze`, `GravGunPunt`, `AllowPlayerPickup`, `PreCleanupMap`,
  `ShutDown`), registers the two right-click entries and tells the clients (`mmdhl_active`, one bool). The server's
  word on how that went is the global string `MMDHLActiveStatus`: `on`, `off`, `no_module`, or the reason the engine
  did not start, which the settings page shows. Off again: every body is let go as it is, every waiting NPC put
  back, the hooks go, the engine's bodies are freed and it is closed. The module itself never raises a Lua error:
  it answers `false, text`, and a fault inside the engine ends one body.
- **Settings:** `M.SETTINGS`, the server's (archived, replicated; [active_ui.lua](active_ui.lua.md) shows them):
  `mmdhl_active_ragdoll_npcs` (2: every hit hands a living NPC over; 1 only the hit that kills it; 0 none),
  `_min_damage` (0), `_strength` (100 %), `_force` (100 %), `_knockdown` (35 % of its health: below it a hit
  takes a character down), `_getup` (2 s lying still), `_max` (6 bodies at once), `_corpse_time` (30 s),
  `_health` (100, a ragdoll brought to life), `_headshots` (1), `_step_limit` (1), `_reactions` (0, the engine's
  extra reactions as bits) and `_debug` (0).
- **A body in the engine:** `bodyFor` makes one per carrier (rig key): `M.Bind`, the skeleton with its arms hanging
  (`M.StandSkeleton`), and the module's `Body`, tried again with the fit's ankles lower or higher until the
  engine's soles are the model's (`M.NextDrop`; with debug on the console says by how much).
- **Taking a body** (`take`): the 18 physical bodies' places and angles now, and where they were a tick before from
  their velocities (a walking NPC's own velocity for its stand-in), go to `Spawn`; the ground under it is sampled
  (below); the Dynamic Ragdoll Collision Joint lets go of it (`mmdhl.anatomy.Untrack`); the bodies' motion is
  switched off and the entity marked (`MMDHLActiveDriven`, `MMDHLActiveKind`: `npc`, `dummy` or `corpse`;
  `ent.MMDHLActive`). From then on each tick `N.Step` runs every body and `N.Pose` gives the 18 bodies' places,
  set with `SetPos` and `SetAngles` (their motion stays off, so Source's joints do not act and the clients get the
  places as they are; a body something set moving again, as the physics gun does when it grabs, is switched off
  again). `release` switches the motion back on with the velocities the engine had (`N.Motion`).
- **The world a body is in:** its own. `sample` traces a 25 by 25 grid of ground heights round the hips (cells of
  10 units, `MASK_SOLID_BRUSHONLY`, the map and brush entities that do not move by physics; a trace that starts
  inside something is a wall, one that meets nothing a drop) and gives it to `N.World`; it is sampled again when
  the hips leave the patch's middle or its height band, at most every 0.15 s, and at least every 2 s
  (`M.PatchStale`). `boxes` gives the props, players, NPCs and vehicles within 150 units as moving boxes (at most
  16, found again every quarter second; a waiting NPC, what is not solid and the Animation Player's collision
  bodies are left out). Bodies do not meet each other.
- **Hits:** `EntityTakeDamage` reads the kind (`M.Kind`), the place and the force. `react` turns them into the
  engine's reaction: a shot (`N.Shot` with the push `M.ShotPush` and the engine's health figure `M.EngineHealth`;
  30 damage or more as a hard weapon), a blast (`N.Explosion`, `M.Blast`), a blow (`N.Melee`), a shock (`N.Tase`),
  fire (`N.Fire`), a crushing prop (`N.Push`). Health 0 is a kill: a killing shot has the engine's own dying fall,
  anything else drops the body limp at once (`limp`: the behaviours stop, then the relax task).
- **Living NPCs** (citizens and Combine soldiers that are Model Hotloader characters; not a dancer of the Advanced
  MMD Animation Player, not a posed proxy, not one an add-on refuses with the hook `MMDHLActiveCanTake`): a hit
  (`takeNPC`) creates a `prop_ragdoll` of the NPC's model in its pose (`GetBoneMatrix`), gives it the character's
  look and drawn model (`mmdhl.InheritCorpse`, as a corpse gets them), hands it to the engine balancing, and
  leaves the NPC not solid, frozen (`COND_NPC_FREEZE`), following its body's place and hidden a tenth of a second
  later (`MMDHLActiveTaken`); the damage is marked `DMG_REMOVENORAGDOLL`, so a waiting NPC never leaves a second
  body. The hit's reaction comes in `PostEntityTakeDamage`, when the game has said how much health is left. A hit
  on the stand-in body is passed on to the NPC (`ScaleNPCDamage` by the part hit, then `TakeDamageInfo`): its
  health is the NPC's. Steady on its feet (`M.Decide`: `handback`), the NPC is put where the body stands, facing
  as its hips face (`M.Facing`), unfrozen, and gets its drawn model back (`MMDHLFormerActor` on the NPC; the body
  stops naming the NPC as its own former actor and is hidden, so the two do not hand the model to and fro), and
  the body is removed 0.3 s later. Killed (`OnNPCKilled`), the body is the corpse: the pending hit is reacted to
  as a kill, `CreateEntityRagdoll` is run for add-ons, and the NPC goes a tenth of a second later; at rest the
  corpse is Source's ragdoll again, removed after the corpse time when the game keeps no corpses. Add-ons hear
  `MMDHLActiveTaken(npc, body)` and `MMDHLActiveReturned(npc, why)`.
- **Ragdolls:** the right-click entries `mmdhl_active_wake` (Bring to life) and `mmdhl_active_rest` (Put down),
  shown only while the server says the engine runs, on a carrier's 18-body `prop_ragdoll` (`M.Carrier`; `M.Wake`,
  `M.Rest`). A ragdoll brought to life (`dummy`) has the health of the setting; a shot to its head kills it when
  the setting says so; put down or dead it goes limp and is let go when it lies slow.
- **Getting up:** a living character that lies still for the get-up time (the module's `State`, `getUp`) is helped
  up (`rise`): a leash on its chest is reeled in at 1.2 m/s to where its chest is when it stands. At 0.82 of its
  standing height (`M.Decide`: `risen`) the body gets a fresh agent (`N.Renew`) standing with its arms hanging
  where it hangs, facing as its hips face, on the highest ground under its hips and its two feet; it balances,
  held by the chest for its first 0.4 s (`M.STEADY_TIME`); and the picture is faded from the hanging pose to the
  engine's over a quarter second (`M.Blend`). A get-up that takes longer than 6 s is given up: a living NPC is
  stood where it lies, a ragdoll lies on and tries again later.
- **Holds:** the physics gun holds a driven body by a leash at the part it grabbed, moved with the beam each tick
  (`OnPhysgunPickup`, `PhysgunDrop`); it cannot freeze one. The gravity gun's punt is a push. A driven body is not
  picked up by hand (the use key, VR's hands: `AllowPlayerPickup`).
- **For add-ons and tests:** `M.TakeNPC(npc)` hands a living NPC over with no hit, `M.HandBack(npc, why)` puts a
  waiting NPC back at once (the Advanced MMD Animation Player calls it before a dance starts), `M.Waiting(npc)`,
  `M.Driven()`, `M.Release(ent)`, `M.ReleaseAll(why)`, and `M.Profile(true)`, which adds up the seconds each part
  of the tick takes.

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md)
(a made-up game and a recorder in place of the module).
