# anatomy.lua

When an active Citizen or Combine NPC needs a physical carrier, `A.SpawnPhysics` applies its ragdoll profile during the handoff. Both NPC takeover and Bring to life use the character’s saved collision and joint settings.

The dynamic ragdoll collision joints (the realistic ragdoll joints of
[ADR 0295](../../../../../docs/decisions/0295-realistic-ragdoll-joints.md),
[ADR 0296](../../../../../docs/decisions/0296-realistic-ragdoll-settings-and-rest.md) and
[ADR 0298](../../../../../docs/decisions/0298-dynamic-ragdoll-collision-joints.md)) in the game: off by default, Model
Hotloader ragdolls only. The model and data are [anatomy_model.lua](anatomy_model.lua.md); the add-on's autorun
includes this file in both realms after `physics_editor.lua`.

- **The switch:** the server's `mmdhl_realistic_ragdoll` (0 by default, archived, replicated), shown on the library's
  Dynamic Ragdoll Collision Joint sub-tab and in the ragdoll editor's Feel tab (`physics_editor_ui.lua`; only the host
  of the game can set it). While it is 0 nothing here runs: no hook (but a client's one-off read of the value at its
  first entity), timer or net message, and no ragdoll or bone is touched. The server's change callback turns
  everything on or off and tells the clients (`mmdhl_anatomy`, one bool); a client reads the value once at its first
  entity. The console variables keep their `mmdhl_realistic_ragdoll` names, so players' saved settings carry over.
- **Settings:** `A.SETTINGS`, the server's (replicated, archived): `mmdhl_realistic_ragdoll_limpness` (percent,
  default 100 since ADR 0298, 50 before), `_stiffness` (100), `_damping` (100), `_coupling` (100), `_legs`, `_arms`,
  `_trunk` (100 each), `_sleep` (1), `_weights` (0, ADR 0298), `_limits` (0, ADR 0299) and `_physical_fingers` (0,
  ADR 0419, [hands.lua](hands.lua.md)); `A.CLIENT_SETTINGS`, each player's own: `_fingers`
  (1), `_finger_curl` (100) and `_finger_contact` (0 since ADR 0436, 1 before), and the physical fingers'
  `mmdhl_physical_fingers_quality` (2), `_range` (400), `_count` (4) and `_view` (0). `A.Options` reads the server's
  once a tick into the factors `A.Step` takes. [anatomy_ui.lua](anatomy_ui.lua.md) shows them all.
