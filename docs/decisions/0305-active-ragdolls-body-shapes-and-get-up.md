# 0305: Active ragdolls, round two: body shapes in the game's physics, the game's own ragdoll when down, a get-up motion, and a blended way back

- Status: Accepted 2026-12-02 for the second experiment round. The user's report of 2026-12-02 on the first round
  ([ADR 0303](0303-active-ragdolls-with-delirium-physics.md)): "this is a very good proof of concept round. Hitting
  NPC works, the animation plays well. Please continue to improve it", with three points:
  1. the engine's own demo lets one drag a living character; in the game this needs "a better source physics
     ragdoll - Delirium layer": "drive the character using a hidden ragdoll with correct collision (don't use the
     bound box collision), and user can collide, drag with physics gun and hit the NPC / ragdoll, with interaction
     with environment like explosion";
  2. "downed NPC is not a source ragdoll, and the mesh does not match the simulated, causing some body parts like
     head to clip into the ground. It also causes a lot of extra bending of joints and unnature poses";
  3. "the animation / reaction from Delirium teleports back to the original source engine pose when it ends".
  "Still, keep everything as an experiment round. You are limit this to only newly spawned models."
- The user's choices (asked on 2026-12-02): a living character that nothing has touched yet collides with its
  **body's shape, always** (the nearest few to a player); **running into it shoves it**. And, during the work:
  "the goal is to keep working until fails a resolved, like the get-up".
- The instruction of 2026-12-02 from the first round stands: off by default, inert while off, not on the Workshop
  page, in the changelog or on the GitHub page until the user decides.
- Package only: the Model Hotloader's Lua (`active.lua`, `active_model.lua`, `active_ui.lua`, the new
  `active_body.lua`, seven catalogs), the module (`delirium/native`, version 0.2.0, with a part of the engine's
  playroom cut out at build time), `tools/ci/pins.json` and `build_delirium.ps1`. No loader change.
- Report: [active-ragdoll-round2-report.md](../handover/active-ragdoll-round2-report.md).

## Context

In the first round the engine moved a body with its own physics in a world of its own: a patch of ground heights
and the things near it as moving boxes. A living NPC collided as the game's one box until it was hit, a body the
engine moved collided through its ragdoll's frozen bodies, and what a prop did to a character was a guess from a
bounding box. A body that went down stayed the engine's: 21 capsules the size of a person's on the engine's own
joints, shown through a model of another shape. And a character that was steady again was put back by swapping
the body for the NPC in one tick.

The engine's guide has two ways for a host: the engine moves the body (LEAD) or it gives torques to the host's
physics (FOLLOW), and advises against the second: a host's joints lack the armature its muscles are tuned for. Its
playroom drags a character with a capped spring on a part, and has stand-in get-up motions from the front and
from the back.

## Decision

### One system at a time, and three states

A character is, at any moment, exactly one of: **its own animation** (a living NPC), **the engine's** (a ragdoll of
its carrier shows the body the engine moves), or **the game's own ragdoll** (down). The engine still leads while it
has a body; what changed is what stands for the body in the game's physics, and who has it when it lies.

### Body shapes: the game's physics speaks through 18 colliders

A character has 18 colliders, one for each body of its carrier's ragdoll, of that body's own hull
(`active_body.lua`): never sent to a client, never found by a trace, colliding with neither the map nor each
other. Bullets, tools and the physics gun's beam meet what is seen (the NPC, or the ragdoll that shows the body);
props, vehicles, players' bodies and other characters' shapes meet the colliders.

- **While the engine has the body** they are ordinary bodies without gravity. Each tick the module says the
  velocity that takes each to where the engine's body will be (`Drive`); a tick later it compares what each has
  with what it was given, and the difference, which is what the game's physics did to it, goes to the engine's
  body as impulses (`Feel`). So a crate thrown at an arm pushes the arm by the crate's own mass and speed, and the
  arm pushes the crate back, with neither physics holding the other. Measured: with nothing in the way a collider
  ends every tick exactly where it was sent. The ragdoll that shows the body has its own collisions off meanwhile.
- **While a living NPC plays its own animation** they are physics shadows on its bones, for the nearest few to a
  player (8 within 1500 units by default), and the NPC's box is out of the physics (it still answers traces,
  blocks players and moves the NPC). What a prop loses to them adds up, and at 15 N s the engine takes the
  character with that push; a thing that hits them hard hurts the character (the game no longer says so itself
  once the box is out of the physics); a player who runs into the character at 250 units a second or faster shoves
  it. A prop that stood still lost nothing: a character that walks into a crate is its animation's affair.

