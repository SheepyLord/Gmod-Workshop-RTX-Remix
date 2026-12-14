# The next loader update, prepared: loader 1.1.0 (2026-12-12)

The user, 2026-12-12: "Gather and Prepare a loader update, show me what is on the list and make it to a state that
passes CI. We will switch our addon to a vanilla readable format (both the main addon and map / model enhancements),
but not deploying in this update. The loader should be ready to pick up the new version of the addon layout (while
still compatible to the old layout). When we switch to the new layout, make sure a full unpack is not required [...]
1 additional issue, when switching Steam account with different subscription, or by some reason the program needs
validate the installed RTX enhancement, it takes a very very long time (like 1 hour) when there are a lot of
enhancement installed. Also, there is a lot of pack and unpack process which write hundreds of GBs into the disk.
Please optimize this part. Don't upload to workshop or create new release. Present the final result for me to decide."

Branch `loader-update` (worktree `out/worktrees/lu`), from `main` 85fa16f1, with `main` 780d3c19 merged in on
2026-12-12 and pushed to GitHub the same day at the user's word ("Bring loader-update up to date with main, then push
and run CI"). Merged into `main` the same day at the user's word ("Merge into main, but don't create a new release
yet") as a fast-forward to `6db94f57` and published as `0.0.0-dev.20261213062537+0e9f00e1`: the RTX package with the rebuilt modules
that link `nl_core`. No tag and no release.

## The list

| Item | Where it came from | In this update |
|---|---|---|
| The main menu's diagnostics name the default branch "main" | ROADMAP's bookmarked item (1), branch `loader-diagnostics-main` | picked (`loader/proxy/ui/mainmenu.js`, its harness) |
| The bundle README's graphics cards | bookmarked item (2), the requirements report | the minimum of ADR 0335 in `dist/README-native-loader.txt` |
| A manifest up to 4 MiB and 500,000 values | bookmarked item (3), ADR 0339, branch `loader-manifest-4mib` | picked |
| Garry's Mod under Proton | bookmarked item (4), ADR 0379, branch `proton-compat` | the loader side picked (`nl::wine`, the deployer's folder listing, kernelbase's command line, the log's Wine lines, the README's Linux section); the package side (the Model Hotloader's XPRESS decoder, rebuilt modules) left for a package update |
| Packages in the vanilla layout (`data_static/native-loader-package/<id>/`) | the user's design choice of 2026-12-11, widened today to the map and model enhancements | ADR 0391, built by a subagent on `loader-layouts` and merged (below) |
| An account switch costs what changed | the user's report today | ADR 0392 (below) |
| The version | | 1.1.0, release notes in `docs/releases/v1.1.0.md` |

Looked at and not on the list: the long-path idea of the performance rounds (`GetFileAttributesW`'s failure value read
as a link) was fixed in loader 1.0.4 (ADR 0314, item 4); the processor-set idea shipped as ADR 0316.

## An account switch costs what changed (ADR 0392)

What a switch did, read from 1.0.5's deployer (RESEARCH.md, "What an account switch cost the deployer"): every file of
a withdrawn pack was read twice (once to decide, once before the move); a pack wanted again was unpacked from its
archive although the rollback copy held its files, and that copy was then read once more and deleted; an update read
every replaced file twice; and a kept file whose time had changed was read at every start, because its record kept the
old time.

