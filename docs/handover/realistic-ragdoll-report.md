# Realistic ragdoll joints for Model Hotloader ragdolls (report)

Claude, 2026-12-01, a side session started from another session for the user's request, on the branch
`realistic-ragdoll` (worktree `out/worktrees/rag`) from `origin/main` at `0bc9c17d`. Package only: the Model
Hotloader's Lua; no natives, loader (`winmm.dll`) or runtime change. Decisions:
[ADR 0295](../decisions/0295-realistic-ragdoll-joints.md); for round two (the settings tab, limpness, no rest
while held), [ADR 0296](../decisions/0296-realistic-ragdoll-settings-and-rest.md); for round three (out of
experimental as the Dynamic Ragdoll Collision Joint, body weights, heels, later rest, the fingers; [below](#round-three)),
[ADR 0298](../decisions/0298-dynamic-ragdoll-collision-joints.md). Facts and sources: [RESEARCH.md](../RESEARCH.md),
"Realistic ragdoll joints: passive joint moments, couplings and the relaxed hand".

**Rounds one and two: experimental and off by default** (round three took it out of experimental, still off by default,
and gave it its changelog line). As the user asked, it is committed on `main` and ships in the Workshop package
switched off, for them to try. It is left out of the Workshop change notes: there is no `CHANGELOG.md` line for it
until the user has validated it (ADR 0222 posts every new changelog entry; nothing in `publish_workshop.py` holds one
back).

Committed on `main` as `ea0d9559` and published as `0.0.0-dev.20261201174349+e2d82170`. That upload's Workshop change
note is its version line alone, which `publish_workshop.py` builds from the pushed commit's subject, so it does name the
feature ("Realistic ragdoll joints for Model Hotloader ragdolls, experimental and off by default"); no changelog entry
was posted. A feature to be kept off the Workshop entirely needs a neutral commit subject.

## The task

The user's words: "For the model hot loader models only, as an experimental feature which default off, we had already
build ragdoll editor for the hot loader models. Here, in source engine the ragdoll's rotational constraint is always a
hard enforcement without any changes in action. However, the gap is, real anatomy has: 1. Rotation of the joints can
be dragged back by muscle when reaching the muscle limit on some joints, like when opening / raising thighs. 2. Some
rotation limit is dependent on other joints, like thigh and calf's rotation. 3. Finger's rest pose can interact with
gravity, environment and is dependent on hand's joint. These point needs to be resolved to build a more realistic
ragdoll system. Some research and real data is needed and should be done first. [...] This should be default off, left
out of workshop changelog (but still ship it in workshop package and commit on main) until human validation is passed
later, and should not interfere with other modules of the remix / hotloader package unless related. Build it your own
and don't use CodeX or ask for user interference, ship it so user will test later. Your own test is still needed and
try to make it works well with a realistic feeling ragdoll in your first deliverable."

## How to try it

Round one's steps; round three moved the settings to the library's Physics & Performance tab, **Dynamic Ragdoll
Collision Joint** sub-tab, and changed some defaults ([round three](#round-three) has its own steps). Single player (or
as the host of a game):

1. Turn it on: the External Models library's **Realistic Ragdoll** tab (also Utilities, User, **Realistic Ragdoll
   (experimental)**), or tick **Realistic joints (experimental)** at the bottom of the ragdoll editor's Feel tab (hold
   C and right-click a Model Hotloader ragdoll, **Ragdoll physics…**), or `mmdhl_realistic_ragdoll 1` in the console.
   It applies at once to every Model Hotloader ragdoll, existing and new; off again puts the fingers back. The tab
   also holds limpness (how much of each joint's pull inside its range is let go; 50% by default, 0% is the measured
   relaxed body), joint stiffness, damping, two-joint muscles, rest, each body part's stiffness, and your finger
   settings (round two, below). Every value is remembered.
2. Things to try, each with the switch off and then on:
   - **Drop a ragdoll** from a height: it lands and settles with the hips and knees a little bent and the elbows
     slightly flexed, as a limp body does, instead of lying straight-legged.
   - **Raise a straight leg** with the physgun while the body lies on its back: past about 60 degrees the hamstrings
     pull it back and bend the knee; let go and the leg falls back with the knee bending.
   - **Spread the legs** wide and let go: the adductors draw them back towards about 40 degrees.
   - **Hold it up by the chest or head**: the arms hang with the elbows a little bent and the fingers softly curled.
     Bend a hand back at the wrist with the physgun and the fingers curl further (tenodesis); bend it forwards and
     they open.
   - **Lay a hand on the floor or a prop**: the fingers rest on the surface instead of going through it and spring
     back when the hand lifts. Swinging an arm makes the fingers lag and flop a little.
   - **The Finger Poser** still works: a hand it poses is the Finger Poser's from then on, for as long as that ragdoll
     exists; the feature leaves it alone.
   - **Rest:** a dropped ragdoll comes to rest a few seconds after it lands (3-6 s measured; a pile of ragdolls up to
     about 11) and is then put to sleep in the pose it has, so it stays exactly as it lies; touching, shooting or
     grabbing it wakes it.
3. Worth reporting: a ragdoll that shakes, never comes to rest or folds into a pose that looks wrong; one that freezes
   while it still seems to be moving; hands or feet that flap while you drag a ragdoll along the floor (a held ragdoll
   is never put to sleep); fingers that bend backwards or look odd on a particular character; the cost with many
   ragdolls near you.

## The research

Done first, by a research agent reading the papers' abstracts and full texts where open, the values checked here
against the equations; every value with its source is in RESEARCH.md, "Realistic ragdoll joints", and beside it in
the data at the end of `anatomy_model.lua`. In short:

- **Passive joint moments** rise exponentially towards each end of a joint's range and are small in the middle.
  Riener & Edrich 1999 measured the hip, knee and ankle together, as double exponentials whose terms depend on the
  neighbouring joints' angles: the two-joint muscles. The hamstrings make straight-leg raising cost -24 N m at 70
  degrees and -51 at 90, against +0.3 with the knee bent 90; the gastrocnemius makes 20 degrees of dorsiflexion cost
  42 N m with the knee straight and 14 with it bent 60. Their constants leave 6-10 N m of flexion at the neutral pose:
  the relaxed body's hips and knees bend a little.
- **Other joints:** hip adduction resisted by 1.276 exp(-0.137 theta) N m (Mirshams Shahshahani & Ashton-Miller 2020);
  the hip capsule's rotation slack and 0.8 N m a degree beyond it (van Arkel 2015); the elbow's exponential ends (Engin
  & Chen 1987: a hanging forearm rests at about 11 degrees of flexion); the wrist's and forearm's stiffness (Formica
  2012); normative ranges (AAOS, CDC/Soucie 2011, 38 CFR 4.71a). The shoulder, spine and neck have no in-vivo passive
  curve to use: their ends are estimates within their ranges, marked so.
- **The hand:** relaxed finger angles (Lee 2008), tenodesis slopes (Su 2005: MCP 0.30, PIP 0.43, DIP 0.16 degrees of
  flexion per degree of wrist extension), MCP stiffness (Shi 2020: 0.03-0.05 N m/rad near rest), phalanx masses
  (Binder-Markey & Murray 2017). Forearm rotation changes the resting curl more than gravity does.
- **Not found:** Yoon & Mansour 1982's, Mansour & Audu 1986's and Amankwah 2004's coefficients; finger damping; an
  in-vivo shoulder model.

## What was built

All in the Model Hotloader part (`packages/model-hotloader/mmd_hotloader`), package only:

- `lua/mmdhl/anatomy_model.lua` (new): the data and the math, free of the game's API. The character's frame and palms
  from `rig.json`'s bind pose; a neutral pose with the arms hanging; per joint, swing and twist relative to it,
  projected on anatomical axes that follow the body's sides; the passive moments (one-joint exponential ends, a linear
  central stiffness where measured, Riener & Edrich's coupled terms); a stable impulse step; the finger chains, their
  rest and tenodesis, their spring under gravity and the hand's acceleration, and their contact correction.
- `lua/mmdhl/anatomy.lua` (new): the game. The server's switch `mmdhl_realistic_ragdoll` (0, archived, replicated);
  each tick the server (and a client, for its client-side corpses) reads every Model Hotloader ragdoll's 18 bodies and
  applies the step's impulses with `ApplyTorqueCenter`; each frame a client poses the fingers of the ragdolls near it
  with `ManipulateBoneAngles`. While the switch is 0 nothing is hooked.
- `lua/autorun/mmdhl.lua`: sends both files to clients and includes `anatomy.lua` after `physics_editor.lua`.
- `lua/mmdhl/physics_editor_ui.lua`: the switch at the bottom of the ragdoll editor's Feel tab (enabled for the
  game's host), with a line saying what it does; three texts in the seven catalogs.
- `companion/nativeloader/lua/autorun/_nativeloader_guard.lua`: the two new files among the render guard's bundled
  paths (the guard's test requires every packaged Lua file there).

How the impulses work, and the one lesson the PoC taught: a joint's moment goes in as equal and opposite angular
impulses on its two sides, sized as an implicit spring and damper so that any stiffness stays stable. Each side's
inertia must be the inertia that really answers an impulse at that joint. The first build sized the parent's side as
the whole rest of the body, while the reaction landed on the parent body alone: a carrier's pelvis weighs about 1 kg
(mass bias 1 of 74), and each hip's reaction spun it apart within six ticks of a drop. Now a reaction on any torso
body is shared by the whole torso (pelvis, both spine bodies, clavicles, which the spine's tight hard limits hold
together) by their inertia; the child's side is the child about the joint with a quarter of what hangs from it; and no
body is spun faster than 15 rad/s by one tick.

The second lesson was rest. Impulses keep VPhysics awake, and a ragdoll lying on the floor with the moments on it
never quite stops: its hands, feet and head keep flapping a little and it creeps against the floor's friction. Runs 7-10
looked for the cause: it was not the wrist and ankle moments, nor the impulses' sizing, nor the speed cap. Rest is
therefore told by how far the bodies go, over half-second windows: two windows in a row in which no body turns more
than 15 degrees and the root moves less than 1.5 units, and every body is put to sleep (`PhysObj:Sleep`). The sleep
holds the pose the moments gave the ragdoll, costs next to nothing, and ends when something touches it; a ragdoll a
player holds is never put to sleep.

The same lesson for masses: a ragdoll's plan is made from its bodies' masses. The ragdoll editor applies every build
by replacing the ragdoll (`mmdhl.ReplaceRagdoll`, `physics_editor.lua`), which is planned anew, but Sandbox's Weight
tool changes one body's mass in place; the one-second sweep now plans such a ragdoll again, so a body made lighter
never gets impulses sized for its old mass.

## Tests

- `tools/tests/test_hotloader_anatomy.py` (LuaJIT, sixteen scenarios, `tools/tests/hotloader_anatomy_harness.lua`)
  on a synthetic ValveBiped rig built in memory: Source's angle convention both ways; swing and twist; the frame and
  palms; known poses on both sides of the body read back (hip, knee, ankle, spine, neck, the shoulder from the A pose,
  elbow, wrist); the moments' shape; Riener & Edrich's published values at nine postures, both legs; impulses that sum
  to nothing; a spread leg pulled back; the light pelvis; the fingers' bind pose, rest, tenodesis, sag and contact; the
  switch in both realms (nothing hooked or pushed while off; on and off again; a body's mass changed in place and the
  ragdoll planned again; a Finger Poser hand left alone); rest (a still ragdoll put to sleep after two windows,
  nothing applied while it sleeps, pushed again once woken; a body still turning, or a held ragdoll, not put to
  sleep).

## Measured

In the PoC (gm_construct, 1920x1080, RTX on), with the Hotloader's own character Linlong spawned as a ragdoll 150
units in front of the player. Each case ran with `mmdhl_realistic_ragdoll` 0 and then 1 on a fresh ragdoll in one
launch. The server logged the joint angles (this feature's own reading of them) at fixed times, and a screenshot ended
each run. Driver and probes are untracked, in the worktree's `out/rag` (`poc_rag.py`, `poc/rag_probe.lua`,
`poc/nl_rag_qa`). Angles are degrees: hip and knee flexion, hip abduction, elbow flexion; negative knee and elbow
flexion is hyperextension.

**The frames.** At the spawn every joint read 0.0, the shoulders 53.2 (the model's A pose). Turned to known poses, the
hip read back 94.9 of flexion and 55.0 of abduction for the 95 and 55 set. The physics bodies' frames are the bind
frames of `rig.json`.

**Linlong's bodies** (`GetMass`, `GetInertia`): pelvis 0.95 kg, spine 7.6 and 8.5, head 3.8, clavicles 3.8, upper
arms 4.7, forearms 3.8, hands 0.95, thighs 6.6, calves 3.8, feet 0.95 (70 kg by the Hotloader's mass bias); stature
1.45 m.

**Run 1** (the first build): with the switch on, a dropped ragdoll's spine and thighs passed their hard limits within
0.1 s (spine -76 at 0.10 s) and it flew off; the same with a ragdoll laid on the floor. The cause was the light pelvis
taking whole reactions, now fixed as described above. A leg moving with the pelvis frozen was already right.

**Run 3** (the fixed build), each case off, then on:

| Case | Off | On |
|---|---|---|
| Drop, standing, 60 units up, 5 s | knees hyperextended to -22.6 and -12.5; a thigh crossed over to -72 of adduction; lies with one leg across, the other straight | knees never past 0 (0 to 120); adduction within -28 to 54; lies on its side, hips and knees bent |
| Leg raised straight to 95 on its back, pelvis held | stays against the 100-degree hard stop, then slides sideways along it (74 of flexion, -64 of adduction) | the hamstrings pull it back and bend the knee: 70 and 48 at 0.5 s, 26 at 1 s (resting on the other leg), the knee settling at 34 |
| Both legs spread to 55 on the floor, 4 s | stay spread, 49-55 and 54-63 | drawn in: 37 and 41 at 0.5 s, 40 and 41 at 4 s |
| Hanging by the chest, 4 s | elbows hyperextended to the -10 hard stop; wrists swing 25-49; hands flat | elbows 6 and 9-11 (Engin & Chen predict about 11); wrists at rest 4-6; fingers curled: MCP 19-27, PIP 15-28, DIP 7-11 |
| Laid on its back, dropped 16 units | hips hyperextended to -31, knees to -10 | hips -10 to 20, settling at 6 and 2; knees 0 to 17; fingertips 0.4-0.9 units above the floor (none in it) |

The screenshots (kept untracked with the evidence, `out/rag/evidence/run3`) show the difference at a glance: off, the
hanging hand is the model's flat bind pose, fingers straight; on, it rests in a relaxed curl, the index least, as in
Lee 2008's relaxed hands. The dropped ragdoll lies on its side with its hips and knees bent instead of a leg crossed
over a hyperextended one.

**Run 4, the branch's package** (`0.0.0-dev.20261201111347+f9aa53cf`, built here, deployed by the loader, no scratch
copy of the files): the feature loaded from the package's Hotloader add-on with the switch at 0 and nothing hooked; the
drop and the leg raise, off and then on, gave run 3's numbers (the leg raise exactly: hip 94.9 to 23.5, knee to 63.4;
the drop's knees 0 to 121 and 0 to 99), and all thirty finger bones were posed while on and back at 0 after the switch
went off.

**Runs 5 and 6, the ragdoll editor** (the package): the editor opens on a Model Hotloader ragdoll with its five tabs;
at the bottom of the Feel tab the checkbox **Realistic joints (experimental)** is ticked while the switch is 1 and
enabled for the host. Clicking it turned the switch to 0 and took the hooks off in both realms (client 0, server 0, no
sweep timer); clicking again put them back (client `Think` and `Tick`, server `Tick` and `OnEntityCreated`, the
sweep); `mmdhl_realistic_ragdoll 0` in the console unticked it. Run 5 had looked like a failure: the test driver's
`--hide-hud` removes every visible Derma frame each half second (RESEARCH.md), which closed the editor at once; the
probe now stops that timer first.

**Runs 7-10, rest.** Run 6 also measured the cost of four ragdolls dropped together, and they cost more eight seconds
later than while they fell: they had never come to rest. With the server sampling every half second (Linlong dropped
from 60 units):

| Run | Case | Result |
|---|---|---|
| 7 | switch off | below 12 degrees/s by 4 s; VPhysics put all 18 bodies to sleep at 7 s |
| 7 | switch on (the build then) | never slept: hands, feet and head still at 50-200 degrees/s after 14 s; the same for four ragdolls |
| 8 | rest by distance, 4 degrees and 1 unit a window, then `Sleep` | the sleep holds (a shoved ragdoll rested again 4.5 s later and cost 23 us a tick asleep), but a fresh drop kept moving 5-40 degrees a window; a speed cap of 3 rad/s changed nothing |
| 9 | wrist and ankle moments at 0, at a quarter, and the neck at 0 too | the same: hands and feet still flapping, whipped by the elbows and knees |
| 10 | child sides sized by their own inertia (three drops each) | late median 8-10 degrees a window against 10: not the cause |

Replaying the nineteen logged drops against rest thresholds: two still windows under 15 degrees and 1.5 units rested
all nineteen 3-6 s after they fell; under 4 degrees and 1 unit only two. The build now uses 15 and 1.5.

**Run 11, the final package** (`0.0.0-dev.20261201172118+f9aa53cf`, the commit's Lua): off at start, nothing hooked in
either realm; the drop and the leg raise off and then on gave run 4's numbers (the leg raise: hip 94.9, 70.1 at 0.5 s,
26.4 at 1 s; knee 48.4 at 0.5 s; the drop's knees 0 to 120 and 0 to 114, off -14.5 and -12.1), with all thirty finger
bones posed while on. A single drop rested and slept 5.5 s after it fell, face down with one knee bent; shoved awake,
it rested again 1.5 s later. Four ragdolls dropped onto it slept at 4, 5, 11 and 11 s, and it, woken under them, at 11;
a second ragdoll dropped straight onto it had not rested after 10 s. Off again: no hook, and its thirty finger bones
back at 0.

**Off is off.** In every packaged run, before the first switch and after the last, the client and the server had no
hook and no timer named for the feature, and the switch read 0. After turning it off the last ragdoll's thirty finger
bones were back at their bind pose (manipulation 0).

**Cost** (runs 6-11, the server's `Tick` and the client's `Think` timed in the game):

| | Server, a tick | Client fingers, a frame (ragdoll near the camera) |
|---|---|---|
| A moving ragdoll | 0.12-0.13 ms | 0.15-0.21 ms |
| Four moving ragdolls | 0.25-0.31 ms | 0.5-0.8 ms |
| A sleeping ragdoll | about 0.012 ms (0.023 before the `IsMMD` check moved to the one-second sweep) | about 0.035 ms |
| Switch off | nothing (no hook) | nothing |

The fingers are the larger part while ragdolls move near the camera; once a ragdoll sleeps its hands rest and only
the check that they still rest remains.

## Round two

The user's feedback of 2026-12-01, with a screenshot of a ragdoll on its back across a box's edge, thighs and calves
held out straight past it: "please keep improving the parameters and designs to follow real anatomy, also, make a
dedicated menu tab for relevant settings for more customizations such as limpness / muscle relaxation degree to open
for adjustments. Currently ragdoll might be too tend to return, like for calf, might need adjustment to the parameters
since the ragdoll does not have her calf hanging down when laying down edge." Decision:
[ADR 0296](../decisions/0296-realistic-ragdoll-settings-and-rest.md). Committed on `main` as `5d4102fd` (its subject names
no feature, so the Workshop change note's version line does not either) and published as
`0.0.0-dev.20261201203243+ed40cb2b`.

**The cause.** The joints themselves let a calf hang: computed from the code under GMod's gravity, a calf over an edge
comes to rest at 65 degrees of knee flexion with the thigh flat and 52 with the hip extended 15, the modified Thomas
test's 50 +- 12 (Peeler 2008). The straight legs came from the rest rule: a ragdoll held still kept counting towards
rest, so the tick after it was let go it was put to sleep where it was held.

**What changed** (package only, the Model Hotloader's Lua and catalogs):

- Rest: a held ragdoll is not watched; heavy bodies may turn at most 8 degrees a half second and light ones (head,
  hands, feet) 20, so a sagging leg is not put to sleep on its way down; a setting turns rest off.
- Limpness: inside a joint's normal range its pull is let go by the setting, at and beyond the range's ends it stays,
  so knees still never hyperextend. Each Riener & Edrich term has the value it reaches at the normal range's end
  (RESEARCH.md). Default 50%: the calf over an edge rests at 77 degrees (thigh flat), 89 at 100%.
- Settings, in a new **Realistic Ragdoll** tab of the External Models library and on a Utilities page of the same
  name: the switch; limpness, joint stiffness, joint damping, two-joint muscles, rest, and per body part (legs, arms,
  spine and neck), the server's (only the host changes them); relaxed fingers, finger curl and fingers resting on
  surfaces, each player's own; Restore Defaults. The ragdoll editor's Feel tab names the tab.
- Tests: twenty-two LuaJIT scenarios (six new: limpness, coupling, the calf over an edge, the step's settings, rest by
  body group and the rest setting, the finger curl; the held ragdoll now needs two still windows after it is let go).

**Measured** (runs 12-15, the branch's package, Linlong on gm_construct, a 48-unit cube standing on the floor):

| Case | Hips (extension) | Knees (flexion) | Rest |
|---|---|---|---|
| Edge under the upper thighs, switched off | 30 (Source's hard stop) | 72 | never asleep (VPhysics' own sleep later) |
| The same, on, limpness 50% (default) | 14 | 69-71, calves hanging | asleep at 3.0 s |
| The same, on, limpness 0% | 5-7 | 64-66 | asleep at 3.0 s |
| Edge 3 units past the hips (buttocks over the corner), off | 39 (stop), the pelvis folded over the corner | 12 (legs straight down) | stays, asleep at 6 s |
| The same, on (0%, 50%, legs straight out or hanging) | 30-35 | 12-19 | slides off feet first in 3-6 s |
| Held still 2.5 s, then let go (buttocks over the corner) | the legs drop at once | | not put to sleep where held |
| Drops (run 12) | | | asleep at 6.0 and 7.5 s |

The side views (untracked, `out/rag/evidence/run15`) show the default case as the user asked: thighs sloping down
over the edge, calves hanging, feet dangling. With the buttocks over the corner, Source's joints fold the hips and
lower back 90 degrees over it and the body stays; the realistic joints keep the hips and spine within their ranges,
so the hanging legs pull the pelvis off the corner and she slides down to sit against the box. Left as it is: a real
body cannot fold that far either.

**The tab** (runs 12-13): the library's fifth tab shows every row with its default (screenshot
`out/rag/evidence/run12/shot-06-ui_tab.png`); the limpness slider, found by its console variable, is enabled for the
host and moving it to 70 set `mmdhl_realistic_ragdoll_limpness` 70; the Utilities page's rows built on a form of their
own (18 rows) without an error; no Lua error in any run.

## Round three

The user's report of 2026-12-01 after round two, relayed by the main session: "A few QoL and feature update. We can
move this out of experimental feature. 1. Merge the menu to physics and performance tab. This should be a subtab.
Rename it to "Dynamic Ragdoll Collision Joint" 2. Give the Character models and Prop models tab some color. 3. Refine
the writing of explanation, the current text is hard to read. Refer to https://arxiv.org/abs/2610.29162 Also, a few
improvements: 1. The ragdoll collision joint (inertia, rotation limit, friction etc...) with the dynamic ragdoll
collision joint on should to be updated to better ensemble anatomy. The current value was old and filled in without
fine reasoning by human. For characters wearing high heel, the rotation of feet should be adaptive for realism. 1.
This might be related to the last one at 50 limpness as default, a relaxed person with thigh flat should have the calf
joint rotate freely when hanging rest ~90 degree down instead of having something holding it at 70 degree (Image 2).
This idea applies to relevant joints. 2. Two-joint muscles' behaviour might be a bit off due to the bad collision joint
definition. 2. Server freezes the ragdoll too fast for the joints to settle and in case of hanging. 3. The relaxed
finger function does not seem to function or the effect is too weak." Later, on the heels: "Heel could be inferred by
the relative angle between feet and toe bone, but be aware of some bad assignment or placements."

Decision: [ADR 0298](../decisions/0298-dynamic-ragdoll-collision-joints.md). Committed on `main` as `59689d15` and published as `0.0.0-dev.20261202010452+95444ed5`; that upload's change note carries the changelog's new section, the feature's first.

**Out of experimental, still off by default.** The changelog now carries the feature (it posts to the Workshop with the
next upload). The switch stays off: the user did not ask for it on; one line in `anatomy.lua` (`'0'` in the
`mmdhl_realistic_ragdoll` console variable) turns that around.

**What changed** (package only, the Model Hotloader's Lua and catalogs):

- **Where it is:** the Model Hotloader library's **Physics & Performance** tab has two sub-tabs, **Hair and Clothing**
  (the earlier contents) and **Dynamic Ragdoll Collision Joint** (round two's tab); the Utilities menu's **Character
  Models** page has the same rows in a section of that name; the ragdoll editor's Feel tab names the sub-tab. The
  **Character Models** tab is violet and the **Static Props** tab green. The texts are rewritten in short sentences
  against the paper's list of what makes text hard to read; the seven catalogs follow.
- **Limpness 100 % by default**, and a server that ran round two (whose `cfg/server.vdf` keeps limpness 50, as the game
  keeps every archived setting) moves to 100 once.
- **Real body weights** (`mmdhl_realistic_ragdoll_weights`, off by default): de Leva's segment masses and inertias
  (times 3) with light body damping, put back when off.
- **High heels** read from the foot's own shape, the toe bone only as a check; the report command
  `mmdhl_realistic_ragdoll_report`.
- **Rest after four still windows** (2 s), six while a body is frozen.
- **Relaxed fingers** curled as a hand without gravity is: MCP 45, PIP 44.5, DIP 21.5 on average (were 26, 31, 14).
- **Not changed:** the hard rotation limits and joint friction, which are each model's build (the default build's
  friction is 0); the ankle's 25 degrees of plantarflexion is the one that shows (below).

**What it took.** The first build's body weights blew a ragdoll apart in the PoC (run 16: the pelvis at 5,600 degrees a
second within a second, the ragdoll gone by the third case): the lower trunk's length came from the Pelvis and Spine1
bones, a unit apart in the carrier, which gave the heaviest body a 45 times too small inertia. The trunk's lengths now
come from the stature (de Leva's landmarks are no bones of the carrier), the shoulder girdle has a share of its own (it
was a 0.5 kg link between a 10 kg chest and an arm). Run 17 tried the inertia factor and the bodies' damping: real
inertias (factor 1) let the feet spin against the ankle's stop at 1,000 degrees a second; factors 3 and 8 were stable in
drops, hangs and the edge; factor 3 is the default. The run also found the limpness of 50 stored by the game from
round two, which the migration fixes (it read 100 at the next start). Run 18 looked at the legs' drift (below).

**Measured** (PoC runs 16-19, Linlong on gm_construct, the 48-unit cube; run 19 the package
`0.0.0-dev.20261202003950+51658dfd`, this code with body weights still on by default, so its first row is the default
now):

| Case (10 s, rest on) | Thighs (lean left / right) | Calves (from vertical) | Knees | Rest |
|---|---|---|---|---|
| Edge at the knees, the defaults (limpness 100 %, weights off) | 1 / 2, together | 9 / 9 | 72 / 72 | asleep at 3.5 s |
| The same, switched off | -3 / -1 | 13 / 8 | 68 / 74 | VPhysics' own, later |
| The same, body weights on | 48 / 21, drifted apart | 2 / 11 | 83 / 74 | asleep at 9.5 s |
| Edge under the thighs (round two's), weights on | 49 / 20 | 2 / 6 | 81 / 74 | not within 10 s |
| Edge at the knees, weights on, limpness 80 % | 3 / 2 | 24 / 21 | 59 / 63 | asleep at 3.5 s |
| The same, weights on, the hips' moments doubled | 43 / -41, both out | 19 / 20 | 65 / 65 | not within 10 s |
| Hanging by the chest, weights on (six windows) | | | | asleep at 9.0 s |
| Run 17: drop from 60 units, the carrier's values / weights x3 | | | | asleep at 7.0 s / not within 8 s |

The knees read 72 with the calves hanging straight down because the thighs droop about 15 degrees over the edge (hip
extension 16-17). Switched off and at limpness 100 % every relaxed foot rests on the build's ankle stop (-24.4 to -24.9).
The hanging hand's fingers, MCP/PIP/DIP (index, middle, ring, little): 42/30/18, 48/34/17, 37/42/16, 24/39/22 (the thumb
11/43/6); round one measured MCP 19-27, PIP 15-28, DIP 7-11 there. The library: the window opened on Character Models,
Static Props and Physics & Performance switched, both sub-tabs built, the Dynamic Ragdoll Collision Joint rows found
(the switch, body weights), the Utilities section built with 19 rows; no Lua error in run 19. The report command printed
`[88] models/mmd/<id>/linlong.mdl: flat feet; body weights on`. The PoC's `server.vdf` held round two's limpness 50
from earlier runs: the game started at 100. Switched off at the end: no hook, no timer.

**The legs over the knee edge drift to one side with body weights.** With the edge at the knees, the thighs flat and
the calves hanging, a weighed ragdoll's thighs swing sideways on the box within a second or two, the left one out to
about 45 degrees of abduction and the right one in to about 20 of adduction (the ends of the hip's soft range); the
calves still hang straight down (2-13 degrees from vertical) and the pelvis hardly rolls (2-6 degrees). The carrier's own
values drift the same way, ten times slower (rest freezes them first). It is not the joints' impulses, which are
mirror-symmetric to rounding with and without the weights (checked offline), nor the bodies' damping (1, 2, 3 and the
carrier's own gave the same angles); with limpness at 100 % nothing in the middle of the hip's range holds the thighs,
and the carrier's knee hinges, which point the same way in both legs, may give the falling calves a sideways push.
Body weights therefore start off (ADR 0298): the user can turn them on and judge. Limpness 80 % keeps the legs
together with weights on, but the calves then stop 21-24 degrees short of vertical, which is what the user asked to
lose.

**Hard limits.** With the joints off, and on, a relaxed foot rests on the build's ankle stop at 25 degrees of
plantarflexion (real: 45-50), in every edge case. Lua cannot widen a ragdoll's own constraints; an anatomical physics
build for each character (its `.phy`) can, which is the user's call.

**Heels in the field library.** Read offline over the field's 742 rigs: 403 flat, 339 with a heel of 3-22 degrees, six not
read (four misplaced toe bones, two hulls marked for review). No character in the PoC wears heels; the harness covers
the reading, and `mmdhl_realistic_ragdoll_report` shows it for any ragdoll in a game.

**How to try it** (round three): the library's **Physics & Performance** tab, **Dynamic Ragdoll Collision Joint**
sub-tab, **Use dynamic ragdoll joints**. Lay a character on its back on a table or box with the knees at the edge: the
calves hang straight down. Drop one: it lands limp and rests after about two seconds of stillness. Hold one up by the
chest with the physgun and freeze it: the arms hang, the fingers curl, and it rests after three still seconds. Type
`mmdhl_realistic_ragdoll_report` in the console to see each ragdoll's heel reading and body weights.

## Anatomical joint ranges

The user chose "Do this task here" for the proposal "Anatomical hard joint limits for Hotloader ragdolls", then: "Good,
note this feature should be off by default, it won't do anything when off. After you ship, I will do in-game test for
verdicts." Decision: [ADR 0299](../decisions/0299-anatomical-joint-ranges.md). Committed on `main` as `96d80be9` and
published as `0.0.0-dev.20261202015459+5d5b27a2`, whose change note is its version line with the commit's subject,
which names no feature. Off by default and left out of `CHANGELOG.md` until the user's verdict.

**What it does.** A new setting on the Dynamic Ragdoll Collision Joint sub-tab, **Anatomical joint ranges** (the
server's `mmdhl_realistic_ragdoll_limits`, 0). With it and the joints both on, a Model Hotloader ragdoll spawned from
then on is built with hard joint ranges as wide as a body's: plantarflexion to 55 and dorsiflexion to 25, inversion 40,
the knee to 150, hip flexion 130, abduction 50 and rotation 45-50, the elbow to 150, the forearm's twist 85-90, the
wrist 85 of flexion and 75 of extension, the neck 50 each way and 80 of turn, more of the spine; nothing is narrowed and
the shoulders keep SCMI's. Each character is built once more (0.2 s in the PoC) and then cached; ragdolls already in the
map keep their build. Limits set in the ragdoll editor win, and the editor never saves the anatomical ranges into a
model's default. Off, or with the joints off, a spawn's options are not touched.

**How it was found to be right.** The ranges are written on the constraint's own axes. Out of the rig frames, 707 of 750
rigs give each axis the same motion and sign (the other 43 are legacy imports); in the game (run 21) each joint driven
both ways about each axis stopped on its build's limit with that motion. On the anatomical build (run 22) the same
drive reached the new limits: the ankle 55 and 25, the wrist 74 and 84, the neck 50 and 80, the forearm 90; the hip
and elbow stopped earlier where body parts meet (96 and 134).

**What it changes** (run 22; Linlong, limpness 100 %, body weights off): on her back with the box's edge at her knees the
feet rest at 37-38 degrees of plantarflexion instead of on the 25-degree stop, the legs together, the calves hanging
straight down; she rests after 6.0 s instead of 3.5. Drops are stable (run 23); they come to rest a little later.

**For the user's test** (single player): the library's Physics & Performance tab, Dynamic Ragdoll Collision Joint
sub-tab, turn on **Use dynamic ragdoll joints** and **Anatomical joint ranges**, then spawn a character (one spawned
before keeps its build). Things to look at: feet and wrists at rest, a knee or hip bent far with the physgun, the head
turned; whether anything shakes. In one drop of run 22 a hand kept vibrating for ten seconds; three more drops did not.
`mmdhl_realistic_ragdoll_limits 0` (or the checkbox) puts later spawns back on the standard build.

## Ragdolls that move by themselves

The user's report on the build of ADR 0299, against the build before round three (`0.0.0-dev.20261201223146+cb08a649`):
"The updated version [...] has instability problem where ragdoll moves their entire body themselves, they bodies could
shift on the ground, and it is especially severe when real body weight and anatomical joint range is on." And: "when
interacting with the ragdoll, it feels like the joints are being pulled into a wrong direction and is always strained".
Decision: [ADR 0301](../decisions/0301-a-ragdoll-joint-pulls-only-its-own-bodies.md). Committed on `main` as `dd6110f6`
and published as `0.0.0-dev.20261202054615+db4626d2`; that upload's change note is the new changelog section, which
leaves the anatomical ranges out as before.

**What was wrong**, found with test switches in the branch's code over ADR 0299's package (Linlong on gm_construct,
limpness 100 %, PoC runs 24-29):

- **A joint pulled bodies that are not its own.** Since round one the hips', the shoulders' and the neck's reactions
  went to the whole torso, shared by its bodies' inertia. A hip at its end turned the shoulders; and while the torso
  bent, the springs pushed bodies whose angles they do not measure, which can put energy in: the ragdoll crept. With
  the joints' stiffness at 0 a ragdoll on its back did not move; with body weights its pelvis moved 34.5 units in the
  last 8 of 16 s, with rest off (run 24). With the reaction on the parent alone the thighs over the box's edge stayed
  together (1.7 and 0.9 degrees apart against 10.7 and 5.7; with body weights 17.6 and 14.7 against 47.4 and 20.8; run
  25), but a weighed clavicle alone shook the arm (run 26), so it shares the chest's side.
- **Rest waited too long.** Round three's limits (5 and 15 degrees, 1 unit a window) kept a creeping ragdoll awake;
  round two's 8, 20 and 1.5 are back.
- **A wrist turned about its own length.** The model held the hand's axial turn, which a wrist does not have, within
  10 degrees each way; the build allows 25. A hand lying on the floor past 10 degrees was pushed back every tick and
  could not move. A hook on the step (run 28) counted 1,345 large pushes on the neck, wrists and ankles in 12 s of one
  weighed drop, 1,189 of them on the wrists' axial turn; on the box's edge one wrist sat at -10.1 to -10.6 degrees for
  the whole case, pushed every tick. Weighed hands (0.4 kg against the carrier's 0.95) shook under them. ADR 0299's
  ranges let the ankle's eversion and the wrist's deviation rest past their soft ends the same way.

**What changed** (package only, `anatomy_model.lua` and `anatomy.lua`):

- each joint's moment acts on its own two bodies, a clavicle's with the chest (`A.MOVES_WITH`);
- rest within 8 and 20 degrees and 1.5 units a window, four windows (six while hanging);
- with body weights the head, hands and feet keep the carrier's damping and at least its inertia per kilogram;
- no axial turn at the wrist (its hard limit, 25 degrees each way, is all there is);
- the anatomical ranges (still off by default) keep SCMI's 35 degrees for the wrist's deviation and 15 for the ankle's
  eversion, and stop its inversion at 35.

Tried and dropped: more damping on the light joints (five times: no change in the game, run 28), and three changes to
the step (damping in proportion to the stiffness, a cap on the speed a joint's own moment gives it, a cap by the depth
past an end), each of which let a steady load push a joint through its end in a LuaJIT model of one wrist.

**Measured** (run 29, the committed code; 12 s a case; rest on):

| Case | Shipped (run 26) | Committed (run 29) |
|---|---|---|
| Dropped from 60 units | asleep at 9.0 s | 5.0 s |
| Dropped, body weights | 9.0 s | 11.5 s |
| Dropped, body weights and the anatomical ranges | never | 8.5 s (from 75 units: 8.5 s) |
| On her back, body weights | 5.0 s | 3.5 s |
| The box's edge at the knees | 3.5 s, thighs 1.5 and 2.1 degrees apart | 3.5 s, -0.2 and 1.8 |
| The edge, body weights | 9.5 s, 47.9 and 21.0 apart | 4.5 s, 7.9 and 9.8 |

Drops vary from launch to launch (one drop with body weights rested at 9.0 s in run 27, never in run 28's first half
and at 9.5 s in its second), so the 11.5 s is one sample. The large pushes on the light joints: lying with body weights
3 (192 before), the edge 1 (247), the weighed drop 200 (1,345), with the anatomical ranges 172 and 521 (551 and 956);
most of what is left is a foot's inversion while it lands on its side.

The launches: six (runs 24-29), about 45 minutes of PoC time, more than a measuring round's usual twenty, for a fix
whose cause was not where the first runs pointed. The probes and the QA add-on's step hook are scratch, in the
worktree's `out/rag`.

**For the user's test** (single player): spawn and drop a character with **Use dynamic ragdoll joints** on, with **Real
body weights** on and off, and with **Anatomical joint ranges**; drag a limb with the physgun and let go; lay one with its knees over
an edge. Things to look at: whether a ragdoll comes to rest within a few seconds and stays where it lies, hands and feet
that shake, and how a dragged limb feels.

## Passive joints

The user's report on the build of ADR 0301: "Ragdoll still shifts herself on the ground. Even when "Freeze ragdoll" on
she will stop in a few seconds, but this is a problem when: 1. Freeze ragdoll is off. 2. Two ragdolls stacking onto
each other. Also, freezing ragdolls in action is very unnatural [...]. I suspect a bad joint rotation limit axis setting
(might got global / local axis wrong?), or maybe a bad joint limit dependence setting? Note that a ragdoll itself should
be unconscious [...] the force from joint rotation limit are all passive. Ragdoll should not shift itself on the
ground." Decision: [ADR 0304](../decisions/0304-passive-ragdoll-joints.md). Committed on `main` as `395f1ed8` and
published as `0.0.0-dev.20261202123831+d8ed6345`; that upload's change note is the changelog's new section.

**The test the user set.** Passive tissue stores and loses energy and never makes any, so a ragdoll left alone must
come to rest. The step was checked against that in three ways: a LuaJIT loop test (the joints driven round closed
loops: a passive field does no work round any), a floating ragdoll in zero gravity (relative spin must die out), and
the game's own floor with "Freeze ragdolls that have stopped" off.

**The axes.** The angular velocities the feature reads (each body's local degrees a second, turned to the world by
its orientation) agree with each body's turn between ticks to 0.996 in zero gravity with the joints off (errors of
about 5 degrees a second on 45). The hard ranges' axes were measured in ADR 0299's runs 21 and 22. Neither is wrong.

**The dependence was the first leak.** Riener & Edrich's hip, knee and ankle equations were fitted one joint at a
time, and their cross terms disagree. Round 30-degree loops in the harness the moments did 2.4 J (hip and knee) and
4.6 J (knee and ankle) of work, none with the coupling off. Each published term is now an elastic element on every
joint its tissue crosses, so the three joints share one potential: the hamstrings and the hip flexors on hip and knee,
the quadriceps on knee and hip, the triceps surae on ankle and knee. Each joint's moment with its neighbours at
neutral stays the published one; a raised straight leg still bends at the knee (40 N m at 80 degrees against -1.4
with the knee bent, in the harness).

**The axes of the moments were the second.** A moment pushed along its degree of freedom's axis at the neutral pose,
while far from neutral its angle changes along another direction: 11.6 J round the hip flexed 90 and abducted 30, 14.1
J round one circle of a thigh held near the end of its rotation. Each moment now pushes along its angle's gradient,
measured each tick; at neutral that is the old axis.

**The third was the order.** All joints were worked out from the same velocities and applied together, so the pelvis
(the lumbar spine's and both hips' parent since ADR 0301) got each of their corrections: in the harness a pelvis
spinning at 6 rad/s was pushed back at 9.8; in the game the dropped ragdoll's pelvis shook at 113-460 degrees a second
on average. The joints now act in turn, each seeing what the ones before it left.

**What is left: the floor.** With the joints off and every body woken each tick a lying ragdoll does not move; with
the joints' stiffness at 0 it does not move; with small zero-sum random turns each tick it slides (run 33). The step
reaches the game as one impulse per body before each tick, and a lying ragdoll presses some joints into the floor (a
straight knee, the heel), which takes the push every tick. Slack tissue at full limpness and ticks that apply nothing
when negligible were tried to take that away and made lying worse (run 35), so they were dropped. Lua has no force for
a `prop_ragdoll` that acts within the engine's step (below).

**Measured** (the published package and this change through the same probe, one launch each, every case twice; run 35
adds one more sample of each):

| Last 10 s of 20, "Freeze ragdolls that have stopped" off | Published package (run 36) | This decision (runs 35, 37) |
|---|---|---|
| On its back: the pelvis's net move | 3.9, 5.0 units | 1.4, 6.2, 3.9 |
| Dropped from 60 units | 4.4, 3.9 | 0.5, 2.2, 3.3 |
| Two stacked (each body): median, range | 2.9, 0.7-13.2 (8) | 2.2, 0.3-6.1 (12) |
| Two stacked: the joints' relative spin at 20 s | 22-1,147 degrees a second | 18-312 |

The stacked pairs' worst cases are gone, drops come to rest nearer where they land, and a ragdoll on its back creeps
about as before. A motion controller, which would push inside the engine's step, does not run for a `prop_ragdoll`:
it starts and takes the 18 bodies, and its `PhysicsSimulate` is never called (run 38).

The launches: nine (runs 30-38), about 50 minutes of PoC time, beyond a round's usual twenty: the cause had four parts,
and each needed its own measurement. The probes and the QA add-on's commands (`nl_rag_float`, `nl_rag_relspin`,
`nl_rag_frames`, `nl_rag_wake`, `nl_rag_noise`, the drift's net move in the last 10 s) are scratch, in the worktree's
`out/rag`.

**For the user's test**: with "Freeze ragdolls that have stopped" off, drop a character, lay one on its back, and
drop one onto another; drag a limb and let go. A dropped ragdoll and a stacked pair should settle without rolling or
shaking; one lying on its back may still creep a few units every ten seconds (the floor, above), which the freeze
stops when it is on.

## Joints inside the physics step

The follow-up the passive joints left, put to the user as "Try the native force path to stop the lying ragdoll's
creep?"; their answer: "Yes, try it". Decision: [ADR 0306](../decisions/0306-ragdoll-joints-inside-the-physics-step.md).
Committed on `main` as `683c5e9c` and published as `0.0.0-dev.20261202181504+9bd69394`; that upload's change note is
the changelog's new section.

**No native code was needed.** The native path would have been a motion controller of our own, made through VPhysics
by the Hotloader's server natives. Lua already reaches the same engine path: a scripted entity's motion controller.
Run 38 had tried one on the ragdoll itself, which is not a scripted entity, so nothing was ever called. A hidden
scripted entity's own controller, given the ragdoll's 18 bodies, is called for each of them in each physics step
(run 41: 4,608 calls in 256 steps).

**Does a push inside the step stop the creep?** Two crates side by side on the floor, a ball joint between them,
twisted against each other with a steady acceleration for 12 s; each crate's travel (run 40):

| Twist | Before each tick (as the joints pushed) | Inside the step | No twist, woken each tick |
|---|---|---|---|
| 150 degrees a second squared about the vertical | 7.7, 8.2 units | 0.01, 0.01 | 0.00, 0.00 |
| 500 about the vertical | 19.3, 19.0 | 0.02, 0.01 | |
| 150 about a horizontal axis | 7.3, 7.6 | 0.02, 0.02 | |
| 500 about a horizontal axis | 10.6, 10.1 | 0.03, 0.01 | |

Run 39 had the controller's crates asleep from the drop on: the engine calls no controller for a sleeping body.

**The same push.** On a floating crate, asked for (60, 40, 80) degrees a second: `ApplyTorqueCenter` gave (59.3, 39.5,
79.0), the controller's `SIM_LOCAL_ACCELERATION` (59.3, 39.5, 79.0) (run 41).

**The ragdoll.** The packaged step through a scratch driver against the published package (run 41), then the branch's
own driver (run 42), then the branch's driver against its own impulses before each tick in one launch (run 43, five
drops and two stacks each way; the QA add-on's `nl_rag_nodriver` drops one ragdoll's driver). "Freeze ragdolls that
have stopped" off unless said; the pelvis's net move in the last half of each case:

| Case | Impulses before each tick | Inside the step |
|---|---|---|
| On its back, 20 s | 2.75, 1.29 units (run 41) | 0.00, 0.00 (run 41); 0.00, 0.00 (run 42); all four asleep within 5 s |
| Dropped from 60 units, 14 s (run 43) | 2.10, 2.08, 2.10, 1.70, 6.04; the joints' relative spin at 14 s 17-118 degrees a second | 0.00, 0.04, 0.00, 0.00, 0.00; 0.0-0.2 degrees a second in four (one asleep), 98.5 in one: its right foot fluttering at 70 |
| Two stacked, 14 s (run 43) | 1.50-4.72; 47-226 degrees a second | 0.00; both pairs asleep |
| Dropped and stacked, 20 s (runs 41, 42) | 0.66; 0.41, 3.25 (run 41) | 0.00-0.01; in run 42 a foot fluttering at 27-34 degrees a second in each |

With the freeze on (run 42) a drop and a ragdoll on its back were asleep within 6 s, and on the knee edge the calves
hung 11.0 and 7.9 degrees from vertical with body weights off, 12.7 and 7.8 with them on (6-25 in earlier runs): the
joints act as they did. The switch off removed the driver and left the ragdoll. No Lua error in any run.

**What is left: a foot that keeps fluttering.** Now and then a foot that came to rest against the floor keeps turning
back and forth, 30-70 degrees a second, without moving the body (one drop in five in run 43; a drop and a stack in run
42). The impulses before each tick did the same in wrists and feet in every drop, and moved the body as well. The freeze
holds it still when it is on. It is the next thing to look at: which of the ankle's degrees of freedom drives it, and
whether the foot is pressed against the floor near the end of its range.

**For the user's test**: with "Freeze ragdolls that have stopped" off, lay a ragdoll on its back, drop one, drop one
onto another, and drag a limb and let go. They should come to rest where they land and stay there; most go to sleep a
few seconds later, as an ordinary ragdoll does, and wake when touched, the joints acting again.

The launches: runs 39-43, five, about 35 minutes of PoC time, beyond a round's usual twenty: the crate test had to be
made fair (run 39's controller crates slept), and the driver's flutter needed its own A/B. The probes and the QA
add-on's commands (`nl_rag_blocks`, `nl_rag_cal`, `nl_rag_ctl`, `nl_rag_drv`, `nl_rag_nodriver`) are scratch, in the
worktree's `out/rag`.

## Stacked ragdolls that kicked each other awake

The user's report of 2026-12-17, handed to a side session by the coordinating session: "Investigate a physics stability
issue, when real ragdoll parameter physics is on, two stacked ragdoll without external force could have themselves
produce a twitch every 1-3 seconds and thus can never come to rest." Decision:
[ADR 0416](../decisions/0416-ragdolls-that-touch-are-put-to-sleep-together.md), proposed on the branch
`claude/ragdoll-twitch-eda48d` (not merged or published).

**How it was looked at.** Three PoC launches (runs 44-46; gm_construct, the published package
`0.0.0-dev.20261217040340+6828d275`, the session on a hidden desktop): two of the Hotloader's own character (Linlong),
one laid on its back and released, the other dropped onto it from 60 units two seconds later, then 30 s with no other
force. A scratch server add-on recorded every server tick, for both ragdolls: each body's angular speed and whether it
slept, the root's place, the joints' own state (asleep, settled, the step applied, the still windows, the rest count, the
driver's steps), the largest speed change of the step, and every `PhysicsCollide` callback with the bodies it named. A
twitch below is the fastest body above 45 degrees a second after at least 0.4 s below 12.

**Run 44: reproduced, with the freeze on only.**

| Settings | Twitches (lower / upper) | Between twitches | Both asleep |
|---|---|---|---|
| Defaults (limpness 100, freeze on), first stack | 5 / 0 | 1.2-4.8 s | at 22 s |
| Defaults, second stack | 7 / 11 | 2.2-4.2 s | never |
| The user's settings of 2026-12-06 (body weights, anatomical ranges, limpness 50) | 10 / 10 | 2.2-3.2 s | never |
| Body weights alone | 0 / 0 | | 4.4 s (the engine first) |
| "Freeze ragdolls that have stopped" off | 0 / 0 | | not within 30 s |
| The joints off | 0 / 0 | | 6.3 s |
| One ragdoll alone on its back | 0 | | 3.2 s |

**What the records show.** 39 of the 43 twitches began within 0.04 s of the rest rule's `PhysObj:Sleep` on one of the
two ragdolls; the other four were a ragdoll still moving after an earlier one. The rule made 32 such calls, all while the
other ragdoll lay awake against the one it put to sleep, and 31 did not hold: the engine woke the ragdoll in its next
step, 25 to 66 collision callbacks fired within 0.1 s, and the one put to sleep went to 126-3,600 degrees a second at its
fastest body, the other to 55-555. The kicked ragdoll's rest count started again; four still windows (2 s) later the
rule put it to sleep while the other was awake, and so on. In the second stack the lower ragdoll twitched at 6.76, 9.57,
12.95, 17.13, 19.32, 21.73 and 24.12 s, each time within 0.02 s of a sleep call on one of the two.

**Run 45: the engine, not the joints.** The rest rule kept out (the joints off, or the freeze off) and `Sleep` called by
hand on all 18 bodies of a stacked pair's ragdolls:

| Call (about 2.5-4 s after the drop) | The ragdoll put to sleep | The other | Afterwards |
|---|---|---|---|
| One of them, the joints off | 18 to 535 degrees a second | 133 to 138 (still settling) | awake again within a second; the pair did not rest in the 9 s left (left alone in run 44: 6.3 s) |
| One of them, the joints on (twice) | 2 to 149, 113 to 204 | 13 to 240, 9 to 228 | awake again within a second, 23-34 collision callbacks in 0.1 s |
| Both in one call, the joints off (once) and on (three times) | no motion | no motion | asleep to the end, no collision callback |

`PhysObj:GetFrictionSnapshot()` on the lower ragdoll's bodies listed 40-57 contacts, 3-17 of them with the upper
ragdoll's bodies (`Other:GetEntity()`), the rest with the world and its own bodies; a sleeping body's list is empty.

**Why the earlier stacked runs passed.** Every stacked run since ADR 0304 (runs 30-43) had "Freeze ragdolls that have
stopped" off, where the rule calls no `Sleep`; with the freeze on only single ragdolls were measured, and a single
ragdoll touches nothing awake. Round one's run 11 had seen a ragdoll dropped onto another not rest within 10 s. Not a
regression: the sleep call is round one's and the rule has not changed since ADR 0301.

**What changed** (package only, `anatomy.lua`): a ragdoll that has come to rest is put to sleep only together with what
it touches (`A.RestTogether`). Its bodies' friction snapshots are followed to every tracked ragdoll it touches, directly
or through others; when each has come to rest too and nothing else awake and movable touches any of them, all are put to
sleep in the same tick. Until then its joints stay on and the check comes again every 6 ticks. The world, frozen bodies
and sleeping ones do not count; a ragdoll a player holds never has come to rest.

**Run 46: before and after in one launch** (the branch's `anatomy.lua` loaded over the package's; the "before" cases
with a scratch switch that makes the sleep call at once and alone, as the shipped module does; interleaved):

| Stack, 30 s | Before: twitches (lower + upper), both asleep | After: twitches, both asleep |
|---|---|---|
| Defaults, first | 11 + 0, never (the upper one put to sleep and kicked awake 11 times, every 2.1 s) | 0, at 4.2 s |
| Defaults, second | 1 + 1, at 8.7 s | 0, at 4.5 s |
| Defaults, third | | 0, at 5.8 s |
| The user's settings, first | 9 + 9, never | 0, at 5.1 s |
| The user's settings, second | 6 + 5, at 18.1 s | 0, at 4.1 s |
| The user's settings, third | | 0, at 4.2 s |

After the change every pair was put to sleep by one call per ragdoll, in the tick the second came to rest, after the
first had waited 0.02-1.8 s with its joints on, and neither moved again. A ragdoll on its own with the change: on its
back asleep at 3.7 s (by the engine), dropped from 60 units at 6.6 s (by the rule), on its back with the freeze off at
4.9 s (by the engine), each 0.00-0.04 units net in the last 15 s. No Lua error in any run.

**For the user's test** (single player, the defaults or their own settings): stack two characters, or drop one onto
another, and leave them. They should come to rest together within a few seconds of the second one stopping and stay
still. Touching one wakes both, as before.

Seen once and not looked into: at the end of the user's settings' first "after" stack, the screenshot showed neither
ragdoll, although the server had both where the defaults' pair lay (drawn in that case's screenshot); no Lua error.

The launches: three (runs 44-46), about 21 minutes with the PoC lock held, each run starting with two minutes of the quiet check. The driver, probes, QA add-on and analyzers are scratch,
in the worktree's `out/twitch`.
