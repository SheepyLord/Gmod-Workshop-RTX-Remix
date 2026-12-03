# install-loader.ps1

Installs the loader's `winmm.dll`, `wsock32.dll` and their PDBs in `bin\win64`. The game root
must contain `bin\win64\gmod.exe` (x86-64 branch) or `gmod_win64.exe` (default, prerelease and
dev branches). The defaults are the Release build and the PoC install. [ADR 0308](../docs/decisions/0308-the-loader-on-the-main-branches.md)

```powershell
tools\build.ps1 -Config Release
tools\install-loader.ps1
tools\install-loader.ps1 -Config Debug -GameRoot '<PoC install>'
tools\install-loader.ps1 -GameRoot '<install>' -AllowSteamManaged -DefaultConfig
tools\install-loader.ps1 -GameRoot '<install>' -AllowSteamManaged -ReplaceUntracked
tools\install-loader.ps1 -Uninstall
tools\install-loader.ps1 -Uninstall -RemoveState
```

`-GameRoot` selects the install. `-Config Debug|Release` selects the build under
`out/build/win64-<config>/loader/proxy`. Installation requires both built DLLs and both PDBs.
Each loader DLL identifies itself by its `ProductName` of `GMod Native Loader` and matching
`OriginalFilename` and `InternalName` of `nl_winmm.dll` or `nl_wsock32.dll`, respectively.

## Installation and ownership

The schema 1 receipt in `native-loader\bootstrap-install.json` records `dll_sha256` and
`pdb_sha256` for winmm at the top level and for wsock32 under `wsock32`. An upgrade from a
winmm-only receipt adds the wsock32 pair. Before replacing an installed loader file, the installer
checks its SHA-256 against the receipt, or against the selected build when the hash is unrecorded.

A foreign DLL moves to `native-loader\original\` with its PDB if that PDB belongs to the other
mod. The receipt records the saved files' hashes under `original` using the same layout as the
installed pairs. This applies to either DLL, including a foreign wsock32 pair beside a winmm-only
receipt. The installer refuses a second foreign DLL of the same name while it holds the first.
[ADR 0035](../docs/decisions/0035-restore-automatically.md)

`-ReplaceUntracked` keeps a hand-installed loader pair in `native-loader\replaced\` before
replacing it. It applies separately to each pair without a recorded DLL hash. A recorded loader
file with a changed hash is refused. For a different loader build extracted over a recorded one,
the diagnostic explains how to move the receipt aside and use this switch. The workflow's
`-Install` option passes the switch through. [workflow.ps1](workflow.ps1.md)

`-DefaultConfig` writes the release bundle's settings when `native-loader\config.json` is
absent. Existing settings stay in place. The installer validates the shipped JSON before copying
it. The default allows Workshop item 3829070317. [Default settings](../dist/native-loader/config.json)
and [ADR 0017](../docs/decisions/0017-release-bundle-and-ci.md).

## Uninstall

`-Uninstall` removes the verified DLLs, PDBs and the bootstrap receipt. Other state stays by
default. With a winmm-only receipt, uninstall leaves a foreign `wsock32.dll` and its PDB in place.
A lone `wsock32.pdb` also stays. If `wsock32.dll` identifies as the loader, uninstall checks its
files against the selected build before removing them. If another mod has replaced either
**recorded** DLL, the installer refuses the whole uninstall before moving any files. Without a
receipt, it also refuses uninstall when a foreign DLL is in place.

The installer puts each recorded original back in `bin\win64`. A missing, changed or locked
recorded original stops the uninstall and preserves the receipt for retry. A file in `original\`
without a recorded original hash stays there.

`-RemoveState` also removes the loader's own `config.json`, `disable`, `session_cvars.json`,
the two proxies' archived files under `replaced\` for the pairs being removed,
`logs\loader.log` and its five rotations, `remix\non-nvidia.conf` and the Remix layer copies
`remix\dxvk-<n>.conf` and `remix\rtx-<n>.conf`. It prunes empty directories and lists files
left in `native-loader`, including user edits, a deployment journal still needed by `nlctl`,
unrecorded originals and ReShade settings. The removal target must resolve to the game's own
`native-loader` directory. [ADR 0036](../docs/decisions/0036-remix-layers-as-short-copies.md)

## Loader update journal

After an install or uninstall that did not remove the state folder, a loader update journal
(`native-loader\updates\journal.json`) is moved to `last-journal.json` beside it: it belonged to the loader
just replaced or removed, so no start consults it again and the next approval starts clean
([ADR 0317](../docs/decisions/0317-the-loader-updates-itself.md)).

## File access and failure handling

Both operations check delete access and Windows delete sharing on every file they must remove,
replace or move, including the receipt, saved originals and selected state files. They also check
the directories needed to place files or put them back. `-WhatIf` runs preflight without changing
the game. A lock refusal names the affected path. Close the handle and retry.

The installer holds files being replaced or removed in a temporary `.native-loader-<GUID>`
directory under the game root. It copies each new file there before moving it into place and holds
delete access on files it has moved so a new reader cannot block their return. If a copy, rename
or receipt write fails, it reverses the completed moves, including restored originals
and changes to `replaced\`. This preserves the previous receipt byte for byte. If another process
also blocks recovery, the error identifies the affected paths and the directory holding the files.

Reparse points in the affected paths or state removal tree are refused. A game whose folder matches
`installdir` in an `appmanifest_*.acf` in its library's `steamapps` requires
`-AllowSteamManaged`. Steam manifests and settings stay in place. The script reports success with
exit 0. Invalid input, ownership or hash mismatches, Steam-managed refusal and I/O errors raise a
terminating error and give a nonzero exit when run as a separate PowerShell process.
