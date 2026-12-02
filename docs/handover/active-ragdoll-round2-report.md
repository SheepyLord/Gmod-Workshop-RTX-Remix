# The Dynamic Active Ragdoll, round two: report (2026-12-02)

[ADR 0305](../decisions/0305-active-ragdolls-body-shapes-and-get-up.md), after
[ADR 0303](../decisions/0303-active-ragdolls-with-delirium-physics.md) and its
[report](active-ragdoll-report.md). The user's report of 2026-12-02 on the first round: "this is a very good proof
of concept round. Hitting NPC works, the animation plays well. Please continue to improve it", with three points:
a real layer between Source's physics and the engine, so that a character has its body's own collision and can be
collided with, dragged with the physics gun, hit and blown about; a downed character that is the game's ragdoll,
not a mismatched one whose head sits in the floor; and no teleport back to the animation's pose when a reaction
ends. "Still, keep everything as an experiment round. You are limit this to only newly spawned models." During the
work: "the goal is to keep working until fails a resolved, like the get-up."

**Where it stands:** built, tested outside the game and in the PoC install (five runs with the development build,
two with the package as built), off by default, inert while off. Nothing is said of it on the Workshop page, in
the changelog or in the README, as the user's instruction of 2026-12-02 asks. On `main` as `08b81f71`; on the
Workshop item as `0.0.0-dev.20261202130458+44824d82`, the same content (digest `d28f932f`) as the package of PoC run r2q. Its change note
is the version line alone.

**How to switch it on:** as before: spawn menu, Model Hotloader library, Physics & Performance, the third sub-tab
(Dynamic Active Ragdoll), "Use active ragdolls (experimental)"; or the console, `mmdhl_active_ragdoll 1`. Single
player, or the host of a listen server. **Start the game once more after the update** before switching it on (the
engine's module is a new one; a game that still has the first round's loaded says so on the page). Then, with
characters spawned after the switch went on:

- throw or push a prop at a Model Hotloader citizen or Combine soldier, run into it, or shoot it;
- hold the physics gun's trigger on it: the part aimed at is pulled toward the beam's end; the wheel is the beam's
  length, the gun's other button ties the part where it is, reload unties it;
- hold C, right-click a Model Hotloader ragdoll, Bring to life (one that lies gets up at once).

The new settings are under "Touch and pull" on the same page, with "Back to its animation over" under Living
characters.

## What the three points became

