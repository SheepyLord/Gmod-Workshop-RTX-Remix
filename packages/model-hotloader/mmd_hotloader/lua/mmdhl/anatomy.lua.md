# anatomy.lua

The realistic ragdoll joints in the game ([ADR 0295](../../../../../docs/decisions/0295-realistic-ragdoll-joints.md)):
experimental, off by default, Model Hotloader ragdolls only. The model and data are [anatomy_model.lua](anatomy_model.lua.md);
the add-on's autorun includes this file in both realms after `physics_editor.lua`.

- **The switch:** the server's `mmdhl_realistic_ragdoll` (0 by default, archived, replicated), shown in the ragdoll
  editor's Feel tab (`physics_editor_ui.lua`; only the host of the game can set it). While it is 0 nothing here runs:
  no hook (but a client's one-off read of the value at its first entity), timer or net message, and no ragdoll or bone
  is touched. The server's change callback turns everything on
  or off and tells the clients (`mmdhl_anatomy`, one bool); a client reads the value once at its first entity.
- **Settings ([ADR 0296](../../../../../docs/decisions/0296-realistic-ragdoll-settings-and-rest.md)):** `A.SETTINGS`, the server's (replicated, archived): `mmdhl_realistic_ragdoll_limpness` (percent, default 50), `_stiffness` (100), `_damping` (100), `_coupling` (100), `_legs`, `_arms`, `_trunk` (100 each) and `_sleep` (1); `A.CLIENT_SETTINGS`, each player's own: `_fingers` (1), `_finger_curl` (100) and `_finger_contact` (1). `A.Options` reads the server's once a tick into the factors `A.Step` takes. [anatomy_ui.lua](anatomy_ui.lua.md) shows them all.
- **Joint moments (server, and a client for its own client-side corpses):** `A.Eligible` takes a Model Hotloader
  ragdoll with the carrier's 18 bodies (a server's `prop_ragdoll`; a client's client-only ragdoll). `A.PlanFor` makes
  and keeps one plan per carrier and body masses (`GetMass`, `GetInertia`, `GetMassCenter`). Each tick (`Tick`,
  `MMDHL.Anatomy`) `A.Simulate` reads the bodies (`GetAngles`, `GetAngleVelocity`, local degrees/s turned to world
  radians/s, `IsMotionEnabled`), runs `A.Step` with the plan's scale times the server's gravity in Earth's
  (`sv_gravity` in inches against 9.81 m/s2) and applies the impulses with `ApplyTorqueCenter` (world frame,
  kg m2 deg/s). A ragdoll whose root body sleeps is skipped. Rest is told by how far the bodies go, since the impulses
  keep the physics awake and a light body resting against the world with a moment on it trembles a little: when for
  `A.STILL_WINDOWS` windows of `A.STILL_WINDOW` seconds in a row no heavy body turns more than `A.STILL_TURN` degrees,
  no light one (`A.LIGHT`: head, hands, feet) more than `A.STILL_TURN_LIGHT`, and the root moves less than
  `A.STILL_MOVE` units, every body is put to sleep (`PhysObj:Sleep`), which keeps the pose, and
  nothing is applied until something wakes it; a ragdoll a player holds (`IsPlayerHolding`, the Hotloader's
  `MMDHLPhysgunHeld`) is not watched at all, so it needs two still windows after it is let go; with
  `mmdhl_realistic_ragdoll_sleep` at 0 no ragdoll is put to sleep. Frozen bodies are never pushed. New ragdolls are found at their creation (`OnEntityCreated`, the next tick) and by a sweep each second
  (`MMDHL.AnatomySweep`), which also plans a tracked ragdoll again when a body's mass changed in place (the Weight
  tool), so the impulses always use the inertias the bodies have (the ragdoll editor replaces the ragdoll instead).
- **Fingers (client):** `Think` (`MMDHL.AnatomyFingers`) steps the fingers of every Model Hotloader ragdoll within
  `A.FINGER_RANGE` units (server ragdolls and client corpses alike) with `A.FingerStep` (sub-steps of at most
  `A.SUBSTEP`), from the hand, forearm and upper arm bones' matrices (wrist extension and forearm supination), under
  gravity less the hand's smoothed acceleration; within `A.CONTACT_RANGE`, when one box trace finds something solid
  within the hand's reach, it traces each segment and turns it out of what it enters (`A.ContactCorrection`). The
  angles go to the bones with `ManipulateBoneAngles` (drawn only, never networked), only when they change by more than
  `A.CHANGE` degrees. This player's finger settings switch the fingers off (every finger put back), scale their
  curl and switch contact off. A hand any of whose finger bones something else posed (the Finger Poser) is left alone, and so is
  a hand whose bones change under it. Off again, every finger this posed is put back.
