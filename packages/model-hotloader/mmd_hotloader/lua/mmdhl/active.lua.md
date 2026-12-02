# active.lua

The Dynamic Active Ragdoll in the game
([ADR 0303](../../../../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md), and its second round,
[ADR 0305](../../../../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md)): experimental, off by
default, Model Hotloader characters only, on the game's own server (single player, or the host of a listen server).
The arithmetic is [active_model.lua](active_model.lua.md), the body shapes are [active_body.lua](active_body.lua.md);
the engine is the module `nldelirium` (the package's `delirium-physics` part,
[delirium/native](../../../../../delirium/native/README.md)). The add-on's autorun includes this file in both realms
after `anatomy.lua`.

- **The switch:** the server's `mmdhl_active_ragdoll` (0 by default, archived, replicated). While it is 0 nothing
  here runs: no hook (but a client's one-off read of the value at its first entity), no timer, no net message, no
  entity class, the module is not loaded, and no ragdoll, NPC or bone is touched. On, `M.SetActive` loads the module
  (`util.IsBinaryModuleInstalled`, `require` in a `pcall`; a module without the second round's functions, as a
  game not started again after an update still has, is refused with a word for the settings page), opens the
  engine, registers the shapes' class, adds fifteen server hooks, all under the name `MMDHL.Active` (`Tick`,
  `EntityTakeDamage`, `PostEntityTakeDamage`, `OnNPCKilled`, `EntityRemoved`, `OnEntityCreated`, `ShouldCollide`,
  `PhysgunPickup`, `OnPhysgunReload`, `StartCommand`, `GravGunPunt`, `GravGunPickupAllowed`, `AllowPlayerPickup`,
  `PreCleanupMap`, `ShutDown`), registers the two right-click entries and tells the clients (`mmdhl_active`, one
  bool; a client adds one hook of its own while it is on, `PlayerBindPress`, for the wheel during a pull). The
  server's word on how that went is the global string `MMDHLActiveStatus`: `on`, `off`, `no_module`, or the reason
  the engine did not start, which the settings page shows. Off again: every body is let go as it is, every waiting
  NPC put back, every shape removed and every box put back into the physics, the hooks go, the engine's bodies are
  freed and it is closed. The module itself never raises a Lua error: it answers `false, text`, and a fault inside
  the engine ends one body; an error in one body's tick ends that body (`bail`), not the tick.
