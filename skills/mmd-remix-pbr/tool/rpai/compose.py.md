# compose.py

Turn one albedo texture into Remix-ready PBR maps.

1. Albedo: the original image from the PMX folder (never the game's VTF), AI
   upscaled when it is smaller than ``max_size``. A low-frequency colour fix
   puts the source's colours back under the AI detail, as PBRify's
   "Color Fix" chain does, so painted anime colours do not drift.
2. PBRify generates DirectX tangent-space normals, roughness and height from
   the albedo at the final size.
3. The texture-space class map scales each generated map per texel: base
   roughness and metallic come from the class, the AI roughness keeps only its
   local variation, normal strength fades to flat on faces and eyes. Classes
   with an ``emissive`` weight (iris, eye white, highlight) get an emissive
   map: the albedo's own colour times that weight. Classes with ``delight``
   (skin) have the shading painted into the albedo softened (``delight()``).
4. Normals are re-encoded as Remix's hemispherical octahedral format.

Steps 1-2 are cached in ``work/<model>/raw``, so changing class parameters
re-composes in seconds instead of re-running the upscaler (minutes per sheet).

Authored maps beat the AI: companion files found by name (``X_BaseColor`` with ``X_Normal``,
``X_Roughness``, ``X_Metallic``, ``X_Height``) and, since 2026-11-03, the per-texture ``rough_map`` /
``metal_map`` settings (``extra_authored``) for sheets whose names carry no such suffix (converted game
textures, ``scripts/ue_toon_maps.py``). With a normal map (authored or the per-texture
``normal_map``) and an authored roughness, the AI stage is skipped for that sheet.

A game's maps can take detail and per-class limits (2026-12-01; tool README, "The game's own maps" and
"Fabric detail over a game's maps"). ``authored_normal`` and ``relief_normals`` take an authored normal
map's Y convention from the texture's ``normal_convention`` instead of measuring it. With ``ai_detail``
(``load_or_make_raw(keep_ai=True)``) the AI stage runs beside the authored maps and its maps are kept
(``RawMaps.ai_normal``, ``ai_rough``). ``compose_maps`` reads the class keys ``normal_ai`` (the AI's
relief added over an authored normal, in slope space), ``grain`` with ``grain_scale`` and ``weave`` with
``weave_period`` (a procedural textile grain and plain weave: ``grain_height``, ``weave_height``; each
value is the median slope it adds, ``unit_slopes``), ``weave_rough`` (thread crests smoother than the
valleys) and, over an authored roughness, ``rough_ai`` (the AI's variation around the class mean),
``rough_max`` (a cap) and ``rough_own`` (the class's own ``rough`` blended over the map, 0-1). A class
without these keys composes as before.

Each material its own level over a game's maps (2026-12-01, the Wuthering Waves pack; tool README, "Contrast and
patterns over a game's maps"): over an authored roughness, ``rough_level`` moves a class's median on the mesh to that
level and ``rough_gain`` scales the map's variation around it (both blurred at class borders like every class
parameter), and ``rough_min`` sets a floor. A texture's ``pattern_map`` (``extra_authored`` kind ``pattern``: a
height stored as ``128 + 32 * h``, ``RawMaps.pattern``) is raised by the class key ``pattern`` (the median slope it
adds where the pattern is, ``pattern_slopes``) and shown in the sheen by ``pattern_rough``; ``rough_min`` applies
last, after every sheen. Metallic is blurred 0.5 texel at class borders, not 1-2 like the other parameters, so thin
metal lines stay wholly metal (rpai 0.1.1). An f0 lift that leaves the albedo unchanged (a sheet without texels of the
class) no longer publishes an albedo.

Part of the `mmd-remix-pbr` skill ([SKILL.md](../../SKILL.md)); the full method and every option are in [tool/README.md](../../tool/README.md).

Run with the rpai venv's Python (`%USERPROFILE%\.rpai\venv\Scripts\python.exe`).

## Side effects

Writes the generated maps under the model's work folder (`raw/` cache and final PNGs) and removes stale cache files of the texture it recomposes.

## Exit codes

None: a library module, imported by `rpai` (`tool/rpai/cli.py`), not run on its own.
