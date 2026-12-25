# 0566. A breath one can see, wet where the water was, and a body that is no doll

- **Status** Accepted 2026-12-24, in the round "alive": the user's "Breathing not applied to living NPCs" and "better
  transition and partial wet effect is needed".
- **Scope** The Model Hotloader's natives (`life.*`, `wet.*`, `skin_stream.*`). Package only. Extends
  [0537](0537-the-life-of-a-character-is-made-in-the-natives.md) and [0548](0548-wet-things.md).

## Context

- A breath lifted a shoulder by a millimetre and a half: half a pixel from three metres. Told in degrees it depends on
  how long a collarbone is.
- One amount of water counted for a whole character.
- When the physics took a body, how it had stood and held its arms was gone in one picture, up to 18 units at a
  forearm.

## Decision

1. **Sizes are told in units on the skin** and measured on every model. 100 percent is a centimetre at the shoulder at
   ease; the player's slider goes from 0 to 200. Whoever stands breathes by turns of the trunk, a lift of the upper
   body and the matrices of ribs and belly; whoever lies by matrices alone, so that no hair wakes. Loose bones on the
   chest go along with the skin under them.
2. **A body is twelve capsules on its bones**, each with an amount for skin, cloth and hair, a stretch and a side. The
   water's line is exact while it stands in the water and hands over to the places in half a second. Skin dries in
   30 s, cloth in 60, hair in 90.
3. **The dead are no dolls.** Lua says what happens (`press`, `nerve`, `stiff`, a hit), the natives make flesh of it:
   jaw and lids by gravity, a face that a push leaves a little other than it was, eyes that swing and come back,
   fingers. After the last event nothing is worked out until somebody touches it.
4. **A body that changes hands does not jump.** What the layer adds for one who stands goes in a quarter of a second
   when something else takes the body and comes back in a third. A carrier that stands in its model's rest right after
   a hand-over is not drawn, for 0.15 s at most: a net, for the body has its pose first
   ([0562](0562-what-one-sees-of-a-character-never-jumps.md)).
5. **A lining that is wound the other way than its cloth stands 0.005 units off** for the ray tracer when one of the
   two is two-sided. A long coat had turned to the colour of its outside and back.
6. **The renderer holds 384 wet places**: the nearest five characters get all of theirs, the others five each.

## Consequences

- One who stands uploads 3.08 MB a frame with and without the breath (game, busy computer).
- The hair of one who lies was not seen to sleep in the game: some 100 MB a second go to the card for it, with a life
  or without. The largest saving left.

## Alternatives considered

- **Breathing by matrices alone for everybody**: hair would not follow a chest that rises for real. **Wetness as a
  texture of the model**: every wet character would leave the fast path.
