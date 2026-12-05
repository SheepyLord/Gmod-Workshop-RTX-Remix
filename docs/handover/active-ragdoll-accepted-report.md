# Accepted character behavior, 2026-12-05

The user approved `codex/active-ragdoll-fixes` at `80c92232942d` and requested a merge into current main and an update of Workshop item 3829070317 with a neutral change note. The release worktree is `codex/active-ragdoll-release`. The starting main revision was `8332eef8`. Steam’s subscribed archive matched the published package `0.0.0-dev.20261205064303+a5ba69ee`, SHA-256 `8bc044d6443be452a1f872efd5bea7ae9b6ef8db9effab782607b881ca6a1df7`.

## Accepted behavior

Delirium owns standing balance, bullet staggers, get-up and level physgun steps. The grounded torso settles while free limbs writhe. The later gaze, facial pain, physgun selection and rotation, suspended fatigue, and worker lifetime changes are included. A live contact-mode switch keeps the current grip. [Decision 0342](../decisions/0342-active-ragdoll-balance-and-contact-ownership.md)

## Evidence

The accepted build returned the reference pose and joint commands on all 620 recorded ticks. In the separate PoC, both spawn routes stayed upright during six nine-second level drags and 12 stock pistol shots registered once each. Three switches from loaded Source foot contact to internal contacts cleared the pair. The optional Source mode can still produce a short spike in individual foot speed under hard pressure.

The development DLL’s SHA-256 is `b6182648f061be4b508f01976f3350fae371034053fe91482e53e4bc2a163d7e`. Its native build passed 24 tests and the focused Lua and package suite passed 79. The replay and gameplay evidence is in the feature worktree under `out/dlx/retest/checkpoint-combine/`. The integrated gate and package comparison are under `out/accepted/` in the release worktree.

The archive comparison caught CRLF conversion of the GMall server guard on a fresh Windows checkout. Its Git blob matched the subscribed archive. A path-specific LF attribute preserves that published checksum.

The integrated GMA passed the production loader and reader checks in the separate PoC. Aemeath registered seven stock pistol hits across NPC and Bring to life cases, held her footing during both nine-second physgun drags, and exited cleanly after a map disconnect. The test loaded the packaged Lua and matched the production DLL hash. The localization checker records `Effort` as the reviewed French label for the getting-up expression strength.
