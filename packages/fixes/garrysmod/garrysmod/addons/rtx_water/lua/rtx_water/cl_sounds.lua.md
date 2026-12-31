# cl_sounds.lua

What one hears of a body in water, by its size and speed: on the RTX package's clips (`water.<kind>`, its add-on nlsounds)
or on the game's. `cl_contacts.lua` says when. At most 10 clips in a tenth of a second and 8 loops, and nothing runs while
nothing sounds.

It also listens to the game (`EntityEmitSound`): the game's one splash for everything is left out where one of these sounds, an
explosion tells of a blast near water, and in Source a splash of the game's tells where it has thrown spray of its own
(`R.Splashed` in `cl_ripples.lua`). That is heard with these sounds switched off, too, but not where another add-on answers for the
sound first. A nearby body alone cannot silence a splash. A clip accepted on the same waterline within 120 ms
can replace it. If the bank was busy, the held engine clip still plays.

When `RTXWater.Sounds.reportsHits` is true, the client asks `RTXWater_HitTaken(entity, time)` before playing a
character hit. Return true only for a hit already played for this listener. `RTXWater_Sounded(entity, kind, x, y, z, time)`
reports the main hit after the bank accepts it or the game clip is submitted. Both times use `CurTime()`.
The hook reports no later drops or secondary bubbles. No files, commands or process exit codes.
The volume setting is `rtx_water_sounds`.