- **Settings:** `M.SETTINGS`, the server's (archived, replicated; [active_ui.lua](active_ui.lua.md) shows them):
  `mmdhl_active_ragdoll_npcs` (2: every hit hands a living NPC over; 1 only the hit that kills it; 0 none),
  `_min_damage` (0), `_strength` (100 %), `_force` (100 %), `_knockdown` (35 % of its health: below it a hit
  takes a character down), `_getup` (2 s lying still), `_max` (6 bodies at once), `_corpse_time` (30 s),
  `_health` (100, a ragdoll brought to life), `_headshots` (1), `_step_limit` (1), `_reactions` (0, the engine's
  extra reactions as bits), `_debug` (0), and from the second round `_shapes` (8 living characters, the nearest to
  a player, carry body shapes), `_shape_range` (1500 units), `_touch` (15 N s: what a prop must lose to a
  character's shapes to start a reaction), `_shove` (250 units a second: how fast a player must run into it),
  `_impact` (100 %: what a thing that hits its shapes costs it in health), `_physgun` (1), `_pull` (100 %) and
  `_blend` (0.35 s back to its animation).
- **Whose characters:** only the citizens and Combine soldiers spawned while the switch is on are the engine's to
  take (the user's limit for the second round): `OnEntityCreated` looks at each new NPC 0.3 and 1.5 seconds later,
  once the Hotloader has made it its own, and keeps a record of it (`M.Characters()`). What stood in the map before
  stays as the game has it. A ragdoll is brought to life by its right-click entry, whenever it was spawned.
- **A body in the engine:** `bodyFor` makes one per carrier (rig key): `M.Bind`, the skeleton with its arms hanging
  (`M.StandSkeleton`), and the module's `Body`, tried again with the fit's ankles lower or higher until the
  engine's soles are the model's (`M.NextDrop`; with debug on the console says by how much), and what each of the
  18 shapes weighs (`Masses`).
- **One system at a time per body.** A character is, at any moment, one of:
  - its own animation (a living NPC), with body shapes that follow its bones (`shadow`) when it is among the
    nearest to a player, its box out of the physics meanwhile (the box still answers traces, blocks players and
    moves the NPC);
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
- **The world a body is in:** its own. `sample` traces a 25 by 25 grid of ground heights round the hips (cells of
  10 units; the map, brush entities that do not move by physics, and props a player froze; a trace that starts
  inside something is a wall, one that meets nothing a drop) and gives it to `N.World`; it is sampled again when
  the hips leave the patch's middle or its height band, at most every 0.15 s, and at least every 2 s
  (`M.PatchStale`). Everything that moves meets the body's shapes instead.
- **Hits:** `EntityTakeDamage` reads the kind (`M.Kind`), the place and the force. `react` turns them into the
  engine's reaction: a shot (`N.Shot` with the push `M.ShotPush` and the engine's health figure `M.EngineHealth`;
  30 damage or more as a hard weapon), a blast (`N.Explosion`, `M.Blast`), a blow (`N.Melee`), a shock (`N.Tase`),
  fire (`N.Fire`), a crushing prop (`N.Push`, unless the hit came through the shapes, whose push the engine has
  already). Health 0 is a kill: a killing shot has the engine's own dying fall, anything else drops the body limp
  at once (`limp`). A body that lies as the game's ragdoll takes no hit from the map (the game calls every bump a
  crushing one).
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
  (`COND_NPC_FREEZE`), its middle kept where the body's hips are, and hidden a tenth of a second later
  (`MMDHLActiveTaken`); the damage is marked `DMG_REMOVENORAGDOLL`, so a waiting NPC never leaves a second body.
  Not taken: a dancer of the Advanced MMD Animation Player, a posed proxy, one an add-on refuses with the hook
  `MMDHLActiveCanTake`, and one past the most bodies at once. The hit's reaction comes in `PostEntityTakeDamage`,
  when the game has said how much health is left. A hit on the stand-in body is passed on to the NPC
  (`ScaleNPCDamage` by the body nearest the hit, then `TakeDamageInfo`): its health is the NPC's. Killed
  (`OnNPCKilled`), the body is the corpse: the pending hit is reacted to as a kill, its shapes go on with the body,
  `CreateEntityRagdoll` is run for add-ons, and the NPC goes a tenth of a second later; at rest the corpse is
  Source's ragdoll again, removed after the corpse time when the game keeps no corpses. Add-ons hear
  `MMDHLActiveTaken(npc, body)` and `MMDHLActiveReturned(npc, why)`.
- **Back to its animation** (`goBack`, `handBack`): steady on its feet (`M.Decide`: `handback`), the NPC is stood
  where the body stands, facing as its hips face (`M.Facing`), moved so that the hips of its animation are the
  body's; the body's picture then goes from the engine's pose to the pose the frozen NPC has there over the
  `_blend` time (`M.Blend`, phase `return`), and only then is the NPC unfrozen, shown and given its drawn model
  back (`MMDHLFormerActor`), the body hidden and removed 0.3 s later. So nothing jumps when the two change places.
  Hit, pushed or pulled on its way back, the engine has it again from where its picture is (`resume`).
- **Ragdolls:** the right-click entries `mmdhl_active_wake` (Bring to life) and `mmdhl_active_rest` (Put down),
  shown only while the server says the engine runs, on a carrier's 18-body `prop_ragdoll` (`M.Carrier`; `M.Wake`,
  `M.Rest`). A ragdoll brought to life (`dummy`) has the health of the setting and shapes of its own; one that
  lies on the ground gets up at once, one that stands or hangs is the balance's. A shot to its head kills it when
  the setting says so; put down or dead it goes limp and is let go when it lies slow.
- **Getting up** (`lying`, `rise`, `risen`): a living character that has lain slow and unheld for the get-up time
  (`M.DecideDown`) is taken by the engine again as it lies and gets up by the engine's own get-up motion, from its
  front or from its back (the module's `GetUp`, with the pose it lies in). When the motion is over (`State`,
  `rising`) the body gets a fresh agent (`N.Renew`) standing where it stands, on the highest ground under its hips
  and its feet; it balances, held by the chest for its first 0.4 s (`M.STEADY_TIME`), and the picture is faded
  from the motion's last pose to the engine's over a quarter second. A body the module has no motion for is helped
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

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md)
(a made-up game and a recorder in place of the module).
