# ReShade in Garry’s Mod with RTX Remix

25 December 2026 · Codex · `codex/issue57-reshade` from `e2dabe5b5`

[Issue 57](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/57) reports that Home no longer
opens ReShade with RTX. The reporter confirmed a [default-branch retest](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/57#issuecomment-8068552636).
The original diagnostics say `2026.12.11 · x86-64`. There is no log from the new test.
**The exact cause on that PC is open.** There are two verified failure paths and a separate key-binding control.

## What the tests showed

The default-branch test copy came from Steam build 27128702, 2,902 verified files, with no other add-ons.
Its main menu showed `2026.12.03 · main`. The test used the [published loader](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v1.1.0),
the low performance tier, a 1280 × 720 window, and a local allowlist containing just the combined package.
The reporter has an RTX 5060 on Windows build 26200. The test machine has an RTX 5090 on build 26300.
The tests used a hidden desktop and sent Home down and up to the test game's own window.
A custom effect draws adjacent magenta and cyan rectangles, independently of the overlay.

| Default branch test | Observation |
|---|---|
| Direct3D 9, ReShade 6.9.1 in `bin\win64`, no loader | The game loaded that DLL. ReShade's own screenshot shows its open panel, the preset and both colors. |
| Same install with the reported package, first RTX start | The loader migrated the settings. The bundled ReShade 6.8.0 drew both colors through Vulkan. Home opened and closed the panel in the main menu and on `gm_construct`. |
| Same install with the current package | The loader kept the settings. Home and the effect worked in both places. |
| Only the root has `ReShade.ini`, automatic mode, no RTX copy yet | The loader said off and the menu prepared the settings. Home did nothing that session. A full restart enabled the layer and the overlay. Both package versions reproduced this sequence. |
| Test-only `VK_LAYER_PATH` points to an empty folder | Both packages said active. Neither listed the layer in Remix's log, loaded `ReShade64.dll`, wrote a fresh layer log, drew the effect or opened the panel. |
| Same condition, project layer folder added first, original entry retained | With the reported package the layer, effect and Home worked again in the menu and map. Removing the test override also restored the current package. Neither test changed the system environment. |
| RTX copy set to F14, original file still set to Home | The shader stayed visible. Only F14 opened the panel. Resetting the RTX binding to Home restored it on the next launch. |

The root-only case tests settings discovery. Placing just the standalone DLL and settings at the root did
not establish a working vanilla baseline on this public build. The game used the system Direct3D 9 DLL.
A ReShade log appeared there even though the main process did not load the game's copy. The working
vanilla comparison above used the game’s `bin\win64` folder. This distinction matters when interpreting
the [earlier investigation](issue42-reshade-report.md).

An older x86-64 reference copy (27102206) also opened the overlay before RTX and on the first and
second RTX starts. It predates the reported December 11 game. Both December 3 test layouts returned
`BRANCH=unknown` in client Lua. The menu [maps unknown to main](../../loader/proxy/ui/mainmenu.js).
Use the running executable and a fresh diagnostic for the second report.

## What to ask the reporter

1. Reach the main menu, fully quit Garry’s Mod, then test Home after a relaunch. Request the updated
   Copy diagnostics output, original INI folder, ReShade version and selected graphics API.
2. In a single-player map run `nativeloader_status` and share its `[nativeloader] reshade:` line.
   If off, the reason identifies what the loader looked for. The guard's preparation message applies to the next process.
3. If active, look for `VK_LAYER_nativeloader_reshade` in `rtx-remix\logs\remix-dxvk.log` and check
   whether `native-loader\reshade\ReShade.log` is fresh. If both are missing, ask whether
   `VK_LAYER_PATH` is set for the game and whether Steam or the game runs elevated. No system changes are needed to check.
4. If the layer loaded, ask for the `KeyOverlay` value under `[INPUT]` in
   `native-loader\reshade\ReShade.ini`. Home was `36,0,0,0` in the test. Keep presets and original files intact.
   Ask for only the relevant lines with personal paths redacted.

## Next engineering step

See the [source trace and measurements](../RESEARCH.md#reshade-and-the-home-key-2026-12-25).
The existing [next-loader plan](../decisions/0424-reshade-beside-gmod-win64-exe-in-rtx-sessions.md)
addresses the first launch. Keep the separate settings and BasePath safeguards. When the project enables
its layer and a nonempty Vulkan layer search override already exists, test prepending the verified layer
directory to that override in the game process, preserving its other entries and the loader's rollback.
Report the distinction between requesting a layer and observing its DLL after the renderer starts.
A loaded DLL alone cannot verify an overlay. The search-path change was tested as a process-local
experiment only. No changes shipped.

## Reproduction and evidence

All paths here are under `out/issue57` in the primary checkout. Keep the raw logs local.
`ReShade comparison.html` contains eight original captures. `reply.md` is a draft. The issue remains open.

- `tools/steam/make_vanilla_copy.py` used the public PoC depot manifests, with the pinned x86-64 manifests
  for the older reference. The [ReShade 6.9.1 archive](https://reshade.me/) was read without running its installer.
  Windows did not trust the self-signed root. The setup and DLL passed signature verification
  with the publisher's advertised certificate fingerprint. No certificate was installed.
- `tools/lib/hidden_desktop.py --require` ran the local probes using `tools/poc_session.py` and
  `tools/qa/guide_input.py`. See `runs/alt` for the working default-branch baseline, `runs/public` for
  root discovery, and `runs/x64` for the older layout. `probeH.py` exercises key and path controls.
  `probeI.py` checks the reported package's layer DLL and manifest hashes before testing the combined path.
- `python proof.py` recorded 18 completed launches and 130 image records in `audit.json`. The completed
  sessions reached the test map, had zero Lua errors, restored the saved settings and exited normally.
  Vanilla window captures were white on the hidden desktop. The two positive vanilla controls use
  ReShade's own overlay captures. The old package's first root-only restart still showed a shader
  compilation notice and a dark background. The panel, marker and subsequent lit map captures were checked separately.
- Three earlier launches of a scratch copy named `public-bin` stopped at an engine error before any map.
  The captured error was “Missing shader API” and also occurred without the ReShade DLL. The same verified
  copy launched as `alt`. These attempts are outside the 18 completed sessions.
- The three test copies passed the game depot check after removal of the loader. The original
  standalone ReShade DLL, INI and preset on each matched their pre-RTX hashes. The results are in
  `cleanup/results.json`. No field install, Steam settings, Workshop items or GitHub issues changed.
