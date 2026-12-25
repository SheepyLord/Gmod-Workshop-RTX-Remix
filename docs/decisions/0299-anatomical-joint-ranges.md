# 0299: Anatomical joint ranges for Model Hotloader ragdolls, off by default

- Status: Accepted 2026-12-01. The user chose "Do this task here" for the proposal "Anatomical hard joint limits for
  Hotloader ragdolls" (ADR 0298 had left the hard limits as each model's build), then: "Good, note this feature should
  be off by default, it won't do anything when off. After you ship, I will do in-game test for verdicts." Shipped in the
  Workshop package and committed on `main`, off; left out of `CHANGELOG.md` until their verdict, as rounds one and two
  of the joints were, under a commit subject that names no feature.
- Amended by: [ADR 0530](0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md): on by default and
  announced; [ADR 0532](0532-muscles-for-ragdolls-inside-the-dynamic-joints.md): the shoulders and clavicles have
  anatomical ranges, too (2026-12-24).
- Package only: the Model Hotloader's Lua (`anatomy_model.lua`, `anatomy.lua`, `anatomy_ui.lua`, one line in
  `server.lua`, `physics_editor.lua`) and its seven catalogs.
- Report: [realistic-ragdoll-report.md](../handover/realistic-ragdoll-report.md), "Anatomical joint ranges".

## Context

ADR 0298 left the ragdolls' hard rotation limits as SCMI writes them into each character's `.phy`. Several are narrower
than a body: the ankle stops plantarflexion at 25 degrees (normal 45-50) and every relaxed foot in the PoC rested on
that stop; the wrist stops at 50 each way (flexion 80, extension 70), hip flexion at 100 (120-134), knee flexion at 125
(135-144), elbow flexion at 120 (145-150), the forearm's twist at 15 and 40 (pronation 80, supination 85), the neck at
26-30 (45). Lua reaches none of a ragdoll's own constraints, and an added constraint only narrows a range.

A character's physics profile (`physicsOverrides`: per body `limits` {x, y, z: [min, max, friction]}, schema 1) is part
of its carrier's build key: `mmdhl.Spawn` reads the model's saved default (`fit_overrides/<id>.json`) into the spawn's
options, the natives build the carrier for that key once and cache it. The ragdoll editor's Apply, Reset and Restore
build through the same path. So a profile with wider ranges gives a ragdoll wider hard limits, with no native change.

The ranges are on the constraint's own axes, the child bone's: for each joint and axis, which motion and sign? Out of
the rig frames (each body turned about its own axes, the anatomy model reading the joint's angles), 707 of 750 rigs
(the PoC's eight and the field library's 742) agree; the other 43 are legacy imports (generator 8 and older), and a
build with a changed profile is always a new fit by the current importer. In the game (PoC run 21, the joints off, a
ragdoll held in the air, each child body spun about its own axis both ways) every stop sat on the build's own limit,
"upper" for the positive turn, with the motions the frames gave.

## Options

- **A. A preset in the ragdoll editor**, applied and saved per character: explicit, but by hand for each one.
- **B. Automatic for ragdolls spawned while the joints and their own setting are on**: one more build of each character,
  cached; the player's own editor limits win. Chosen.
- **C. Wider SCMI defaults for every build**: changes every player's ragdolls with the joints off as well. Rejected.

## Decision

1. **A setting of the Dynamic Ragdoll Collision Joint**, the server's `mmdhl_realistic_ragdoll_limits` ("Anatomical
   joint ranges"), 0 by default. It acts only while the joints' switch is on too: wider hard ranges without the joints'
   soft ends would only make ragdolls floppier. While either is off, `A.SpawnPhysics` gives `mmdhl.Spawn` the spawn's
   profile back as the same table: no build, key or file changes.
2. **On**, a ragdoll spawned from then on (role `ragdoll` or none; players' and NPCs' models keep theirs) is built with
   `A.HARD_LIMITS` in every axis its profile does not set (friction 0): SCMI's ranges widened to the normal range of
   motion and about 5 degrees more, never narrowed; the shoulders and clavicles keep SCMI's (their bind pose is the A
   pose). The table and its axes are in `anatomy_model.lua`, its sources in RESEARCH.md "Round three". Ragdolls already
   in the map keep their build until spawned again.
3. **The ranges stay the setting's.** The ragdoll editor shows a ragdoll's profile without them and saves a model's
   default without them (`A.WithoutHardLimits`); its next build adds them again while the setting is on.
4. **The wrist stays in.** In one drop with the ranges (PoC run 22) a hand kept vibrating, its fastest instant 600-960
   degrees a second, for the ten seconds measured; three more drops each way (run 23) showed nothing like it with either
   build. Left as it is, a thing for the user's test to watch.

## Consequences

- Measured in the PoC (Linlong on gm_construct, the package's own code; [the report](../handover/realistic-ragdoll-report.md#anatomical-joint-ranges)):
  - The setting at its default: 0; a ragdoll spawned with the joints on built as before (no profile, SCMI's limits:
    ankle -18..25 on z).
  - On: a new build of the character (another rig key), ready 0.2 s after the spawn command and taken from the cache
    for the next spawn; its rig carried the 13 bodies' ranges (ankle -40..25, -25..25, -25..55; knee to 150; elbow to
    -150; wrist -85..75 on z; neck -50..50 and 80 of turn); the ragdoll editor saw an empty profile.
  - Its stops with the joints off: the ankle 55 of plantarflexion and 25 of dorsiflexion on both feet, the wrist 74 of
    extension and 84 of flexion, the neck 50 each way and 80 of turn, the forearm 90 of supination, the thoracic spine
    36 of turn, the knee 146, the lumbar spine 37 of flexion; the hip and the elbow stopped where the thigh met the
    trunk (96) and the hand the body (134), before their new limits.
  - On her back with the box's edge at the knees (limpness 100 %, body weights off): the feet rested at 37-38 degrees of
    plantarflexion instead of on the 25-degree stop, the thighs together (lean 6 and 3), the calves 9-12 degrees from
    vertical, asleep at 6.0 s (the standard build 3.5 s).
  - Drops (run 23, three each): with the ranges one rested within 10 s and two were one window short; with the standard
    build two of three rested. No blow-up.

- Tests: [`test_hotloader_anatomy.py`](../../tools/tests/test_hotloader_anatomy.py.md), thirty LuaJIT scenarios: ADR
  0298's twenty-eight plus `hard_limits` (every range holds SCMI's and is wider somewhere; the layered profile passes
  `physics_profile.lua`'s `P.CheckPhysics`, which mirrors the native build's checks; the player's own limit wins;
  taking the layer off gives their profile back; the axis signs on the synthetic legs) and `spawn_physics` (the same
  table while either setting is off; the layer for ragdolls with both on; NPCs and players untouched).
- Not covered: corpses of player models and NPCs (their own builds); a ragdoll the editor's "previous version"
  restores keeps the ranges it was built with; a limit a player set exactly to a layered value is taken for the layer's
  when the editor saves the model's default; the shoulders.
