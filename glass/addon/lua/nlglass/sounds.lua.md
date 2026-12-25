# sounds.lua

`NLGlass.Sounds`, client only: every sound of glass. The package's own clips (`NLSounds`, names `glass.*`) where that add-on
has the moment, the game's files otherwise; asked for at each use, so load order does not matter.

- `Break(pieces, point, impact, def, whole)`: the blow, a crash by how much came out, the deep push of a large sheet, the
  last tinkles; tempered glass shatters, pours and settles. At most four breaks a tenth of a second sound.
- `Crack`, `Strain`: a hit that held; glass that goes on creaking.
- `Drain(api)`: pieces the native world saw landing, breaking again or falling into water. `tick` for crumbs, `ring` for
  shards, pitch by weight. Limits: 1,536 units, two a frame, nine a second (burst 10), one a piece every
  0.15 s, one that breaks again every 0.22 s: the ear follows no more.
- `Walk(lies)`: feet crunch on glass, once a stride, for players within 900 units; asked only while some glass lies about.

Archived per player: `rtx_glass_sounds` (100 percent; 0 plays and loads nothing; the switch `rtx_glass_debris_sounds` of before moves over once). Counters `received`, `played`, `culled`, `limited` feed
`NLGlassDebris.Stats`; `Clear` resets them. No network, no files.

Loose glass: `Kick(at, dice)` a foot in it, `Spray(at, dice, blast)` a bullet or a blast, `Plough(entity, dice a second, mass, at)` a loop on what is dragged through it (0 ends it). A whole sheet of tempered glass is
one clip, `glass.curtain`. Each is asked of `NLSounds.Has` first; the clips of before stand in.