| The user's point | What was built |
|---|---|
| 1. A Source physics - Delirium layer: the body's own collision, collide, drag, hit, explosions | **Body shapes:** 18 colliders a character, one for each body of its carrier's ragdoll, of that body's own hull, in the game's physics. While the engine has the body they are ordinary bodies sent after its pose each tick, and what the game's physics does to them goes to the engine as pushes; while a living NPC plays its animation they follow its bones (the nearest 8 to a player, the user's choice "Body shape, always"), and a prop's push, a hit or a player's run into it (the user's choice "Running into it shoves it") hands it to the engine. The physics gun pulls a part with a spring, as the engine's own playroom drags a character |
| 2. A downed character is not a Source ragdoll; the head in the ground, unnatural joints | A body that has gone down and lies slow for 0.3 s **is the game's own ragdoll** from then on: its model's own shape on the floor, its own joints, the Dynamic Ragdoll Collision Joint if that is on. The engine takes it again when it gets up |
| 2b. The get-up ("like the get-up") | **A get-up motion:** the engine's playroom's own stand-in get-ups, from the front and from the back, played on the body from the pose it lies in. The first round's leash on the chest is only what is left for a body with no such motion |
| 3. Teleports back to the Source pose when it ends | **A blend:** the NPC is stood where the body stands, its animation's hips where the body's are, and the body's picture goes over to the NPC's pose (0.35 s) before the two change places. And a takeover begins exactly in the pose taken, easing into the engine's own over a third of a second |
| "only newly spawned models" | A living NPC is the engine's only when it was spawned while the switch was on |

## How the layer works

The engine still moves a body with its own physics (its LEAD mode; its guide advises hosts against the other, and
Source's joints have no armature). What the first round lacked was a way for the game's physics to speak to that
body. Three things were measured in the PoC before anything was built (run X1):

- a plain body of the game's physics with no gravity, given each tick the velocity that takes it to a target, ends
  the tick exactly on the target: no error in place or in velocity. So 18 such bodies can be where the engine's
  body is without being held there;
- what is left of the velocity a tick later, against what was given, is what the game's physics did to the body:
  `PhysicsCollide` reports the same change from the other side;
- a physics shadow on an animated bone lags it (up to 19 units on a fast bone), does not collide with players or
  other NPCs (two shadows never do in Source), and with an NPC's box out of the physics the game deals the NPC no
  crush damage any more.

So: `Drive` (the module) says where each collider is to go; a tick later `Feel` reads what became of it and hands
the difference to the engine's parts as impulses, each part by its own mass. A crate thrown at an arm moves the
arm by the crate's momentum and is slowed by the arm's. Nothing is tuned per prop.

The colliders are the server's only (never sent to a client), are found by no trace (bullets and the physics gun's
beam meet the NPC or the ragdoll that is seen), and meet neither the map nor each other. The ragdoll that shows an
engine-driven body has its own collisions off meanwhile and is kept awake.

## What the PoC runs found, and what was done

All runs: `gm_construct`, the library's bundled character as a citizen and as a ragdoll, RTX on, 1920x1080. Each
case is driven by a probe script and read from the server's own lines; pictures are in `out\dlr\evidence\`.

| Run | What it ran | What it found |
|---|---|---|
| X1 | The three measurements above | As above |
| r2a | Shapes on an idle citizen, a crate, a shove, the physics gun, a ragdoll brought to life, off | The shapes work (18 colliders, the box out of the physics, 0 left when switched off). A dead NPC's removal took its shapes with it and the body stopped dead (the shapes now go on with the body; a collider that is gone pushes nothing). A ragdoll brought to life "died" lying: the game calls every bump against the map a crushing hit (a lying body takes none from the map now). An error in a tick left the NPC hidden (an error now ends that body and puts its NPC back) |
| r2b | The same after the fixes, with the get-up motion | The whole chain on the server: pulled 150 units and lifted a metre by the gun, let go, down as the game's ragdoll, the get-up from its front (3.3 s), on its feet, its picture back to its animation, handed back. **The picture did not follow one get-up:** a ragdoll that had gone to sleep where it lay got up on the server and lay on in the picture (the game sends a ragdoll's pose only while one of its bodies is awake; a body taken is now woken, and kept awake while it is placed). **One crate counted twice** (27 + 18 killed a citizen of 40): the damage was given once to the NPC and once to the body that stood in for it |
| r2c | After those fixes; the client's picture against the server's body, 4 times a second | The picture's hips within 2.5 units of the body's in 124 of 127 samples (the other three after a hand-back, when the two are different things). A shove at 400 units a second: 76 N s, a stagger of 35 units, back in its animation after 1.8 s. A 30 kg crate at 300: knocked down with 35 of 40 health, lay, got up from its front, handed back. A ragdoll brought to life where it lay: on its feet 3.35 s later. A blast of 70 at 64 units on one that cannot be killed: thrown 70 units, lay, got up from its back (3.0 s). The first touch of a crate is often a hand, a tick before the chest (impact damage is now by the hardest touch of a meeting, and by the thing's own speed) |
| r2d | A body sent to sleep by force before its get-up; a toss at 220; cost | Asleep 18 of 18, then awake and placed: the picture followed all the way up. The toss: 5 damage, a stagger of 45 units on its feet, back in its animation after 1.9 s. Cost below |
| r2p, r2q | **The package as built** (the loader deploying the module from it), with the Dynamic Ragdoll Collision Joint on for the ragdoll cases; r2q is the content that was pushed | See "The package as built" below |

### The get-up

The first round drew a character up by a leash on its chest, which looked like a puppet lifted. Three things were
tried this round:

1. **The engine's learned get-up** (`getup.net`, its task `GetUp`): 0 of 48 lying bodies of ours came to their
   feet, from the front and from the back, at both carriers' sizes. Not used.
2. **The engine's playroom's stand-in motions** (`crates/delirium-room/src/getup.rs`: two recorded motions and
   key poses for the front and the back, laid onto a body with its hands and feet planted). Played on our body
   they work, once four things were right: the agent takes the pose the body lies in as the game has it
   (`nm_rig_take`; a fresh agent's own first steps pulled a lying pose 8.6 cm); the pose handed out is eased from
   exactly where the body was seen (held on a pose, the engine's parts still give to its joints: 8 cm at a hand);
   the parts are blended from where each lay into the motion over its first 0.6 s (the playroom's own additive
   fade put a knee 14 cm under the floor); and no joint of the carrier goes lower than its lowest joint lay.
3. The leash stays for a body the module has no motion for.

Measured outside the game (the crate's test): from the front 3.33 s, the hips end 0.97 m up, 1.06 m from where
the body lay; from the back 3.04 s, 0.92 m, 0.21 m; no jump over 3 cm at the start; nothing lower than it lay less
8 cm; a fresh agent then balances for the 3 s watched.

The motions are the engine's (GPL-3.0-only). The build cuts them out of the pinned commit into a file the module
includes; none of them is in this repository, and the shipped notice says what was taken.

### The cost a tick

The PoC, 66 ticks a second, this machine, the engine's steps side by side:

| What | A tick |
|---|---|
| The switch on, nothing driven, no character | 16 to 25 µs |
| Four living characters with shapes, none driven | 224 µs (56 µs each; worst 765 µs) |
| One body the engine has | 0.80 ms: the engine's step 582 µs, reading the shapes and the pushes 84, placing the ragdoll and sending the shapes 57, the state and the decision 61 |
| Three bodies | 1.20 ms: the step 766 µs, 196, 130, 91 |

The first round measured 1.13 ms for four standing bodies: the colliders cost about 0.1 ms a body.

## The package as built

Run r2p: the package built in the worktree (`tools/build_package.py`, 2322 files), the loader deploying the module
from it (the module says version 0.2.0), no development override, and the Dynamic Ragdoll Collision Joint on for the
ragdoll cases.

| Case | Result |
|---|---|
| The map's start, the switch off | 0 hooks, the module installed and not loaded |
| A 30 kg crate tossed at a citizen at 220 units a second | Taken at the first touch, 5 damage, a stagger on its feet, its picture back to its animation after 2.1 s, handed back with 35 of 40 |
| A player runs into it at 400 | Shoved with 76 N s, steps, back after 1.8 s |
| The crate at 300 | 7 damage (by the hardest touch), down after 1.8 s, lies as the game's ragdoll, gets up from its back in 3.0 s, back in its animation, handed back with 29 of 40 |
| A ragdoll that sleeps where it lies (18 of 18 bodies asleep, in the collision joints' care), Bring to life | Up from its front in 3.3 s, stands |
| A blast of 70 beside it (it cannot be killed) | Thrown, down; the collision joints have the lying body; the get-up from its back; the collision joints let it go |
| The physics gun's trigger held on it, the view turned, let go | Pulled by an arm and lifted, falls, down, gets up |
| The client's picture against the server's body, 4 times a second through the downs and get-ups | Within 0.9 units in 105 of 105 samples |
| One body the engine has | 0.80 ms a tick |
| The switch off | 0 hooks, 0 characters, 0 shapes, the engine closed |

No Lua error, and nothing from the render guard but its usual line.

Run r2q: **the content that was pushed** (2322 files, digest `d28f932f`). It is r2p's with one fix more (a waiting
NPC whose body a tool removes is stood on the ground), put on top of `main`'s passive ragdoll joints
([ADR 0304](../decisions/0304-passive-ragdoll-joints.md), another session's work of the same day), with the module
built again from the sources as committed. The same cases pass. This time the shove took the
character down (75 N s at 395 units a second): it lay as the game's ragdoll, got up from its front in 3.3 s and
went back to its animation; the crate at 300 left it on its feet (7 damage and 2 more at a harder touch); the
sleeping ragdoll got up from its back; the collision joints, now the passive ones, took the lying body and let it
go; the picture within 0.9 units of the body in 71 of 71 samples; one body 0.77 ms a tick; off clean; no Lua
error.

## Tests

- **The module** (`delirium/native/tests/body.rs`, against the real engine, no game): a takeover comes back in
  exactly the pose taken (under 1 mm and 0.1 degrees) and eases into the engine's own; the 18 colliders weigh what
  the body weighs, follow it within 2 mm and 0.2 degrees at the game's tick with no false push, and 0.5 m/s on
  every collider gives the body 0.5 m/s (within 0.08); colliders that are gone push nothing; a pull brings a hand
  within 0.2 m of its target; a body gets up from its front and from its back as measured above; and the first
  round's cases.
- **The Lua** ([`hotloader_active_harness.lua`](../../tools/tests/hotloader_active_harness.lua.md), 18 scenarios
  under LuaJIT): the made-up game now has scripted entity classes, bodies that can be built, woken and parked, a
  player with a physics gun, and damage handed round as the game does it. The harness found a fault no PoC run had
  met: a character hit before it carried shapes errored in every tick after its hand-back. Run 30 times each, the
  scenarios with several bodies pass every time (the bodies of a tick are served in no fixed order; a first
  version failed 12 runs of 25 for it). Broken on purpose in 17 places (no wake, both halves; the double count;
  the hips' alignment; the limit to new characters; and others), the code fails a scenario each time.
- **What must agree** ([`test_hotloader_active.py`](../../tools/tests/test_hotloader_active.py.md)): 35 state
  slots, 53 functions, the four the Lua asks for before it switches on, the cut of the get-up motions, the notice,
  the stored module against its sources, the render guard's list, the settings and their page.

## What was not tested

- **A listen server** with a second player, and a dedicated server (the module is used on the game's own server).
- **Combine soldiers** this round (the first round ran them; the code path is the citizen's).
- **The physics gun's wheel, its other button and reload** in the game: the probe can only hold the trigger; the
  three are covered by the harness.
- **Vehicles** against the shapes, **two characters' bodies** meeting, and a **dancer** of the Advanced MMD
  Animation Player beside a driven body.
- **Stairs, slopes and narrow places** for the get-up: the motion is played where the body lies, and a wall beside
  it is not known to it (the engine's world has the ground only). A body that cannot end its get-up is stood where
  it lies (an NPC) or lies on and tries again (a ragdoll).
- **Saves and the duplicator** with a body the engine has.
- Other maps than `gm_construct`, and other characters than the bundled one.

## Known limits, and choices for a next round

1. **A player walks through a body the engine has.** The player's body shoves the colliders, which moves the
   character, but nothing blocks the player's hull. A blocking volume that follows the body would do it, at the
   price of the push.
2. **Shadows do not meet players or NPCs** (Source), so a living character's shapes only meet props, vehicles and
   engine-driven bodies; the shove is an arithmetic rule for that reason. Plain bodies driven to the bones
   instead of shadows would meet everything and need no rebuild at a takeover (below), for about twice the cost a
   tick of an idle character.
3. **75 ms after a takeover** a fast prop can pass a limb whose collider is not rebuilt yet (four a tick, the
   trunk first).
4. **Impact damage** is a rule of this add-on (energy over a threshold), not the game's own table, and only for
   things that come at a character: a character thrown against a wall is not hurt by the wall.
5. **The get-up does not look round:** no wall, no furniture. The engine's world could be given the props that
   stand (it has the frozen ones already).
6. **One motion from each side.** The playroom has two recorded motions; a longer lying time, a roll first, or a
   get-up to a knee under fire are behaviours the engine has names for and no data in this fork.
7. **The cost** is the engine's step (0.6 ms a body alone); six bodies at once is the default cap.
