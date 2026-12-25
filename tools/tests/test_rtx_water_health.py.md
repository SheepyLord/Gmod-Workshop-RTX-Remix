# test_rtx_water_health.py

GitHub issue 46 ([ADR 0429](../../docs/decisions/0429-rtx-water-keeps-the-maps-water-faces-undrawn.md)): grey, noisy
water on every map, the map's own water faces drawn over RTX Water's surface as the hide tag's noise. RTX Water now
keeps those faces undrawn with their materials' no-draw flag while it draws the water itself, instead of only binding
a tag whose hash Remix is asked to hide; it tries again the texture categories Remix refused; and a self-check reads
each tag file as the game loads it against the CRC-32 `cl_data.lua` records, and names other add-ons that carry RTX
Water's files. And water is calm (mirror flat) unless the player or a map's profile asks for waves, the user's request
of the same day ([ADR 0430](../../docs/decisions/0430-rtx-water-is-calm-by-default.md)).

```powershell
python -I -m unittest discover -s tools\tests -p "test_rtx_water_health.py"
```

`WaterHealthTests` unpacks RTX Water's stored tag VTFs into a temporary folder and runs
[`rtx_water_health_harness.lua`](rtx_water_health_harness.lua.md) under LuaJIT (skipped without it) for each
scenario: the CRC-32, the package's tags, an old copy of a tag and where copies are, the faces not drawn and drawn
again, categories tried again after a refusal and after an error, an earlier map's hidden water put back with RTX Water
off, and Calm as the default waves. The scenarios `faces`, `categories`, `recover` and `calm` fail on the RTX Water
published before these changes.

Only `crc`, `tags_ok` and `tags_copy` need the texture bytes. They share the
[tag reader](test_remix_tag_textures.py.md) and skip on a local checkout with only Git LFS pointers.
GitHub Actions must have the bytes. The six remaining scenarios run in either checkout.

**Inputs:** RTX Water's Lua and tag textures in `packages/fixes`. **Writes:** a temporary folder, removed afterwards.
**Exit:** unittest's.
