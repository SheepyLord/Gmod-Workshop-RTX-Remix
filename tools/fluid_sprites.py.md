# fluid_sprites.py

Makes the list of the game's own pictures of fire, smoke and steam, by the renderer's hash of each:
[`fluid/addon/lua/nlfluid/sprites.lua`](../fluid/addon/lua/nlfluid/sprites.lua.md). Beside something that it simulates the renderer leaves sprites with these pictures out.

```powershell
python tools/fluid_sprites.py --game "<PoC install>"            # writes the list
python tools/fluid_sprites.py --game "<PoC install>" --check    # is it still what the install gives?
python tools/fluid_sprites.py --game "<PoC install>" --systems  # every particle system of fire and smoke, and the materials that it draws
python tools/fluid_sprites.py --game "<PoC install>" --out <file>
```

- **Which materials:** those that the client's own effects draw (`MATERIALS`, by the names in `client.dll`), and those of the base game's particle systems of fire, smoke, steam and explosions
  (`SYSTEMS`: `fire_01.pcf`, `burning_fx.pcf`, `train_steam.pcf`, `rocket_fx.pcf`), with all that a system's children draw. Not what is to be seen beside a simulated fire all the same: sparks, stones, splashes, and
  heat that bends the light (`OTHER`).
- **Two lists:** what those systems draw, and what only the client's own effects draw ([why](../fluid/addon/lua/nlfluid/sprites.lua.md)).
- **Which picture:** the material's `$basetexture`, every frame of it, and its first three sizes. Some files say that the game is to begin with a smaller one, which
  *Texture detail* at Very High takes back by one: the flame sheet arrives with 1024 pixels on High and with 2048 on Very High, under two hashes
  ([RESEARCH.md](../docs/RESEARCH.md#what-the-client-knows-of-fire-smoke-and-explosions-30-december-2026-utc)). Sizes below 32 pixels are left out.
- **The hash:** XXH64, seed 0, of the top mip as the game uploads it: compressed blocks as they are, other formats as blue, green, red and alpha, with 0 for the alpha of a picture without any. The code for that is
  [`vtf_hash.py`](../skills/workshop-content-pack/scripts/vtf_hash.py.md). 23 of the 50 are in the runtime's list of particle pictures (`rtx.particleTextures` in the classic layer), which was read in the running game, and one more in another of that layer's lists.
- **Whose files:** loose ones under `garrysmod/`, then the archives `garrysmod`, `hl2_misc`, `hl2_textures`, `content_hl2` and `fallbacks`, in this order, as the game looks for them.

Reads the install and never writes there. Needs `xxhash`. It takes about a second.

**Exit:** 0 written, current or printed; 1 another list (`--check`), more than 256 pictures, or a file that is missing or is not what it should be (the reason on stderr). Materials without a picture are named, and are no error. Tested by
[`test_fluid_sprites.py`](tests/test_fluid_sprites.py.md).

Run it again when the game's files change, or when the add-on learns a new effect; commit the list.
