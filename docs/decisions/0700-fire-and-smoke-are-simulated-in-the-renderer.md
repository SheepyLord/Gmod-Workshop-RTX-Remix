# 0700. Fire and smoke are simulated in the renderer, in boxes round what burns

- **Status** Proposed 2026-12-30. Part of the user's order: "Some liquid or particle simulation system for the vanilla explosions, fires,
  steam, smoke, and blood effect in RTX to make them look realistic."
- **Scope** The renderer's `rtx.gmod.fluid.*`, its `rtxfluid_*` exports, the add-on [`fluid/`](../../fluid/README.md).

## Context

Garry's Mod draws fire, smoke and explosions as flat pictures that turn to the eye. Path tracing lights them as what they are: cards that cut through
walls, throw no true shadow and do not move round anything. The matter itself has to be known, on the graphics card, where the map's surfaces and
its light are.

## Decision

1. **A solver of our own in the renderer fork**, in compute shaders: speed on a grid half as fine as the matter's, soot, heat, fuel and pale matter,
   buoyancy, burning that expands, swirls that are kept alive, pressure by relaxation in overlapping blocks. The renderer's own particle light and
   water passes were the pattern. NVIDIA Flow (BSD-3-Clause) was read for its method and not taken over: it brings a renderer interface, a sparse
   grid and a shading path of its own, all of which would have to be fitted to the path tracer.
2. **Few boxes that follow their matter** instead of one grid over the map: a cube for a blast, a tall box for a fire or a chimney. A box moves and its
   cells grow with what is in it. It closes when nothing is left.
3. **Walls come from the scene itself.** Each cell asks the ray tracing structure with six short rays what stands between it and its neighbours.
   Nothing about a map has to be exported, thin walls count, and doors, props and people do as well.
4. **Light both ways.** The scene's sun, sky and lamps light the smoke through the rays of the see-through particles' grid; the smoke shades itself;
   what glows is summed up into a few sphere lights that the path tracer samples like any lamp. A small lit copy of each box is met by shadow rays and
   mirrored rays, so that smoke throws shadows and mirrors show fire.
5. **The eye's view is laid over the denoised picture's input, before the upscaler**, with the matter's own motion where it hides what is behind it. Sparks are single
   points on the processor. Each is drawn over that as its way within the picture, and adds to a pixel once, with all of its light.
6. **Limits before beauty.** Memory has a fixed limit for each quality and later boxes are coarser before one is refused. The passes are timed; when they
   take more than `rtx.gmod.fluid.budget` for most of a second they do less, in three steps. Without matter nothing runs, and 8 s later the
   memory is given back.

## What keeps it cheap

- **Steps have a rate of their own.** A box makes 72 steps a second on ultra, 60 on high and medium, 45 on low, no matter how many pictures there are; half as many
  when it is small on the screen, 18 when it is out of sight. In between the picture carries the matter on along its movement, so that it stays smooth.
  Boxes take turns, so that not all of them step in one picture.
- **Cells as wide as they show.** A box gets the coarsest cells that are no wider than a pixel and a half. When somebody walks up to a fire it goes over
  into a finer box. Steps through the smoke are no shorter than a pixel and a fifth is wide there.
- **Rays pass by the empty part of a box.** A step measures where its matter is. The eye, shadow rays and mirrors look through that part alone, with a margin for what
  has moved since: 48 % of the box's face for an explosion, 27 % for smoke, 92 % for a fire. The pictures are the same but for the grain.
- **In no ray tracing shader without smoke.** Shadow rays, mirrors and bounced paths ask for smoke behind the gate that glass, caustics and wet things share
  (`GlassLightArgs::enableMatter`), whose value is compiled in. Each part has a bit of its own: smoke in shadow rays and mirrors one, smoke in bounced paths (high and
  ultra) another. So neither lit foam nor rough glass brings the loops of smoke into the shaders, nor smoke those of rough glass.
- **Only in rays where it shows.** Smoke smaller than a tenth of the picture's height is in no shadow ray and no mirror; from there to a fifth it comes in softly. Passes that
  only choose or compare light samples do without it, since the final shading has it. One test against all boxes together comes before the single ones.
- **Half resolution where it loses nothing:** when smoke with cells wider than two pixels fills much of the view, on low, when the time runs out, and above 2.4 million
  pixels. One of four pixels has its turn in each picture, and the others are made of those around them that see as far.
- **No image twice.** What a step only works with (six images) is there once for all boxes of a shape. What a box keeps takes 11 bytes a cell. Half floats
  throughout but for the pressure, which is solved in whole ones; the pattern of the billows has 8 bits. Movement has a sign, so that the 11-bit formats do not do.
- **Nothing for nothing.** Without matter no pass runs, no Lua hook hangs, and 8 seconds later no image is held. Switched off, or while Vanilla (Source) draws,
  they go at once; in the main menu, where nothing is traced, after two seconds.

