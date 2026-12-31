# 0764. Test balance in the support frame

31 December 2026 UTC · Proposed · Dynamic Active Ragdoll

## Decision

Use the measured motion of a common support for the hosted balance step. Keep
the existing joint limits, step and fall tasks, and front and back get-up clips.
Leave learned corrections out of this change.

On a translating surface the two soles can be almost still in world space
while the floor slides under them. Applying a common velocity correction
after `Lead` made this hard to diagnose. In a development trial at 0.3 m/s
the measured slip fell from 1.67 to 0.15 m, but the two feet together spent
only 1.34 of 6 possible seconds near the floor. The pelvis still lagged the
floor by 0.64 m. The next balance step was reacting to that correction.

The host now checks both feet, the velocity relative to the last accepted
frame and the available friction. A grip preempts transport. The host can
brake to an explicit zero. Losing the support ends transport with the actor
still moving. The solver sees the previous accepted velocity subtracted on
entry and the new velocity restored on exit. A predictor would have to
preserve those same constraints. The remaining failures at an edge provide
no reliable labels for a reachable step. The earlier 48 learned get-up
trials in the [module guide](../../delirium/native/README.md#getting-up)
tested a different task.

The distinction between a moving centre of mass and a stationary one follows
[Hof, Gazendam and Sinke](https://pubmed.ncbi.nlm.nih.gov/15519333/).
A push can require another step to recover, as shown by
[Pratt and colleagues](https://www.ambarish.com/paper/Pratt_Goswami_Humanoids2006.pdf).
The tests retain hard pushes and loss of support. A controller that freezes
a body to keep it upright would lose those reactions.

## When the floor disappears

The pinned solver retains terrain contacts while a foot stays close to its
old contact points, even after the host replaces the mesh. A still actor
remained within 5 mm of its starting height 1.8 seconds after the floor
dropped 1.25 m. The host first verifies that **both** feet lost their support.
After a successful terrain update it can ask the engine to discard only the
two feet's cached terrain contacts. Ordinary resampling leaves them in place.

The `release-terrain` and `release-terrain-sdk` edits in
[the build pin](../../tools/ci/pins.json) add a method on the ragdoll and a
Rust helper in the SDK. Collision stays enabled and velocities, joints,
poses and self-contact pairs stay intact. On the same drop with a terrain refresh
after 80 ms and a fall task after 160 ms, the hips descended 1.2 m in
0.58–0.59 s instead of 1.00–1.05 s. Clearing on every 0.3 s refresh also
disturbed ordinary steps. This is why the extra argument to `World` is
optional and specific to measured loss.

## Replaying the comparison

[The fixture](../../delirium/native/tests/character_control.rs) shares the
[18-body host](../../delirium/native/tests/hosted/game.rs) with the existing
bridge regressions. The ordinary test checks reversal, braking, actual loss
of the floor and a spinning airborne release. The longer test prints one row
per run. Run from the checkout with the native build environment and staged
crate from [the build script](../../tools/ci/build_delirium.ps1.md).

```powershell
python tools/lib/hidden_desktop.py --require -- cargo test --release --locked --manifest-path out/ci/work-delirium/native/Cargo.toml --test character_control -- --ignored --nocapture
```

The development carrier was excluded. Three other generated rigs with
different proportions and masses, 15 and 20 ms ticks, and two new sequences
with different seeds, speeds, directions and friction give 216 pairs across
18 scenes. The run order alternates. Both sides use the same solver and
collisions. Only the candidate submits a support frame and retires lost
contacts. Each episode counts at most one fall.

The primary test was to halve median slip speed on a moving, braking or
reversing deck while retaining at least 90% of the original stance time and
adding no falls. Slip uses the velocity of the point on the foot sphere
relative to the surface, including rotation. Stance requires a gap under
2 cm and normal speed under 0.38 m/s. This is a proximity measurement.
It cannot measure contact pressure.

| 36 paired deck trials | Original | With support frame |
| --- | ---: | ---: |
| Median slip speed, m/s | 0.334 | 0.0079 |
| 95th percentile slip speed, m/s | 0.723 | 0.0123 |
| Combined stance time, foot-seconds | 216 | 216 |
| Median final horizontal pelvis error, m | 0.693 | 0.007 |
| Falls | 0 | 0 |
| Median of trial mean bridge times, ms per tick | 0.280 | 0.236 |

All 144 trials on stationary geometry matched their controls. Both versions
fell in 35 of 216 trials, including 11 of 12 at the partially supported edge,
all 12 hard pushes and all 12 removed floors. On the moving deck, peak grip
error rose from 45 to 51 mm. In the separate 24 one-step airborne releases,
seeding the correction limit from observed motion reduced the largest
spin change from 42.52 to 6.29 rad/s or less, and the widest joint gap from
127 to 3.81 mm.

Timing covers the hosted bridge through the motor commands. A moving frame
adds two velocity samples per actor and no model or inference dependency.
These measurements exclude Source, Lua tracing, networking and rendering.
The generated host cannot establish how the motion looks in the game.
