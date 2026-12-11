# rtx_map_probe.lua

Asks the RTX fixes' map interface, `RTXMap`
([ADR 0390](../../docs/decisions/0390-the-rtx-fixes-own-map-interface.md)), the same questions of the current map from
each source it can use, and writes each source's answers for [`rtx_map_compare.py`](rtx_map_compare.py.md):

- with NikNaks loaded, first from NikNaks, then from the fixes' own reader (`RTXMap.Start(nil, "reader")`), and then
  puts the interface back on NikNaks;
- without NikNaks, from the reader only.

What it records: the entity count and classes, the lights, spawn points, sky camera, fog controller and worldspawn
(every key, as text), the 3D sky box, the map's bounds, material names and static prop models (sorted), every static
prop, the world lights, every surface (its flags, normal, number of corners and triangles, sums of the triangles'
positions and texture coordinates), every displacement (power, size, sums of positions, alphas and texture coordinates,
its first vertex), contents, cluster, leaf and visible set at the player, the lights and the first 80 props, the
clusters and outside test of the first 80 props' boxes, and the materials of the first 20 prop models.

Usage: in a client realm of an RTX start after the map has loaded, `poc_session.py run ... --lua
tools/qa/rtx_map_probe.lua --lua-shots 900`, or `lua_openscript_cl` with the file in the game's `lua` folder. Output:
`garrysmod/data/rtx_map_probe/<map>-niknaks.json` and `<map>-reader.json`; console lines `NL_RTXMAP_PROBE wrote ...`
(entities, surfaces, props, world lights, seconds), `NL_RTXMAP_PROBE source in use: ...` and `... source after: ...`,
then `NL_SHOT_DONE`. Side effects: while it runs, the interface answers from the reader for a moment; its caches are
built again afterwards. Development tool, not shipped.
