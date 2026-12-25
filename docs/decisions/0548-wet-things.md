# 0548. Wet things

- **Status** Accepted 2026-12-24, in the round "alive". How it looks on people and things is superseded by
  [0573](0573-wet-is-light-and-lies-where-the-water-was.md); the exports go on as version 2.
- **Scope** runtime patches 0168 and 0170, used by the Model Hotloader's natives (`wet.*`,
  [0537](0537-the-life-of-a-character-is-made-in-the-natives.md)) and by RTX Water for crates, barrels and the game's
  own ragdolls. Package only.

## Context

Whoever came out of the water was as dry as before. A character's look is a texture and its PBR maps, and a character
has to stay on the fast path ([0519](0519-a-characters-vertices-are-made-where-they-are-drawn.md)): a wet copy of its
materials would be new surfaces and new uploads.

## Decision

1. **Plain exports `rtxwet_*`** beside the damage masks' ([0443](0443-a-damage-mask-per-draw-in-the-runtime.md)): 127
   slots with a state (amount below and above a line, flow, how much soaks). Draws carry the slot's number in seven
   free bits of the surface's record; only the table changes from frame to frame.
2. **Things the game draws itself** get a slot by a ball around them: every model whose middle lies in the ball and
   that is no larger than the ball. So nobody who walks or drives gets one, who would wet the dry things they pass.
3. **What soaks gets darker and deeper in colour, what does not gets a glossy film, drops and threads of water.** What
   clings lives in the thing's texture, in cells that are as wide as high whatever the texture's stretch; what runs
   goes down in threads that follow the world's down.
4. **Drops have sizes of their own in millimetres**, many small and few large; the large ones hang. They are lenses:
   the light gathers on the side away from the sun. A drop that a pixel could only show as a dot is left out: such
   dots were freckles on skin and dust on boots.

## Consequences

- One test for a dry surface. Eyes and glowing materials get slot 0 from the caller. Water is left out where a ray
  asks only for a surface's opacity or glow.
- A slot that nobody sets dries after a minute of real time, and with the scene, so a pause menu changes nothing.
- On nearly white skin a drop is flatter: the renderer shades the skin below it by the drop's faces, and what that
  takes away cannot be given back where no colour goes over 1.
- In a draw that several parts share, all of them must have the same slot (0537).
