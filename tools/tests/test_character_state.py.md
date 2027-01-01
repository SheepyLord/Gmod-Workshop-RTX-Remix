# Character state checks

The callback cases run the Life request and Active property receiver.
They compare an unchanged request, an initial refusal and permissions
revoked while the game resolves pending damage.

The landing and grip cases also load the [impact scenes](character_impact.lua.md)
in memory for their simulated contacts and damage callbacks. They check
immediate and delayed charges, head decisions, replaced grips, a nested
snapshot and the server's angular contact filter. The cue case counts the
accepted hit on the wire and verifies its episode and cancellation of a
superseded gesture.

Nested listener requests are checked against the saved injury and original
hit episode. The report case counts the server reaction, witness notification
and transmitted landing independently, then starts a second flight.

The controller health cases compare current and copied bodies across
controller release, host setting changes, explicit revival, disabled
Life and a retained beam. The tests check health and both Life damage
counters separately.

The damage test supplies a distinct wrapper for each of the three game callbacks.
Only a matching, accepted offer can cause a head response.

The carrier release test runs 300 simulation ticks for each state. The wire cases
check the size and ownership of an event with and without a negotiated episode number.
The floor test starts a turn from rest and checks for spurious landings.

Run `tools/check.ps1 --jobs 1 --only test_character_state`. Python runs LuaJIT on
the production modules using the simulated Life and Active games. It inserts
the [state scenes](character_state_life.lua.md) and [carrier scenes](character_state_active.lua.md)
before their ordinary dispatch calls in memory. No local game assets or network
access are used. The tests print a fixed-seed count and unittest reports.
A missing LuaJIT skips the suite. A failing scenario returns a nonzero exit.
The active carrier cases include a held pivot in both drive modes and a
supported return to animation after the native controller has closed.
Damage regressions cover reused hit-group data, the minimum on each accepted
head hit, and transfer of control before a queued injury has been processed.
Two plain-body cases check physical pickup and handoff, and expiry of a
release when the joint controller never supplies its physics step.
Parked, refused, retired and saved-health cases run in the Active harness.
The same suite checks that a spent grip cannot undo a fatal hit and that
unsent actions retire on rebinding for old and new clients alike.
The injury boundary case disables either layer or copies the character
between accepted engine damage and the pending reaction callback.
There are no fixture files to restore.
