# GitHub issue 41: a layer beneath bullet holes, and where a cut ends (2026-12-22)

The user tried the holes ([phase 4's report](issue41-phase4-report.md)) and wrote on 2026-12-22:

> Some models (some part of material on model) has no mesh [...] to display when body texture is broken, causing a
> transparent body issue. A solution to this issue is needed.
>
> Cut through inner layers by default it too low and the distance is not adjustable.

What was decided: [ADR 0464](../decisions/0464-a-layer-beneath-holes-and-where-a-cut-ends.md). The feature stays off by
default and unannounced: no changelog line.

## What it is

- **Clothing that is the body.** Characters made for games often carry no body under their clothes. Of 285 characters of the
  user's library, taken evenly from its 757, 198 have such clothing on more than a twentieth of what tears, and 207 with
  hoods, bags and soles, which are as empty. A hole there showed the inside of the far side, or, as that is seldom drawn
  from its inside, the world behind the character.
- **The depth.** A shot cut what lay within 2 units of the first layer. Over the same characters, 6,132 shots that went
  through more than one layer reached the last one before the body with these depths:

  | Depth, units | 2 | 4 | 6 | 8 | 12 | 16 | 24 |
  |---|---|---|---|---|---|---|---|
  | Shots, % | 72 | 84 | 89 | 92 | 95 | 97 | 99 |

  A deeper cut without more would have gone out on the other side of every arm, and of every body without skin.
- **What one sees through a hole**, before and now: a bullet's hole (1 unit) at 4,132 places of the clothing of 189 of these
  characters, hit from outside at up to 60 degrees, and nine lines of sight through each to the first thing that is drawn.

  | Lines that end on | before, % | now, % |
  |---|---|---|
  | the skin's colour beneath the hole | 0 | 47.9 |
  | the character's real skin and other parts that never tear | 26.9 | 29.1 |
  | cloth that was left whole | 25.0 | 4.3 |
  | the inside of the far side | 33.3 | 2.6 |
  | nothing | 14.8 | 15.9 |
  | a dark inside | 0 | .3 |
  | **the last three or nothing, straight through the body** | **19.0** | **.5** |

  "Nothing" is right for a coat's tail, a skirt's edge or a ribbon; the last row counts the lines that end on a far side or
  nothing after passing within a unit of the body's bones. What is left of it are the insides of hats, bags, shoes and cuffs.

## What was built

- `damage_body.cpp` asks the model at rest what a triangle opens onto; `damage_skin.cpp` finds the character's skin colour;
  the renderer draws the hollow triangles of a hole once more, a little further in; a cut ends where the body begins. The
  ADR says how. The settings are **Cut depth** (1-40, 12 by default) and **Beneath a hole** (the character's skin, a dark
  inside, nothing) on the Bullet holes page.
- What the first looks in the game showed, and what became of it:
  - **A slit at a crease.** The layer moves in along the clothing's normals, and at a crease two rows of vertices lie in one
    place with normals of their own, so the layer opened there by as much as it moved. All vertices of one place now go one
    way (`Seams`, made with the model's other data).
  - **Crumbs of cloth in a row** where a hole crosses the edge of a piece of the texture. The mask is read between its texels,
    and the texel beside the edge belonged to another piece and was left whole. It goes with the hole now: that other piece
    is drawn without the mask, so nothing is lost there. The crumbs were there before; a layer of skin shows them.
  - **The skin's texture at the clothing's coordinates** after the player had chosen the dark inside and then the skin, on a
    character that stands still, and a brown "dark" the other way round. Its vertices were not written again there, so the two
    looks got buffers of their own; and RTX Remix takes geometry whose positions it knows for unchanged and keeps its texture
    coordinates, so they lie at depths of their own as well, a hundredth of a unit apart. It would have happened as well
    whenever the skin was found a moment after the first hole.
  - **The blue of the clothing in the skin**, read in the code: for a part with a colour of its own the layer took red and
    green from the skin's part and blue from the clothing's.
  - **The sky in thin lines** in a hole over a strap: where the question met the strap the layer was left out, and one looked
    past it. A place beside a hollow one counts as hollow now.
  - **Skin and dark in one hole**, and **a saw's edge** where the layer ended, where a coat hangs away from the back: both were
    decided triangle by triangle. They are decided for a layer of the hole now, the pieces of one cloth side by side. The
    skirt of a long coat follows what is above it, from where the physics swings it, and so does a hem.
  - **A dark layer with a saw's edge over a back that is there**, behind a flap over a lined coat. A lined coat is a thin sheet,
    as the body's far side is, and a lining has all the coat's layers behind its back and then the open. The body's middle,
    from its bones, tells what comes before it from the far side, and whose back is turned to the outside. The same middle
    makes a padded coat clothing instead of a bag, and gives the fingers of gloves a body.
  - **The same edge once more, and a patchwork** where several shots overlapped, on a hood sewn to a flap over that coat: the
    hood was dark inside, the flap under it was a bag in one shot and open in the next. A shot goes through a hood into the
    coat behind it, so what is worn over something shows that, and dark is only what has nothing behind it. A lining no
    longer counts in its coat's layer, a large triangle belongs to the ones it shares a corner with, and the edge of a hem,
    which faces along the cloth, is asked towards the body. A cut goes on through a flap's two sheets, and through a coat's
    own lining at a slant, where it had ended.

## Tests

- **Offline over the library** (files read only): what every clothing triangle of 285 characters opens onto, drawn from the
  front and the back for twelve of them and looked at; the skin's colour of 285, looked at as swatches: 278 have one, after
  the next candidate is tried where the first has tights painted on it. A model that names neither skin nor face is dark
  inside.
- **The C++ test** `damage`: from 912 checks to 1,213, on a made-up person of tubes and sheets
  ([Source.md](../../packages/model-hotloader/source/Source.md) lists what). Each rule was broken on purpose, one at a time,
  to see a check fail: 55 breaks, nine of which first went unnoticed and brought tests of their own (a lined coat off the
  skin, a lined shirt over nothing, a shot past a limb's side with an arm in the sleeve and without, a coat and its lining in
  one part, a part named for face and eyes, a coat that is the body above and a bag below, a ledge under a bag's wall, a large
  triangle with a strap behind its middle).
- **Cost**, 24 shots at each of four characters, old and new in one run, with other programs busy: a bullet's hole (1.1 units)
  takes 3.5 to 7.2 ms of the main thread, 1.8 to 4.4 before; an explosion's (3 units) 3.5 to 16.2, 3 to 9.5 before. The
  slowest single ones took 29 and 70 ms, 12 and 21 before. The questions take .2 to 2.8 ms of a bullet's, of which joining the
  triangles by their corners is a tenth; the rest goes to layers that stayed whole before. The skin takes 50 ms on average
  and .4 s at most on a thread of its own.
- **In the game**, ten sessions on a copy of the public build (gm_construct, 1280 by 720), nine of them finding what is
  listed above: a character whose clothing is her body, and one in a lined coat with a hood over a crop top and trousers,
  nine shots each from the front and the back and bursts of twelve to fourteen that overlap, looked at close up with nothing,
  with the skin and with the dark beneath, and switched to and fro on a body that lies still. Skirt and stocking under it, coat
  and trousers under it are torn by one shot, and the skin shows; hood and flap open onto the coat, and the coat onto skin.
  The same four shots with a depth of 2 and of 12: with 2 the trousers behind the coat stay whole. The second character's
  skin was found as the brown it is. An NPC that moves takes the same holes. The settings page was looked at in English.

## Not tested, and limits

- The layer has the skin's colour and no drawing of it, and follows the clothing's shape.
- What a part is called decides what is skin and what tears; a model that names its parts otherwise is dark inside, or does
  not tear until its parts are chosen.
- A shot that all but slides along the clothing (over 60 degrees off) leaves a hole a little short on its near side, as
  before.
- A game with other players and a player's own character: they draw through the same code, and were not shot again.
- Each shot decides for its own hole. Where a closed thing with nothing behind it is sewn to one that has something, two holes
  that meet there can still differ; one hole in 240 is dark inside at all.

## Next

The user's verdict on the holes; then the defaults they choose, a changelog line and the announcement.
