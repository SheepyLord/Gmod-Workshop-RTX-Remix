# package_loader.py

Builds the end-user bundle of the loader
([ADR 0017](../docs/decisions/0017-release-bundle-and-ci.md)). The GitHub workflow
([`.github/workflows/build.yml`](../.github/workflows/build.yml)) runs it after the build and
publishes the zips as an artifact, and as a release on a `v*` tag. It also runs locally.

```powershell
tools\build.ps1 -Config Release
python tools\package_loader.py                 # out\dist\gmod-native-loader-<version>+<commit>.zip
python tools\package_loader.py --json
```

## Inputs

- Both built proxies, `winmm.dll` and `wsock32.dll`, from `out\build\win64-<config>\loader\proxy`.
  Their PDBs are optional. Choose the build with `--config Debug|Release` (Release by default), or
  point `--build-dir` at another folder.
- [`dist/native-loader/config.json`](../dist/native-loader/config.json): the default settings, which
  allow the project's Workshop item 3829070317. They are checked before packing: strict JSON,
  schema 1, an `allow` object, and no key the loader would refuse.
- [`dist/README-native-loader.txt`](../dist/README-native-loader.txt): install, settings, updating
  and removing, for players.
- The version, from the `project(... VERSION x.y.z)` line of `CMakeLists.txt`.
- The commit: `GITHUB_SHA` in the workflow, otherwise `git rev-parse HEAD`. Its first eight digits go
  into the file names.

## Outputs (`--out`, default `out\dist`)

- **`gmod-native-loader-<version>+<commit>.zip`** extracts into the Garry's Mod folder and contains four files.

  - `bin/win64/winmm.dll`
  - `bin/win64/wsock32.dll`
  - `native-loader/config.json`
  - `README-native-loader.txt`

  The text files get CRLF line endings. Every member has a fixed time, so two bundles of the same
  files are the same bytes.
- **`gmod-native-loader-<version>+<commit>-symbols.zip`** holds whichever of `winmm.pdb` and
  `wsock32.pdb` the build provides. The script writes this zip when at least one PDB exists.
- The console lists the bundle path and each DLL's hash prefix, then the symbols path if present.
  `--json` gives the version, commit, `winmm_bytes`, `winmm_sha256`, `wsock32_bytes`, `wsock32_sha256`,
  bundle path and SHA-256, and the symbols path (`null` without PDBs).

Exit 0 on success, and 1 when either DLL is missing or lacks the `MZ` header, the config would be refused,
or the commit cannot be told.

Tests: [`tests/test_package_loader.py`](tests/test_package_loader.py.md).

The JSON summary includes `build` (`release` or `development`) from the two compiled images. A test-hook resource mark in either image, or different trust tiers in the pair, exits 1 before creating a zip. [ADR 0320](../docs/decisions/0320-signed-project-files.md)

The bundler parses the PE `.nltrust` section emitted by the linked C++ table object. `winmm.dll`, the loader, must carry exactly one, matching the approved production rows and tier. `wsock32.dll` is from loader 1.0.5 a forwarder that holds none of the loader ([ADR 0324](../docs/decisions/0324-wsock32-forwards-and-winmm-starts-the-loader.md)): it must carry no signing table, and its version resource's release mark must agree with `winmm.dll`'s tier (both release builds or neither). The JSON includes `key_table_sha256`. For a nonempty table a matching nlctl must import its points successfully. The version-resource marks are checked for disagreement. `--require-release` refuses development identity and is enforced for pushed version tags.

The nlctl that vouches for a table is looked for beside the build (`<build>\..\cli\nlctl.exe`), then in this checkout's `out\build\win64-release` and `win64-debug` (`nlctl_candidates`); only one whose own linked table is the bundle's identity counts, and its `check-keys` must succeed. A release-tier build whose folder, or one of its three parents, holds `release-trust-rehearsal.txt` (written by `tools\build.ps1 -ReleaseTrust`) is refused by the command line: a local rehearsal of the tag's build is never bundled. `bundle()` called from Python takes `refuse_rehearsal=True` for the same check; the tests' fixtures leave it off.
