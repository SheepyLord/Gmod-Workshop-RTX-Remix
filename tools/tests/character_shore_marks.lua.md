# character_shore_marks.lua

Run through [test_character_shore.py](test_character_shore.py.md) or pass a water Lua directory
and one case to LuaJIT. The fixture supplies a floor, a moving prop, two actors, the clock and
a mesh sink. It runs the shipped prints client and checks the triangles actually submitted.
It reads local scripts, writes no game files and prints `PASS <case>` on success. Exit 0 means
success and 1 signals an assertion or Lua error.

| Case | Check |
| --- | --- |
| `still` | One minute at 120 Hz. Two actors share a wet patch. One disappears, the patch stops growing, stays wet, then dries |
| `floors` | A single actor above two heights leaves separate marks |
| `platform` | The mesh translates and rotates with the floor, hides while dormant, survives a new drop and expires on generation change |
| `platform_walls` | Footprints and drops on a prop beside a brush wall, a separate prop divider or its own raised edge. Move and rotate a support between checks. Verify the rolling budget and the hit filter |
| `platform_growth` | An open platform admits a full puddle. Repeated drips keep it wet without new sweeps |
| `edges` | On a slope, a mark stops at a thin wall or a ledge |
| `walls` | A short wall between sample directions and a continuous wall 0.35 units thick block the tested footprint on level ground and a slope |
| `notch` | A 4.9-unit opening beneath a growing puddle on either side of level and sloping floors |
| `fade` | Inspect the actual triangle alpha on refreshed crossed soles through expiry of one impression |
| `midfade` | An earlier, stronger sole fades faster. The shared pixels follow the stronger remaining imprint before either expires |
| `pool` | Transparent toe margins do not carve a full puddle. Steady drips reuse its clipped geometry |
| `rewet` | Two full puddles share some floor. A last drip within half a second of the clipping gives the covered one its part back in time. Drips that go on clip the pair twice a second at most |
| `platform_budget` | Continuous dripping leaves enough probes for a platform, including beside a wall. A burst can confirm two soles. Refusal spends no steps |
| `planted` | Two opposite steps on a platform translating at 66 units per second and rotating. Stopping it leaves the prints alone |
| `overlap` | Crossing soles, a repeated step and neighbouring drops straddle a grid edge. Check toes, heels and transparent margins, sample for double coverage and clear the meshes after a renderer round trip |
| `budget` | Reuse at 160 marks, a dense cluster of 160 neighbouring spots, effect off, short drying time and full cleanup |
