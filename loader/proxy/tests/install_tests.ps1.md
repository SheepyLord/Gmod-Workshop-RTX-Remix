# install_tests.ps1

CTest runs this script as `nl_proxy_installer`. It takes `-Repo` (the worktree root) and
`-Config Debug|Release`. It uses the built winmm and wsock32 DLLs and their PDBs in synthetic
game roots under `out/tmp/installer-tests/<UUID>`. Run it directly with Windows PowerShell
after building both proxies.

```powershell
& .\loader\proxy\tests\install_tests.ps1 -Repo (Get-Location).Path -Config Release
```

The tests cover both 64-bit game layouts, refusal of a 32-bit-only root, `-WhatIf`,
install and reinstall, version identity, SHA-256 checks, Steam-managed install protection,
`-DefaultConfig`, `-ReplaceUntracked` and `-RemoveState`. They check the receipt hashes,
restoration of foreign DLLs and PDBs, removal of the receipt on default uninstall and retention
of other state.

- A winmm-only fixture uses a distinguishable loader DLL and PDB and a receipt with only their
  hashes. Uninstall runs with an absent wsock32.dll, a foreign DLL held open exclusively, a PDB
  on its own and a hand-installed loader checked against the build. Replacing either *recorded*
  DLL with a foreign one must refuse the whole uninstall.
- Real Windows sharing locks exercise the second DLL, a saved original, the receipt and an
  optional state file. Tests also deny file creation in the scratch destination directory and
  check missing and edited originals. Two locks taken after preflight force rollback after
  files have already moved. Releasing the locks allows a retry to restore both original pairs.
- Upgrade tests hold a foreign wsock32.dll or PDB open, then install and uninstall the pair after
  releasing the lock. After the winmm pair has been copied, a test attempts to open the first DLL
  without delete sharing and fails the second DLL copy after writing partial bytes. It exercises
  upgrades over both a foreign pair and a hand-installed loader with an existing `replaced\`
  archive. A fresh install must also undo a partial second DLL or default settings copy, down to
  removing the new state directory.

Failure checks compare directory names and SHA-256 hashes of every file in the fixture, including
the receipt, originals and archived copies. The script releases its locks, restores the scratch
directory's access rules and removes only its verified UUID directory in `finally`. It prints
the check count and exits 0 on success. A failed check raises a terminating error. The dummy game
executables are never run.