The change: the deployer moves its own files by size and time under a handle that shuts out writers, takes a file the
plan wants back from the rollback copy instead of unpacking it, reads a file whose time alone changed once and records
the new time, and no longer re-reads an unchanged package's payload folder because another package changed. It still
reads every file before deleting it and keeps one the player changed. The report gives `verified_bytes` and
`unpacked_bytes` (status.json, the loader's log, `nlctl`).

Measured with `tools/qa/account_switch_bench.py`, two accounts of 4 GiB each (4,096 files), on a PCIe 5 NVMe SSD while
other builds ran: a switch went from 51-56 s, 12-16 GB read and 4.1 GB written to 2.5-2.7 s, 4.5 MB read and 7.5 MB
written (the first switch to an account that was never installed still unpacks its packs once); a start after the
files' times changed read 4.1 GB every time before, and reads it once now, then 0.24 s. The full table is in ADR 0392.

What it gives up, on purpose: an edit that keeps a file's size and its time to the 100 ns is taken for the loader's
file when the file is moved aside, replaced or taken back, as every start already takes it. Such a file goes into the
rollback copy instead of `native-loader/backup/edits`, and its bytes are kept if that copy is deleted.

## Packages in the vanilla layout (ADR 0391)

Built by an Opus subagent on the branch `loader-layouts` (`out/worktrees/lv`, three commits) from the design of
2026-12-11 ([vanilla-mount-design.md](vanilla-mount-design.md)), reviewed and merged here.

- **The loader reads both layouts, for good.** Layout 1 is `native/manifest.json`; layout 2 is a package folder
  `data_static/native-loader-package/<id>/` with `manifest.json` (byte for byte layout 1's) and `<x>.dat` for every
  `native/<x>`. The package reader presents layout 2 under layout 1's names, so the manifest checks, the content-only
  rules, planning, deployment, the journal, activation and `nlctl` are unchanged. It refuses both layouts in one
  archive, two manifests, a file under the prefix outside the package's folder or without `.dat`, two files standing
  for one name, and a folder not named after the manifest's id. Discovery's subscribed-content scan and development
  folders accept either layout.
- **The RTX package and the content packs**, as the user asked today (the design had the RTX package only).
- **No unpack at the switch.** A package version is `id@manifest_sha256` in the journal, and the manifest is the
  same in both layouts: the same manifest in the other layout is an unchanged start with nothing unpacked, and a new
  version unpacks only the files whose bytes changed. `test_layouts.cpp` proves both directions with Workshop items
  under new archive names (runtime payload files linked, root files kept). By hand: the real RTX package built in both
  layouts and switched in a scratch game folder, unchanged with nothing unpacked; a subscribed layout-2 content pack.
  Added here (ADR 0392): such a start records the new archive's place, so the menu's presentation of the package
  (ADR 0039) prepares its display archive from it instead of noting the old archive as missing.
- **The builders write layout 2 behind a switch**, layout 1 by default and byte for byte as before:
  `package_workshop.py --layout vanilla` and `package_content.py --layout vanilla`, `workshop.json`'s
  `package.layout`, `build_package.py --layout`; every name checked against Garry's Mod's whitelist, no file over
  2,000,000,000 bytes, a warning past 4 GiB. `package_report.py` and the content-pack skill's `check_pack.py` read
  both.

What the switch itself still needs, from ADR 0391:

1. This loader released and offered for a while (layout 1 carrying its signed update record and
   `loader-release.json`) before **any** item switches, content packs included: a released loader keeps its whole
   last deployment once any deployed package's archive is unreadable to it, so one content pack switched early also
   freezes the RTX package's later updates for players on 1.0.4 or 1.0.5 until they update the loader.
2. The notice in the layout-2 package (client Lua offering the new loader, its window and texts).
3. The server view (ADR 0370) hides `native/` from a server's Lua but not `data_static/native-loader-package/`, which
   Garry's Mod mounts in layout 2: to add before the switch.
4. The main checkout's `nlctl` rebuilt before any layout-2 build there (an older `nlctl` refuses layout 2; the
   builders say so).
5. The six packs over 4 GiB stay refused by vanilla Garry's Mod in any layout unless split.

## Tests and CI

- **What CI runs, here** (`tools\workflow.ps1` on `6436e528`, the code complete): conventions OK, the Release build and
  CTest 64 of 64, the Python suites (2,873 tests, 14 skipped), and the bundle
  `gmod-native-loader-1.1.0+6436e528.zip` with its symbols.
- **A `v*` tag's gate, rehearsed** (`tools\test.ps1 -Config Release -ReleaseTrust` on `74c6abbe`, the documents
  after the code): the same results with a build that trusts only the release keys.
- **The antivirus check** of `docs/releases/README.md` on the candidate (`tools\av_check.py --copy --web-url <the
  release's address> --wait 300`): the bundle, `winmm.dll` and `wsock32.dll` clean.
- **GitHub's own run** (`build.yml`, started by hand at the user's word). Run 49070911934 on `904826c7` failed in two
  tests of `main`'s that met GitHub's runner for the first time (no run since 2026-12-03): `nl_exit_observer_integration`'s
  commit-sample case wrote `memory.json` while the loader's own memory worker replaced it (`PermissionError`), and
  `test_the_packaged_delivered_update_is_a_signed_release` unpacked loader 1.0.5's DLLs in `packages/fixes/loader/`,
  Git LFS content the workflow does not check out. Both fixed in `a4eed551` (the case waits for the worker's first
  sample; the test skips where those DLLs are pointers, its fixture half a test of its own). Run 49072915753 on
  `a4eed551` passed: conventions, the Release build, CTest 64 of 64, the Python suites (2,875 tests, 78 skipped on the
  runner) and the bundle `gmod-native-loader-1.1.0+a4eed551.zip` with its symbols (the artifact expires on
  2026-12-15).