The engine's world keeps only what stands still: the map, brush entities that do not move by physics, and props a
player froze. The first round's moving boxes are gone.

### Down is the game's own ragdoll

A body that has gone down and lies slow for 0.3 s is let go to Source's physics as it is, moving as the engine had
it. Its agent ends and its place among the driven bodies is free; its colliders are parked. It lies with its
model's own shape on the floor and its own joints, and the Dynamic Ragdoll Collision Joint may have it. A living
NPC stays hidden under it; hits on it are still the NPC's. The physics gun holds it as it holds any ragdoll.

### Getting up is a motion

A character that has lain slow and unheld for the get-up time is taken by the engine again as it lies and gets up
by the **engine's playroom's own stand-in get-up motion**, from its front or from its back, played on the body with
every part held on it; when it is over the body gets a fresh agent standing there, as before. The first round's
leash on the chest is what is left for a body the module has no motion for. The engine's learned get-up
(`getup.net`) brought none of 48 lying bodies of ours to its feet and is not used.

The motions are a part of the engine's playroom (`crates/delirium-room/src/getup.rs` and two recorded motions
beside it), under the engine's licence. The build cuts them out of the pinned commit as they are, with the four
methods that lay a motion onto a body, into a file the module includes; none of it is kept in this repository,
the playroom itself is not built, and the shipped notice says what was taken. The module stays GPL-3.0-only.

### The way back is a blend

Steady on its feet, the NPC is stood where the body stands, moved so that the hips of its animation are the
body's, and stays frozen and hidden while the body's picture goes from the engine's pose to the pose the NPC has
there (0.35 s by default). Only then do the two change places. A hit, a push or a pull on the way takes the body
back to the engine from where its picture is.

And a takeover begins exactly in the pose taken: what the engine's joints make of a pose they cannot hold (a
forearm turned about its own length, a wrist past its range) comes in over a third of a second instead of as a
jump at the first tick.

### The physics gun pulls

The gun does not hold a body the engine has (its bodies are placed, not simulated). Fired at a living character or
a driven body, it pulls the part the beam hit toward the beam's end with a capped spring, as the engine's playroom
does, for as long as the player fires; the wheel is the beam's length, the gun's other button ties the part where
it is, reload unties it. A pulled or tied body is never handed back.

### Only what is spawned while the switch is on

A living NPC is the engine's to take only when it was spawned while the switch was on (the user's limit for this
round). What stood in the map before stays as the game has it. A ragdoll is brought to life by its right-click
entry whenever it was spawned; one that lies gets up at once.

### Off is still off

While the switch is 0 nothing runs and nothing is loaded, as before; the colliders' entity class is made known to
the game only when the switch first goes on. Switched off, every collider is removed and every NPC's box is back in
the physics.

## Consequences

- A character the engine has can be walked through by a player: the player's body shoves its colliders, which
  moves the body, but nothing blocks the player's hull. A living NPC that plays its animation still blocks a
  player with its box, and its shadow colliders do not meet players or other NPCs (two shadows never collide in
  Source).
- Changing a collider between shadow and plain body builds its physics again (1.4 ms each): a set changes four a
  tick, the core first, so for 75 ms after a takeover a fast prop can pass a limb that is not built yet.
- Cost a tick (the PoC, 66 ticks a second): 56 µs for each living character that carries shapes; 0.8 ms for one
  body the engine has and 1.2 ms for three (the engine's steps side by side), of which the colliders are about
  0.1 ms a body.
- A body that falls or is thrown against something that stands is not hurt by it: impact damage goes by the speed
  the thing itself came at.
- The settings page gains a "Touch and pull" section and "Back to its animation over"; 21 settings in all.
- Still nothing is said of it on the Workshop page, in `CHANGELOG.md` or in the README.

## Alternatives not taken

- **The engine's FOLLOW mode** (torques on the game's own ragdoll): the engine's authors advise against it, and
  Source's ragdoll joints have no armature and a different range in every model.
- **The ragdoll's own bodies as the colliders** (the first idea in the user's report, "a hidden ragdoll with
  correct collision"): a ragdoll's bodies are tied by Source's joints, which fight a pose placed from outside, and
  a living NPC would need a second ragdoll entity that the client must not draw. Eighteen loose bodies of the same
  hulls collide the same way and are tied by nothing.
- **Keeping a downed body in the engine and fitting the capsules better:** the mismatch is in the shapes and the
  joints themselves; the model's own ragdoll has neither problem.
