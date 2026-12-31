# test_leftover_edges.py

Checks that an edge or a surfedge no face uses does not cost the map
([ADR 0512](../../docs/decisions/0512-an-edge-no-face-uses-does-not-cost-the-map.md)): the RTX fixes' native patch
[leftover-edges](../../packages/fixes/licenses/oversized-skinning/leftover-edges/README.md).

```powershell
cd tools; python -m unittest discover -s tests -p test_leftover_edges.py -v
```

- **The patch** (`PatchFiles`): it comes after the other patches that change the map reader, so its complete files are what the
  module is built from; they are its after side by blob id, and with the patch taken off its before side. The tree that all
  patches give is checked by [test_ci_tools.py](test_ci_tools.py.md)'s replay and by the module builder.
- **Where the lists are read:** the map reader keeps edges and surfedges unchecked, so only `Map::faceVertices` may take an
  index from them, after its checks. The test fails when another place in what the patches add to the module starts to.
- **The regression** (`Regression`; Windows with the VS 2022 Build Tools): `map_reader_test.cpp` compiled with
  `cl /EHsc /std:c++17 /W4 /WX` on the sources as the patches leave them. Maps made in memory with edges that name no
  vertex, unused and under a face, and every refusal of a damaged map for its own reason. The same maps through the Lua
  table `RTXMapReader` are in [test_lua_safety.py](test_lua_safety.py.md)'s regression, and what the map interface makes of a
  face without corners in [test_rtx_map.py](test_rtx_map.py.md)'s.

Reads only this repository; writes and removes scratch folders under `out\tmp`. Exit codes: unittest's.
