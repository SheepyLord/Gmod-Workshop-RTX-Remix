# 0513. What the texture tracker costs a repeated draw

Date: 2026-12-23. Status: accepted. Native patch: `draw-cost`, the RTX fixes' twenty-ninth. Builds on ADR 0281 (the bind
cache), 0297 (what may be pinned) and 0331 (no symbol search off the main thread).

## Context

The RTX fixes' client module watches `IMatRenderContext::Bind` and `IDirect3DDevice9::SetTexture` on Source's render thread to
learn which texture belongs to which material. A sampled profile of gm_csgoagency put more than half of the module's time into
one function, `RenderThreadVars::Walk`: at every bind the tracker looked for `$basetexture2` in the material's parameters. As
long as no material of the map has a parameter of that name, its symbol is unknown, so the text of every parameter, a hundred
and more, was compared, and each `IMaterialVar::GetName` takes the lock of the engine's symbol table. A bind of the same
material as before cost the same again, and every texture went through the whole decision.

Earlier shortcuts in this place caused crashes and wrong pictures by outliving what they described (ADR 0281, 0297, 0331).

## Decision

Only things that cannot change behind the tracker's back are remembered, each with the reason why:

1. **Symbols that are other names.** The engine's symbol table only grows; a symbol means one name while the game runs. Each
   parameter's text is compared once per thread and wanted name.
2. **The place where a name was last found.** A hint: the parameter at that place says its symbol at every use.
3. **What a shader declares itself.** A material's list is made in one go, and made anew when the material is loaded again or
   gets another shader: first all of the shader's own parameters in the shader's order, then what the file adds. A name the
   shader does not declare can only be among the rest, a handful. The first material of a shader is compared with the shader's
   own list in full; a material that does not end that part with the same parameter is searched whole. Forgotten with the
   tracker's epoch.
4. **The facts of a material or texture by its address**, while the tracker holds a reference on it. Nothing else can lie at
   that address then, and a resource gets its name and group in its constructor only. Whoever lets a reference go first raises
   the slot's serial, then a count that every reader compares, and only then releases it.
5. **The size of an accepted D3D texture.** Level zero never changes size, and the tracker holds the texture for the epoch.

A texture the tracker accepted before then takes a short path. It still asks the engine, at every draw, for the current
material, the texture its sampler holds now, that texture's error state and its size. Everything else (a new texture, a
conflict, a detail stage) goes through the old code, unchanged.

**`$basetexture2` is looked up when a texture arrives on the second stage, not at the bind.** In between, a material proxy can
change which texture the parameter holds; the parameter itself appears or vanishes only when the material is loaded again or
gets another shader. Off the main thread, a material that is set up by that very bind also has no parameters before it. In
both cases the tracker now sees the texture in that draw instead of the next one. It never read the answer before a texture was set, and no proxy of
this project touches the parameter.

The main thread uses the same search as the others when the game renders on one thread. Where there is no list yet (a material
that is not set up, a part of a material page whose page is not), it asks `FindVar`, which makes one.

## Consequences

- In a scene with 600 props the module took 1.7 ms of the render thread a frame instead of 5.6 (sampled in one launch on a busy
  computer; the old side was a development switch that imitates the released module).
- `rtx_texture_bind_cache_check 1` also checks the short path: it runs on a copy of each draw's state beside the full one.
- The tracker's own source now has a test without the game: `tests/tracker_world` stands in for the engine, with materials,
  parameters and textures that come and go at recycled addresses. The released and the new tracker have to do the same there.
- Not changed: `RTX_SetEyeTexGenState(0)` before each studio group, eight device calls. It also sets the address modes of two
  samplers. Whether the device already holds them cannot be known without two more device hooks, and asking costs as much as
  setting: the renderer returns from an unchanged state after its lock and one comparison.
