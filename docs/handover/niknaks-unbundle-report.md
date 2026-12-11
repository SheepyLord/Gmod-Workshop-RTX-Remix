# NikNaks out of the RTX package

The user's request of 2026-12-11, relayed from a side chat: "remove NikNak code from our addon's package. If user
subscribed to NikNak, the addon should still work by calling NikNak methods, if not subscribed, the addon should also
still work by falling back to binary module functions." They amended it the same day: "If user have NikNak subscribed,
it is fine. If not, we have to follow the rule that we can not ship any derivation of NikNak in our workshop addon.
Please research about a reconciliation on this since we want to follow the license." Their answers to the questions
that followed: players without NikNaks, on a server without it and in a test setup must still have a fully working
Remix; the bundled copy leaves the package now; the fixes get their own map interface; NikNaks is already listed under
the RTX item's Required Items.

Branch `niknaks-unbundle` from `main` `3c7dfe05`, worktree `out/worktrees/i11`. Two stages: stage one (this report's
first part, [ADR 0389](../decisions/0389-the-rtx-package-carries-no-niknaks.md)) takes NikNaks out of the package;
stage two gives the fixes their own map interface, so nothing shaped after NikNaks ships (ADR 0390, to come).

## What the licence allows

NikNaks' `LICENSE` is BSD-3-Clause with a fourth clause: redistribution in the Steam Workshop, with or without
modification, needs the author's specific prior written permission. Its README asks add-ons that need it to list the
official item, 2861839844, under Required Items, and its loader's header says it may not be re-uploaded. The RTX item
had carried NikNaks 0.73 since it started, inherited from the fixes fork, where NikNaks is a submodule.

ADR 0388's fallback copies no NikNaks code: in runs of 8 tokens, 73 of its 4,280 also occur in NikNaks 0.73's Lua and
none of 16 do; the longest shared run is 14 tokens of a contents test. But it stands in for NikNaks by name (the global
`NikNaks`, NikNaks' method and field names, 0.73's answers on purpose), which a strict reading of "derivation" counts.
Hence stage two. The numbers and the method are in [RESEARCH.md](../RESEARCH.md) ("NikNaks' licence, the Workshop's
NikNaks and how much of it the fallback shares").

## Stage one: what changed

- `packages/fixes`: the 42 files of `garrysmod/garrysmod/addons/niknaks` and their index entries are gone.
- `tools/package_fixes.py`: `RETIRED_ADDONS` names `niknaks`, so a later import of the fixes fork cannot bring it back
  (`tests/test_package_fixes.py`: the fixture's generic add-on is now `maplib`, and a `NikNaks` add-on in the source is
  left out).
- `remixlua/niknaks_fallback.lua`: the table it installs as `NikNaks` has `VERSION` and `Version` 0. NikNaks' loader
  (0.73 and 0.98 alike) compares `NikNaks.VERSION > version` when a `NikNaks` global exists; without the field a real
  NikNaks loaded later stopped there with a Lua error.
- The render guard's list of the package's own Lua (`companion/.../_nativeloader_guard.lua`) drops NikNaks' 39 files.
- Docs: the main-menu note's comment and README, the fixes part's README, the packager's and the tests' READMEs.

## Stage one: the sessions

A copy of the public build (`GarrysMod_Main`), gm_construct, one start each, the shared lock held; driver
`out/nnr/run_stage1.py` (scratch), evidence `out/nnr/sess1`.

| Start | Package | NikNaks | What the console and the game showed |
|---|---|---|---|
| 00 | published `0.0.0-dev.20261211212330+f9ceb15b` | the package's 0.73 | `[NN] NikNaks 0.73 loaded.`; the loader deployed `garrysmod/addons/niknaks` |
| 01 | this branch | none | the loader deleted the whole `addons/niknaks` folder; `[gmRTX-cl] Reading the map with the RTX fixes' own reader: NikNaks did not load (... Module not found!)`; the probe answered with 0 errors |
| 02 | this branch | the Workshop item's 0.98 as a local add-on | `[NN] NikNaks 0.98 loaded.`; the fixes used it; the probe answered for both with 0 errors |
| 03 | this branch | 0.98, the reader forced (`rtx_niknaks_fallback 1`) | a later `require("niknaks")` let 0.98 take over: `before_fallback=true require_ok=true version=0.98 fallback_after=nil` |

No Lua error in any of the four consoles. On gm_construct NikNaks 0.98 and the reader differ in 180 places: 162 are
fields only 0.98 returns (displacement vertices' lightmap coordinates, colour and user data, more displacement info),
which the fixes did not read, except the displacement renderer, which passed NikNaks' lightmap coordinates on as a
second texture coordinate (stage two drops them: Remix does not use them, and the reader never gave them); 14 are `GetTextures`, which in 0.98 still leaves out the map's first material name; one is
a displacement's `minTess` (0.98 reads it as 16 bits); one of the 26 traces meets another face. The leaf and
displacement pairs, 12 of 1,916 apart against 0.73, are equal against 0.98.

Not tested in stage one: Workshop maps and maps in VPKs, multiplayer (a server that blocks client Lua, a listen
server), the x86-64 build in a game. They are stage two's tests, since stage two replaces the reader's Lua.
