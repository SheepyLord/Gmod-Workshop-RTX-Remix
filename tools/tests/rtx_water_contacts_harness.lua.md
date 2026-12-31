# rtx_water_contacts_harness.lua

RTX Water's client Lua (and `sv_ride.lua`) under LuaJIT in a stand-in game: a lake at z = 0, ragdolls with the 18 hitboxes of an
imported character, crates, small things. The bodies move by formulas and the clock is made up, so every scenario gives
the same numbers each time. Everything the add-on asks of the engine is counted, the native core is a stand-in that refuses
what the real one refuses (`Core()` as the module before version 6, `Core(6)` with everything new).

```
luajit tools/tests/rtx_water_contacts_harness.lua <the add-on's lua/rtx_water folder> <scenario> [v]
```

`views` and the scenarios named `source_...` start RTX Water with the shipped `W.Start` and let its own draw hook run, with
stand-ins for materials, meshes and render targets that record what is drawn in which view.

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
| `admission` | a busy bank, a drip and a splash on a different floor leave the engine splash available. A hit already played is skipped and an accepted one reports the actual actor |
| `prints` | wet soles fade step by step. The fixture counts floor traces and swept hulls, with solid contents below the same plane. Spots run into puddles and dry |
| `blood` | under water a cloud of its colour that rises and is gone, in the air the ordinary drops |
| `lens` | after the player's own head comes up some twenty small drops of the core fall through the view within a second, none nearer than half a metre, in first person only; none of a ripple over the eye; nothing of Lua's own is made for it |
| `stand` | the plate under somebody who stands on the water: just under the surface, touched by that one alone, following, gone afterwards; the physics gun lifts her as she stands, and a hit that takes her takes the plate |
| `menu` | every row of the settings page names a setting there is; the choice of how lively the water is; greyed rows |
| `views` | Source draws: the shipped draw hook with the views of a frame in the engine's order. Whoever stands over the lake is not under water, though the mirror's eye is: no dull sound, no drops off the head at the switch back, the core told of the player's own eye once a frame. A real dive counts in both renderers, and its two views to the screen are one frame's work; a monitor's camera never counts, a picture that is drawn into a target as a whole does. What a frame costs is all of its views |
| `palette` | Change archived colour and clarity while custom appearance is off and on. Count submissions and check the native key, scattering, renderer round trip, map profile, explicit water type and non-native fallback |
| `source_hits` | one splash a hit in Source. The game's own is to be seen for every shot, at any distance, for heavy things and for players who dive, and there is none of RTX Water's beside it, whether the game's comes a tenth of a second before one sees the body there, with it or a few frames later. Corpses and light things have RTX Water's. A splash of the game's elsewhere, on another floor or a while ago counts for nothing. RTX has all of them from the core |
| `source_white` | a hit in Source throws the white water of RTX, drawn from Lua with Source's pictures and only once the game's shaders are in; the core gets it as well. Spray and mist in the mirror and the view, bubbles and blood in the refraction and the view. RTX draws and keeps none of it |
| `source_layout` | without a core: each renderer its own pictures and meshes, solid cards in RTX, blended ones in Source |
| `source_light` | spray, mist and blood in Source as bright as their place, white by day and on a map without light, one question to the engine a hit, none in RTX |
| `source_prints` | wet marks stay through both switches on the same mesh, not in the refraction, and dry in Source too |
| `source_wakes` | the Lua solver in Source: a wake under corpses and blasts over the water, in the view alone, from above, not on the land, 32 at most, gone in two seconds; none where the game leaves its own (shots, things, players, blasts in the water) and none with the core; no surface of ours and nothing tessellated |
| `source_cost` | what the core is asked for in Source: coarse meshes at the player's rate, Ultra as it is, fine ones from the switch's word that RTX comes back; wet things looked at five times a second. RTX as before |
| `defaults` | who still holds the old first-run values gets the new ones once; what a player chose stays |
