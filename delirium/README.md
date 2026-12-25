# delirium/

The engine side of the Model Hotloader's **Dynamic Active Ragdoll**
([ADR 0303](../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)), on by default since 2026-12-24
([ADR 0578](../docs/decisions/0578-the-dynamic-active-ragdoll-is-on-by-default.md)).

| Path | What |
|---|---|
| [`native/`](native/README.md) | `gmsv_nldelirium_win64.dll`: this repository's Garry's Mod module, a Rust crate linked with Delirium Physics at the commit [`tools/ci/pins.json`](../tools/ci/pins.json) names (`delirium`) |

The Lua that uses it is the Model Hotloader's: `packages/model-hotloader/mmd_hotloader/lua/mmdhl/active.lua`,
`active_model.lua` and `active_ui.lua`. The built module is the package's `delirium-physics` part
([packages/delirium-physics](../packages/delirium-physics/README.md)).

## Licences

Delirium Physics is **GPL-3.0-only**. None of its source is in this repository: the build fetches it at the pinned
commit. This folder's own source is MIT, like the repository; the **module built from it links the engine and is
conveyed under GPL-3.0-only**, with the licence text and a notice of what was changed and where the source is
(`native/notice/nldelirium-NOTICE.txt`, shipped beside the module). The Model Hotloader's Lua calls the module's
functions and holds no code of the engine.

The engine describes itself as a reverse-engineered port of a commercial engine. Its licence covers its authors'
own work; the user chose to carry its build in the package for an experiment round (ADR 0303) and decides whether
it stays.
