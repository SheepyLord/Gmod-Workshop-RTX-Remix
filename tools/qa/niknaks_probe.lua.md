# niknaks_probe.lua

Asks NikNaks and the RTX fixes' own map reader ([ADR 0388](../../docs/decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md))
the same questions about the current map, the ones the fixes' Lua asks, and writes each one's answers to
`garrysmod/data/niknaks_probe/<map>-niknaks.json` and `<map>-fallback.json` for
[niknaks_compare.py](niknaks_compare.py.md).

Run it in the client realm of an RTX start once the map has loaded, through
[poc_session.py](../poc_session.py.md): `run --name <step> --addons --map <map> --lua tools\qa\niknaks_probe.lua
--lua-shots 600 --screenshots 0`. One second after it runs it probes `NikNaks.CurrentMap` when NikNaks is loaded (not
the fallback), then a fresh `RTXNikNaksFallback.NewMap()` (it includes `remixlua/niknaks_fallback.lua` itself when
`cl_rtx.lua` did not), and prints `NL_SHOT_DONE`.

What it records for each: the entities (count by class, the first of nine classes with every key's type and value),
the textures and static prop models, the static props (key range, the first three with their fields, position and
model bounds, how many props `FindStaticInSphere` finds near twenty of them), the leafs (key range, how many are
outside, faces per leaf with and without displacements, clusters), the faces (key range; how many draw, are
translucent, are displacements, belong to brush models, have a parent, have no material; six samples with their
material, vertices and first triangles), the first displacement (its grid, info and triangles), the displacement
vertices, the sky box, the brush bounds, the brush models, the world lights (LDR and HDR), the answers at up to
fifteen points (spawns, lights, the sky camera, the origin, the player's eye: cluster, contents, a box outside the
map, props within 48 units, the PVS, the leaf, the leafs within 64 units), traces down and ahead from each point, and
four models' materials; with the milliseconds each timed call took, any error a call raised and, under `missing`,
each method the object does not have (NikNaks 0.73 has no `GetModels` or `GetModel`; the fixes check for them too).

Prints `NL_NIKNAKS_PROBE wrote data/...` for each file, `NL_NIKNAKS_PROBE failed: ...` on an error, and `NL_SHOT_DONE`.
**Writes** the two files under the game's `data/niknaks_probe/`; changes nothing in the game.
