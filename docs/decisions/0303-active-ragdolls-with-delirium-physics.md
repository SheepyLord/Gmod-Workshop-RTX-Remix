# 0303: Active ragdolls with Delirium Physics: a second ragdoll sub-menu, experimental and off by default

- Status: Accepted 2026-12-02 for an experiment round. The user's request of 2026-12-01: "We built a realistic
  ragdoll system for hotloader models already, in the physics submenu of the model hot loader. Let's make another
  sub-menu for this: here, let's implement this open-license repo's method:
  https://github.com/ronokopl/delirium-physics-no-game [...] make it works with the living NPC and the ragdoll in
  gmod. Also needs to be compatible to existing bundled addons. [...] We are still in the experiment round, don't
  update the read-me yet. Still ship it to the workshop after you test it so I perform the in-game test."
- Amended by: [ADR 0578](0578-the-dynamic-active-ragdoll-is-on-by-default.md): on by default and announced
  (2026-12-24).
- The user's choices (asked on 2026-12-01): the engine as a part of the main Workshop item; a living NPC handed to
  it on every hit; an NPC's body plays out its dying fall and returns to Source's physics, a spawned ragdoll stays
  limp until Bring to life is picked from its right-click menu; one system at a time per body (while the engine
  drives a body the Dynamic Ragdoll Collision Joint leaves it alone).
- The user's instruction of 2026-12-02: not on the Workshop page, in the changelog or on the GitHub page until a
  few rounds of tuning are done and they decide whether to keep it; off by default; while off it must not
  interfere with or break anything.
- Package only: a new part `delirium-physics` (the server module `gmsv_nldelirium_win64.dll`, GPL-3.0-only), the
  Model Hotloader's Lua (`active_model.lua`, `active.lua`, `active_ui.lua`, and small changes in `anatomy.lua`,
  `actors.lua`, `instances.lua`, `ui.lua`), one call in the Advanced MMD Animation Player. No loader change.
- Report: [active-ragdoll-report.md](../handover/active-ragdoll-report.md).

## Context

The Dynamic Ragdoll Collision Joint ([ADR 0295](0295-realistic-ragdoll-joints.md) to
[ADR 0301](0301-a-ragdoll-joint-pulls-only-its-own-bodies.md)) gives a limp ragdoll a body's passive joints. The
user asked for the other half as a second sub-menu: bodies that use muscles, by the method of Delirium Physics.

