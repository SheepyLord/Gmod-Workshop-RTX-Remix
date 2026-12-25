# 0592. Find ReShade before the first Vulkan instance and report the layer separately

Accepted for loader 1.1.1 on 25 December 2026. Completes [ADR 0424](0424-reshade-beside-gmod-win64-exe-in-rtx-sessions.md)
and extends [ADR 0028](0028-reshade-in-rtx-sessions.md). The player requested both fixes from
[issue 57](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/57).

## Findings

The [original tests](../handover/issue57-reshade-report.md) found that the game can load Direct3D 9
ReShade from `bin/win64` even on the main branch. A profile only beside the root executable took
two starts. A separate test with a Vulkan layer search override showed a second problem. The loader
reported success even when the renderer could not find the layer.

## Settings

The bootstrap uses the running executable’s directory, which the existing activation check has
already limited to the game root or its `bin/win64` folder. The offline CLI uses the installed
`gmod_win64.exe` as its indication of the root layout.

- Keep `native-loader/reshade/ReShade.ini` when present. Otherwise take the working
  `bin/win64/ReShade.ini` first. For a root executable also check the game root and use its profile
  when the bin folder has none. The legacy route remains confined to the bin folder.
- Decide before the first Vulkan instance. Pass the same folder through the probe, plan and
  preparation, including resolution of relative effect and texture paths, screenshots and presets.
  An explicit `on` without a profile starts fresh with the executable's screenshot folder.
- ReShade reads [its executable-side BasePath first](https://github.com/crosire/reshade/blob/v6.8.0/source/dll_main.cpp#L54-L65).
  Leave ReShade off if either applicable game INI contains an explicit override or the loader cannot safely
  inspect it. A kept profile still needs this check. An unreadable game INI cannot safely be treated
  as absent. A linked or directory-shaped RTX INI is also refused. A refusal leaves RTX running.
- The package’s fallback for old loaders remains available. New loaders have already prepared the
  settings by the time the menu runs. Explicit `off` stays off.

## Discovery and observation

[Khronos defines the layer search order](https://github.com/KhronosGroup/Vulkan-Loader/blob/main/docs/LoaderLayerInterface.md#L218-L236).
The loader prepends the validated layer directory to the game's existing `VK_LAYER_PATH` when that
variable exists, even if empty. Without an override it prepends to `VK_ADD_LAYER_PATH`, preserving
normal Vulkan discovery. It keeps the layer names in `VK_INSTANCE_LAYERS` after its own. The override and
additive lists never replace one another. During rollback the environment is restored, including the
difference between missing and empty variables. The report names only entries added by this loader.

The bootstrap now says `requested` when the environment is set. With the existing module watcher,
`session.json` records whether the verified library path has ever been seen and whether the latest
notification has it mapped. The callback uses prepared paths and an atomic state. The writer publishes
later. Rollback retires the writer. A DLL of the same name elsewhere cannot satisfy the check. The
companion checks process identity and freshness before displaying a later observation. A mapped DLL
is useful evidence of discovery. Verifying the panel still calls for an input and rendering test.

This does not alter the Vulkan registry, another program's environment, the system-wide ReShade setup,
or the signed loader-update format.
