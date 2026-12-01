# Realistic ragdoll joints for Model Hotloader ragdolls (report)

Claude, 2026-12-01, a side session started from another session for the user's request, on the branch
`realistic-ragdoll` (worktree `out/worktrees/rag`) from `origin/main` at `0bc9c17d`. Package only: the Model
Hotloader's Lua; no natives, loader (`winmm.dll`) or runtime change. Decisions:
[ADR 0295](../decisions/0295-realistic-ragdoll-joints.md) and, for round two (the settings tab, limpness, no rest
while held), [ADR 0296](../decisions/0296-realistic-ragdoll-settings-and-rest.md). Facts and sources: [RESEARCH.md](../RESEARCH.md),
"Realistic ragdoll joints: passive joint moments, couplings and the relaxed hand".

**Experimental and off by default.** As the user asked, it is committed on `main` and ships in the Workshop package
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

Single player (or as the host of a game):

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
