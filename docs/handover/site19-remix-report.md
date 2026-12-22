# Site 19 Gamma Final RTX

> Status on landing (2026-12-21): the package of 2026-12-04, kept as a record. The Workshop item 3850506859 has had its
> textures in `.usdz` archives since 2026-12-05 ([usdz-textures-report.md](usdz-textures-report.md)) and has held a remake of
> the whole pack since 2026-12-08.

2026-12-04, Codex. Local map package built from the `main` checkout at `163891f0`. The build inputs and evidence are under `out/site19-rtx`.

## Map and content

The target BSP is `rx_site19_cn_gamma_final` in `[RXSEND Content] New Map` (3403962053), with 44,655 faces. Its cubemap-patched VMTs and prop models resolve through two additional Workshop GMAs. The package uses 214 source textures from `[RXSEND Content] New Breach Map Props` (3604884432) and 12 from `[RXSEND Content] Breach Map Props` (3404471476). The resolver prefers the newer prop archive for duplicate paths. The original Workshop items provide the map, its models and their Source materials.

The build uses the repository's [map PBR skill](../../skills/remix-map-pbr/SKILL.md) and Claude's Atmospheric House pipeline at `b9e40cd` in its offloaded GPL-2.0 worktree. The tool copy, extracted assets and derivatives stay under ignored `out`. PBRify inferred 77 selected sets locally. The remaining 149 use source bumps and local normal and roughness processing. The archive has 245 material hash entries for 226 source textures. Its 691 block-compressed DDS files have full mip chains. Color reaches 1024 pixels, normals 512 and roughness 256. The replacements use normal detail without a height pass. Particles, transparent shaders and gameplay displays use their source material paths.

## Performance profile

The single-player map add-on enables the fixes' PAS path, bounds the legacy lightupdater when applicable, and raises Light2RTX startup batches to at least 12. The map has 12,947 BSP visibility clusters. The median potentially visible set is 91 clusters and the median potentially audible set is 369. PAS retains nearby rooms for reflections and indirect lighting. The addon responds to sky changes and releases its settings at map shutdown. An independent sky preset exposes the mapper's sky with its scale-16 3D skybox.

## Package and checks

- The initial benchmark package was a 187,798,308-byte native-loader content package. Its SHA-256 was `305b89f69494d7be58522563fc1808b1f1455121a1a7e3542dc6e9fc52c4f02a`.
- The archive's full CRC check, `nlctl manifest`, and Workshop pack validation passed. The archived USD layers reference exactly the DDS files in the archive. `out/site19-rtx/archive-verification.json` records DDS formats, mip levels and limits.
- The PoC mounted the map and both prop packs. The tour recorded zero Lua errors, and Remix reported zero unlisted textures. All 194 source textures observed in the upload probe matched their predicted hash. The probe had no upload for the other 32 sources.
- Light2RTX created 3,448 lights in 288 batches after deduplication. `out/site19-rtx/qa/packaged` holds its console log, performance pilot and 14 test captures. `out/site19-rtx/screenshots.zip` holds ten selected 1920×1080 JPEGs under 1 MB each.

## Final PoC benchmark

The initial GMA was installed temporarily for this run. The same PBR and sky settings were held across the whole-map and PAS samples. Each five-second sample followed a move to a different BSP cluster and a return to the camera, so Source refreshed its visibility cache. The RTX 5090 ran at 1920×1080 with frame generation disabled. Both modes were sampled with the window unfocused. P99 is the 99th percentile within a sample, then the median across repeats where available.

| Camera | Whole-map median | PAS median | Whole-map P99 | PAS P99 |
| --- | ---: | ---: | ---: | ---: |
| Gate B lower | 416.1 ms | 6.8 ms | 433.9 ms | 11.9 ms |
| Containment 914 | 393.6 ms | 5.8 ms | 436.6 ms | 11.3 ms |
| Lower chamber | 410.0 ms | 5.4 ms | 436.2 ms | 11.0 ms |
| Checkpoint | 390.0 ms | 7.1 ms | 421.0 ms | 12.3 ms |

The median across the four camera medians was **401.8 ms with the whole map drawn and 6.3 ms with PAS**. The repeated whole-map medians varied by up to 16.5 ms and the repeated PAS medians by up to 0.21 ms. With the package's default night sky, the extra Containment 914 run measured 5.1 ms median and 10.2 ms P99. The sky switch kept PAS active. The benchmark quit normally with zero Lua errors and the temporary test payload was cleaned up. The base map emitted warnings for cubemap variants referencing two missing glass materials. The package uses the map's own glass material paths.

`out/site19-rtx/performance.json` records every sample and the partial repeat spread. The matching runtime log contains a 3.06-second Remix mod import and no missing DDS references. The benchmark material toggle produced the same-camera comparison in `out/site19-rtx/pbr-comparison.jpg`. This toggle covers all enabled Remix material replacements in the PoC.

A scratch `nlctl apply` installed the same GMA, `nlctl status --verify` reported zero file drift, and `nlctl uninstall` removed it. The updated package below uses the same map and both installed content packs.

## Metallic and roughness follow-up

