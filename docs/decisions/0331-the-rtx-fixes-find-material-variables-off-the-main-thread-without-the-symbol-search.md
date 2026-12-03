# 0331. The RTX fixes find material variables off the main thread without the symbol search

- **Status** Accepted 2026-12-03: the user's "Fix the GetTexture race in the native module too", after the report of
  the same day ([branch-gates-report.md](../handover/branch-gates-report.md)).
- **Scope** The RTX fixes' client module, both builds (`gmcl_RTXFixesBinary_win64.dll` for the x86-64 beta,
  `gmcl_RTXFixesBinaryMain_win64.dll` for the public, prerelease and dev branches): the fixes' twenty-second native
  patch, [render-thread-vars](../../packages/fixes/licenses/oversized-skinning/render-thread-vars/README.md). No Lua,
  loader or runtime change.

## Context

Measured in a copy of the public build (ADR 0329's report): with the fixes' module loaded and queued rendering on
(`mat_queue_mode 2`, what the user's settings pick), Lua's `IMaterial:GetTexture("$basetexture")` returned nil in
4-17 of about 4,000 frames, on any material, while the material's text still named the texture. No nil with the
module refused, none with `mat_queue_mode 0` all through, none without the package's add-ons. GMod's own Derma skin
reads its texture that way at each paint, so a menu bar, button or notification painted in such a frame raised
`lua/derma/derma_gwen.lua:14: attempt to index local 'tex' (a nil value)`; any add-on reading a texture could fail
the same way.

`IMaterial::FindVar` finds a variable by its name's symbol in the material system's symbol table
(`IMaterialVar::FindSymbol`). The Source SDK's `CUtlSymbolTable::Find` keeps the string it searches for in a member
of the table (`m_pUserSearchString`) while it walks its tree, and the multi-threaded table takes only a read lock
around it, so two threads searching at once can compare against each other's string and miss. The engine's own render
thread does not search: its shaders use `FindVarFast` with tokens that keep the symbol. The fixes' texture tracker
hooks the render thread's `IMatRenderContext::Bind` and `IDirect3DDevice9::SetTexture`, and looked up `$basetexture`,
`$basetexture2`, `$envmap`, `$detail` and `$bumpmap` with `FindVar` there (and the bind cache's `SamplerLookup` with
`FindVar` to check its `FindVarFast` answers); the material pipeline's categorisation, reached from those hooks, did
the same for its own names.

## Decision

- A header, `render_thread_vars.h`: `GMOD_MODULE_OPEN` records its thread, the game's main thread.
  `RenderThreadVars::FindVar(material, name, &found)` calls the engine's `FindVar(name, &found, false)` there,
  unchanged. On any other thread it walks the material's own parameters (`ShaderParamCount`, `GetShaderParams`):
  a name is compared as text with each parameter's `GetName()` until one matches, and from then on that thread
  compares the parameter's `GetNameAsSymbol()` with the symbol it learned. Reading a parameter's name or symbol
  never searches the table. An absent variable is null there, not the engine's dummy.
- Every material variable lookup in the module goes through it: 32 calls in the tracker, the material pipeline,
  ToPBR's material reading, the categorisation and the Lua material bindings, and the bind cache's two sampler
  reads, which keep `SamplerLookup` on the main thread only.
- Off the main thread the walk leaves out a material that is not precached yet: reading its texture would precache
  it there, and the engine's precache runs `FindVar` itself. The engine precaches it in its own `Bind`.
- `RenderThreadVars::FindMaterial`: the pipeline's and categorisation's retries ask for materials by name from the
  render thread, and `FindMaterial` loads a material the system does not have, naming its variables there. Off the
  main thread only a material `IsMaterialLoaded` reports is asked for (the slot after `FindMaterial` on both engine
  lines); seven calls go through it.
- An SDK-free regression and a test that no patched source calls `FindVar` or `FindVarFast` on a material directly.

## Consequences

- Measured in the copy of the public build ([branch-gates-report.md](../handover/branch-gates-report.md#the-fix-in-the-native-module)):
  the skin's texture read nil 44 times in 24,095 frames with the published module and twice in 88,106 with the
  patched one; a probe of eight materials, 23 times in 4,000 frames and 16 times in 44,000. No Lua error in those
  runs. A remainder stays, mostly in a map's first seconds, and needs the fixes (none in seven runs with the module
  refused); the fixes' model reload, the pipeline's processing, the player copy and Lua setters were ruled out, and
  its source was not found.
- On the x86-64 beta's engine (build 27102206) neither the published nor the patched module showed a miss in two runs
  each: the race is the public branch's engine's.
- On the main thread nothing changes. Off it, a material whose parameters are not set up yet (not precached) has no
  variables for the walk, where `FindVar` would have set them up from the render thread; the tracker's next bind of
  it, once the engine has precached it, finds them.
- A walk costs a few comparisons of small integers per parameter once a thread knows a name's symbol; a name no
  material of the session has is compared as text each time (`$basetexture2` on a map without blended displacements).

## Alternatives

- **Learn the symbols on the main thread with `FindVarFast` tokens**: the token's layout is the engine's, and its
  first use on any thread searches.
- **Take a lock around the tracker's lookups**: the main thread's lookups are the engine's and add-ons', which a lock
  of ours cannot reach.
- **Hide the Derma error in Lua**: only the skin, not the other readers of textures.
