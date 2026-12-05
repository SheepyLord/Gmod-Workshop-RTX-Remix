# Accepted character behavior, 2026-12-05

The user approved `codex/active-ragdoll-fixes` at `80c92232942d` and requested a merge into current main and an update of Workshop item 3829070317 with a neutral change note. The release worktree is `codex/active-ragdoll-release`. The starting main revision was `8332eef8`. Steam’s subscribed archive matched the published package `0.0.0-dev.20261205064303+a5ba69ee`, SHA-256 `8bc044d6443be452a1f872efd5bea7ae9b6ef8db9effab782607b881ca6a1df7`.

## Accepted behavior

Delirium owns standing balance, bullet staggers, get-up and level physgun steps. The grounded torso settles while free limbs writhe. The later gaze, facial pain, physgun selection and rotation, suspended fatigue, and worker lifetime changes are included. A live contact-mode switch keeps the current grip. [Decision 0342](../decisions/0342-active-ragdoll-balance-and-contact-ownership.md)

## Evidence

The accepted build returned the reference pose and joint commands on all 620 recorded ticks. In the separate PoC, both spawn routes stayed upright during six nine-second level drags and 12 stock pistol shots registered once each. Three switches from loaded Source foot contact to internal contacts cleared the pair. The optional Source mode can still produce a short spike in individual foot speed under hard pressure.

The development DLL’s SHA-256 is `b6182648f061be4b508f01976f3350fae371034053fe91482e53e4bc2a163d7e`. Its native build passed 24 tests and the focused Lua and package suite passed 79. The replay and gameplay evidence is in the feature worktree under `out/dlx/retest/checkpoint-combine/`. The integrated gate and package comparison are under `out/accepted/` in the release worktree.

The archive comparison caught CRLF conversion of the GMall server guard on a fresh Windows checkout. Its Git blob matched the subscribed archive. A path-specific LF attribute preserves that published checksum.

The integrated GMA passed the production loader and reader checks in the separate PoC. Aemeath registered seven stock pistol hits across NPC and Bring to life cases, held her footing during both nine-second physgun drags, and exited cleanly after a map disconnect. The test loaded the packaged Lua and matched the production DLL hash. The localization checker records `Effort` as the reviewed French label for the getting-up expression strength.

## Published and verified

GitHub main received the merge `bf2be97dd7d9` based on `8332eef8`. Steam confirmed version `0.0.0-dev.20261205080948+4b1302bf` for item `3829070317` with content handle `7112619606029211014`. The public change note matched the neutral preview. [Workshop change notes](https://steamcommunity.com/sharedfiles/filedetails/changelog/3829070317)

The uploaded GMA is 3,508,044,406 bytes with SHA-256 `de15211f21b8763ee415a436cd864e8029e7b7d48862589cf98f4e483fd976b4`. Its content digest `5c9d94e20c5450172037e4dd52634835609ce977076806c1af915e609398a343` matches the game-tested candidate. All 2,430 payload hashes were checked against the archive. The 18 replacements matched the accepted revision and the other 2,412 matched the preceding Workshop package byte for byte.

The final Release gate passed the repository conventions, all 63 CTest cases and the Python suites (29, 29 and 2,684 cases). The cleanup test had failed intermittently in a parallel run, passed three times in isolation and passed the full rerun. The installed local development build and its rollback are described in the feature worktree's `out/dlx/FIELD.md`.
