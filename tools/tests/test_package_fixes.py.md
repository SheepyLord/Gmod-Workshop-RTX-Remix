# test_package_fixes.py

G1 adds a fixture-backed exclusion regression: the retired Glass-Rewrite-Remix folder is absent
from the archive/manifest, while the glass VMT and Remix replacement remain. Every packaged
translation is compared to the original catalog with only glass-exclusive phrases removed;
shared phrases and GPL license are preserved, and retired source references are absent.
Filtered catalog scratch is under `out/tmp`; the source catalogs remain unchanged.

Also verifies the optional verified-client bootstrap's journaled SHA-256/root, required licence
notices and refusal when the companion is excluded.

The startup text (finding 17 of the repository review of 2026-11-16): `companion/presentation`'s texts go to
`rtx-remix/mods/nativeloader_ui` (`STARTUP_TEXT`, where runtime patch 0103 reads them) with create-only policy, and
nothing to `garrysmod/data/nativeloader_ui`, where any server's client Lua writes; a fixes tree with a Remix mod of
that name is refused.

Unit tests for [`package_fixes.py`](../package_fixes.py.md). Each test builds a small fake fixes repo
in a temporary folder under `out\tmp`: add-ons (with a submodule's `.git` file, a `.git` folder,
`Thumbs.db`, `desktop.ini`, a `.bak`, a loose file), Remix mods (one empty), seed data
(`data\remix_map_configs\`, packaged create-only), the files the package must leave out (menu,
gamemode and HTML files, `cfg\`, root configs, PDB), built modules and an `autoexec.cfg` with an
RTX section, a personal section and every kind of line the parser skips.
The real fixes repo is never read; the real Lua companion is (read only).

```powershell
cd tools; python -m unittest tests.test_package_fixes -v    # or tools\test.ps1
```

Covers: the manifest's keys, kinds, `root_files`, `module_overrides` and file list exactly; every
Lua script's source sidecar excluded from deployment while source, README and license files remain;
listed file's size and SHA-256, and no unlisted file under `native/`; what stays out (Steam files,
configs, junk, by-products, the companion's `.md` files) and the summary's `left_out` and `junk`;
`session_cvars` from the RTX section (later assignments win, every skipped line with its reason) and
from a whole file without one; the patch sets' shape and the loader's rules, and that they equal the
table in [RESEARCH.md](../../docs/RESEARCH.md) section 12; the switches (`--no-patch-sets`,
`--no-session-cvars`, `--exclude-addon` including the companion, `--id`, `--version`, `--name`,
`--with-debug-module`); the default version from the newest input and the main module's hash, and
byte-identical manifests and archives from the same inputs; `--force`; a `.gma` with the same files
in their original case; refusals that leave no partial output (non-ASCII and `~1` names, a bad add-on
folder name, an empty add-on, missing modules or shader, outputs inside the fixes repo, ...); the text
summary. Private files (R1-017): a map compile log in an add-on (as the real fixes ship), a file in a
mod's `logs\` and a `user.conf` in seed data are refused together and listed by package path. With
`--allow-private` for each, they are packaged, listed in `allowed_private` and noted in the
inventory. The inventory beside the folder and beside the `.gma` lists every file with the
manifest's size and SHA-256 and its exact source, `native/manifest.json` last. When `nlctl.exe`
0.2.0 or newer is built (`out\build\win64-debug` or `win64-release`), it
must accept both the folder and the archive (`nlctl manifest`); otherwise that case is skipped.

Side effects: only the temporary folder, removed afterwards. Exit code: unittest's (0 when all pass).

The expected companion payload includes both the companion and bundled-interface translation namespaces, generated with the strict builder, as the whole table and as its parts for the client realm (`nativeloader/i18n_data/`, ADR 0418); the glass test also checks that the add-on parts leave out the retired glass phrases.

The expected payload also includes the bundled-interface catalog sources and their GPL license; all normal manifest and file-content checks cover them.

The fixture supplies distinct X and classic client binaries. Tests check both file hashes and replace-owned roots, the existing X-based version suffix, and a named missing-input failure when the classic DLL is absent.

Also builds combined archives with unsigned and test-signed render recipes. Each archive's schema-1 manifest and member bytes must match its inputs, with the seven reviewed manifest patches in both archives.

The fixes builder must reject a private-key-shaped sidecar, a zero sequence and an unknown fixture signer before creating an output. The signed archive fixture explicitly selects its test reader.

The fixtures include both Water binaries and both optional debug binaries. The folder and archive reader test includes debug. All four use ordinary schema-1 replace-owned module paths.

`test_a_delivered_loader_update_travels_as_ordinary_payload`: the release folder signed with the fixture key, which a test key table lists as a release key, is carried; an unsigned record, one a development key signed (the real table), a test-hook DLL, a record with less than 30 days left, a missing record and a changed DLL stop the build with an error before it writes (ADR 0323).
