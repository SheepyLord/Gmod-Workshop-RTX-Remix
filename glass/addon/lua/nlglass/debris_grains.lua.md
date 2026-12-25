# debris_grains.lua

Loose glass that gives way (ADR 0568), client only, included by [`debris.lua`](debris.lua.md). The finest of what breaks (dice, splinters, flakes,
powder) are grains of the [native world](../../../native/README.md): they fall, bounce, roll and come to rest there, on the thread of the
physics; feet, crates, bodies, doors, bullets and blasts push them aside and they lie where they came to rest; the path tracer is given their meshes
directly. Nothing is worked out or drawn here for any of them.

- `Open(api)`: once, when the native world is there. `on` stays false, with `reason`, where the glass module or the renderer is an older one or
  the path tracer does not run: then [`debris_crumbs.lua`](debris_crumbs.lua.md) does all of it as before.
- `Put(x, y, z, vx, vy, vz, size, flake, look, longer, gone)`: one grain more, handed over with the next step; at most 2,048 between two.
- `Hand(eye, life, amount)`: before a step: the new ones, and from where, for how long and how many of them are looked at (22,000 lie at most,
  by the setting for crumbs).
- `Read(owner)`: after a step: whether they want another one (none is asked for once all of them lie), and what was heard: a foot that kicks
  some (at most four times a second a foot), something that ploughs through them (a loop on that entity, by dice a second), a spray where a bullet or a blast
  went in. `owner(key)` names the entity behind a number of `debris_scene.lua`.
- `Feet(entity, dt, add)`: the soles of whoever walks near glass, as two small boxes under the foot bones; two that take turns under the body where a
  model has no such bones. Asked by [`debris_scene.lua`](debris_scene.lua.md) for players and NPCs near glass only. Whoever looks through their own eyes has those two as well: setting their bones up for it would cost more than all the rest.
- `Due()`: every three seconds, while some lie: how long it is since the last time. The step taken for it is told that time, or nothing that lies at rest would ever grow old; else `false`.
- `Under(who)`: whether somebody has just walked in them. `Lies`, `Waiting`, `Share`, `Clear`.

Client setting `rtx_glass_give` (percent, 100; 0 to 200): how readily they give way. 0: they lie still, and no feet are looked for.

No files, no network. Tested by `tools/tests/glass_debris_harness.lua` (mode `grains`) with a module that answers as the native one does, and by
`glass/native/tests/test_grains.cpp`.
