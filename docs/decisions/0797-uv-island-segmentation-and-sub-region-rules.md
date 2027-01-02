# ADR 0797: UV-Island Topology Segmentation and In-Game Declarative Sub-Region PBR Rules

- **Status:** Proposed (2027-01-02)

## Context

Many Garry's Mod character, weapon, and prop models pack multiple distinct physical materials (fabric, leather boots,
gold trim, metal buckles, bare skin) into a single base texture atlas without Source PBR maps. Assigning a single
global surface class per texture cannot separate those materials, and naive texture-space gradients bleed dark UV
gutters across UV seams.

## Decision

1. **Native `.mdl`/`.vvd`/`.vtx` UV-island extraction (`surface_uv.h`):** Parse LOD-0 triangles for model materials in
   pure bounds-checked C++17, cluster connected UV shells via Union-Find, sort deterministically by descending UV area
   (`1..N`), pad unmapped UV gutters (`PadImageGutters`) before normal/roughness filtering, and stabilize per-texel
   neural family predictions within each UV shell (60% texel + 40% island mean).
2. **Declarative sub-region rules (`surface_regions.h`):** Store compact per-texture overrides in
   `~gmod_topbr/surface_regions.json` (a few KiB total, never raw mask bitmaps) supporting ordered rules by `island`,
   `hsv`, `island_hsv` (magic wand inside a UV shell), `rect`, or `all`, overriding class preset, roughness, metallic,
   normal strength, height/POM, anisotropy, thin film, emissive, or `original` (skin/face protection).
3. **Interactive in-game editor:** Expose path-validated native bindings (`InspectTextureUV`, `SampleTextureHSV`,
   `GetRegionRules`, `SetRegionRules`, `ClearRegionRules`) and a client Derma Sub-Region Editor (`rtx_pbr_regions`,
   3D crosshair ray-to-UV `rtx_pbr_uv`, 2D texture canvas with UV island outlines & HSV color picker) that hot-reloads
   the edited material in-game within ~1 second.

## Consequences

- Multi-material models get clean UV-island coherence automatically, zero gutter bleed halos, and full sub-region
  control in-game with negligible disk footprint.
- All paths from Lua pass `LuaPathPolicy::RelativePath` and bounded size/count caps (<= 64 rules/texture, <= 64 KiB JSON).
