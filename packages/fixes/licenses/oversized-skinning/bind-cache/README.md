# Texture tracker decisions on repeated material binds

[bind-cache.patch](bind-cache.patch) is the eighteenth native patch to the GPL-2.0 RTX fixes. It follows
[game-rescan](../game-rescan/README.md) in [the CI pins](../../../../../tools/ci/pins.json). Its input
`source` tree is `41dc27fc1717a5e3d7b35197f76a1bfdf999d358`. The eighteen patches produce
`20a723043ba050ec75ff73268869721ca35da128` with the F1c registration fix. This is the input tree for
the nineteenth patch, [hook-entry](../hook-entry/README.md). The [licence](../COPYING) covers the patch and complete files.

## What each hook decides

| Call | What the tracker hands on | When the cache can help |
|---|---|---|
| `SetCurrentMaterial` | Starts the thread's bind, clears the previous stage-zero pointer and detail stage, normalizes the logical material name, checks its texture group and non-scene namespaces, and samples whether it has a valid `$basetexture2`. A null material starts an empty bind. | A retained material supplies its normalized name, group/namespace decision and displacement debug filter. The engine resolves the sampler against the current parameter array. Its current texture and error state decide presence at bind time, before the original Bind can run a proxy. |
| `Hook_Bind` | Calls `SetCurrentMaterial`, optionally identifies a displacement for the bounded debug log, and forwards the original context, material and proxy data once. | Uses the same material facts for the debug filter. Queued and immediate contexts keep separate thread-local draws. |
| `Hook_SetTexture` | Cross-checks the stage-zero render context's current material against the bound name, allowing the logical subrect's own atlas. A conflict suppresses that observation and rebinds. Checks eligibility, sampler stage, 2D type, expected Source texture, level-zero dimensions and normalized texture identity. Discovers new variants, retains their D3D textures, records owners, queues unresolved hashes, notifies the pipeline and reconciles category collisions. Stage zero also records the pointer and the material's detail stage for subsequent passes. | Compares interned logical names by identity. An accepted repeat uses the exact logical name, stage, D3D pointer, tracker epoch and Source texture serial, and checks the live dimensions. A proven repeat or a stage with no tracker work can pass the original sampler call without the recursive mutex. New or ambiguous observations, debug output and live detail/category work use the existing locked path. The ordinary 100-call retry and 500-call context-hook checks still run. |

## Lifetime and changes during play

The [SDK-free header](source/bind_decision_cache.h) retains up to 2,048 materials and 2,048 Source textures
across hook threads. The first lookup pins the actual resource. A full table retires its oldest slot,
advances that slot's serial and releases its reference. A thread can reuse copied facts only while its serial
and the live name/group addresses still match. Two objects can occupy identical addresses, including the
name buffer, across that release. The new owner gets new facts and a new Source texture serial. A thread's
accepted-pair table is bounded at 16,384 entries. Its entries hold copied name data, with the D3D reference
owned by the original tracker's variant list.

| Change | Result on the next affected call |
|---|---|
| Map change, `rtx_flush_textures`, or shutdown | The tracker advances the variant epoch and releases its Source references before releasing its D3D variants. The existing map-exit drain and pipeline cleanup run before Source uncaches materials (ADRs 0261 and 0262). Other threads reject retired slots and observe the new epoch. |
| Lua invalidates one material | Advance the epoch and release the Source pins before erasing either stage's variants, even if the named material had no variants. This also covers another material sharing the same D3D pointer when its recorded Source identity is removed. |
| Reload, `mat_reloadallmaterials`, changed shader or material page | An uncached material uses the original name/sampler/group order so `FindVar` can initialize its shader parameters. A warm material uses the engine's fast lookup and verified numeric variable symbols. Every dereferenced variable comes from the current lookup. The code asks for the live atlas, current texture, error state and dimensions. Source resource names belong to retained objects. The original name-indexed detail-stage rule remains authoritative. |
| Animated textures, proxies and Lua `SetTexture` | Sample `$basetexture2` on Bind and the actual expected sampler on SetTexture. Stage zero uses the material page's `$basetexture` where applicable and falls back to `$envmap`. A changed Source texture or D3D frame goes through the original association validator. An already known animation frame can hit under its own key. |
| Game-map resubmission after re-import (ADR 0263), delayed ToPBR conversion, a hash changing from zero to ready | The cache contains no replacement, conversion or hash verdict. Submission, deferred discovery, publication and collision reconciliation continue in their owners. A newly observed D3D variant takes the discovery path. |
| Lua world/BSP texture lists, category flags and switches, shared hashes | Their setters, rechecks and retries still update the canonical lists and Remix state. A detail-stage bind which can query or reapply IGNORED always takes the original path, even when the base texture is already known. |

## Console and verification

- `rtx_texture_bind_cache 1` selects the cached implementation by default. Set it to `0` for the original
  name, association and locking path. Changing the switch retires the cache.
- `rtx_texture_bind_cache_check 1` computes cached and fresh decisions on every Bind/SetTexture call,
  including with the first switch off. Its default is `0`. It compares normalized names, group/namespace
  filtering, secondary sampler presence, displacement filtering, queried identity and atlas agreement,
  variant action, detail stage and stage-zero bookkeeping. The fresh association check reads the canonical
  tables under the tracker mutex. Only the selected path performs discovery and category side effects.
- `rtx_texture_bind_cache_stats` prints cumulative material and Source texture hits/misses, repeat hits/misses,
  skipped tracker locks, explicit invalidations, retention-slot evictions, checked calls and mismatching calls. A mismatch identifies
  the material and differing decision. One process-wide timer limits mismatch output to one line per second.
  Counter deltas between two readings give a session interval.

The first PoC session on gm_construct reported an unknown command when client Lua tried to set
`rtx_texture_bind_cache_check`. F1c asks GMod's `LUACONVARS001` factory for each missing switch with
`FCVAR_NONE`. It checks the actual console registry, explicitly registering the factory's object if needed.
An existing variable keeps its live value and has the archive flag cleared. One engine change listener updates
the tracker's atomics when either named switch changes. Console reads and client Lua's `GetConVar` and
`RunConsoleCommand` address the same registered variables.

At client close, the module removes its listener and its native stats command. GMod owns the variables.
On the next client load the module reads the current values of surviving variables, recreates missing
ones with defaults 1 and 0, and registers stats again. A fresh game starts with those defaults. These
switches do not write the player's config. The [console lifecycle code](source/bind_console_controls.h)
and [its regression](tests/bind_console_controls_test.cpp) cover both orders of realm teardown.

The complete module changes are in [the tracker](source/d3d9_texture_tracker.cpp), [its declaration](source/d3d9_texture_tracker.h)
and [console registration](source/module.cpp). The [offline regression](tests/bind_decision_cache_test.cpp)
forces address reuse, slot retirement on another thread, replacement variables, shared-atlas stage keys,
changed dimensions and every detail-stage combination. The [Python gate](../../../../../tools/tests/test_fixes_native_inputs.py.md)
compiles it with assertions and verifies the complete files against the patch's blob IDs.

The local `build_modules.ps1 -Only fixes` build used the pinned compiler configuration and a basename-only
CodeView PDB locator. The [package index](../../../files.json) records the imported image and its compressed
size and hash. The matching linker PDB is kept under `out/perf-symbols/fixes-f1/` in the worktree.
