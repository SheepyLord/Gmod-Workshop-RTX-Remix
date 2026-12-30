# 0701. The game's effects run on, and the renderer leaves their pictures out

- **Status** Proposed 2026-12-30.
- **Scope** `fluid/addon`, `rtxfluid_SetSprites`, `RtxFluid::replacesSprite`.

## Context

Where an effect is simulated, the game's own flat pictures of it must not be drawn as well. Taking an effect away in Lua and giving it back fails at each
edge: the switch to Vanilla (Source), a renderer without room for one more, an explosion that an add-on draws by itself.

## Decision

The client's effects are never touched. The add-on only says where matter comes from and names the pictures (texture hashes, made offline by
[`tools/fluid_sprites.py`](../../tools/fluid_sprites.py.md)). The renderer leaves a picture out while its texture is on the list **and** it lies within the
reach of a source or a blast that is simulated at that moment. There are two lists: what particle systems of fire draw counts always; what only the
client's code draws (explosions, trails, chimneys) counts only while such a thing is simulated and for 5 s after a blast, because two of those
pictures are the dust of a bullet in a wall as well.

## Consequences

- Vanilla (Source), the off switch and a renderer that has no room show the game's own effect at once, in the next picture.
- What is not recognised looks as before.
- The game goes on simulating particles that nobody sees. That is its usual cost.

Rejected: overriding the effects in Lua; one list for all, which took the dust of bullets away beside a fire.
