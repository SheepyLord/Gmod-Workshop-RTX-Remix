# hotloader_finger_reaction.lua

Exercises Life events through both client hand controllers on a stationary synthetic ragdoll. Its finger
joints follow the normal spring simulation. The game provides no input or output. All controls, events and
poses are in memory.

Run from the repository root, replacing the scenario as needed.

    python tools/lib/hidden_desktop.py --require -- luajit tools/tests/hotloader_finger_reaction.lua impact packages/model-hotloader/mmd_hotloader/lua/mmdhl

Scenarios cover a hit and a burst at different frame rates (impact), timing and release (gestures), tool
and solver ownership (ownership), a driven body with a weapon (active), restoration after waking (revive),
and collisions and pickups on a client-only corpse (local_corpse).

Prints measured angles and elapsed times for the first two scenarios and a PASS line for every success.
Exits zero on success. A failed assertion or unavailable input exits nonzero.
