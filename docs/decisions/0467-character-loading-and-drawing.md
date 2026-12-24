# 0467. Loading and drawing an imported character

Local trial on `codex/perf23`, 2026-12-23. Package only. Extends [0458](0458-what-is-done-in-the-frame-a-character-appears.md)
and [0460](0460-a-characters-pictures-come-before-it.md).

## Context

An imported character reduced the frame rate even after the loading pause. A controlled
single-player test separated four costs. Source converted textures on the main thread.
Both the client and the host classified the transparent parts of the model. The client
submitted a pose and new mesh data every frame. The server found the bodies that could
touch the hair and clothes every tick.

On a 131,429-vertex character, two threads spent about 1.56 seconds each in the same
alpha-mask constructor. These times overlapped. After the fit, loading the archive into
the operating system's cache added another 0.42 seconds. In steady play the actor had 58
Source bones, 630 model bones, 216 expressions and 83 material slots. Polling the slots
every eighth frame caused an extra half millisecond on those frames.

## Decision

- Read an existing materials archive in parallel with the fit for a spawn. A preview
  still waits for the mount. Limit abandoned previews and collect completed native jobs
  into the same bounded model cache. The shared runtime owns the destruction callback,
  which may outlive the module for one realm.
- Classify the alpha bytes of sixteen pixels together. Keep five rows of temporary
  coverage and preserve the wrap at every image edge. Preserve the original seven
  triangle samples and footprint test. The game still receives the original textures,
  material names and mip chains.
- Keep the full model in nanoem. The runtime's working copy retains the components of
  the additional UV set that can reach the renderer. The CPU skinning layout owns rest
  positions until an expression actually changes them. Reuse a held expression and
  restore just its affected vertices when it changes. A queued draw retains its own
  immutable result. The AVX2 path keeps the same arithmetic order, including fused
  operations, and still has the scalar fallback.
- Skip hardware skinning plans when the fixed-function renderer is known to reject
  them. In that renderer, an ordinary position, normal, colour and UV mesh can use
  those 36 bytes directly. The older path remains available with
  `mmdhl_compact_vertices 0`. A material that needs other attributes retains them.
  Cache topology by source vertex index and preserve first encounter order, winding,
  visibility and bone spans. A single dirty span needs no list of upload jobs.
- At each physics step queue only the pose entries that Source drives, including
  aliases. The simulated bones still use the original fixed step, solver, collision
  geometry and iteration count. The rigid sweep-and-prune world can omit a second
  tree used only for world ray queries. Spring and soft-body worlds keep it.
- Keep the scene's shape records in contiguous rows. The engine list continues to
  decide order. A lookup checks identity, and the regular shape validation still
  runs. Release unused shapes when capture ends. Classify nearby entities only
  once even where regions overlap. Recheck known carriers on the host, notice
  attachments immediately and revisit the remaining candidates over 32 ticks.
- Resolve the character's material adapter and live expression readers once per
  scan. Read every weight and keep per-slot overrides and custom adapters. Ask for
  a full native physics report only on a presentation error or a diagnostic request.
  Prepare lighting after establishing that a pass actually has geometry to draw.

## Consequences

The four native binaries and their two identity records form one build. In particular
the in-memory vertex layout changed. Never combine a module from the previous build
with this build's shared runtime. The format of existing imported models is unchanged.

The default geometry replacement rule identifies positions, indices and the geometry
descriptor. A custom rule that also identifies the stride can distinguish a compact
mesh. Its author can use the old layout by disabling compact vertices. Texture
replacement hashes do not depend on that stride.

The host still checks an explicitly invalidated list in full. Ordinary third-party
changes that give no notification and bypass the attachment API can take up to one
host sweep to appear. The client continues to use its existing sweep.

## Alternatives considered

Changing worker counts helped some scenes and hurt others. Delaying the creation of
an unused physics world moved a measurable cost to the first standalone body. Both
experiments were dropped. A different byte order for texture files reduced conversion
time in one test, but changed the archive's identity and complicated sharing and the
eye texture cache. The local package retains the original files.
