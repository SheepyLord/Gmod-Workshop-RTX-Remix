# The Dynamic Active Ragdoll: report (2026-12-02)

[ADR 0303](../decisions/0303-active-ragdolls-with-delirium-physics.md). The user's request of 2026-12-01: a second
ragdoll sub-menu for the Model Hotloader that runs the method of
[Delirium Physics](https://github.com/ronokopl/delirium-physics-no-game) on living NPCs and on ragdolls, compatible
with the bundled add-ons, shipped for their in-game test, with nothing said of it on the Workshop page, in the
changelog or in the README until they decide whether to keep it.

**Where it stands:** built, tested outside the game and in the PoC install, off by default. With its switch off
nothing of it runs and the engine's module is not loaded. On `main` as `012ea7c1`; on the Workshop item as
`0.0.0-dev.20261202095721+d1244e63`, the same content (digest `8b340156`) as the package of PoC run 9. Its change note is the
version line alone.

**How to switch it on:** spawn menu, Model Hotloader library, Physics & Performance, the third sub-tab (Dynamic
Active Ragdoll), "Use active ragdolls (experimental)"; or the console, `mmdhl_active_ragdoll 1`. Single player, or
the host of a listen server. Then shoot a Model Hotloader citizen or Combine soldier, or hold C, right-click a
Model Hotloader ragdoll and pick Bring to life.

## What was built

| Piece | Where |
|---|---|
| The engine's module, `gmsv_nldelirium_win64.dll` (GPL-3.0-only): Delirium Physics at a pinned commit with a Rust crate of this repository in front of it; 44 functions for Lua | [`delirium/native`](../../delirium/native/README.md), built by [`tools/ci/build_delirium.ps1`](../../tools/ci/build_delirium.ps1.md), stored in [`packages/delirium-physics`](../../packages/delirium-physics/README.md) with the licence and a notice |
| The Lua: the arithmetic, the game side, the settings page | `packages/model-hotloader/mmd_hotloader/lua/mmdhl/`: [`active_model.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_model.lua.md), [`active.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active.lua.md), [`active_ui.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_ui.lua.md); the sub-tab in `ui.lua`; 47 texts in seven languages |
| What the other add-ons needed | `anatomy.lua` (a driven body is left alone), `actors.lua` (the corpse's look for the stand-in body), `instances.lua` (a drawn model that comes back), one call in the Advanced MMD Animation Player's `sv_commands.lua` |
| Tests | [`tools/tests/test_hotloader_active.py`](../../tools/tests/test_hotloader_active.py.md) with [`hotloader_active_harness.lua`](../../tools/tests/hotloader_active_harness.lua.md) (twelve scenarios); the crate's own tests against the real engine |
| The package workflow | a `delirium` job in `.github/workflows/package.yml`, its cache key, its pin |

## What the engine needed from a carrier

All of these were found by measuring, in the game and with the real carriers' rigs outside it. The carrier measured
is the library's bundled character (62 inches tall, in shoes with heels), as a ragdoll carrier and as an NPC
carrier; the engine fitted it at scale 1.00 and 47.1 kg.

### A shot at the takeover threw the character across the map

In PoC runs 3 and 4 a living NPC hit once left at 8 to 49 m/s (315 to 1926 units a second), upward and backward,
whatever the hit's size; a ragdoll brought to life earlier and hit the same way did not. The speed came in one
engine step. Outside the game it only happened away from the world's origin: 46.9 m/s for a body 28 m from it,
77.6 m/s at 75 m. The engine carries what it knew of an agent's place over its next two steps, the agent was made
at the origin and then placed, and a shot's reaction read the way from there as the body's own motion.

Now an agent is made where its body is, runs two steps on its own inside the module, is placed again and runs one
more. A shot in the tick of the takeover then moves the body at 0.40 m/s, a 17.8 N s push on 47.1 kg being
0.38 m/s; without the last step a push right after a placing arrived at 0.08 to 0.21 m/s. In run 5 the same hit
gave 40 units a second at most and the NPC was handed back steady.

### Every takeover began with a pull, and the body stood ankle-deep

In the engine's first real step after a takeover the hips moved 4 cm and the lower spine turned 20 degrees, from
the bind pose and with nothing acting on the body; standing, the engine held the hips pitched 42 degrees off the
model's; and the engine's soles were 6.6 cm over the model's, so a standing character sank that far.

The cause was one: the engine's fit turns its hips by the line from the middle of the hip joints to its first spine
joint and hangs the legs from the hips' place. In a carrier the Pelvis bone lies 8.2 cm over the hip joints and
3.1 cm ahead of them, and the first two spine bones lie on it. Fitted to those places the hips sat 42 degrees
into their limits and the legs hung high. The module now seats the hips, the first spine joint and the neck's
lower joint as the engine's own body has them, from the carrier's hip joints and collarbones (`Engine::seat`).
After it: no pull in the first steps (0 mm, 0.0 degrees for the hips, the spine and the legs), the hips at
95.7 cm standing against the model's 97.8, and soles 2.0 cm under the model's instead of 6.6 over.

The rest of the soles is the foot: the engine's is a bare one. The model's sole is read from its foot bodies'
hulls (the ragdoll carrier's lies at 0.12 units of its space, the NPC carrier's at 2.52: an NPC carrier's bind pose
is raised), and the fit's ankles are moved until the engine's soles are there: 1.5 cm higher for this character,
found in three tries. In the game a standing body's ankles are 3.6 units over the ground, the model's own being
4.1.

### Arms out like a scarecrow, and a stood-up body that fell again

A ragdoll brought to life kept its arms out as in the model's A pose, and a character stood back up with its arms
down was pulled off its feet within a second, three times in a row in run 5. The pose a body is fitted in is the
pose its muscles hold. The carrier's skeleton is now handed over with its arms hanging: taken in the A pose, the
arms come down (hands 16 cm from the body's middle line after four seconds outside the game, about three seconds
in the game), and the stood-up body stays up.

### A body that has fallen does not balance again

A lying body drawn up to standing height and told to balance stayed up in 3 of 24 trials outside the game (twelve
falls of each carrier, shoved from six sides at two strengths), whichever way it was drawn up: by a leash on the
chest with the balance started early or late, or by the engine's own muscle get-up, whose helper spring sags to
63 % of standing height. The engine's balance does not hold a body it has already lost; its own playroom makes a
fresh agent after its learned get-up. With a fresh agent in the hanging pose 12 to 18 of 24 stayed up; with one
standing where the body hangs, 22 or 23 of 24. That is what is built (the module's `Renew`), with the picture
faded over a quarter second. In run 6 a ragdoll brought to life lying was helped up in 0.8 s and then stood for
the seven seconds watched; in run 5 a citizen shot down to a quarter of its health got up and was handed back.

In run 8 a stood-up ragdoll fell again at once and stood at its second try. Over 24 falls of each carrier outside
the game, 45 of 48 stayed up; with the fresh agent held by the chest where it stands for its first 0.4 s, 48 of
48. The hold is built in, and the fresh agent stands on the highest ground under its hips and its two feet. In
run 9 the ragdoll stood at its first try.

### An NPC that stayed unseen after a short takeover

In run 5 a citizen handed back 0.9 s after it was taken was there, solid and armed, and not drawn. The drawn
model moves from an entity to the one that names it as its former actor. After a hand-back the NPC named the body
and the body still named the NPC, so the model went to and fro until the body was removed, and whichever had it
last decided. The body now stops naming the NPC and is hidden at the hand-back, and an entity that gets a drawn
model back is no longer marked as one that gave it away (`instances.lua`). In run 6 the NPC was seen again after
each of two takeovers.

### A removed body kept its place

In run 6 the fifth and sixth of six ragdolls were refused: two driven bodies removed earlier still counted
towards the most at once. Fixed, with a test that fails without it.

## Measured

**Cost a tick** (run 6, four bodies standing, 66 ticks a second, this machine): 1.13 ms with the steps side by
side on the module's six threads (0.78 ms for the steps, 0.21 ms placing 72 bodies, 0.12 ms for ground and boxes,
0.02 ms reading states), 2.74 ms with the steps one after another (2.30 ms for the steps: 0.58 ms a body). A mean
of 1.11 ms over 200 ticks, the worst tick 7.3 ms (a ground patch sampled: 625 traces). With six bodies (run 7):
1.34 ms side by side (0.82 ms for the steps), 3.97 ms one after another, a mean of 1.30 ms, the worst tick 9.3 ms.
Outside the game five made-up bodies took 0.46 ms side by side against 1.01 ms.

Placing with `SetPos` and `SetAngles` alone costs 0.05 ms a body; switching each body's motion on and off round
it, as first written, 0.99 ms. The clients follow either way.

**Off:** no server hook named `MMDHL.Active`, the module not loaded (every run's first lines). **On:** twelve
hooks. **A map change** with four bodies driven (run 6; six in runs 7 and 8): each let go at the old map's end, the engine closed; in
the new map the switch was still on, the engine open again, and a ragdoll brought to life stood (12,250 units
below the world's origin); switched off there, everything was let go and the hooks gone.

**No Lua error** in any run's console part; no fault caught by the module.

## PoC runs

All in `GarrysMod_PoC` on gm_construct at 1920x1080 with the package's add-ons, the module copied in and the
changed Lua as a temporary override add-on, both removed again after each run (runs 7 to 9: the package itself). Evidence (console part, screenshots)
is under `out/dlr/evidence/run01` to `run09` of the worktree that made them.

| Run | What it showed |
|---|---|
| 1 | Off: inert. On: a ragdoll brought to life stands; a citizen is taken and handed back, the drawn model with it both ways; a killed NPC's body flew 1,800 units (the dead NPC's own hull was a moving box inside its body: fixed); "put down" did not make a body limp (the engine's behaviours must stop first: fixed) |
| 2 | Placing costs (above); the leash get-up falls again |
| 3 | A hit NPC is thrown at 22 to 49 m/s |
| 4 | The throw happens only when the hit lands in the tick of the takeover; the get-up loops |
| 5 | After the warm-up, the seat and the soles: no throw, feet on the ground, a citizen knocked down gets up and is handed back, a killed one leaves a corpse; an NPC unseen after a short takeover; a stood-up ragdoll falls again; arms out |
| 6 | After the arms-hanging fit and the hand-back's order: the NPC seen after two takeovers, arms down, the stood-up ragdoll stays up, four bodies' cost, the map change; the count of driven bodies leaked |
| 7 | The package as built (`tools/build_package.py` in the worktree, the loader deploying the module from it, no override): off inert with the module installed and not loaded; an NPC taken and handed back twice; a ragdoll brought to life standing, and lying (helped up, on its feet); six bodies at once, 1.34 ms a tick side by side against 3.97 ms; the map change. A body helped up beside a kerb was stood at the ground height of where it had lain, 5 inches into the higher side, and the engine threw it 9 inches up before it landed on its feet |
| 8 | The package built again after run 7's fix (a character helped up stands on the ground under where it hangs): the same cases pass; six bodies 1.35 ms a tick side by side against 4.04 ms; the ragdoll helped up fell again at once and stood at its second try, 4.5 s later |
| 9 | The package built again with the steadying hold, the content that was pushed: the same cases pass; the ragdoll helped up was on its feet 1.2 s after the get-up began, with no jump, and stood for the 6.5 s watched; six bodies 1.37 ms a tick side by side against 3.64 ms, a mean of 1.34 ms, the worst tick 10.0 ms; no Lua error |

After run 6 the count was fixed, hands were kept off driven bodies and a body set moving again is switched off
again; those three are covered by the harness, not by a run of their own. At an NPC's takeover the engine's pose is
up to 60 degrees off the bodies at the forearms (runs 5 to 7): the game's animation turns a forearm about its own
length, the engine's elbow is a hinge, and the forearm is turned back in the first step. It is not seen on a
sleeve; it was left as it is.

## What was not tested, and what this round does not do

- **In the game, not tested:** the physics gun's hold and the gravity gun's punt on a driven body (the harness
  covers the hooks; no player input was simulated); a dance started on a waiting NPC and a hit on a dancing NPC
  (the harness covers both; no dance was built in the PoC); Combine soldiers (the same code path as citizens);
  blasts, blows, fire and shocks on NPCs after run 1's blast; more than six bodies at once; multiplayer with a
  second client; VR.
- **Carriers:** one character in two carriers, and two more rigs read for their soles. The fit reads every
  carrier the same way, but other proportions were not run.
- **Bodies do not meet each other.** Each has a world of its own; two driven bodies pass through one another.
- **An NPC's weapon is hidden** while its body stands in, and back in its hands at the hand-back.
- **The get-up is a pull by the chest** and a fade into a standing pose. It is a stand-in for an animation the
  game does not have.
- **Only citizens and Combine soldiers** are taken; other NPC classes keep their animation.
- **What changes the stand-in body's look** while it stands in (a piece detached by the Mesh Separator, a
  bodygroup an add-on removes on a hit) is gone when the NPC is put back: the body is removed.
- **Blood Overhaul's ragdoll impacts** come from Source's collisions, which a driven body does not have; they are
  back when it is let go.
- **Dedicated servers and other players' games:** the module is deployed to the player's own game. On a server
  without it the switch does nothing and the page says so.
- **The arms take about three seconds to come down** after Bring to life on a ragdoll in its A pose.

## For the next round: choices that are the user's

1. **The name.** The page and its right-click entries say "Dynamic Active Ragdoll", beside "Dynamic Ragdoll
   Collision Joint".
2. **How a character gets up.** Now: drawn up by the chest in under a second, then standing. Others: a living NPC
   simply stands where it lay (its own animation takes over at once); or it stays down until it is hit again.
3. **Which hits.** Every hit by default, as chosen. Light hits make an NPC stagger for about a second, during
   which it does not shoot back.
4. **The most bodies at once** (6), **the knock-down health** (35 %) and **the get-up time** (2 s).
5. **Whether the engine's extra reactions** (arms windmilling, curling up, looking at the hit, bracing against
   walls) should be offered as settings; they exist as bits of `mmdhl_active_ragdoll_reactions` and are off.

## Sources

- Delirium Physics, the "no game" fork, version 0.7.0, commit `7d291653a478a7730caa2648997ac5417813a2cc`:
  its `docs/modding.md` (hosts, LEAD and FOLLOW, the rig functions), `docs/how-it-works.md` (behaviours, hits, the
  get-up modes) and `docs/no-game.md` (what the fork runs on); its C interface `crates/delirium-sdk/src/lib.rs`
  and `rig.rs`; its fit `crates/delirium/src/ragdoll.rs` (`fit_capped`).
- Rust 1.100.1; the engine's own crate versions (the crate's lock file).
