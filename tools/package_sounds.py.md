# package_sounds.py

Packages the part [`sounds`](../packages/sounds/README.md): the add-on `nlsounds`, its licence and notice, and the archives with its
recordings. `tools/workshop.json` names it as the part's builder; `publish_workshop.py` and `build_package.py` run it.

```powershell
python tools/package_sounds.py --out <folder> [--gma <file.gma>] [--archives <folder>] [--force] [--json]
```

The archives are **not in git**: whether they may lie in the public repository is the user's decision. They are looked for in
`out/inputs/sounds/nlsounds/data_static/nlsounds` (once they are imported into `packages/sounds`), in `out/inputs-alive/sounds` of this checkout,
and in that folder of the main checkout when this is a work tree. Only archives with the SHA-256 that
[`tools/sound/clips.json`](sound/build_sounds.py.md) records are taken: a package can never carry other sounds than its tables name.
Without them it fails and says where they were looked for.

The rest (what of the add-on ships, the manifest, the checks) is [package_content.py](package_content.py.md)'s work, and so are the summary and
the exit codes: 0, or 1 with the reason.