The updated local GMA adds 20 metallic masks and retunes the corresponding roughness maps for tread plate, painted lab walls, crates, pipe fittings and other mixed surfaces. The masks use reviewed Source specular data and texture colors to distinguish their exposed hardware from paint and grime. The SCP-205 printed sign now uses dielectric shading.

The package contains 225 BC5 normal maps, 224 roughness maps and 20 metallic maps. Each packed normal stores two components. The Remix opaque material shader samples the red channel separately for roughness and metallic, so those maps use separate BC4 textures capped at 256 pixels with full mip chains. Scalar constants cover uniform materials. The net archive size increase is 740,498 bytes. Archive comparison isolated the file changes to the new metallic maps, updated roughness maps, the material layer and package metadata.

The intermediate 188,538,806-byte GMA is archived under `out/site19-rtx/qa/pre-expanded`, with SHA-256 `4e40be9b2518b1d111ff808098f79a0339ece433cae54b8847fe55884a131f35`. All 717 archive CRCs and the manifest passed. The USD references all resolve and each BC4 metallic mask decodes with varying values. A scratch loader upgrade from the initial GMA deployed generation 2 with zero file drift and verified removal afterward.

The PoC loaded the map with both prop packs and the updated package. A five-second Containment 914 smoke sample had a 6.4 ms median at 1080p with PAS on and frame generation off. `out/site19-rtx/qa/metallic-followup` contains the game logs and wall and tread-plate captures in beauty, roughness and base-reflectivity views. An unavailable client function stopped the first capture probe. The corrected probe completed the views in the same session. `out/site19-rtx/pbr-channels.jpg` shows four archived material sets.

## Expanded mesh-contextual PBR pass

The latest local GMA expands the pass from 226 to 1,272 texture sets. It resolves the active skin-slot assignments of the compiled prop meshes. Of 1,179 readable model material tables, 225 models yielded UV triangles in the detailed pass. That pass produced 317 atlas coverage masks and constrained 34 metallic masks to the sampled islands. The material treatment uses the Source surface properties, assigned mesh and skin, original bump and reflection masks, and the appearance of the surface. Bare steel gets higher reflectance and tighter highlights. Painted housings and dusty concrete get separate roughness and relief, and glazing gets its own optical materials. The normal review softens extreme relief angles on 95 surfaces, particularly on stamped tread plate and printed indicators.

Gamma Final reuses props baked for Site 19 Alpha, Beta and Delta. The three sibling BSP packs installed with the map were checked for loose cross-references. The reused props' sources came from the installed RXSEND content archives, and the package covers 102 of those referenced texture sets. The Workshop audit also resolved 29 previously missing model paths from Breach SCP, Breach Items and SCP Model Content. The PoC mounted those items, both prop packs, Breach Misc and the map. The `.vmt` fallbacks for two missing glass paths restored the intended glass material routing in that session.

The GMA contains 1,335 material hash bindings and 3,946 unique DDS files. The maps include 1,257 normals, 1,198 roughness maps, 108 metallic masks, 110 emissive masks, eight glazing transmittance maps and two shallow tread displacement maps. Color and normal maps reach 2K and 1K respectively on prominent surfaces. The scalar maps use compact BC4, and full mip chains support runtime streaming. The shared inset lamp lens uses the map's original dynamic color path. Its housing has a separate material assignment.

The final 1,740,179,640-byte GMA is `out/site19-rtx/rx_site19_cn_gamma_final-rtx.gma`. SHA-256 `84563107ddfb042513b4ff0bba3ebbc6a478cfabd77baed4e6c295c86121a821`. Packed validation checks all 3,954 entries and exact USD-to-DDS references. An upgrade from the intermediate GMA to the expanded test build installed through the native loader with zero drift and removed cleanly.

The full PoC tour checked 21 views of the expanded build, including roughness and base reflectivity. All 100 observed source texture sets matched their packaged hashes, including 70 of the reused-map sets. The archive loaded every DDS reference. The first mod import took 17.26 s. The map's two missing glass-fallback warnings cleared. The tour exited normally with zero Lua errors.

| Camera | Expanded PAS median | P99 |
| --- | ---: | ---: |
| Gate B lower | 6.90 ms | 12.32 ms |
| Containment 914 | 5.60 ms | 11.50 ms |
| Lower chamber | 5.22 ms | 11.16 ms |
| Checkpoint | 7.48 ms | 13.53 ms |

The median across the four views was 6.25 ms at 1920×1080 on an RTX 5090 with frame generation off. The initial package measured 6.28 ms in the four-view PAS comparison. Both use the same PAS profile. Keep `out/site19-rtx/expanded-performance.json` with the raw tour evidence. `out/site19-rtx/expanded-pbr-comparison.jpg` shows the same camera positions in the previous and expanded passes. `out/site19-rtx/screenshots-expanded.zip` contains ten in-game JPEGs.

The final alarm-lens smoke test restored the map-controlled red lamp at the same laboratory view. The exact delivered archive loaded 1,335 materials and all 3,946 DDS references in 18.02 s, completed the capture and quit normally. At Containment 914 it measured 6.12 ms median and 11.34 ms P99 with PAS active and frame generation off. The final comparison uses the corrected laboratory-wall capture.
