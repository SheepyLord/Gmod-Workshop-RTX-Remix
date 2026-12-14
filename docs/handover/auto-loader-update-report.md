# Loader updates install by default (2026-12-12)

The user, 2026-12-12, after the loader update (loader 1.1.0) was merged into `main`: "Merge into main, but don't create a
new release yet. In the addon side, by default, the loader update should install automatically (not requiring user to
click install update), still we give user to not to install update. The loader update notice should also give a short
changelog about what is new, the writing must be understandable and short." Told that released loaders (1.0.4, 1.0.5)
install only from their own window after a click on Install, they chose "Automatic for everyone now": the package's own
module gives the consent released loaders honour, so also 1.0.x updates without a click.
[ADR 0394](../decisions/0394-loader-updates-install-by-default.md).

Branch `loader-auto-update` (worktree `out/worktrees/lau`), from `main` `ddb109b7`. Package only: no loader change.
Merged into `main` on 2026-12-13 with the branch `rtx-off-water` (below, "In a game before the release").

## How it works

- **The consent is the loader's own.** What the loader's window records on Install is files: the two DLLs and the signed
  record staged under `native-loader/updates/stage/<digest>/`, a copy of the running loader as the helper, and the
  journal in phase `pending`; the helper the consent starts waits for the game to close, checks everything again with
  the loader's own keys and swaps, and a start that finds the `pending` journal starts that helper itself. The code that
  writes them, `loader/proxy/update.cpp`, did not change from v1.0.4 to `main`. `loader/client/update_consent.cpp`
  compiles that file with `NL_UPDATE_CONSENT_ONLY`, which leaves out its start-up, helper and window parts, into the
  library `nl_client_update` that only the RTX client module and its tests link. The guards change nothing in the
  loader's own build: the `.text`, `.pdata` and `.rsrc` sections of `winmm.dll` and `wsock32.dll` built with them are
  byte-identical with those built without; `.rdata` and `.data` differ only in the PDB's path and GUID, time stamps and
  the anonymous-namespace names MSVC derives from the build folder.
- **Who takes part.** The module acts for a start whose own `status.json` is this process's, active, with the
  `self-update` capability, from a loader in `kKnownLoaders` (1.0.4, 1.0.5, 1.1.0), whose DLL is loaded from `bin/win64`
  and offers its review export, and only for the version the start found delivered by the RTX package (`loader_update`,
  source `package`). The review runs again before the consent and refuses a different version (M8). A digest of the
  update code in `test_loader_update_notice.py` fails when that code changes, until someone checks the list again.
- **The notice.** `companion/nativeloader/lua/nativeloader/menu/loader_update.lua`, run by the module in the menu realm
  with the module's private API (`loader_update_state`, `_install`, `_withdraw`, `_choices`, `_choose`), starts the
  consent at the main menu and shows a box in the right-hand column: the version, what is new (at most four short lines
  per release, `WHATS_NEW`), the status, **Don't install** (withdraws a waiting approval and declines the version), and
  the tick **Install loader updates automatically** (on by default; off, the box offers Install, Not now, Skip this
  version). The loader's own reminder stays away for that start. The choices live in
  `native-loader/update-choices.json`, written only by the module.
- **Today.** The package delivers loader 1.0.5. A whole 1.0.4 does not need it (ADR 0324's notice sets the reminder's
  cookie, which the new notice honours), a 1.0.4 without its `wsock32.dll` cannot update itself (the loader's review
  needs both DLLs, so its start offers nothing), and 1.0.5 is current: nobody's loader changes until the package delivers
  1.1.0.

## What's new lines

- 1.0.5: "wsock32.dll only hands the start to winmm.dll now, so Windows Defender no longer mistakes it for a threat."
- 1.1.0: account switches and full checks in seconds instead of up to an hour, without rewriting gigabytes; ready for the
  package's coming format without unpacking everything again; Linux with Proton; larger content packs.

All in the companion's six languages (fr, ja, ko, ru, zh-CN, zh-TW), with the loader interface's own words for "loader",
"Review update" and "Check for a loader update".

## Tests

- `loader_update.py` (the loader's update harness, test builds of the loader): new cases `pkg-auto` (the module's
  consent code approves the update the RTX package delivers in a synthetic game; the log line, the helper's swap after
  the exit, the trial, the commit) and `pkg-auto-withdraw` (approved, then withdrawn from a later start: cancelled,
  nothing replaced). Both pass on the x86-64 route (`nl_proxy_host`) and the main route (`gmod_win64.exe` with the
  launcher), beside the existing `pkg` case. The probe is `loader/proxy/tests/auto_update_probe.cpp`.
