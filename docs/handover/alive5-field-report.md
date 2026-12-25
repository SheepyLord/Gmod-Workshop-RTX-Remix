# Alive 5 field report

25 December 2026 · Codex · `codex/alive5-field`, integrated on GitHub `main` as a single snapshot

This delivery follows the [Alive 4 handoff](alive-report.md). The player found the breathing too strong, the
shoulder pose unconvincing on imported meshes and some expressions distorted. They asked for a usable Face
Poser snapshot, lifeless spawns, a smoother loss of consciousness, varied reactions and finger movement.
After the field deployment they authorized merging into GitHub main and preparing the tested archive
for a later Workshop update. They then approved [publication](#publication-status) after the menu and
welcome picture changes.

## Changes

- [Visible expressions](../decisions/0586-live-face-snapshots.md) come from `LifePose` in version 5 of the
  Hotloader client. Right-click, the extra controls, named copy and presets read the same unexpanded weights.
  The host accepts a single reply scoped to the current tool, entity, rig and generation. Replaying predicted
  clicks no longer restores stale sliders. The tool restores a small or zero original scale on Resume. A new
  body inherits the underlying face so the temporary expression does not persist through an NPC handoff.
- [Breathing and arm range](../decisions/0587-arms-and-breath.md) changed in `native/life.cpp`,
  `anatomy_model.lua` and the active and passive pose solvers. The arm follows a damped limit relative to
  the chest. The automatic target stops at 110 degrees from hanging. External pulls can exceed that.
- [Fainting, help and passive reactions](../decisions/0588-faint-and-settle.md) coordinate the server state,
  the current owner of each hand, and the native face and breath. The controller uses the current pose for
  the release. Pressing Use at close range can prompt eye contact or help a temporarily fainted character.
  A pickup updates cleanup time without starting an impact reaction. A body held by a player or under active
  Face Poser control stays available. A lifeless spawn records its resolved choice in its save modifier.
- [Client delivery](../decisions/0589-joining-a-host.md) moves the host controller into `sv_active.lua` and
  sends the exact Lua dependencies of the RTX fixes. The loader, renderer, Workshop subscriptions and
  server's policy for client scripts keep their existing behavior. The guide and controls cover all seven languages.

## Build

The isolated worktree started at `11b56a267` and incorporated `6e769d1e9`, `53d1114b1` and the five lines
in `d54d8df23`. The input tool recompressed the same renderer from 153,165,000 to 120,316,064 bytes. The
[Hotloader source history](../../packages/model-hotloader/source/Source.md) records the new client binding
and its patch. The four binaries and both hash records came from a local Release build with pinned dependencies.
`python tools/inputs.py verify` reported `18 parts checked, 0 problems`. `python tools/build_package.py
--require-nlctl` produced `0.0.0-dev.20261225102009+99dd9dc3`, 3,779,607,562 bytes.

Package SHA-256 `3471ee9f0e9e169ff202642ca21cca9920417beb5f140c50b92dd9c748e9b8be`.

The five sound archives remain private inputs under `out/inputs-alive/sounds`. A clean GitHub checkout
cannot reproduce the full package without those recordings. The separate EEER add-on has a locally staged
build in the main checkout's `out/alive/eeer-5/guests`. It is neither required by the Hotloader nor installed
by this switch. The EEER split retained 5,703 strings and passed 248 tests.

## Checks and evidence

The historical [measurement notes](../RESEARCH.md#imported-characters-in-a-local-field-build-2026-12-25)
give the baseline and deltas. The paths below refer to private test evidence. No game assets, settings backups,
log files or models belong in the source branch.

- `out/worktrees/a1/out/alive5` in the main checkout contains the gate logs, native tests and host/guest
  evidence. The native suite passed 16 of 16 tests, including the life, hand, skinning, damage and pinned-bone
  tests. The skin stream test is built outside the folder of the runtime DLL. Include `build/bin/Release`
  on the test process's PATH. The Lua tests also ran 1,500 extra seeded timelines, all reaching idle with
  no pending actions. A set of 80 default runs gave 35.8 to 55.5 seconds of diminishing spontaneous movements.
- `multi/runs/rc2attack-1225-032217` and `rc2plain-1225-032407` cover the same candidate on both ends of
  a loopback connection with `sv_allowcslua 0`. All four processes exited normally without Lua errors.
  With RTX on the host the guest read 50 of 50 expected dependencies byte for byte. Its real secondary fire
  produced one NPC replay and three ragdoll replays. All 20 channels matched the clipboard and the sliders
  after the stock tool's next update. The standalone EEER menu and host settings worked on the guest.
  Without RTX the host kept its character systems off and had nothing to share. That test ran the host
  with `-noshaderapi` after earlier raster starts exited on a busy machine. The result covers the server state. The raster host's
  graphics remain unverified. The previous large-library test's screenshots confirmed the two pending labels.
- `release/20261225-102615Z-3471ee9f0e9e/results.json` records successful install, start, map, character
  checks and uninstall on dev build 27327625, x86-64 build 27102206 and public build 27128702. The three
  copies reported no Lua errors, all seven expected engine patches applied, and all depot checks passed.
  Defender checked the two local archives and 2,748 unpacked files. `av-rc2.json` records a clean scan.
- `out/worktrees/alive/out/lab/runs/codex5` contains the hidden game runs. In `roundtrip1`, Sandbox
  `gmsave.SaveMap` and `gmsave.LoadMap` preserved three characters on `gm_flatgrass`, including a lifeless
  and a sleeping ragdoll after a default change. This exercised the in-memory serialization path. In
  `scales_final`, low and zero scale, selecting the same ragdoll before and after waking it, and Use
  all passed. The earlier same-target scale test wrote directly to the entity under an existing selection.
  Using the stock slider to set the value fixed that test setup.

## Release checks

`tools/test.ps1 -Config Release` ended with `All checks passed.` All 64 native tests passed. The four Python
groups discovered 29, 105, 40 and 3,708 tests. Nineteen were skipped, with no failures. The script's negative
tests deliberately print errors for absent inputs and invalid archives. See `out/alive5/gate1.log` in the
integration worktree and `native-verified.log` for the separate Hotloader tests.

A 3840 × 2160 comparison with 20 imported characters ran on the same copy at the engine's measured 66 Hz.
Both sessions were marked quiet, exited normally and reported zero Lua errors. Each window lasted five seconds.
The automatic simulation maintained 65.7 to 66.4 ticks per second. These are CPU and GPU frame times together.

| Window | Alive 4 mean, ms | Alive 5 mean, ms |
|---|---:|---:|
| Empty | 7.97 | 8.54 |
| 20 standing | 16.85 | 18.03 |
| First five seconds of fighting | 35.52 | 33.41 |
| 7 to 12 seconds | 44.67 | 43.23 |
| 12 to 17 seconds | 44.41 | 46.34 |
| 17 to 22 seconds | 45.63 | 39.63 |

The battles diverged as different characters fell. The simulation kept up under load. These samples are
too short for a precise speed comparison. The longest observed combat frame was 191 ms on Alive 5 and 221 ms on
Alive 4. The runs are `base66-1225-031612` and `candidate66-1225-033432`.

## Field installation

The field loader selected this package locally alongside 49 others. The switch replaced one local path.
A dry round trip restored the original configuration byte for byte. Before the switch, the previous package
and the configuration, settings, databases and 51 destination files being replaced were backed up or retained.
The previous file hashes showed no local edits. The 51 replacements and one additional script then matched
both the new package and the loader's journal.

The hidden single-player run at 3840 × 2160 and 120 ticks on `gm_construct` recorded `Observed 14 of 14`.
One shot spent ammunition and the active NPC transferred to the visible body. It remained responsive for
28.325 seconds and subsequently unconscious for 25 seconds. Finger cues appeared on both hands. The highest
sampled upper-arm angle during these two stages was 99.2 degrees. The beam moved the passive body without
a registered impact. An independent shot after release registered one new hit. The live expression samples
matched the visible weights. Actual tool right-click was exercised separately on the test copies to avoid
editing personal sliders. All seven render patches applied, the process quit normally, and there were no Lua
errors. The field observations, six screenshots and per-stage measurements are in `out/alive/field/evidence/alive-5`
in the main checkout. The 52 destination checks and the probe summary are in the integration worktree's
`out/alive5/field-alive-5.log`.

The original client and server settings differed only in numeric formatting after the game saved them.
They and the recent-model list were restored byte for byte. The original loader binaries and Remix user
configuration stayed intact. Two new cached rigs and their approval and name records remain. No character
asset, library entry or face preset was removed. Keep `out/alive/Alive-5` in place. Its `Go back.cmd` restores
the previous selection when the game is closed.

## Publication status

The player released the hold on 25 December 2026. [Workshop item 3829070317](https://steamcommunity.com/sharedfiles/filedetails/?id=3829070317)
now carries `0.0.0-dev.20261225111655+7f75bc8e`, built from `f2911f65f`. The staged and field copies match
the 3,779,535,541-byte archive. Its SHA-256 is
`17511e91dda5fd3d178604483c788c5a87cfdc4f805f6bd52d903afb636e295e`.
The archive and receipts are in `out/workshop/ready/Alive-5` in the main checkout.

Only the menu script and the guide's original pool corridor JPEG changed in the package after the field trial.
The README pins that same picture from `fc5098309`. On the public and dev game copies, Start here appeared
at Y=20 and New effects at Y=37. Quick Filter worked and both copies loaded the original JPEG without Lua
errors. Defender cleared the archive and 2,698 unpacked files. The release suite passed again with 64 native
tests and 3,863 Python tests passing and 19 skipped. The evidence is in `out/readme-poster` in the integration
worktree, including `release/20261225-111827Z-17511e91dda5/results.json` and `release-tests.log`.
See the [two-part change notes](../RESEARCH.md#workshop-change-notes-2026-12-25) for the delivery check.
The separate EEER item did not change. The full development history remains on `codex/alive5-field`.

## Limits

The sound archives remain outside the public Git repository. An existing engine collision notice occurred in
the local multiplayer test without interrupting the guest. The controls capture morphs. Eye-bone rotations are outside those controls.
Model-specific skin weights, explicit manual limits and strong physical pulls can still affect the shoulder.
The player's aesthetic verdict is open. This round does not change the earlier renderer limits, the intentional
hair collision choice or support for a guest missing the package.
