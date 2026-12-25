# test_rtx_water_look.py

Checks RTX Water's look data against water's physics ([ADR 0397](../../docs/decisions/0397-rtx-water-looks-like-water.md)).

RTX Water keeps each water type's material twice: in `lua/rtx_water/cl_data.lua`, which its native core gives the
Remix API, and in its Remix mod layer `rtx-remix/mods/rtx_water/materials.usda`, which the map's own water faces and
Lua's meshes get through their tag textures. The test reads both from `packages/fixes`:

- **The two copies say the same:** for each of the 18 (water type, wave pattern) tags, the mod layer's material has
  the type's transmittance colour, measurement distance and index of refraction, and the wave pattern's normal map
  (none for Calm).
- **No water type is clearer than pure water:** each type's colour, decoded from sRGB as the runtime decodes it,
  absorbs at least pure water's 0.34, 0.0565 and 0.0092 per metre at 650, 550 and 450 nm (Pope and Fry 1997; 3 % below
  for rounding).
- **No wave layer scrolls slower than water's slowest wave:** each normal layer's motion times its repeat is at
  least the minimum phase speed of capillary-gravity waves, (4 g sigma / rho)^(1/4) = 0.231 m/s, 12.1 units a second.

- **The sun behind a splash comes through it:** with the sun 20 degrees beside the line of sight, the spray's material
  (`w_spray`) passes on at least as much of its light as a white sheet that lets half of it through, by the renderer's own
  formula for thin surfaces.

## Usage

```powershell
python -I -m unittest discover -s tools\tests -p test_rtx_water_look.py
```

`tools\test.ps1` runs it with the other Python tests.

## Inputs, outputs, exit codes

Reads the two files above; writes nothing. Exit code 0 when every check passes, 1 otherwise (unittest).
