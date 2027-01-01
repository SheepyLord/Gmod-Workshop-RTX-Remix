# r20_blood_harness.lua

The interrupted landing also checks that an expired projection releases its
permanent stain slot without allowing another attempt inside the rate limit.

The server-delivery scenario checks that both the private screen marker and panel adapter are sent
before a multiplayer client tests their presence. This prevents a second Utilities shortcut.

An independent reference flight check requires at least half of the configured droplets to clear
a 12-unit body radius and fall 48 units within their lifetime. Engine motion is measured separately
in the PoC; the reference model is a conservative transport check, not an engine-equivalence claim.

Ragdoll scenarios preserve native forwarding and previous Lua effects, retain source blood colour,
infer flesh/alien surfaces, reject metal/bloodless bodies, handle client-only rays and deduplicate
cross-name events while retaining pellets. A world-landing case uses HitWorld with an invalid entity.
The `multi_hit` case checks overlapping sources, distinct nearby actors, changed creation ID, ray
origin, expiry, cleanup and an imported carrier with matching and stale source generations.
`owners` and `foreign` check reentrant queries, add-on registration,
rejected sprite creation and intentional culling. `opt_out` checks the game's filters, no-blood
codes and Source pass-through. `callbacks` verifies that switching and disabling invalidate late marks.
The `model_mark` case pairs an entity-less burst with the native bullet call and checks model tint,
normal and mode restoration. Controls cover a different point, stale frame, replaced actor, metal,
no blood, custom mode, engine error, unavailable material, model decals disabled and Source.
The `reported` case follows an anonymous burst through each dispatch order for claims,
fallbacks, full budgets, exceptions and successes. It checks one surface call per observation,
retention of the original decision and distinct actors, families, frames and pellets.
The `donor` case checks missing engine colour, explicit opt-out, metal and unknown surfaces.
The `emitter` case throws in construction, the first or third addition, a setter, cleanup and
the mist after an accepted liquid hit. It verifies exact charges and at most one stock
fallback. The `window` case delivers up to 160 simultaneous bursts followed by the surface
reports in the same order. All match and only the first 80 reach the provider.

LuaJIT harness for the real R20-C bootstrap, core, impact and menu files. Invoked by
`test_r20_blood.py <repo> <scenario>`: rolling budgets, exact stock forwarding, palette/quality
choices, cone directions, collision storms/map cap/toggle resistance, menu relocation and duplicate
include protection with optional parts present/absent. API doubles model particles, material tint,
time and normal effect data; no game is launched. Exit 0/PASS on success, nonzero assertion on failure.

`patterns_ahead`: an impact loads nothing in the middle of a frame; its patterns come one material at the end of each
frame, a stain waits for its own and is dropped by a cleanup of the map; one on an entity does not wait. The drops of a
colour share one material. Rainbow chooses once per impact and a change of palette reaches both.

`renderer`: RTX Remix and Source change places and every material is made anew, from the part's own `.vmt` files or from
what Lua created it with. The companion's real `_nativeloader_material_writes.lua` runs beside the blood files, and each
write is reported to it as the render guard does. For the default, a plain, the rainbow and the custom scheme every stock
decal, pattern and drop keeps its picture and colour through four changes; so do a scheme chosen and patterns first used
while Source draws, and the files' own values when the blood is switched off. The same materials without the values written
again are red (and the alien flesh untinted, also with the default scheme), so the scenario sees the loss.

Additional scenarios cover an already-loaded screen on both realms and a server-preloaded legacy
blood wrapper/hook set. External Lua blood droplets retain their recolour control, extra arguments
and disabled pass-through. Stock SP/MP blood amounts remain distinct after bounded scaling.

R21-A adds `stock_materials`: all original shapes in four families, twelve schemes, stock/flesh model
tints and textures, exact disabled restoration and a fresh baseline after external edits. Subrect
parents/stains remain untouched; variety off maps blood1 back to bo_blood1. Material doubles expose
shader/base texture/vector reads so restoration is exercised with non-white initial values.
The stock scenario returns distinct proxy wrappers with shared backing material state, matching
engine userdata aliasing. It checks restoration of a model material used by both a stock subrect
and the mixer, which must have exactly one original snapshot.
Texture doubles expose ITexture-style GetName, exercising filename snapshots and rebindings with
the same interface as the game rather than returning a raw string from GetTexture.
The shared model receives one restoration. Native visual QA, rather than the doubles, decides
which texture-binding calls are required by the RTX renderer.
During an enabled blue-to-violet change, the texture trace must contain only palette paints and
no baseline restoration. Master off still restores the originally captured texture and tint once.
