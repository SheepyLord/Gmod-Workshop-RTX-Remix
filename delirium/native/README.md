# delirium/native

`gmsv_nldelirium_win64.dll`: the Garry's Mod server module that runs Delirium Physics for the Model Hotloader's
Dynamic Active Ragdoll ([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)). A Rust
crate, `nldelirium`, linked with the engine's own crates (`delirium`, `delirium-data`, `delirium-sdk`) at the commit
[`tools/ci/pins.json`](../../tools/ci/pins.json) names.

`require('nldelirium')` on the game's server gives the global table `nldelirium`. Its functions take and give
Source's units (inches, degrees, QAngles) and return `false, text` for a problem instead of raising a Lua error. The
caller is the Model Hotloader's `mmdhl/active.lua`, and only while its switch is on: nothing loads the module
otherwise.

## Files

| File | What |
|---|---|
| `Cargo.toml`, `Cargo.lock` | The crate. The engine is a path dependency at `../upstream`, which exists only in the build script's work folder: `cargo` run here as it is stops. The lock started from the engine's own, so its crates stay at the versions the engine was made with; `rayon`, which the engine uses itself, is named for the module's own thread pool |
| `src/lib.rs` | The module's entry points (`gmod13_open`, `gmod13_close`) and the 44 functions of the `nldelirium` table: unit conversion, argument checks, and the catch that turns a fault inside the engine (a Rust panic) into `false, text` |
| `src/bridge.rs` | The engine's side: a body fitted to a carrier skeleton (`Engine::create_body`, with `seat` and the ankles' `drop`), actors (`spawn`, `renew`, `step`, `pose`, `state`), their world (a patch of ground heights, moving boxes), the engine's reactions (a shot, a blow, a blast, fire, going limp, a leash) and the pool several bodies are stepped on |
| `src/lua.rs` | The part of Lua's C API the module uses, taken from the game's `lua_shared.dll` when the module opens; only calls that cannot raise a Lua error |
| `src/math.rs` | Vectors and quaternions as arrays, and Source's angles |
| `tests/body.rs` | The bridge against the real engine with no game: a made-up carrier skeleton comes back in the pose it was taken over in, is not pulled about in its first steps, has its soles where asked, stands, is shot and falls, lands on a patch of ground, is shoved by a moving box; a small character runs on its own clock; a hit in the tick of a takeover, far from the world's origin, pushes as the same hit a second later; five bodies are stepped side by side |
| `notice/nldelirium-NOTICE.txt` | The notice shipped beside the module: its licence, that it is a modified build, what was changed and where the source is |

## How the body is fitted and shown

A carrier is an 18-body ValveBiped skeleton; the engine's body has 21 parts (hips, two legs of three, four spine
parts, neck, head, two arms of four). `active_model.lua` says which bone is which part. Every physical bone turns
with a part. The spine's and the neck's other bones are on parts too, so that a takeover places every part where
the bones are; but the pose handed back turns only the 18 physical bones and keeps the others rigid on their
parent, as Source's ragdoll holds them, so no body is ever asked to leave its joint.

The engine moves the body with its own physics (its LEAD mode), as its guide tells hosts to: a game's own joints
lack the armature its muscles are tuned for. Its step is a sixtieth of a second of its own clock; a body that runs
at another size (legs outside 0.9 to 1.1 of a person's) has a faster or slower clock, and `Engine::step` runs whole
engine steps and hands back the pose between the last two by the time left over, whatever the game's tick is.

### The fit

The engine's fit turns its hips by the line from the middle of the hip joints to its first spine joint, and its
chest by the line from the middle of the collarbones to the lower joint of its neck; and it hangs the legs from the
hips' place. A ValveBiped carrier has those points elsewhere (its Pelvis bone 8 cm over its hip joints and ahead of
them, its first spine bones on the Pelvis, its neck bone straight over its collarbones). Fitted to the bones as
they are, the first carriers measured got hips pitched 42 degrees into their limits and legs hung 6.6 cm too high:
every takeover began with the engine pulling the hips 4 cm and the lower spine 20 degrees, and the body stood
ankle-deep in the floor. `Engine::seat` therefore puts those three joints where the engine's own body has them,
from the carrier's hip joints and collarbones at the carrier's own width; none of them is a joint the carrier's
ragdoll bends at. The spine joints no bone gives lie on the line up to the chest.

`BodyOptions::drop` fits the ankles lower or higher than the foot bones: the engine's foot is a bare one, and a
model in shoes stands at another height over its sole. `create_body` says where the fitted body's soles are
(`low`), and the Lua tries again until they are the model's (`active_model.lua`, `M.NextDrop`).

The pose a body is fitted in is the pose its muscles hold when nothing else asks. The Lua therefore hands the
skeleton over with its arms hanging (`M.StandSkeleton`), not in the model's A or T pose.

### A takeover

An agent is made where its body is, placed, runs two steps on its own (`WARM_STEPS`), is placed again and runs one
more (`AFTER_STEPS`). The engine carries what it knew of an agent's place over its next two steps: with agents made
at the world's origin, a shot in the tick of a takeover threw a character at 8 to 49 m/s, more the farther from
the origin it stood; and a push in the step right after a placing arrives at a quarter to a half of its strength.
After the warm-up a hit in the tick of the takeover pushes as the same hit a second later (the crate's test).

`Engine::renew` gives an actor a fresh agent in its world, in a pose given or in the one it has: the engine's
balance does not hold a body it has already lost, so a character helped back up gets one standing where it hangs.

### Several bodies

Each actor has a world of its own, so bodies do not meet, and a step can run them side by side: with two or more
due, `Engine::step` hands each to a thread of a small pool of the engine's own `rayon` (half the computer's
threads, at most six; none on a computer with fewer than four). The module pins itself in the process when the
pool is made, since the game unloads a module with its Lua state and a parked thread must not wake in code that is
gone. Measured with four bodies in the game: 0.78 ms a tick for the steps side by side, 2.3 ms one after another.

## Build and test

```powershell
tools\ci\build_delirium.ps1 -Test                                   # fetches the engine at its pin; needs Rust
tools\ci\build_delirium.ps1 -Source <a clone at the pin> -RustRoot <folder with rustup\ and cargo\> -Test
```

[`tools/ci/build_delirium.ps1`](../../tools/ci/build_delirium.ps1.md) lays the crate out beside the engine's source,
makes the one change to the engine (its C entry points unwind instead of aborting, so a fault ends one body and
not the game), builds with the pinned toolchain and the C runtime linked in, runs the tests, and checks the module
exports `gmod13_open` and `gmod13_close`, needs no redistributable and holds no folder of the machine that built it.

## Licence

This folder's source is MIT, like the repository. Delirium Physics is GPL-3.0-only, so the **built module is
conveyed under GPL-3.0-only** (see [../README.md](../README.md)).
