# debris_crumbs.lua

The finest glass (ADR 0553), client only, included by [`debris.lua`](debris.lua.md): crumbs that spray out of a break, dice of tempered
glass, and the carpet they leave. They are not bodies: they fall and bounce on a floor that a few traces found, and nothing
meets them.

- `Break(frame, pieces, impact, now)`: first the **heart**, where something struck: flakes in every direction, powder that the
  air stops and that is gone in a third of a second, a few dense puffs. Then 40 to 440 crumbs by how much glass broke: one in
  seven back at the blow, a third just drops, the rest with it; and of a whole window a thin veil of dust that drifts on for a second (soft
  white sprites, which the renderer lights: their texture stands in `rtx.particleTextures`). A shard's powder is a burst no wider than two hands,
  gone in a third of a second. Pieces smaller than two square units become crumbs of their size; it returns those that stay bodies.
  Farther than 2,200 units from the eye, over a drop, switched off or without the package's materials, all of them do.
- `Burst(at, velocity, radius, now)`: a bottle or a jar broke (`NLGlassDebris.Shed`); 10 to 60 crumbs, the game has its pieces.
- `Dice(piece, speed)`: a clump of tempered glass has landed and is a heap of dice. `Split(piece, now)`: a shard broke again.
- A crumb is white, green in its depth, a mirror, or glitter (four strips of one picture); one in five is a needle. A die of
  tempered glass is a little box as soon as it lies.
- **Drifts** (`Drift`): seven shapes, made once (`Prepare`, in the seconds after there is glass that could break; else one a
  tick when a pane is struck): three heaps of dice, two beds of splinters, the flat ring of dice round a heap, and dice that
  ran out over the floor. No outline is round. A heap is a low hill whose picture (`pile`) shows thousands of pieces, cut
  out one by one, with real ones strewn over it. Where tempered glass comes down, each clump adds to the heap that lies
  there: it rises out of the floor, its middle first, while the ring spreads; at most fourteen a break, along the wall the
  pane stood in. A clump that comes down farther than 26 units from that wall runs out the way it flew. Window glass gets up
  to five beds between its shards. A house full of windows shares 120 drifts, at least four a window. A drift is one draw
  from afar, three within 450 units, and no upload, and needs a flat floor (four traces).
- What flies is **one mesh a frame**, at most 1,100 crumbs of four vertices. What has come to rest becomes a mesh of its own
  every 0.2 s, at most 100 crumbs with a few grains around each. When the last one lies, meshes of 2,000 vertices, one a
  tick, take the place of them all.
- A shard that breaks again sheds into the break it came from while that still sheds, so that one crash leaves one carpet.
  At most forty carpets; they go with the lifetime of broken glass, one a tick. A carpet that goes early takes with it what
  its break still has in the air.
- `Lies(x, y, z)`: whether a carpet is under a foot. `Clear` frees everything.

Chance is drawn once, while the file loads (4,096 numbers, 1,024 ways for a crumb to leave), and picked in turn. LuaJIT compiles
only what runs every frame (`Tick`, `Draw`), whose loop over the crumbs has no branches; see [`fracture.lua`](fracture.lua.md).

Archived per player: `rtx_glass_crumbs` (1; 0 none, 2 twice as many). No network, no files.

Where the native world has grains ([`debris_grains.lua`](debris_grains.lua.md)) only the first part is done here: the spray of the blow and the pieces smaller than two square units are handed
over as grains, each shard is told how many splinters it sheds; no carpet, no drift and no dice are made. `Blow(frame, impact, speed, area)`: that spray for a sheet of tempered glass.
