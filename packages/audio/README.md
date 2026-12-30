# packages/audio

The 3D audio of the RTX package ([audio/](../../audio/README.md), [ADR 0690](../../docs/decisions/0690-3d-audio-beside-the-games-mixer.md)).

| Here | What | Licence |
|---|---|---|
| `bin/gmcl_nlaudio_win64.dll` | the client module, built from `audio/native`; refresh with `python tools\ci\repo_builds.py refresh audio/bin/gmcl_nlaudio_win64.dll` | MIT |
| `nlaudio/data_static/nlaudio/heads.dat` | three heads (KU 100, KEMAR, a small person), made by [`build_heads.py`](../../tools/audio/build_heads.py.md) from the SADIE II recordings; SHA-256 `72dfc7ec1a3011bafbdd8fa964b59617fe13d2350a075f3d4b2ae22d910b6886` | Apache-2.0, University of York: [licence](licenses/SADIE-II-LICENSE.txt), [notice](licenses/SADIE-II-NOTICE.txt); both ship in the add-on |

`tools/workshop.json` deploys the DLL to `garrysmod/lua/bin` and the add-on `nlaudio` (data and licences) to `garrysmod/addons`. The Lua is in the companion.
