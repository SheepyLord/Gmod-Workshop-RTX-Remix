# surface-pbr-v2

GPL-2.0 patch #35 on top of `garrys-mod-rtx-remixed` implementing **Surface Material (PBR) v2**:

- **Strict Source PBR & community format detection**: stops false-matching standard Source Phong models with `*_e`
  exponent maps (such as Silver Palace characters) as BlueFlyTrap PseudoPBR and stops false-matching standard
  CS:GO/ARC9 Phong weapons (`Arc9EnvMapTint` + `*_exponent`) as MWB PBR; routes translucent glass names cleanly to
  the glass handler instead of BFT metallic.
- **Full Source Engine PBR extraction**: parses `$phongboost`, `$phongalbedoboost`, `$phongalbedotint`,
  `$phongfresnelranges` (F0 metal), `$envmaptint`, `$phongwarptexture` (steel/metal warps), `$parallaxmap` +
  `$parallaxmapscale`, `$selfillummask` + `$selfillumtint`, `$envmapsphere` + `$envmapmode`, and preserves author
  normal/exponent resolution up to 2048 px without smearing synthetic albedo gradients over author bump maps.
- **Per-texel spatial multi-material PBR & full Remix channels**: uses the 18-family segmentation head per texel
  (instead of collapsing to a single global class), unlocks bump-less character clothing while protecting faces/eyes/skin,
  adds `stockings` and `gem` classes, calibrated POM `height_texture` + `displace_in` (0.0008–0.008 on tiling world
  masonry/floors only), `emissive_mask_texture` + `enable_emission = 1`, `anisotropy_constant`, `enable_thin_film`,
  and `Subtle` / `Vivid` / `Aggressive` style presets.
- **4 GiB / Auto BC4+BC5 cache**: compresses legacy ToPBR normals/roughness/metallic/height to DX10 BC5/BC4, omits
  uniform roughness DDS maps, raises default disk limit to 4096 MiB (`0` = auto 5% of free space clamped 2–16 GiB).
- **UV-island segmentation, model-aware refinement & declarative sub-region rules** (`surface_uv.h`, `surface_regions.h`):
  parses `.mdl`/`.vvd`/`.vtx` for deterministic UV island IDs and bone-weight hints (`head`, `hands`, `feet`, `legs`,
  `torso`), runs automatic 5-stage UV-aware refinement (`RefineMapsWithUV`: bone-weight skin/hair/boot priors, small
  accessory island metal coherence + large cloth despeckling, same-island RGB-guided joint bilateral edge snapping,
  polished-metal grain suppression, 6-pass output PBR gutter dilation, and UV-seam-safe normal gradients), persists
  `~gmod_topbr/surface_regions.json` rules (UV island, HSV color, UV island + HSV magic wand, UV rect, leave-original
  protection), and exposes Lua bindings (`InspectTextureUV`, `SampleTextureHSV`, `GetRegionRules`, `SetRegionRules`,
  `ClearRegionRules`).
- **Cross-GPU DINOv2 DirectML bridge** (`surface_gpu.h`): dynamically loads native `448×448` `rtx_surface_gpu.dll` when
  installed and enabled (`rtx_pbr_gpu`), fusing full-res neural normals + resolution-invariant `-∇gpuHeight` bevels +
  native high-pass micro-detail, releasing VRAM on idle (`0 MiB`), and falling back transparently to CPU `rtx_surface_net.dat`.
