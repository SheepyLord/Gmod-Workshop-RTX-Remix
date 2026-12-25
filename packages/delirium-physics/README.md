# packages/delirium-physics

The engine of the Model Hotloader's second ragdoll sub-menu, the Dynamic Active Ragdoll
([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md); its second round,
[ADR 0305](../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md); its third,
[ADR 0307](../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md); its fourth,
[ADR 0310](../../docs/decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md)), on by default since
2026-12-24 ([ADR 0578](../../docs/decisions/0578-the-dynamic-active-ragdoll-is-on-by-default.md)). While its switch (`mmdhl_active_ragdoll`) is off the module is not loaded. Since module 0.7.0 a body that the game's physics
and the character's own muscles move (carried, lying, dying) is left out of the engine's steps (`Pause`), and a get-up
runs at the pace the Lua gives it (`GetUpPace`); both are this repository's own code, the engine's source is changed no
further.

| File | What |
|---|---|
| `bin/gmsv_nldelirium_win64.dll` | The server module: [Delirium Physics](https://github.com/ronokopl/delirium-physics-no-game) (the "no game" fork, version 0.7.0) with this repository's module [`delirium/native`](../../delirium/native/README.md) linked in front of it |
| `bin/nldelirium-LICENSE.txt` | The engine's licence, word for word: the GNU General Public License version 3, with the engine's one additional permission |
| `bin/nldelirium-NOTICE.txt` | What the module is, that it is a modified build, what was changed and where its source is ([`delirium/native/notice`](../../delirium/native/notice/nldelirium-NOTICE.txt)) |
| `LICENSE` | The same licence text, for this folder |

All three files are deployed to `garrysmod/lua/bin` (`tools/workshop.json`, part `delirium-physics`), so the
licence and the notice lie beside the module they belong to.

## Licence

**The module is conveyed under the GNU General Public License, version 3 only.** It is a work based on Delirium
Physics, which is under that licence. This repository's own code in it (`delirium/native`) is MIT, which that
licence can take in. The rest of the RTX package is a mere aggregate with it: the Model Hotloader's Lua calls the
module through the game's Lua, and neither is part of the other. The engine's additional permission (linking with
Unreal Engine, free of charge) is not used here.

The engine describes itself as a reverse-engineered port. The fork this is built from reads no game file: it
runs on its own stand-in numbers and character, and so does this module. Nothing of a game is in this folder.

## Where it comes from

`tools/ci/pins.json`, `delirium`, names the engine's repository, the commit, the paths of it that are built and the
Rust toolchain. [`tools/ci/build_delirium.ps1`](../../tools/ci/build_delirium.ps1.md) fetches that commit, makes the
four changes to the engine's source (its C interface gets two functions that read and set an agent's zero pose,
ADR 0325; three edits, ADR 0330: an agent's elbows aimed no straighter than a floor, its joints recentred at a pose it
is given, a shot's reaction that knows the attacker; its C entry points unwind instead of aborting the process, so a
fault inside it ends one body and not the game; its step sends the follow-up lines of its extra behaviours on, as its
playroom does), cuts the stand-in get-up motions out of the playroom's `getup.rs` as they are
(the playroom itself is not built), builds the module with the lock file as it is, and runs the crate's tests. The
package workflow's `delirium` job runs it for a release; for development the module is built here and stored:

```powershell
tools\ci\build_delirium.ps1 -Test                      # out\ci\built\delirium-physics\bin\gmsv_nldelirium_win64.dll
python tools\inputs.py import delirium-physics --file out\ci\built\delirium-physics\bin\gmsv_nldelirium_win64.dll=bin/gmsv_nldelirium_win64.dll
python tools\ci\cache_key.py delirium                   # goes into pins.json: delirium.packaged.built_from
```

`pins.json` records what the stored module was built from (`delirium.packaged`: the module's SHA-256 and the
cache key of its sources: the crate, the build script and the pin).
[`test_hotloader_active.py`](../../tools/tests/test_hotloader_active.py.md) fails while the crate, the script or
the pin differ from that record, or the stored module is another file: build and store it again, then write the
new key and hash into the record.

The licence and the notice are stored from the engine's `LICENSE` at the pinned commit and from
`delirium/native/notice/nldelirium-NOTICE.txt`; the same test compares them.