- **Experimental finger settings ([ADR 0436](../../../../../docs/decisions/0436-experimental-finger-settings-on-a-hidden-tab.md)):**
  `A.EXPERIMENTAL` names finger contact and the physical fingers' settings, which `anatomy_ui.lua` shows on a tab of
  their own; `A.ExperimentalShown()` says whether that tab shows: this player's `mmdhl_experimental_fingers` (archived,
  0) is 1, or finger contact or the host's physical fingers are on. Once per player
  (`mmdhl_realistic_ragdoll_client_defaults`, archived, 0 to `A.CLIENT_DEFAULTS_VERSION` 1), a saved setting still at
  an old default (`A.OLD_CLIENT_DEFAULTS`: finger contact's 1) moves to the new one; a value set after that stays.
- **Joint moments (server, and a client for its own client-side corpses):** `A.Eligible` takes a Model Hotloader
  ragdoll with the carrier's 18 bodies (a server's `prop_ragdoll`; a client's client-only ragdoll). `A.PlanFor` makes
  and keeps one plan per carrier and body masses (`GetMass`, `GetInertia`, `GetMassCenter`). Each tick (`Tick`,
  `MMDHL.Anatomy`) `A.Simulate` reads the bodies (`GetAngles`, `GetAngleVelocity`, local degrees/s turned to world
  radians/s, `IsMotionEnabled`; the angular velocities read so agree with each body's turn between ticks to 0.996, PoC
  run 31 of [ADR 0304](../../../../../docs/decisions/0304-passive-ragdoll-joints.md)) and watches for rest. **On the
  server the step acts inside the engine's physics step** ([ADR 0306](../../../../../docs/decisions/0306-ragdoll-joints-inside-the-physics-step.md)):
  each tracked ragdoll gets a driver, a hidden entity of `A.DRIVER_CLASS` (`mmdhl_ragdoll_joints`, registered by the
  first ragdoll taken, so the class does not exist while the switch is off; `TRANSMIT_NEVER`, not solid, no draw, not
  spawnable, no tools or physics gun, `DoNotDuplicate`, `MMDHLSceneExcluded`, deleted with its ragdoll), whose motion
  controller takes the ragdoll's 18 bodies. The engine calls its `PhysicsSimulate` for each awake body in each physics
  step; the first call of a step (a body already served marks the next) reads the bodies and runs `A.Step` with the
  plan's scale times the server's gravity in Earth's (`sv_gravity` in inches against 9.81 m/s2), and each body's call
  returns its impulse turned to its own frame over its inertia per second of the step (`A.Drive`,
  `SIM_LOCAL_ACCELERATION`: the speed change `ApplyTorqueCenter`'s impulse gives). The tick only says whether the step
  applies (`st.apply`: not while the ragdoll sleeps or rests settled). A step that fails inside the engine's call returns
  nothing for every body; the tick then drops the ragdoll with one message. A removed driver lets the ragdoll go and the
  sweep takes it again; untracking (`A.Untrack`, `active.lua`'s takeover), the switch off and a ragdoll that is no longer
  the Hotloader's remove the driver (`A.DropDriver`); drivers nothing tracks (this file loaded again by Lua's refresh)
  are removed when the joints go on. Where no driver can be made (no entity left), and on a client for
  its own corpses, `A.Simulate` runs `A.Step` itself and applies the impulses with `ApplyTorqueCenter` (world frame,
  kg m2 deg/s) before each tick. A ragdoll whose root body sleeps is skipped. New ragdolls are found at their creation
  (`OnEntityCreated`, the next tick) and by a sweep each second (`MMDHL.AnatomySweep`), which also plans a tracked
  ragdoll again when a body's mass changed in place (the Weight tool), so the impulses always use the inertias the
  bodies have (the ragdoll editor replaces the ragdoll instead). Frozen bodies are never pushed.
- **Body weights (ADR 0298):** while `_weights` is 1 (0 by default), `A.Weigh` gives a tracked ragdoll's bodies de
  Leva's segment masses (`A.Segments`: each body's share of the ragdoll's own total, which stays the same), the
  inertias of real segments times `A.WEIGHT_INERTIA` (3; at 1 the feet spun against the ankle's stop in the PoC; the
  head, hands and feet keep at least the carrier's inertia per kilogram and its damping, ADR 0301) and
  damping of their own (`A.WEIGHT_LINEAR_DAMPING` 0.1, `A.WEIGHT_ANGULAR_DAMPING` 1; the joints damp the rest). It
  starts off because in the PoC a weighed ragdoll's thighs swung apart over an edge within seconds, where the
  carrier's values kept the legs together. `A.Track` plans the ragdoll, weighs it, then plans it again with the new masses. What the bodies had is
  kept; `A.Unweigh` puts it back when the setting goes to 0 (the sweep), the switch goes off, the ragdoll stops being
  tracked or its step fails.
- **Rest:** told by how far the bodies go, since a light body resting against the world with a moment on it trembles a
  little (and the impulses before each tick, where they are used, keep the physics awake; inside the step the engine
  also puts a still ragdoll to sleep by itself, about 4 s after it stops, ADR 0306). When for `A.STILL_WINDOWS` (4) windows of `A.STILL_WINDOW` (0.5)
  seconds in a row no heavy body turns more than `A.STILL_TURN` (8) degrees, no light one (`A.LIGHT`: head, hands,
  feet) more than `A.STILL_TURN_LIGHT` (20), and the root moves less than `A.STILL_MOVE` (1.5) units (round two's
  limits again since ADR 0301: round three's 5, 15 and 1 let a ragdoll's last creep keep it awake), every body is put to
  sleep (`PhysObj:Sleep`), which keeps the pose, and nothing is applied until something wakes it. While any body is
  frozen (a ragdoll hanging from it) it takes `A.STILL_WINDOWS_HANGING` (6) windows. A ragdoll a player holds
  (`IsPlayerHolding`, the Hotloader's `MMDHLPhysgunHeld`) is not watched at all, so it needs the full count after it is
  let go; with `mmdhl_realistic_ragdoll_sleep` at 0 no ragdoll is put to sleep.
  A ragdoll that has come to rest is put to sleep only together with what it touches
  ([ADR 0416](../../../../../docs/decisions/0416-ragdolls-that-touch-are-put-to-sleep-together.md)): `A.RestTogether`
  follows its bodies' friction snapshots (`GetFrictionSnapshot`) to every tracked ragdoll it touches, directly or
  through others; when each of them has come to rest too (`st.ready`) and nothing else awake and movable touches any
  of them (the world, frozen bodies and sleeping ones do not count), all of them are put to sleep in the same tick.
  Otherwise it waits with its joints on and is checked again every `A.REST_EVERY` (6) ticks. `PhysObj:Sleep` on a
  ragdoll that another awake body touches does not hold: the engine wakes it in its next step and kicks both (also
  for plain Source ragdolls), so two stacked ragdolls put to sleep in turn kicked each other awake every 2-3 s.
- **Anatomical joint ranges ([ADR 0299](../../../../../docs/decisions/0299-anatomical-joint-ranges.md)), off by
  default:** `A.SpawnPhysics(options)`, which `server.lua`'s `mmdhl.Spawn` calls after it has read the model's saved
  default, returns the options' physics profile as it is (the same table) unless the switch and
  `mmdhl_realistic_ragdoll_limits` are both on; then, for a ragdoll (no role, or `ragdoll`; players' and NPCs' models keep
  theirs), the profile with `A.HARD_LIMITS` in every axis the player did not set (`A.WithHardLimits`). The profile is
  part of the carrier's build key, so each character is built once more with those ranges and then cached. Ragdolls
  already in the map keep their build. `physics_editor.lua` shows and saves a ragdoll's profile without them
  (`A.WithoutHardLimits`), so they stay the setting's and never become a model's saved default.
- **The report (ADR 0298):** the server's console command `mmdhl_realistic_ragdoll_report` (its host, or an admin)
  prints one line for each ragdoll the joints move: its entity index and model, the heel read from its feet (or why its
  feet were read as flat, `plan.heelWhy`) and whether its bodies carry real segments' weights. It only reads.
- **Fingers (client):** `Think` (`MMDHL.AnatomyFingers`) steps the fingers of every Model Hotloader ragdoll within
  `A.FINGER_RANGE` units (server ragdolls and client corpses alike) with `A.FingerStep` (sub-steps of at most
  `A.SUBSTEP`), from the hand, forearm and upper arm bones' matrices (wrist extension and forearm supination), under
  gravity less the hand's smoothed acceleration; within `A.CONTACT_RANGE`, when one box trace finds something solid
  within the hand's reach, it traces each segment and turns it out of what it enters (`A.ContactCorrection`). The
  angles go to the bones with `ManipulateBoneAngles` (drawn only, never networked), only when they change by more than
  `A.CHANGE` degrees. This player's finger settings switch the fingers off (every finger put back), scale their
  curl and switch contact on (off by default). Whose a hand's fingers are now, read from all its finger bones
  (`A.HandState`, [ADR 0437](../../../../../docs/decisions/0437-relaxed-fingers-survive-server-side-bone-changes.md)):
  a finger back at zero where this set it was put back by the server (Garry's Mod sends a ragdoll's whole manipulation
  table to each client whenever the server changes any bone of it: another add-on's eyes, the Eye Poser, Edit Bones),
  and every finger of that hand is set again in the same frame, a resting hand too; a finger at another angle is
  another tool's (the Finger Poser): what this set on the hand's other bones goes back to zero, so the hand shows the
  tool's pose alone (the server sends only the bones it changes once it has a table), and the hand is left alone until
  that tool puts every finger back to zero (checked every `A.POSED_CHECK`, 0.5 s). A hand whose step fails, or whose
  model lacks a finger bone, is left alone for good. Off again, every finger this posed is put back. The fingers of a
  character the Dynamic Active Ragdoll's own finger driver holds are that driver's
  ([active_hands.lua](active_hands.lua.md),
  [ADR 0307](../../../../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)):
  the loop passes them by (`mmdhl.active.Hands.Holds`), and `A.LetFingers(ent)` puts back what this file set on one
  entity and forgets it, so that it is set up afresh once it is this file's again. The same goes for a ragdoll whose
  fingers the physical fingers' natives simulate (`mmdhl.hands.Holds`, [hands.lua](hands.lua.md), ADR 0419); the
  client's sweep and the switch ask `mmdhl.hands.Refresh()` whether those run.
- **Bodies the Dynamic Active Ragdoll drives ([ADR 0303](../../../../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)):** one system at a time per body.
  `A.Eligible` refuses a ragdoll marked `MMDHLActive`, and `A.Untrack(ent)` lets go of one the joints had at the tick
  it is taken ([active.lua](active.lua.md)); let go by the engine, it is a ragdoll the joints find again.
