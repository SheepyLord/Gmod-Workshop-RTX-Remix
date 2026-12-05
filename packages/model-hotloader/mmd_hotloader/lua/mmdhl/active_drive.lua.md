# active_drive.lua

`mmdhl_active_ragdoll_leg_self_collision` selects Delirium’s internal leg contacts (`2`, default), Source pairs (`1`), or Off (`0`). A live change preserves the held bone and its pose. The drive waits for intersecting hulls to clear before enabling Source pairs and refreshes colliders after transferring a touching pair back to Delirium. A level upper-body grip allows the native step to rise, then limits excess common upward velocity. A suspended or frozen character keeps neck support as its limbs tire.

The driven body of the Dynamic Active Ragdoll
([ADR 0310](../../../../../docs/decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md)):
experimental, off by default. The server's alone: [active.lua](active.lua.md) includes it past its client part and
calls it, and nothing here runs by itself (no hook of its own, no timer). It is never sent to a client.

Until the fourth round the ragdoll that shows a body the engine moves was placed where the engine had it, with its
motion and its collisions off. Only the engine's own world stopped it (a patch of sampled ground, boxes on the
walls), and what that world did not have, the body went through. With `mmdhl_active_ragdoll_drive` at 1 (the
default; 0 places the body as before) the ragdoll is a simulated one, the game's own, and this file is the loop
between it and the engine:

- **`D.Begin(st)`**: the game's physics has the body from here on. The module's `Host` puts the actor in the
  engine's FOLLOW mode; each of the 18 bodies gets its motion and collisions on, the game's gravity and damping off
  (the engine's are in what the bodies are told to do), the weight of the engine's parts that ride with it
  (`N.Masses`), and the self-contact flag for its collision owner. What it changed is kept in `st.keep`. The ragdoll gets a
  `PhysicsCollide` callback (`D.Collide`) and a custom collision check, which
  [active_body.lua](active_body.lua.md)'s `ShouldCollide` answers.
- **`D.End(st)`**: everything is put back (weight, gravity, damping, the flag, the callback) and the actor leaves
  FOLLOW mode. The body moves on as it moves.
- **`D.Before(st, now)`**, before the engine's step: `D.Read` takes the 18 bodies as the game's physics left them
  (place, angles, velocity, spin: 216 numbers) and the module's `Sync` hands them to the engine. What `Sync` returns
  is kept for reports: `st.gameFelt` (the changes of momentum the game's physics made against what was asked, N s),
  `st.gameWhich` (the body that got the most) and `st.gameFar` (how far the game kept a body from where it was
  sent: the hips from their place, any other body from its joint; for a body taken to a pose, from its place in the
  pose). `active.lua` reads `st.gameFar` to tell a get-up that something blocks.
- **`D.After(st, dt, target)`**, after it: the module's `Lead` says what each body is to do in the game's next
  step, and each gets that velocity and spin (`SetVelocityInstantaneous`, `SetAngleVelocityInstantaneous`). Never a
  place: a body the game's physics stopped stays where it stopped, and the next `Sync` takes it from there. A body a
  tool froze is left frozen, and the engine takes it as held. `target` is a pose to take the bodies to instead of
  the engine's own (a get-up's clip, a blend), at the slower `D.TRACK_V` and `D.TRACK_W`.
- **`D.Sync(st, on)`**: whether the engine takes its parts from the game's bodies each tick (`true`), only looks
  (`false`: it holds every part on a motion of its own, a get-up's clip), or takes them from a time on.
- **The physics gun's hold**: with `st.drag` set by `active.lua` (`body`: which of the 18, `at`: the held point in
  that body's frame, `to`: where the gun has it), that body is given, after the engine's word, the velocity that
  takes the held point to the gun's (`D.HOLD_RATE` of the way a second, at most `D.HOLD_MOST`, or `st.drag.most`
  when `active.lua` asks for a slower pace; along the ground only when `st.drag.free` is set, up and down keeping
  the engine's word) and `D.HOLD_SPIN` of its spin. The game's joints carry the rest of the
  body along, as they carry any ragdoll's. `D.Held(st, on)` tells the engine: held, a character hangs as one that is
  carried, its trunk firm and its limbs loose (the engine's `carried` without its own spring); let go, it finds its
  feet if it stands and breaks its fall if it does not. A character that is on its feet is held by the same hold,
  at a pace it has a chance at, and is told nothing: it keeps its balance
  ([active.lua](active.lua.md)'s `gunHold`, `gunCarry`, `gunMode`).
- **`D.Grip(st, body)`, `D.Ungrip(st)`**: while the physics gun has a body, it weighs `D.GRIP_SHARE` of the
  character (the engine's parts' weights), or its own weight when that is more, and what it weighed is kept in
  `st.grip`; one body at a time, and `D.End` lets go of it with the rest. A hand of a third of a kilogram was 1.2 m
  from the beam's end it was carried by; at a fifth of the body every body was within 0.11 m (the module's trials).
- **`D.Collide(st, data)`**: what one of the bodies met (not the ragdoll itself) goes into `D.touches`, at most
  `D.MOST_TOUCHES` a tick, with the other thing, its weight, how fast the body itself came and where; `active.lua`'s
  `met` takes and empties the list each tick (a prop that hits hard hurts, a long fall hurts).

## What is exchanged

The engine keeps of a body where its hips are and how they move, and how every part is turned and spins: it joins
its parts again from the hips at each step. So that is what `Sync` takes from the game (the hips' velocity and each
body's spin as the game's physics changed them, a body's turn where the game did not turn it as asked), and `Lead`
asks the same of the game's bodies through the game's own joints: a spin for every body, a velocity for the hips, and
for each limb the velocity its joint in the game has. What is asked is then always a motion the game's ragdoll can
make, and its physics adds what only it knows: the map as it is, props, players, vehicles, a joint's range, the
physics gun. The module's `bridge.rs` says why (`sync`, `lead`): the first version of this loop also sent every limb
to a place of its own and took every limb's own change of velocity, and a body that lay on the game's floor never
came to rest.

## Constants

| Name | Value | What |
|---|---|---|
| `D.MOST_V`, `D.MOST_W` | 1200 in/s, 2400 deg/s | The fastest the hips are sent and a body is turned |
| `D.CLOSE_V` | 30 in/s | The fastest a joint the game has let come apart is drawn together and the hips are put right |
| `D.SETTLE_W` | 360 deg/s | The fastest a body is turned to where the engine put its pose right (an elbow onto its hinge), over the motion it had |
| `D.TRACK_V`, `D.TRACK_W` | 260 in/s, 520 deg/s | The same for a pose that is not the engine's own physics |
| `D.GATE_V`, `D.GATE_W` | 0.05 in/s, 0.5 deg/s | The least change by the game's physics the engine is told of |
| `D.SAME_PLACE`, `D.SAME_TURN` | 0.02 in, 0.1 deg | How near where it was sent a body is where it was sent |
| `D.HOLD_RATE`, `D.HOLD_MOST`, `D.HOLD_SPIN` | 14 /s, 1200 in/s, 0.5 | The physics gun's hold |
| `D.GRIP_SHARE` | 0.2 | What the body the gun holds weighs, of the character |

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md)
(scenarios `driven`, `lasting`, `proposals`); the loop itself, against a made-up game with joints, by the module's
`tests/hosted.rs` ([delirium/native](../../../../../delirium/native/README.md)).
