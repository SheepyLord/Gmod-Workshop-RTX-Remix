# ADR 0796: Surface PBR v2 — Strict Source PBR Fidelity, Vivid Per-Texel Maps, Full Remix Channels, and 4 GiB BC4/BC5 Cache

- **Status:** Proposed (2027-01-02)
- **Supersedes (in part):** [ADR 0672](0672-surface-pbr-from-names-and-pictures.md)

## Context

In-game testing of Surface Material (PBR) v1 on Garry's Mod RTX exposed four major visual and storage failures:

1. **False community-PBR detection corrupted real Source PBR assets:**
   - Standard Source Phong character models using `*_e` exponent textures and `$alphatest 1` (e.g., Silver Palace
     Alf) were misclassified as BlueFlyTrap PseudoPBR (`format_bftpseudopbr.cpp` + `surface_vmt.h`). Cutout alpha
     (`255`) was interpreted as `metallic = 1.00` across clothes and stockings, roughness was crushed to `0.19–0.30`,
     and translucent glass was emitted as `metallic_constant = 0.9` opaque mirror.
   - Standard CS:GO / ARC9 Phong weapons using `Arc9EnvMapTint` with `*_exponent` (without `_rgb`/`_e`/`pbr/`) were
     misrouted to MWB PBR (`format_mwbpbr.cpp`), producing `roughness ≈ 0.15` and `metallic ≈ 0.01` ("toy plastic").
2. **Authoritative Source PBR parameters were ignored:** `surface_vmt.h` and `surface_maps.h` ignored
   `$phongexponenttexture`, `$phongboost`, `$phongfresnelranges`, `$phongalbedotint`, `$phongwarptexture`,
   `$envmaptint`, `$parallaxmap`, `$selfillummask`, and `$envmapsphere`, while mixing synthetic luminance gradients
   onto real author normal maps and banning dark gunmetal (`lum < 0.30`) from becoming metallic.
3. **Non-PBR and character surfaces looked flat and invisible:** Bump-less characters were skipped entirely, the
   128×128 18-family head was collapsed to one global scalar class, roughness was pulled toward `0.70`, and Remix
   `AperturePBR_Opacity` height/POM, emissive, anisotropy, and thin film channels were unused.
4. **512 MiB disk limit + uncompressed legacy DDS:** Real play sessions routinely exceeded 512 MiB while legacy ToPBR
   wrote uncompressed 2048 px RGBA8 DDS files (21.3 MiB per map).

## Decision

1. **Strict community format detection:** Require real BFT markers (`$blendtintbybasealpha 1` + dark `$color2` without
   `$alphatest`, or stacked `$translucent` + `$phongalbedotint` + mid-grey `$color2`/`$additive`/BFT fresnel, never
   glass) and require MWB texture naming (`_rgb`, `_e`, `pbr/`) alongside `Arc9EnvMapTint`. Route translucent glass
   cleanly to the glass handler.
2. **Authoritative Source PBR extraction:** Parse and apply `$phongexponenttexture`, `$phongboost`, `$phongalbedotint`,
   `$phongfresnelranges` (F0 metallic detection), `$envmaptint`, `$phongwarptexture` (steel/metal warps, enabling dark
   gunmetal), `$parallaxmap` + `$parallaxmapscale`, `$selfillummask` + `$selfillumtint`, and `$envmapsphere` +
   `$envmapmode`. Never smear synthetic albedo gradients over author bump maps; preserve author normal/exponent
   resolution up to 2048 px.
3. **Per-texel spatial multi-material PBR & full Remix channels:** Evaluate the 18-family segmentation head per texel,
   convert bump-less character clothing while protecting faces, eyes, and skin (`Class::Skip` / `Class::Skin` +
   per-texel skin mask), add `stockings` and `gem` classes, emit calibrated POM `height_texture` + `displace_in`
   (`0.0008–0.008`, strictly on tiling world masonry/floors or explicit `$parallaxmap`), `emissive_mask_texture` +
   `enable_emission = 1`, `anisotropy_constant`, and `enable_thin_film`. Add `rtx_pbr_style` (`0` Subtle / `1` Vivid /
   `2` Aggressive) and `rtx_pbr_height` (`0..2`).
4. **4 GiB / Auto BC4+BC5 cache:** Compress legacy ToPBR normals to DX10 BC5 and roughness/metallic/height to DX10 BC4,
   omit `_r.dds` when roughness is uniform, and raise `rtx_pbr_disk` default to `4096` MiB (`0` = auto 5% of free space
   clamped to 2–16 GiB).

## Consequences

- Silver Palace Alf, ARC9/CS:GO weapons, vanilla maps, and non-PBR characters render with clear path-traced material
  separation while using 4×–8× less disk space per map and zero skin/eye regressions.
- Cache stamp version bumps to `surface-3`; older `surface-2` files are cleanly superseded without disturbing user-edited DDS files.
