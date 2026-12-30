# build_package.py

Builds the combined RTX package, what Workshop item 3829070317 carries, from this repository alone
([ADR 0033](../docs/decisions/0033-one-repository-package-inputs-in-git-lfs.md)). Uploads nothing;
[`publish_workshop.py`](publish_workshop.py.md) does that, with the same build.

```powershell
git lfs pull
python tools\build_package.py                                        # into out\dist
python tools\build_package.py --compare out\workshop\published.json  # and say whether the content changed
python tools\build_package.py --require-nlctl --json                 # without the workflow's binaries
python tools\build_package.py --require-nlctl --built out\ci\built --keep-packaged <part/path> --json   # what CI runs
```

| Option | Meaning |
|---|---|
| `--config` | The package and its parts (default [`workshop.json`](workshop.json)) |
| `--out` | Where the `.gma` and its summary go (default `out\dist`) |
| `--version` | The package version (default `0.0.0-dev.<UTC time>+<input fingerprint, 8 digits>`, as a publish) |
| `--require-nlctl` | Fail unless a built `out\build\win64-release` or `-debug` `nlctl.exe` checks the parts and the result. Without it, a checkout with no loader build skips that check and says so |
| `--compare RECORD` | A publish record (`out\workshop\published.json` or `build.json`): report whether this build has the same content digest. Exit 3 if not |
| `--keep-work` | Keep the built part folders in `out\tmp\package-work` |
| `--built DIR` | R16 ([ADR 0106](../docs/decisions/0106-the-rtx-package-built-on-github.md)): the native binaries a workflow built or fetched, as `<part>\<path in the part>` ([`tools/ci`](ci/README.md)). They replace the stored files (whose Git LFS content need not be there), and every `.dll`/`.exe` a part indexes must come from there ([`inputs.py`](inputs.py.md) `unpack --overlay`); the summary records the folder |
| `--keep-packaged PART/PATH` | With `--built`: a native binary (or a folder, ending in `/`) still taken from `packages\`, also when the build provides it (repeatable) |
| `--layout native\|vanilla` | The archive's package layout ([ADR 0391](../docs/decisions/0391-two-package-layouts.md)): `native` (layout 1, every released loader reads it) or `vanilla` (layout 2, which vanilla Garry's Mod mounts and loaders with ADR 0391 read). Default: the config's `package.layout` ([`publish_workshop.py`](publish_workshop.py.md)), else `native`. A layout other than the config's is part of the input fingerprint, so the default version differs |
| `--json` | Print the summary as JSON (progress goes to stderr) |

## What it does

`publish_workshop.build()`: unpacks the parts the config reads (`out/inputs/<part>/...` paths) from
`packages\` ([`inputs.py`](inputs.py.md) `unpack`, checked against the indexes), runs each part's
packager into `out\tmp\package-work\<part>`, and combines everything with
[`package_workshop.py`](package_workshop.py.md) into `<out>\gmod-rtx-remix-<version>.gma`. The
summary (`id`, `version`, `digest`, `files`, `gma`, `gma_bytes`, `gma_sha256`, `layout`, `nlctl`, and
`compared_with`) goes beside it as `<name>.json`. The content digest leaves out versions, so two
builds of the same inputs have the same digest; layout 2 counts in it, so the switch of the item is new content.

**Exit:** 0; 1 on an error (`build_package: ...`); 3 when `--compare` finds other content.
**Writes:** `out\inputs\`, `out\tmp\package-work\` (removed afterwards), the `.gma`, its inventory and
summary in `--out`.

First run, 2026-10-30, from the parts imported that day: 877 files, 1,798,746,608 bytes, digest
`942d0083...`, the same content as the item's upload from `bbab69e`.

Use `--nlctl <exe>` to build specifically for a reader. The builder passes it to both the fixes part and the final combination so that both authenticate the exact recipe bytes against that reader's table. The normal reader is the built production nlctl.
