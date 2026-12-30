# 0672. Surface PBR from names and pictures, on by default

Supersedes [ADR 0229](0229-topbr-takes-the-maps-own-surfaces-unless-the-player-widens-it.md) (ToPBR's range) and the world
part of [ADR 0091](0091-automatic-pbr-fallbacks.md). The user, 2026-12-29: "Look into the current toPBR conversion heuristics …
smartly improve the material quality, optimize the VRAM, RAM and disk usage, to a stage we can make it default on"; 2026-12-30:
"a null assignment is better than incorrect assignment, avoid making everything look glossy".

## What was wrong

On gm_mall the old conversion published 55 of 223 drawn materials, 13 with relief and 7 with a roughness texture, 83 MB of
uncompressed files, and the picture hardly changed: it looked only at materials with a bump map, phong or a reflection, wrote each
file as BGRA8, kept every texture in memory at full size and started when a surface was first drawn.

## Decision

- **Every opaque surface is looked at.** What it is made of comes from its names first (the material's, its texture's, folders,
  `$surfaceprop`, the model's), then from its picture ([ADR 0673](0673-a-small-network-judges-pictures.md)). 36 kinds of
  surface each have a recipe: where roughness may lie, how strong the relief is, whether metal is possible at all.
- **Doubt shrinks everything towards what the game shows** (roughness 0.7, no metal, flat). Metal and polish need strong
  evidence; painted, dirty and mixed surfaces stay dull; metal inside a sheet of several substances only where the picture shows
  it. A person's clothes and skin are taken only when their author supplied a normal map.
- **Relief** is the gradient of six brightness bands of the texture, added to the author's bump map where there is one. Measured
  against a published upscaler's normals it is as close as a trained small network (3.5 degrees), for 2 ms a texture.
- **Texture hashes are computed** the way Remix computes them (XXH64 of the top mip as Source uploads it; 183 of 185 right on
  gm_mall), so a map converts while it loads, from its own list of materials and models, and is finished before its first picture.
- **Small and streamed:** BC5 and BC4 with mips, at most half the texture's size (512, or 1024 for large ones; 256 and 1024 to
  choose), no preloading. The game's own colour texture is never copied. Files are named by everything they were made from and
  used again on the next visit; a limit on the disk removes those of maps not visited lately, also after a setting has made new ones.
- **The game's Texture detail** at Medium or Low uploads a smaller size of most textures, which Remix knows by another hash. An RTX start sets it to
  High ([ADR 0425](0425-texture-detail-raised-to-high-for-an-rtx-session.md)); when the player lowers it again, the same maps are published for those hashes too.
- **Nobody's file is lost.** Every file carries a hash of itself, and only one that still matches it is ever removed. The older
  world conversion's files (up to 1 GB) have none, so nothing can prove that nobody has edited one: they stay until the player clicks **Delete what
  other maps left**, whose help names them. Then one goes only if its name with the id of its source, the header word for word and its size
  are that conversion's, and if every smaller size in it is still exactly what that conversion computed from the one above (the mean of 2 x 2,
  cut off, not rounded). The maps of imported characters lie in the same folder,
  written by the same code: they are told by their names (`game_`) and never touched. Whatever else lies there stays.
- **What a thing is** comes from the map too: a soldier or a car placed as a prop is a person or a vehicle, so the switches hold for it and
  nothing is claimed of a painted face. What is heard later counts as well: a coat first seen as some other thing gives its maps back when it turns
  out to be a person's.
- **The player says where** (map surfaces, props, weapons, first-person hands, characters, vehicles, everything else) **and how
  much** (relief, shine, metal, detail, disk), and can correct a surface by looking at it. The module reads these settings itself
  (rule R19, [ADR 0112](0112-fixes-lua-apis-stay-in-the-game-and-follow-the-player.md)); a server's Lua can only name materials.
- Community PBR materials (ExoPBR, GPBR, MWB PBR Gen, BlueFlyTrap) and see-through glass keep their own handlers. A Remix mod for a
  texture always wins, as before ([ADR 0212](0212-topbr-kept-and-publishes-past-unreadable-mods.md)).
- **On by default.** New names (`rtx_pbr...`), because the old switch is saved as off in every player's settings.
- The renderer keeps its opacity micromaps when a reload changes no opacity (runtime patch 0255): adding a prop's maps while the
  game runs no longer rebuilds them all.

## Measured

In a test copy of the public build with the RTX package, 1080p, single player, hidden (three starts, then two with the network):

- **gm_mall:** 123 textures converted (the map's own 55, props 54, the rest weapons, hands, characters, vehicles). The 109 that the map
  lists are ready 1.4 s after it begins to load; six seconds of processor time on four threads below normal priority. 50 MiB of files, streamed.
- **Memory of the process:** 206 MiB more at the peak while a map converts, 5 MiB five seconds after the last texture.
- **Coming back** to a map takes 0.0 to 0.1 s. Without the network, slums_1 had 201 surfaces in 1.0 s and cmdr_office_summer 285 in 1.4 s.
- **A frame** took 7.15 and 6.11 ms with the surfaces, 6.16 and 6.10 ms without, in turns at 1080p; video memory 1.89 GB both ways. At 4K at the
  lake of gm_construct 10.37 ms with them (five times, 10.23 to 10.51) and 10.15 without.
- **Looked at:** tiles, blocks, plaster, brick, corrugated steel, doors, lockers, shelves, six props, five weapons, characters and cars, with and
  without. Relief at 100 % looks natural, at 200 % overdone. No surface turned glossy that the game shows dull.
- **On the x86-64 branch** (gm_construct, 1080p, with 3D audio and the water foam laid over the package): 70 surfaces ready 0.9 s after the map
  began to load, 71 after 0.1 s on the second start, no script error.
- **On the dev branch** (build 27327625): 70 surfaces after 1.2 s. **On servers** with two players, without the package on the server and with it: the
  joining player has 71 surfaces after 0.9 s, and after 0.1 s the second time; no script error.
- **Not measured:** cards with 8 GB, maps with thousands of textures.