**The engine.** [Delirium Physics](https://github.com/ronokopl/delirium-physics-no-game), the "no game" fork,
version 0.7.0, a Rust workspace. A character is 21 rigid parts and 20 joints with a motor on each; behaviours
(balance, stagger, catch a fall, the reaction to a shot) set the motors sixty times a second. It has a C interface
(`nm_*`) and two ways to live in a host: it moves the body with its own physics and the host's picture follows
(LEAD), or it gives torques to the host's physics (FOLLOW). Its guide tells hosts to use LEAD: a game's own joints
lack the armature its muscles are tuned for, and Source's ragdoll joints have none.

**Its licence and where it comes from.** GPL-3.0-only, with one additional permission (linking with Unreal Engine,
free of charge), which is not used here. Its authors describe it as a reverse-engineered port of a commercial
engine. The fork named reads no game file: it runs on its own stand-in numbers and character. This was put to the
user before anything was built, with the alternative of a separate item; they chose the main item.

**What the game gives.** A Model Hotloader carrier is an 18-body ValveBiped ragdoll with a rig file (bones, bind
pose, each body's hull). A living NPC has no physical bodies at all, only an animated skeleton.

## Decision

### The engine is a part of its own, under its own licence

`gmsv_nldelirium_win64.dll` is built from the engine's source at a pinned commit (`tools/ci/pins.json`, `delirium`)
with this repository's Rust crate `delirium/native` linked in front of it
([`tools/ci/build_delirium.ps1`](../../tools/ci/build_delirium.ps1.md)). None of the engine's source is in this
repository. The module is a work based on the engine and is conveyed under **GPL-3.0-only**; the crate's own source
is MIT. It ships in a part of its own, `delirium-physics`, with the licence text and a notice (that it is a modified
build, what was changed, where the source is) in `garrysmod/lua/bin` beside it. The rest of the package is a mere
aggregate with it: the Hotloader's Lua calls the module's functions through the game's Lua and holds none of its
code. The package workflow builds it in a job of its own; for development it is built here and stored, with a
record of what it was built from that the tests check.

One change is made to the engine's source at build time: its C entry points unwind instead of aborting the process.
The module catches a fault inside the engine at every entry and in every body's step, so a fault ends one body and
not the game. The module never raises a Lua error; it answers `false` and a text.

### Off is off

One switch, the server's `mmdhl_active_ragdoll`, 0 by default. While it is 0: no hook (but a client's one-off read
of the value), no timer, no net message, the module is not loaded, no ragdoll, NPC or bone is touched. The module
is server-side only and used on the game's own server (single player, or the host of a listen server). A test
checks all of it.

### The engine leads, the ragdoll follows

A driven body's 18 physical bodies have their motion switched off and are placed where the engine has them each
tick. Source's joints and the Dynamic Ragdoll Collision Joint therefore do not act on it: one system at a time per
body. Let go, the bodies get the engine's velocities and Source's physics has them again.

Each driven body has a world of its own in the engine: a 25 by 25 patch of ground heights traced round it (the map
and brush entities that do not move by physics) and the props, players, NPCs and vehicles near it as moving boxes.
Bodies do not meet each other in this round.

### The body is fitted to the carrier, not to its bones as they lie

Three things in a ValveBiped carrier are not where the engine's fit expects them, and each cost something visible
before it was found (the report has the measurements):

- **The seat.** The fit turns the hips by the line from the hip joints to the first spine joint and hangs the legs
  from the hips' place; a carrier's Pelvis bone lies 8 cm over its hip joints with the first spine bones on it. The
  module places the hips, the first spine joint and the neck's lower joint as the engine's own body has them, from
  the carrier's hip joints and collarbones. None of the three is a joint the carrier's ragdoll bends at.
- **The soles.** The engine's foot is a bare one. The model's sole is read from its foot bodies' hulls, and the
  fit's ankles are lowered or raised until the engine's soles are the model's.
- **The neutral pose.** The pose a body is fitted in is the pose its muscles hold. The carrier's skeleton is handed
  over with its arms hanging, not in the model's A or T pose.

### A takeover is clean in the tick it happens

An agent is made where the body is, runs three steps on its own inside the module and is placed again in between,
so that a hit in the tick of the takeover, which is every NPC's case, pushes as hard as the same hit a second
later. Without it a shot at the takeover threw a character across the map.

### Living NPCs: a body stands in

A hit on a living Model Hotloader citizen or Combine soldier (every hit by default, as the user chose; a setting
makes it only the killing hit, or none) creates a ragdoll of its carrier in its pose, which gets the character's
look and its drawn model as a corpse does. The NPC waits where the body is: not solid, frozen, hidden. Its health
stays its own: a hit on the body is passed on to it. Steady on its feet again, the NPC is put back where the body
stands and gets its drawn model back. Killed, the body is its corpse: it plays out the fall, goes limp, and is
Source's ragdoll again when it lies still. Down and alive, it is helped up.

### Ragdolls: brought to life on request

A spawned ragdoll stays as it is until Bring to life is picked from its right-click menu, as the user chose. It
then stands, balances and reacts until it is put down or killed.

### Getting up needs help

Half-Life 2's characters have no get-up animation, and the engine's own get-ups are animations or a trained
network that this fork does not carry. A character that lies and lives is drawn up by a leash on its chest; up, it
gets a fresh agent standing where it hangs, and the picture is faded from the hanging pose to the standing one.
The fresh agent is what makes it stay up: the engine's balance does not hold a body it has already lost.

### Several bodies are stepped side by side

With two or more bodies due a step, the module runs each on a thread of a small pool. At most six bodies are
driven at once by default; a hit past that leaves the NPC to its animation.

### The bundled add-ons

- **Dynamic Ragdoll Collision Joint:** leaves a driven body alone and lets go of one it had; takes it again when
  the engine lets go.
- **Advanced MMD Animation Player:** a dancing NPC is not taken. Before a dance starts on an NPC that waits for its
  body, the player has the NPC put back (`mmdhl.active.HandBack`), which is its one change.
- **The Hotloader's drawn models, hair and clothing:** the drawn model's world moves from the NPC to the body and
  back, as it moves to a corpse, so hair and clothing carry on.
- **Procedural Bodygroup Destruction, and whoever listens for an NPC's body:** `CreateEntityRagdoll` is run with
  the body when its NPC dies.
- **The physics gun** holds a driven body by a leash and cannot freeze it; **hands** (the use key, VR's) do not
  pick one up.

## Consequences

- Nothing is said of it on the Workshop page, in `CHANGELOG.md` or in the README, and the commit that carries it
  names no feature, until the user decides. The settings page exists and says "Experimental".
- The package grows by the module (4.0 MB, 1.3 MB compressed) and gains a GPL-3.0-only part.
- A release needs Rust on the build machine; the package workflow installs the pinned toolchain.
- Known limits of this round, each in the report: bodies do not meet each other; an NPC's weapon is hidden while
  its body stands in; a get-up is a pull by the chest; only citizens and Combine soldiers are taken; nothing
  happens on a dedicated server or for a client of someone else's game; what an add-on does to the stand-in body's
  look is gone when the NPC is put back.
- If the user decides against it: remove the part, the three Lua files and their includes, the sub-tab and the
  catalog keys, the call in the Animation Player and the workflow job. Nothing else depends on it.
