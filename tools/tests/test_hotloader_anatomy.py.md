# test_hotloader_anatomy.py

Unit tests of the Model Hotloader's dynamic ragdoll collision joints, the realistic ragdoll joints of
[ADR 0295](../../docs/decisions/0295-realistic-ragdoll-joints.md): each test runs one scenario of
[hotloader_anatomy_harness.lua](hotloader_anatomy_harness.lua.md) under LuaJIT against
`packages/model-hotloader/mmd_hotloader/lua/mmdhl/anatomy_model.lua` and `anatomy.lua`.

The [posture scenarios](../../docs/decisions/0755-posture-from-passive-joint-moments.md) also load
`life_model.lua`, `life_body.lua` and `life_strain.lua`. They check passive measurements, local
loading, sensitivity, time, controller changes, suppression and relief. A mass handoff case checks
that current buoyancy survives weighing and grip changes. The controlled-motion cases check an
ordinary wrist gesture, its lowering, an idle turn and the get-up clip against matched loaded,
held, pinned and blocked positions. The tests exercise the actual passive solver at those angles.
The sleeping-pose regression also changes a physics object without changing the entity's body count
and checks that the next Life turn drops the cached exposure without a new pose solve.
The readout case checks the selected joint's diagnostic during release, a second site's
contribution and the onset of local pain at two-decimal display precision.

```powershell
python tools\tests\test_hotloader_anatomy.py
```

- **Inputs:** the Lua files above; LuaJIT from `PATH` or `%LOCALAPPDATA%\Programs\LuaJIT\bin\luajit.exe`.
- **Outputs:** none; the harness builds its synthetic rig in memory.
- **Skips** every test when LuaJIT is not installed.
- **Exit codes:** unittest's (0 when every test passes).

The `upper_arm` scenario also loads `active_model.lua` and `life_body.lua` to check that passive and
active carrier limits agree and joint targets respect the shared elevation range.

The tests: Source's angle convention both ways; swing and twist; the character's frame and palms; the angles of known
poses on both sides of the body; one-joint moments that rise only at the ends of a range; Riener & Edrich's published
moments at known postures and the hamstring and gastrocnemius couplings; internal, finite impulses; a spread leg pulled
back into its range that comes to rest; a thigh folded past its swing end pushed back (ADR 0369); a joint's reaction kept on its own bodies (ADR 0301; it was a light pelvis
sharing a hip's reaction with the torso); no push on a hand turned about its own long axis, and the light joints'
anatomical ranges within their soft ends (ADR 0301); no work done by the joints round closed loops of the leg, and a pelvis several joints share not corrected once by each
(ADR 0304); the fingers' bind pose and flexion towards the palm, their rest, tenodesis and
limits, their sag under gravity and their give against a surface; thumbs that bend the way their pad faces on any model, and
relaxed fingers that come to rest clear of their limits (ADR 0585); the server's switch (nothing hooked or pushed while
off; a mass changed in place planned again) and the client's (fingers posed while on and put back when off, a hand the
Finger Poser posed left alone, a ragdoll whose fingers the physical fingers' natives simulate left to them); rest (a still ragdoll put to sleep, nothing applied while it sleeps, pushed again once woken;
a turning or held one never put to sleep; a held one needs the full count of still windows after it is let go); round two
([ADR 0296](../../docs/decisions/0296-realistic-ragdoll-settings-and-rest.md)): limpness, the two-joint muscles'
coupling, a calf over an edge resting as in the modified Thomas test, stiffness, body parts and damping in the step,
rest by body group and the rest setting, and the finger curl.

`no_palm`: a hand without a palm refuses the plan with its reason instead of raising an error (the code validation of
2026-12-01, H1).

Round three ([ADR 0298](../../docs/decisions/0298-dynamic-ragdoll-collision-joints.md)): high heels read from the
foot's own shape whatever the toe bone's place, misplaced bones not read; body weights applied and put back; a
hanging ragdoll's later rest; the report command; the relaxed fingers' means. Anatomical joint ranges
([ADR 0299](../../docs/decisions/0299-anatomical-joint-ranges.md)): the table against SCMI's, the profile layer and its
removal, the axes on the synthetic legs, and a spawn's profile left alone unless the switch and the setting are on.

The joints inside the physics step ([ADR 0306](../../docs/decisions/0306-ragdoll-joints-inside-the-physics-step.md)):
one hidden driver per ragdoll on the server, its motion controller taking the 18 bodies, one step per physics step, and
each body given the speed change the impulse before each tick gave it; nothing for frozen bodies or a sleeping ragdoll;
a failing step dropped with one message; the driver replaced after a cleanup and removed with the switch.

Ragdolls that touch rest together ([ADR 0416](../../docs/decisions/0416-ragdolls-that-touch-are-put-to-sleep-together.md)):
`rest_together` stacks two ragdolls whose bodies report each other in their friction snapshots. A ragdoll that has come
to rest under one that still moves is not put to sleep alone and keeps its joints; once both have come to rest they are
put to sleep in the same tick; an awake prop keeps a ragdoll awake until the prop sleeps; the world, frozen bodies and
sleeping ones do not; a ragdoll a player holds keeps the one under it awake until it is let go and still. It fails on
the module before that decision (the lower ragdoll put to sleep alone).

The defaults (ADR 0530): `defaults_migration` starts games that have saved nothing, what version 2 saved, what a slider
saved, a choice of the host's own, values of games older than version 2 and choices made after the move, and checks each
setting, whether the joints run, whether the clients are told and that a client moves nothing. Nothing runs without
somebody to run it for (ADR 0529): `nobody_here`; what begins does so from a zero timer: `taken_inside_a_tick`. An arm that overlaps the chest is not thrown out when a ragdoll is let go of: `calm_release`. What the ragdoll editor set
outlives the real body weights: `weights_edited`. What the fingers of a ragdoll at rest cost: `fingers_at_rest`.

Relaxed fingers and another add-on's server-side bone changes ([ADR 0437](../../docs/decisions/0437-relaxed-fingers-survive-server-side-bone-changes.md)):
`fingers_wiped` puts every finger back to the server's zero, as Garry's Mod does when the server changes any bone of a
ragdoll, and checks that the fingers are posed again at once, also on a resting hand, that a finger the server turned
to another angle leaves that hand to the other tool, and that the hand is posed again once the tool resets it. The
experimental finger settings ([ADR 0436](../../docs/decisions/0436-experimental-finger-settings-on-a-hidden-tab.md)):
`client_defaults` checks the one-time move of Fingers touch surfaces from the old default 1 to 0, the defaults, and
when the hidden Experimental fingers tab shows. Both fail on the module before those decisions.
