# test_hotloader_life.py

The two event formats must share the same size guard. A listener advertises
its supported format on the existing request channel without naming a target.

The realm checks require the shared landing file on the client. State, water and posture observations stay on the server.

The posture cases exercise the server turn, the client face mask and a controller handoff
with the actual joint solver and a generated ragdoll. They add no fixture files.

Life and feelings of Model Hotloader characters (ADR 0531, ADR 0532): runs the scenarios of
[hotloader_life_harness.lua](hotloader_life_harness.lua.md) under LuaJIT, and checks that

- the add-on sends and includes each file in the right realm, after the joints and the active ragdoll, and the render guard knows them;
- no setting is archived and each one has a row on the page;
- the page is reached from the library and the Utilities page, and every phrase is in the seven catalogs;
- a client can only ask, one way in, checked and limited;
- every word the Lua gives the natives is one they know (skipped while their source is not in the tree).

```powershell
python -E -s tools\tests\test_hotloader_life.py
```

Skipped without LuaJIT. Writes nothing.

The faint scenario exercises both temporary and staged loss of consciousness, including the pause between
reactions, recovery, fast interruptions, tools and the final return to rest.

The Use interaction test distinguishes a reversible faint from the last two stages and checks that a visit cannot extend either deadline.

The hurt_face and hurt_breath cases exercise the packed injury, visitor and release moods, the quieter late stages, stroke timing and sound cutoffs. The time limits in the long simulations include the final, widely separated twitches.
The cadence scenario compares early and late pulse strength and frequency across 64 seeds. It checks held and frozen bodies, interrupted schedules and bursts of real damage separately.
The cut_voice case covers the voice that was active during a sudden change of stage, the last exhale and displaced air under water.

The live group and legacy EEER cases require both controllers to release callbacks on handover. Every unowned actor reaches the original callback exactly once.

The trace cases verify host-only recording, an inactive default, scalar-only event records,
bounded memory, explicit saves, pose ownership and on-demand native snapshots.

Capture and Resume must update the host’s packed pose before the next tick, including on a sleeping character.

The enemy composure test retains the full-strength legacy check and compares the ordinary, half and fully guarded reactions in both local and packed mood data. The disposition must not change.

The air reserve for a passive contact still recovers over three seconds. Its late capacity eases
from 80 to 40 percent over seconds 160 to 200, removing the jump at three minutes. Keeping the
fraction spent makes a resting body's reserve independent of the number of observations.

The `resume_hidden` case hides and re-shows one NPC three times without a stand-in.
It checks the actual client-bound fields, a voice choice made while the actor is out
of sight, a different asset on return and a later hit.

The `local_deadline` case checks both group and viewer opt-outs on local bodies with
no server clock. It verifies suspension, elapsed time, new bodies during opt-out, no
late performance or additional death sound and isolation from a model change.

The `player_cues` and `player_mix` cases exercise seven quiet player reactions,
remote delivery and all four local listening choices. They also check that the
same option leaves ordinary NPCs, injury and startle responses alone.

The `clock_matrix` case applies the real carrier release predicate for a local
hide and the no-draw effect. It tests a living entity at three points in its
timeline, viewer and group switches, elapsed time, replacement and fresh actors.
The original clock must expire without a delayed replay or a permanent watcher.

The server realm check includes the physical contact helper `life_pairs.lua`.
