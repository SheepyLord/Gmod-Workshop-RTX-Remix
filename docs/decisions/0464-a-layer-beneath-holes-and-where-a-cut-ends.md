# 0464. A layer beneath holes where a model has no body, and where a cut ends

- **Status** Accepted 2026-12-22, on the user's request of that day after they tried the holes: "Some models (some part of
  material on model) has no mesh [...] to display when body texture is broken, causing a transparent body issue. A solution
  to this issue is needed" and "Cut through inner layers by default it too low and the distance is not adjustable". The
  feature stays off by default and unannounced.
- **Amended by** [0530](0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md): on by default and
  announced (2026-12-24).
- **Scope** The Model Hotloader's natives (`damage_body.cpp`, `damage_skin.cpp`, both new, `damage.cpp`, `renderer.cpp`,
  `module.cpp`), `mmdhl/damage.lua`, `damage_ui.lua` and the seven catalogs. No loader change, no runtime change, no
  changelog line. It changes the depth [ADR 0444](0444-bullet-holes-painted-by-the-hotloaders-natives.md) gave a cut, and adds
  a bit to the word of [ADR 0451](0451-a-hit-painted-later-is-traced-in-the-pose-it-was-made-in.md).
- **Report** [issue41-beneath-report.md](../handover/issue41-beneath-report.md).

## Context

- Characters made for games often have no body under their clothes: the clothing is the body. A hole there looks into an
  empty shell, whose far side is drawn from its inside or not at all, so one sees through the character. Of 285 characters
  of the user's library 198 have such clothing on more than a twentieth of what tears, and 207 with hoods, bags and soles,
  which are as empty.
- A shot cut every layer within 2 units of the first, whatever lay there. Of 6,132 shots through more than one layer that
  reaches the last one before the body in 72 of 100; 8 units do in 92, 12 in 95, 24 in 99. Nothing but the depth ended a
  cut: a deeper one would have gone out through the other side of an arm, and of every body without skin.

## Decision

1. **What a triangle opens onto is asked of the model at rest** (`BodyShape::beneath`), where no arm lies on a chest: a line
   from it straight in. A surface facing it before the body's middle, which its bones give, is something beneath (skin, a
   shirt, a leg). Leaving on the body's other side, or reaching that side's inside, before anything of that kind means there
   is nothing: the clothing is the body (`Hollow`). Leaving something closed before the middle and coming to another layer
   means it is worn over that layer (`Worn`): a hood on the back, a flap of two sheets, a padded coat. With nothing behind it,
   it is a bag at the side or a horn (`Shell`). No surface within 26 units, or a part the hair and clothing physics swings: it
   hangs free (`Open`). A back turned to the outside, as a lining's is, never opens onto anything (`Inside`). A unit is a
   seventieth of the character's height, an inch on an ordinary one. The cloth's own inside (within a unit) and cloth in the
   same place, which is cut along, do not count; hidden parts and triangles RTX Remix leaves out are not there.
   Straight in is along the cloth's normals. The edge of a hem faces along the cloth, so it is asked towards the nearest bone
   instead; and what looks like the body from a fold or a seam, but is worn over something in that direction, is worn.
2. **What is drawn beneath is decided for a layer**, the triangles of one piece of cloth side by side in one hole, however
   large they are; so a coat and the shirt under it are two even within one part, and a lining is no part of its coat's.
   Where a third of a layer or more is hollow, all of it counts as hollow, or what is drawn beneath would end in a saw's
   edge. That goes for a hem, where the line in slips out through the opening, and for the skirt of a coat, which the physics
   swings. A layer has one look, the body's where a third of what is hollow or more is the body, else dark. Where less than a
   third is hollow, the body is still drawn there and in the places beside it, or one would look past a strap on both its
   sides; a dark inside is not, so it never ends in teeth.
3. **Beneath a hole that opens onto nothing the renderer draws its triangles once more**, .12 of a unit further in along
   their normals, all vertices of one place the same way, so the layer does not open at a crease. Where the clothing is
   the body they take **the character's own skin**: the material of a part named for the skin, else the face, at one small
   even patch of its texture in the colour most of that part has, so the skin's PBR and its settings in RTX Remix hold for
   it. If that colour is none of people's skin (tights painted on a "lower body skin"), the next such part is tried.
   Inside anything else, and for a model that names no such part, they are the cloth itself under a mask that **darkens**
   it to a tenth. Not under cloth that is translucent as it is, where the layer would show beside the hole.
4. **The player chooses**: the character's skin (the default), a dark inside, or nothing (`mmdhl_damage_beneath`, each
   player's own). It is a matter of drawing alone, so it changes at once for every hole, and nothing of it goes over the
   network: every game finds the same layer on the same model.
5. **A cut ends where the body begins**: at skin, or at clothing that is itself the body, or where the shot leaves a body it
   has met no skin in; never at hair, and not in a hood, a flap or a bag, whose other side is one more layer, nor at a coat's
   own lining, which a slanted shot is longer on its way to. It goes a little further, as far
   as a hole's rim lies behind its middle on a surface met at a slant, and never to the other side.
6. **So it can go deeper**: 12 units by default, and **Cut depth** sets 1 to 40 (`mmdhl_damage_depth`). The depth is a
   person's: on a character twice as large it reaches twice as far. The shot is traced that much further too.
7. **The word on a hole says when the body ended its cut.** A game that paints it later with a deeper setting then knows it
   would have found nothing more, and still paints it by the bones the word names alone.

## Consequences

- What one sees through a hole, over 4,132 holes in 189 characters: 19 of 100 lines of sight went straight through the body,
  now one in 180; 25 of 100 ended on cloth that was left whole, now 4. A dark inside is seen in one hole of 240.
- One more draw for each damaged part with such triangles, of a few hundred triangles; one mask of 512 by 512 texels for all
  characters together while something is dark inside.
- A bullet's hole takes 3.5 to 7.2 ms of the main thread instead of 1.8 to 4.4 (four characters, with other programs busy),
  up to 2.8 of it for asking, the rest for layers the old depth left whole. The skin is found on a worker thread, in 50 ms
  on average.
- The layer has the skin's colour and no drawing of it: no navel, no muscles. It follows the clothing's shape, a sleeve's too.
- What a part is called decides what is skin. A model that names its parts otherwise is dark inside.
- In a hole at the edge of real skin both can be seen, a tenth of an inch apart.

## Alternatives considered

- **Not to tear clothing that has nothing beneath**, or to darken it only: on most characters shots would leave no hole.
- **A body mesh of our own under every character**: it would have to fit every figure and every pose, and would show in
  every gap of the clothing.
- **Flesh or blood instead of skin**: a hole in clothing shows skin on every character that has it; the other choices are
  one setting away.
- **To close the hole with the far side's cloth**: that is what one sees through now.
- **A dark inside for hoods and flaps too**, as this was at first: where one is sewn to the other a few overlapping shots left
  a patchwork of dark and open, and the shot goes on into the coat behind them anyway.
- **To ask every triangle towards the nearest bone** instead of along its normal: as clean on hoods, but cuffs, shoes and hats
  were taken for lined more often (lines through the body: .7 % instead of .5 %).