- `test_update_consent.cpp` (5 cases): the choices file, who takes part, no offer but a withdrawable approval, the
  known loaders.
- `test_loader_update_notice.py` (14 tests): the notice in a LuaJIT harness (ten scenarios, the screenshot preview
  `nativeloader_loader_update_preview` among them), every text translated, What's new kept short, the update code's
  digest.
- The Release gate on `5f4c20d6`: conventions OK, the Python suites 2,888 tests OK (15 skipped). CTest ran while
  something else loaded the machine (999 s against about 120 s): eight integration tests failed or timed out (the exit
  observer's "quiet observer did not exit" within 12 s among them); alone they all passed at their usual times, and the
  whole suite passed right after, 64 of 64 in 179 s.
- The loader's own build compared section by section with and without the guards (above).
- Not tested in a game. The shared test lock was held by another session the whole afternoon, then the user's own game
  ran; a run with signed releases needs loader 1.0.4's `wsock32.dll`, which Windows Defender quarantines. The check
  for a quiet machine: a test copy with this branch's package, `nativeloader_loader_update_status` (the module's API
  reached and the decision, "the RTX package delivers no newer loader" with loader 1.1.0) and
  `nativeloader_loader_update_preview` for a menu screenshot. The run with real releases is
  1.0.5 to 1.1.0, in a test copy, before the package delivers 1.1.0.

## What waits

- The user's review of the behaviour, and the 1.1.0 release, which the user starts.
- Before the package delivers 1.1.0: write its What's new lines if they change, and run the update from 1.0.5 in a test
  copy with the signed record (the box, the consent, the swap after the exit, the trial).
- After a loader release that changes the update code: check `kKnownLoaders` and record the new digest.

## In a game before the release (2026-12-13)

The user's request of 2026-12-13: "Merge all commits and publish a workshop update and loader release. Please ensure the
changes tested to minimize the possibility of problems and everything should passed the anti virus check." Before the
push, the merged package (`0.0.0-dev.20261213090000+layouttest`, both branches; its record still names loader 1.0.5) ran
in the PoC (the x86-64 build of 2026-11-12) with this branch's loader 1.1.0 and the account's Workshop mounted
(`out/tmp/release_ingame.py`, scratch; evidence `out/ingame-1.1.0-b`):

- `nativeloader_loader_update_status` at the main menu: no box, "the RTX package delivers no newer loader", loader
  1.1.0, nothing offered, automatic on: a loader newer than the record is not offered the older one.
- `nativeloader_loader_update_preview 1.1.0 approved`, then `hideconsole`: the box says "It will be installed when you
  close Garry's Mod.", lists the four What's new lines and has OK, Don't install and the tick for automatic installs;
  `... offered`: "A new loader is ready to install.", Install, Not now, Skip this version and the tick.
- gm_construct loaded, no Lua error, a normal quit, the field's settings written back; the same in the three layout
  runs of [loader-update-report.md](loader-update-report.md#in-a-game-before-the-release-2026-12-13).
- The automatic install itself, from the released 1.0.5 to 1.1.0, ran after the release on both branches (below).

## The released 1.0.5 updating itself (2026-12-13)

After loader 1.1.0's release, with the package of the commit that delivers it
(`0.0.0-dev.20261214040000+deliver110`, built here) and released 1.0.5's two files put in by hand (no install receipt),
in a copy of the public branch's build 27128702 (`wsock32.dll` through `LauncherMain`) and in the PoC (x86-64,
`winmm.dll` at the entry point), three starts each (`out/tmp/release_files_ingame.py`, scratch):

1. Loader 1.0.5 found 1.1.0 delivered (`loader_update` 1.1.0, source `package`); at the main menu the RTX client module
   approved it ("Automatic loader updates approved the two verified DLLs for installation after exit (ADR 0394)"), the
   helper waited, and after the normal quit it swapped both DLLs ("the swap held the game lock for 282 ms", 188 ms on
   x86-64); the box at the main menu: "It will be installed when you close Garry's Mod.", the four What's new lines,
   OK, Don't install and the tick; the loader's own reminder stayed away.
2. Loader 1.1.0 "completed its startup trial"; the package unchanged, RTX active, gm_construct, a normal quit.
3. Loader 1.1.0 again, the same.

Both copies were put back and checked (the public copy against its depot manifests).
