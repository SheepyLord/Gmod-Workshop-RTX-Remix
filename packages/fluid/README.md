# packages/fluid

The part of the RTX package that tells the renderer of fire, smoke, steam and explosions. Only the native module is stored here: `bin/gmcl_nlfluid_win64.dll`, built by `tools\build.ps1 -Config Release` from
[`fluid/native`](../../fluid/native/README.md) (this repository's code, MIT) and imported, with the record of what it was built from
([ADR 0126](../../docs/decisions/0126-a-record-of-what-this-repositorys-modules-were-built-from.md)), by:

```powershell
python tools\ci\repo_builds.py refresh fluid/bin/gmcl_nlfluid_win64.dll
```

`tools\check_repo.py` fails while its sources in `tools/ci/pins.json` `repository_builds` (`fluid/native`, the GMod headers, the root CMake files) differ from that record.

The add-on is read from [`fluid/addon`](../../fluid/README.md) in this repository and deployed as `garrysmod/addons/nlfluid`, with the module in `garrysmod/lua/bin` (`tools/workshop.json`, part `fluid`). It carries its MIT licence
(`nlfluid/LICENSE`). It holds no picture, sound or text of anybody else's: `nlfluid/sprites.lua` names pictures of the base game by their hash.
