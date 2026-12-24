# What the texture tracker costs a repeated draw

[draw-cost.patch](draw-cost.patch) is the twenty-ninth native patch to the GPL-2.0 RTX fixes, for both client modules. It
follows [skybox-room](../skybox-room/README.md), whose `source` tree is `743f46b018f19a6b5f8b4507b789ce5f7f4ee7c2`; with it the
tree is `a14a41c3f413880abd684ccca8b2580a16681b45`. It shares no file with the twenty-eighth patch, `leftover-edges`:
with both, in either order, the tree is `d1d2ba3121c346b748f262566926273dfea4f112`.
[CI pins](../../../../../tools/ci/pins.json) · [Licence](../COPYING) ·
[ADR 0513](../../../../../docs/decisions/0513-what-the-texture-tracker-costs-a-repeated-draw.md)

The tracker's hooks of `IMatRenderContext::Bind` and `IDirect3DDevice9::SetTexture` run for every draw on Source's render
thread. Most of their time went into one search: at every bind the tracker looked for the material's `$basetexture2`. While no
material of the map has a parameter of that name, its symbol is unknown, and the text of every parameter, a hundred and more,
was compared; each `IMaterialVar::GetName` takes the lock of the engine's symbol table.

## What is remembered, and why it cannot go stale

Everything is kept per thread; no lock is taken for a repeated draw.

| Remembered | Why it holds, and what ends it |
|---|---|
| Which symbols are other names than the wanted one (`OtherSymbols`) | The engine's symbol table only grows: a symbol stands for one name as long as the game runs |
| Where a name was last found in a parameter list (`Entry::place`) | A hint. The parameter at that place is asked for its symbol at every use; another one leads to the search |
| What a shader declares itself (`Declared`, `ShaderTable`) | The engine makes a material's list in one go, and anew when the material is loaded again or gets another shader: first all of the shader's own parameters in the shader's order, then what the file adds, no name twice. A name the shader does not declare can only be among the rest. The first material of a shader is compared with the shader's own names; every list has to end that part with the same parameter, or it is searched whole. Forgotten with the tracker's epoch. The engine's list of shaders is read once, on the main thread, before the hooks; a shader that comes later is not in it, and its materials are searched whole |
| The facts of a material or Source texture, by its address (`PinnedFacts::Recall`) | They answer only while the tracker holds a reference on that object, so nothing else can lie at the address, and a resource gets its name and group in its constructor only. Letting go raises the slot's serial, then a count every reader compares, and only then releases the reference |
| The size of an accepted D3D texture (`Accepted::width`, `height`) | Level zero of a D3D9 texture never changes size, and the tracker holds that texture until the epoch ends, which ends the entry |

`RepeatedTexture` puts these in front of the full path. For a texture the tracker accepted before, it still asks the engine at
every draw for the current material, the texture its sampler holds now, that texture's error state and its size, and compares
the tracker's epoch. What it cannot settle (a new texture, a conflict, a detail stage) goes through `ObserveTexture`, the old
code.

- **`$basetexture2` is looked up when a texture arrives on the second stage**, not at the bind. In between, a material proxy can
  change which texture the parameter holds, and off the main thread a material nobody has set up gets its parameters. The
  tracker then sees the texture in that draw instead of the next one. Nothing read the answer before a texture was set.
- **The main thread uses the same search**, for games that render on one thread. Where there is no list yet (a material that is
  not set up, a part of a material page whose page is not) it asks `FindVar`, which makes one. Other threads never do
  ([render-thread-vars](../render-thread-vars/README.md)).

## Complete files

| File | Change |
|---|---|
| [render_thread_vars.h](source/render_thread_vars.h) | `OtherSymbols`, `Declared`, `ShaderTable`; the walk starts at the last place and passes over what the shader declares |
| [bind_decision_cache.h](source/bind_decision_cache.h) | `Recall` and the count of released references; accepted entries with their size, the recent ones in one cache line each; `SamplerLookup` is gone |
| [d3d9_texture_tracker.h](source/d3d9_texture_tracker.h), [d3d9_texture_tracker.cpp](source/d3d9_texture_tracker.cpp) | `RepeatedTexture` in front of `ObserveTexture` (the hook's old body); `SecondBase`; one block per thread; the self-check covers the short path; `rtx_texture_bind_cache_stats` counts it |
| [bind_decision_cache_test.cpp](tests/bind_decision_cache_test.cpp), [render_thread_vars_test.cpp](tests/render_thread_vars_test.cpp) | Each memory above and what ends it: eviction by another thread, recycled addresses, reloads, shaders that come late, lie or share names |
| [tracker_world_test.cpp](tests/tracker_world_test.cpp), [tracker_world](tests/tracker_world/engine.h) | The tracker's own source run against a made-up engine whose materials, parameters and textures come and go at recycled addresses |

## Checks

- **Old against new without the game**: the released tracker and this one, each built from its own source, have to do the same
  over the made-up engine's histories, on the main thread and beside it.
- **In the game**: `rtx_texture_bind_cache_check 1` also runs the short path on a copy of each draw's state and compares it with
  what the full path does. `rtx_texture_bind_cache 0` turns all of it off.

## Built modules

Built with `tools/ci/build_modules.ps1 -Only fixes,fixes-classic` at the recorded settings of the
[optimised build](../optimised-build/README.md) (`Release` with the full-PDB property sheet), the patches without
`leftover-edges` checked against `fixes.patched_tree`:

| Module | Bytes | SHA-256 |
|---|---:|---|
| gmcl_RTXFixesBinary_win64.dll | 2,001,408 | `f0e21da6a2b0eeda4094b0accc43114ce85125923ae1c289384f1e286d71fbec` |
| gmcl_RTXFixesBinaryMain_win64.dll | 1,993,216 | `eb02118effebfb90fef84f21d1160a4976f65049b36dc7f911425427cbc3fc66` |

The [offline test](../../../../../tools/tests/test_draw_cost.py.md) checks the complete files against both sides of the patch and
compiles and runs all of the above with MSVC.
