# test_package_runtime.py

Unit tests for [`package_runtime.py`](../package_runtime.py.md). Each test builds a small fake
runtime (a few named files, a `usd\` tree, an Enhanced sky shader, night data, credits and licences
under `numos\`, and PDB/EXP/LIB/BAK by-products) in a temporary folder under
`out\tmp` and packages it; the real fork build is never read.

```powershell
cd tools; python -m unittest tests.test_package_runtime -v    # or tools\test.ps1
```

Covers: every runtime file listed with its size and SHA-256 and copied byte for byte; by-products
and PDBs left out unless asked for; `--d3d9-from`; config layers in order, `--env`, the switches,
id/version/name; the default version derived from `d3d9.dll` and a reproducible manifest; the
loader's path rules (shared cases with `nl::paths`); refusals that leave no partial output and
never touch a non-package folder; `--force`; a `.gma` with the same files in their original case,
byte-identical when rebuilt.

Two folder-swap cases simulate Windows `WinError 5` without sleeping: a transient rename denial
eventually installs the complete new package, and a persistent denial while replacing an existing
package restores the old folder with no `.old-<pid>` left behind. These cover the package builder's
real scratch-rename failure seen in the Release gate and during the server-invisibility candidate build.

Notices: `--notice NAME FILE` puts a library's licence text at `runtime/licenses/NAME`, byte for byte; a missing file and a name that is
taken are refused.

R6 optional tiers: medium/low payload paths, hashes, copied and archived bytes, inventory presence,
unchanged schema/loader requirement, and absence from the unconditional layer lists. Refuses an
unknown or repeated tier, missing/non-conf input, non-UTF-8 text, empty tiers, non-rtx assignments,
malformed assignments and duplicate keys before writing any package output.

Private files (R1-017): `user.conf`, a `.log`, `.env` and `*.env` (any case), `.dmp`, `.mdmp`, a
file in `logs\` and one in `usd\Logs\`, and an `--rtx-conf` layer named `user.conf`. All are refused
together and listed by package path, and nothing is written. With one exception missing, only that
file is listed. An `--allow-private` for a file that is not private is refused. With every
exception given, the files are packaged and listed in `allowed_private`. The inventory beside the
folder and beside the `.gma` lists every file with the manifest's size and SHA-256, the source with
the same bytes, the exception's note, and `native/manifest.json` last. The `.gma` holds exactly the
inventory's files. When `nlctl.exe` is built (`out\build\win64-debug` or
`win64-release`), it must accept both the folder and the archive (`nlctl manifest`); otherwise that
case is skipped.

Side effects: only the temporary folder, removed afterwards. Exit code: unittest's (0 when all pass).

The direct-read tests reject a malformed runtime in the ordinary and isolated Python entry points.
An injected export table checks that the declared symbol has to be executable code in the
runtime itself. Rejected images leave the output directory untouched.

The manifest assertion expects the internal DirectX level 95 for the two resident shader families.
