# active_burden.lua

The server's active controller uses [Life's pressure sample](life_burden.lua.md) for both
a hosted body and one lying in Source while no solver slot is available.
The module adds no timer, file, network message or constraint.

| Call | Effect |
|---|---|
| `Burden.Load(st, now, recheck)` | Read the current load on a living body, excluding its own NPC and weapon. Set `recheck` for the physical handoff from a retained NPC carrier. |
| `Burden.Press(st, now, dt, load, share)` | Use simulation time and remaining health to adjust a free hand or heel. Targets start near the actual limb and stay with the normal balanced solver. |
| `Burden.Pinned(st, k)` | Read the restriction on a limb, numbered 1 to 4. |
| `Burden.Over(st)` | Discard pressure targets and mark the start of settling. Ordinary recovery still checks room. |
| `Burden.Contact(st, data, index, world, other, theirs)` | Pass an actual body contact to the shared [pair controller](life_pairs.lua.md). |
| `Burden.Paired(st)`, `Burden.Brace(st, now, o, joints, k, dt)` | Check for an authorized arm and supply the target only in place of an idle hand. |
| `Burden.Tick(now)`, `Burden.Together(st)` | Check reach on the existing tick and release any claim on handoff. |

Effort falls with fatigue and successive attempts. A fixed contact allows one attempt,
an immobilizing load two, other loads up to three. A powerless limb yields. A nearby hostile
character can still fire a retained weapon when its hand is free to aim.
`mmdhl.active.Shove(player, direction, strength, off)` scales nearby hostile shoves using
`mmdhl_active_ragdoll_push`. Zero disables the shove. A player standing on a ragdoll or a legacy
request naming a ragdoll in `off` is refused. Loads never request a shove, change an owner,
suspend collisions or schedule an ejection event.

[Decision 0754](../../../../../docs/decisions/0754-loads-and-brief-support.md)
and [the active harness](../../../../../tools/tests/hotloader_active_harness.lua.md).
