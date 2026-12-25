# fracture.lua

Deterministic fracture of a convex pane, and what still holds. Pure Lua 5.1: no GMod globals, no global randomness, no
library square roots or sines, no files. Server and clients run the same code on the same quantized hits, so only hits
travel.

`New(def)`, `Apply(state, impact, forceAll, watchOnly, sheet)` (mutates the state; returns the released pieces, whether the hit
counted, whether it broke), `Snapshot`, `Restore`, `Remaining`, `Threshold`, `CrackFloor`, `Hull`, `Clip`, `Area`, `Center`,
`Generator`.

- **Energy.** Weak hits add up (`pending`); nothing shows before the crack floor (8 % of the threshold, 36,000 at most). The
  threshold grows with thickness squared, strength and the root of the area (scale 0.35 to 2), and 3.5 times for tempered.
- **Annealed cells** (at most 200). Each hit starts 6 to 10 rays by its seed, two more per 120,000 energy up to 16; long
  daggers between them, few cross cracks, and it stops when both of a wedge's cracks have left the pane. Only the
  neighbourhood of a hit is refined; complete distant groups coarsen to their exact parent when the budget runs out.
- **What comes out.** A hit with `parts` (the discs of a body or a prop) releases the cells they meet, so the hole has their
  shape; a bullet or a blast releases what its energy pays for; then whatever no longer hangs together with the frame.
- **Tempered** glass holds as one cell until it lets go; then all of it: compact clumps of nine units or more (at most 120),
  each `craze` and `brittle`, with a `delay`: at once where a body meets it, otherwise from the hit outwards within 0.7 s.
- **A whole annealed break** (a blast): `impact.left` of a hundred of the small shards that sit in the frame stay as cells of
  the pane, at most sixteen, more of them in its corners; the state is then `open`, not `all`. Without that number all of it goes.
- **What is left of a pane with a hole** (`open`, ADR 0567) is loose glass: a blow meets the cells at its point (0.6 units wide for
  a bullet, 3 for a club) or under its `parts`, a blast meets all. Each needs an energy by its area and by the share of its round
  that the frame and its neighbours hold (1,000 for a loose splinter, about 160,000 inside a cracked region that still
  hangs together); the loosest go first, each for its share. Those cells crack through the point that was struck and go, and `Apply` answers the
  energy spent as its fourth value. If the blow is too weak for all of them it is a pane's blow as before: it cracks and adds up.
  Through a gap nothing is met and nothing happens. What lay beside a piece that went lets go by chance within 0.7 s (`delay`),
  slivers always, since the engine's collision passes over them. `Takes` answers beforehand, `Meets` and `Nearest` say where glass is.
- **How pieces leave** (`fly`): with what hit them, small ones ahead and tumbling, large ones behind, fanned out from the
  middle; the rest topples out of the frame the same way. Never against the blow.

- **As a collision** (`Solids`): what stands in as few convex polygons as the cuts allow; where every part of an older cell is
  there, the older cell stands for them. A pane that is only cracked is one polygon, whatever its cracks.
- **Later** (`Weak`, `Release`): which shard that borders a hole is held along less than half of its edge; and that shard, with
  whatever hung only on it, letting go without a blow.

LuaJIT's compiler is off in this file, in [`shape.lua`](shape.lua.md) and in the other code that runs only when glass breaks: for
the first panes of a game it took three times as long to compile it as it takes to run it, in the one frame that must not
stall, and it filled LuaJIT's cache, which is thrown away whole when it is full.

Cells and impacts are immutable across `Apply`; the arrays of `Remaining` and `Snapshot` are read-only. At most eight impacts
and 512 cells reach a message. Clipping merges corners nearer than 1/256.

`sheet()` is asked when all of a pane of tempered glass comes down. True: somebody else works its pieces out (the client's native world; the server wants none), and
`Apply` answers one piece, the whole outline.