## When there is much of it, and on smaller cards

The images of all boxes together may take 36, 76, 190 and 210 MB on low, medium, high and ultra. The layer for the picture, the copy for mirrors and the billows add
at most 16, 41, 41 and 41 MB. So it is at most 64 MB on the low tier, 128 on the medium one, which a card with 8 GB gets, and 256 on the others. Measured in a run
with five fires and smokes and a new blast every half a second: 29, 62, 179 and 209 MB for the boxes.

**When memory or boxes run out,** the nearest things come first. Fires and smoke take no more than half of the memory and leave two boxes, so that an explosion
has room. Things that burn beside each other share a box, in pairs, or by three when that is not enough; so do the parts of somebody who burns, and the box goes
along when they run. What comes later gets coarser cells as long as there is room; then the oldest and thinnest smoke ends to make some. A fire that finds no
room at all keeps the game's own flat flames: a sprite is left out only when the nearest effect to it is simulated. So the player sees a mixture at worst, never a
fire that is missing. An explosion that was told of while nothing was drawn (a window in the background, shaders still being compiled) is dropped after half a
second, not made up for.

**When the time runs out** (`rtx.gmod.fluid.budget`, 2 ms), nothing disappears and nothing stops. After 0.7 s above it the renderer takes one step, and one more
after each further 0.7 s. With each a box is simulated less often: 45, 36 and 30 times a second instead of 60. First it also looks through the smoke at half
resolution and in fewer steps; then the fine wrinkles go and the smoke moves more smoothly; at last new effects get the cells of the next lower quality. After six
seconds with time to spare it goes one step back.

## Measured

gm_construct on 30 December, the shore of the lake with surf, RTX 5090, 3840x2160, the package's settings (High, DLSS Performance with Ray Reconstruction, no frame
generation), a hidden window, the camera held, nothing else running. One session has six blocks of 42 s in the order nothing, simulated, the game's own, the game's own,
simulated, nothing; the last 7 s of a block are measured. So the shaders of the state before are out of use by then, those of this state are compiled, and what the
game's clock changes cancels out. Mean frame time in ms / 99th percentile; "card" is what the simulation and its picture take of the graphics card.

| | nothing burns | the game's own | simulated | card | its images |
|---|---|---|---|---|---|
| one fire (`env_fire`, size 96) | 10.33 / 11.9 | 10.72 / 12.7 | 11.08 / 12.9 | 0.41 + 0.11 | 69 MB |
| six fires and an explosion every 2 s | 10.52 / 12.6 | 14.57 / 19.2 | 15.70 / 23.6 | 1.62 + 0.39 | 205 MB |

- One fire costs 0.36 ms more than the game's own, six with explosions 1.1 ms more. Most of what many fires take, 4 ms, the game's own take as well: lights, sprites, splashes.
- The slowest pictures are slower: one of a hundred takes 24 ms with six fires and explosions, and 19 with the game's own.
- The second row runs at the last of the three steps. With a budget of 3 ms and 72 steps a second, as it was before, that row had 16.26 ms, 3.0 of them on the card. The first row
  is from that build; at its frame rate both make the same steps.
- At 1920x1080, three fires at the same place, in turns within one session: 4.86 ms simulated and 4.82 with the game's own, the 99th percentile 6.6 and 6.5 ms.
- The sparks of an explosion take 0.003 ms of the card at 1920x1080.
- Not measured: any other card.
- An earlier comparison turned the switch every few seconds. It showed no difference for blood (somebody shot ten times a second) at 1080p and 0.3 ms at 4K, but it hides
  what shaders cost that stay in use for half a minute, so it says little about fire and smoke.

The video memory is back 8 to 12 s after the last of it. The RAM shows no difference (6.5 to 6.8 GB at 4K either way). Blood: at most 1,500 drops and 20,000 triangles, nothing
allocated while it runs, its thread sleeps when all is dry ([ADR 0703](0703-blood-is-a-liquid-beside-the-games-thread.md)).

Seen in the game with the imported renderer, together with the day's other branches
([RESEARCH](../RESEARCH.md#the-seven-branches-of-30-december-together-2026-12-30-claude)): the switch to Vanilla (Source) and back with a fire burning (it burns on in both),
the x86-64 branch and the dev branch (seven and ten sources, `rtx_fluid_check` passes), and a server whose host has none of this: the guest sees its fires and an explosion
simulated. No script error anywhere.

## Consequences

- Each player's computer simulates for itself. Nothing is sent, so it works on every server; two players see different curls of the same smoke.
- Matter is a picture: it hides players from the eye, not from the game's bots.
- A new version of the renderer's interface needs `RTXFLUID_API_VERSION`; the add-on stays silent with a renderer that lacks it.
