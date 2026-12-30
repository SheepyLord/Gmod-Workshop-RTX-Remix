# sprites.lua

**Made** by [`tools/fluid_sprites.py`](../../../../tools/fluid_sprites.py.md) from the base game's files; do not edit. Returns the renderer's hashes (`"0x..."`, sixteen digits) of the pictures
that the game's own fire, smoke and steam are drawn with, with the texture's name beside each as a comment. Hashes and names only, no picture. Two lists:

- `systems`: what particle systems of fire, smoke and steam draw: map fires, burning things, wrecks.
- `effects`: what only the client's own code draws, for explosions, trails, chimneys, steam jets and smoke grenades. Two of these pictures are the dust of a bullet in a wall as well.

[`sources.lua`](sources.lua.md) hands the first list to the renderer before the first source, and both while something of the second sort is simulated and for five seconds after a blast. So one sees bullets raise dust beside a fire. Beside a source or a blast that the renderer simulates, sprites with these pictures are not drawn in RTX. A picture that
the list lacks stays visible inside the simulated fire; one that it has too much vanishes near one. At most 256.