- **The layout branch's gate** on its own commits: the same, but for the four module records refreshed here.
- **In a game:** this build (`1.1.0`) in the copy of the public build with the published RTX package
  (`0.0.0-dev.20261212015059+4ae98331`, layout 1), gm_construct twice (`out/smoke/run_smoke.py`, scratch). The
  first start deployed it fresh: 3,507,594,640 bytes unpacked, 65,601 file operations, 27.1 s; the runtime was
  active and path traced, the map loaded, the game quit normally. The second start: `unchanged`, 0 operations,
  nothing unpacked, 0.3 s. Both read 92 bytes back: `rtx-remix/mods/~gmod_topbr/materials.usda`, a create-only
  file the game rewrites, compared at each start as before.
- Not tested: an account switch between two real Steam accounts in a game (the deployer's path is the one the tests
  and the bench drive by allowlist; ADR 0313's account reading is unchanged), Proton on the Linux machine with this
  build (the loader side was tested there on `proton-compat`), the x86-64 and dev branch copies.

## What waits for the user

- The loader release (a `v1.1.0` tag, GitHub's build and the antivirus checks of `docs/releases/README.md`); the
  merge into `main` is done (2026-12-12).
- Proton's package side, a package update of its own.
- For the layout switch itself, later: the in-game notice that offers the new loader, and publishing the packages in
  the vanilla layout.

## In a game before the release (2026-12-13)

The user's request of 2026-12-13 for the release, and their "ensure that the loader will adapt to the package structure
update we will make in the future": the RTX package of the release branch (with `loader-auto-update` and
`rtx-off-water` merged) built twice with one version, `0.0.0-dev.20261213090000+layouttest`, in layout 1 and in layout
2 (`build_package.py --layout vanilla`; the same manifest of 439,121 bytes in both), and started in the PoC (the x86-64
build of 2026-11-12) with the release branch's loader 1.1.0, holding the test lock. The PoC's own loader, deployment
and add-ons were moved aside first and put back after, verified by `field_snapshot.py` (`out/tmp/release_ingame.py`,
scratch; evidence `out/ingame-1.1.0-b`).

| Start | Deployment | Unpacked | Time | The game |
|---|---|---|---|---|
| Layout 1, fresh | deployed: 2,135 changes, 65,636 operations | 3,508,308,878 bytes | 47.4 s (a build ran beside it) | RTX active, gm_construct, RTX Water's native core, a normal quit |
| The same package in layout 2 | `unchanged`: 0 changes, 4 operations, 291 bytes read back | nothing | 0.17 s | the same |
| Layout 2, fresh (after an uninstall) | deployed: 2,134 changes, 65,622 operations | 3,508,240,304 bytes | 28.2 s | the same |
| `-nonativeloader` on that deployment | the loader did nothing | | | the system's `d3d9.dll`; the 19 add-on folders mounted, no line from the package's add-ons (the material editor and RTX Water print one at each RTX start), no Lua error (ADR 0395); a normal quit |

The fresh layout-2 start made one change fewer: `rtx-remix/mods/~gmod_topbr/materials.usda`, a create-only file the
uninstall keeps, was already there (its 92 bytes read back). The first attempt at these runs stopped at a mistake in
the driver after the layout-1 start; its snapshot had been checked against the field's depot manifests, which now
describe the public branch's build rather than the PoC's older x86-64 build, so its rollback reported 86 depot files
missing and 210 different, every one dated 2026-11-12 or earlier. The rerun's snapshot skipped the depot check, and its
rollback was clean.

Not run in a game: a layout-2 archive from the Workshop, which Garry's Mod mounts itself and whose deployed copy the
menu presents with its display archive (ADR 0039); that needs a Workshop item of the account in that layout.
`test_layouts.cpp` covers it with Workshop items under new archive names.

## The release (2026-12-13)

The user's request of 2026-12-13: "Merge all commits and publish a workshop update and loader release. Please ensure
the changes tested to minimize the possibility of problems and everything should passed the anti virus check."

- **The merge and the first upload.** `loader-auto-update` (ADR 0394) and `rtx-off-water` (ADRs 0395-0397) merged on the
  branch `release-1.1.0`; the Release gate passed (native 64 of 64, Python 2,901); the game checks of
  [the section above](#in-a-game-before-the-release-2026-12-13); `main` `3485f636` published as
  `0.0.0-dev.20261214011831+ea14b488` (Steam: 3,508,996,243 bytes, 2026-12-14 01:20 UTC), still delivering 1.0.5. Its
  change note's header names that commit, whose subject announces no loader.
- **The update record's history ([ADR 0398](../decisions/0398-the-loader-update-record-keeps-every-release-known.md)).**
  The releases v1.0.4 and v1.0.5 list their zip alone, so the tag's signing step would have made 1.1.0's record as the
  first one, with no known release; a loader installed from the zip has no install receipt and would not have been
  offered 1.1.0. The step now continues the record the package delivers, and `make --known` keeps 1.0.4 from its own
  record in `tools/ci/loader-releases/v1.0.4`. Commits `00c0e24d`, `a1d9ef4d`.
- **GitHub.** Run 49190926844 (`3485f636`) passed; run 49195820154 (`a1d9ef4d`) failed in "a withdrawn file the player
  changed is still left in place": the runner's clock moves in 15.6 ms steps, so the test's same-size rewrite kept the
  deployed file's time. That test and one like it now move the time on (`34df3f42`); run 49197935472 passed. The
  release-trust rehearsal (`tools\test.ps1 -Config Release -ReleaseTrust` in `out\worktrees\rt`): Python 2,901 OK,
  native 63 of 64, `nl_vr_tests`'s 100 ms latency check failing under load and passing 3 of 3 alone. A first rehearsal
  from a worktree nested in this one failed four tests on paths past 260 characters.
- **The tag.** `v1.1.0` (annotated, "Remix loader v1.1.0") on `34df3f42`, run 49199493472. The signing step logged
  "continuing the one the RTX package delivers"; the record: sequence 1797216790, `known` 1.0.4 and 1.0.5, signed by
  `project-release-update-1`. Assets: the zip (1,162,941 bytes, SHA-256 `a397a99b...`), its symbols,
  `gmod-native-loader-1.1.0-winmm.dll` (2,749,952, `42827022...`), `-wsock32.dll` (125,952, `fbbb19ba...`),
  `loader-update.json` and `.sig`; the zip's DLLs are the assets' bytes.
- **Antivirus.** Before the tag: the local candidate and GitHub's build of the candidate (run 49190926844's artifact),
  the zip and both DLLs as browser-marked copies scanned after five minutes: clean. After the release: each of the six
  published files copied with the mark of its own download address and scanned after ten minutes: clean; no Windows
  Defender detection since the checks began, and none that day involving the loader or a game folder.
- **The published files in games.** The PoC (x86-64 build of 2026-11-12, `winmm.dll` at the entry point) and a copy of
  the public branch's build 27128702, the field's (`wsock32.dll` through `LauncherMain`): loader 1.1.0 deployed the RTX
  package (3,508,308,878 bytes in 36 s and 26 s), RTX active, the render recipes verified by
  `project-release-recipes-1`, gm_construct, normal quits; both copies put back and checked. A first attempt pointed at
  a package the publisher had rebuilt and replaced in the meantime, so it deployed nothing. Then
  `gh release edit v1.1.0 --latest`.
- **The package delivers 1.1.0.** `loader_update_release.py import` with the release build's `nlctl` (the four files;
  1.0.5's DLLs removed), `companion/nativeloader/resource/loader-release.json` 1.1.0, the changelog's entry. After the
  Release gate (native 64 of 64, Python 2,903) and Windows Defender on the three native modules rebuilt this round
  (both RTX Water builds and the RTX client module, clean), `main` `39d4d100` was published as
  `0.0.0-dev.20261214032837+d1f9215e` (Steam: 3,509,044,274 bytes, 2026-12-14 03:29:46 UTC), the content digest
  (`cbcdb540...`) of the package the update tests below ran with.
- **The released 1.0.5 updated itself to 1.1.0 in a game** on both branches, from a hand-installed 1.0.5:
  [auto-loader-update-report.md](auto-loader-update-report.md#the-released-105-updating-itself-2026-12-13).
