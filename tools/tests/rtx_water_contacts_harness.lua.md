# rtx_water_contacts_harness.lua

RTX Water's client Lua (and `sv_ride.lua`) under LuaJIT in a stand-in game: a lake at z = 0, ragdolls with the 18 hitboxes of an
imported character, crates, small things. The bodies move by formulas and the clock is made up, so every scenario gives
the same numbers each time. Everything the add-on asks of the engine is counted, the native core is a stand-in that refuses
what the real one refuses (`Core()` as the module before version 6, `Core(6)` with everything new).

```
luajit tools/tests/rtx_water_contacts_harness.lua <the add-on's lua/rtx_water folder> <scenario> [v]
```

Prints `PASS <scenario>` and exits 0, or the first thing that is wrong and exits 1; with `v` also what was measured.

| Scenario | What must hold |
|---|---|
| `fall`, `thrown`, `light` | one hit with the speed of the fall; also for a thing that was made a moment ago; a hand set down at 30 units a second shows, a trunk as slow does not |
| `drips` | a body lifted out pours, runs, drips for a quarter of a minute from its own parts, and is dry after a minute and a half (`RTXWater.Wet`) |
| `idle`, `still`, `cost` | 200 things over the water: nothing is called in a frame; a still crate is looked at a few times a second; a sample of a body makes no garbage |
| `kinds`, `many` | client corpses, broken pieces, grenades and weapons count, helpers nobody sees do not; five bodies at once stay within the budgets |
| `core`, `lua`, `off` | a core that throws the water of bodies itself is left to do it; without any core Lua makes waves, sheets and drops; splashes off throws nothing and keeps the waves |
| `drag`, `head`, `breath` | loops that end, the head's and the whole body's going under and coming out, breaths under water |
| `blast` | heard once and only near water; four patches of foam, little in all, the last one a ring; no more of it once the water is cleared |
| `mouth`, `spit` | air from a mouth under water, asked for by another add-on: a few single bubbles, a string that thins out, a burst blown out, the last of it, each from where the mouth is then; and water coughed up |
| `hang` | who is lifted out upright sheds the water at the feet and the hands, not from the hips inside the clothes |
| `rewet` | what the review of the second round found: a half dry crate set back into the water, more than 32 wet things, splashes from two sides, more than twelve bodies, switches in the middle of it, bubbles only where water is, coughed-up water on a floor lower than the pool |
| `unheard` | a grenade whose sound another add-on answers for is noticed when it is gone, once; one that was heard is not two |
| `refused` | the render queue refuses for a moment: nothing happens; for longer: the core stops and is taken back later |
| `same` | somebody becomes a ragdoll: the new entity is as wet and drips on; without a word it is dry |
| `switches`, `drying` | each effect off: none of it, and all others stay; how long things stay wet |
| `reached` | a splash wets who stands beside it, as far and as high as it flies and a moment later, not behind a wall; rain falls on characters under the open sky |
| `surface` | the server's `RTXWater.SurfaceAt`: over and under a point, in a puddle of four units, with a face in its floor, with the wave a body rides on |
| `mist` | what one sees of a puff of mist never reaches down into the water, which would cut its picture off in a straight line |
| `wetness`, `wetthings`, `wetwater` | who lies in the water stays wet; a crate is wet up to where the water stood, whichever way it lies then, a car is left out; what floats dries from above, what rolls is wet all round, and the renderer is never wrong by more than 0.03 units about where a thing is |
| `wetparts` | a body is wet part by part, up to where the water came, and what takes over from it too; each part gets wet within a third of a second and dries evenly; who lies still costs three questions a frame; who walks has places that end at his size, your own body only where one sees it; a splash wets a crate on the side it came from; a core without zones; a crowd |
| `elsewhere` | a crate carried off while nobody looked, a swimmer who is all at once in a dry room under the lake, a player who died in the water: no longer in it, no bubbles, and dry in time |
| `ride` | a crate in a buoyancy that knows no waves rides one, lies still again, and only the host can move it |
| `sounds`, `mute` | the package's sounds by kind and strength, the game's clips behind them, the engine's own splash left out only while ours is heard; who is lifted out pours loudly, who swims hardly |
| `prints` | wet soles where somebody walks away from the water, fainter from step to step; spots that run together into a puddle; dry after a minute |
| `blood` | under water a cloud of its colour that rises and is gone, in the air the ordinary drops |
| `lens` | after the player's own head comes up some twenty small drops of the core fall through the view within a second, none nearer than half a metre, in first person only; none of a ripple over the eye; nothing of Lua's own is made for it |
| `stand` | the plate under somebody who stands on the water: just under the surface, touched by that one alone, following, gone afterwards; the physics gun lifts her as she stands, and a hit that takes her takes the plate |
| `menu` | every row of the settings page names a setting there is; the choice of how lively the water is; greyed rows |
| `defaults` | who still holds the old first-run values gets the new ones once; what a player chose stays |
