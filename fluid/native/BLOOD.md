# Liquid blood

A hit throws a torn sheet of threads: chains of drops to be, held together by the skin of the liquid. They leave with uneven speeds, so they stretch, thin out,
neck and tear into drops of uneven size, small ones left between large ones. The drops swing until they are round, fall, slow in the air by their size, splash where they
come down hard, leave a wet spot, gather on a wall to a bead that runs down it, and drip from edges.

## The simulation (`blood.cpp`)

Steps of 1/120 s, a row for each number of a drop, no memory taken while it runs, everything from the hit's seed. What is left over of a picture's time is
drawn ahead (`owed`), so that it is smooth at any frame rate.

- **The throw.** A thread is made of its knots' speeds: the shape of the speeds is the shape that it grows into. Half of a hit is two sheets that tear as they leave
  with the bullet, one an open cup, the other a flatter fan: an arc that widens is the rim, fingers with a drop at their tip run ahead of it, trails hang back
  towards the wound. A sixth is a smaller one that comes back towards whoever shot. The others are threads by themselves, single drops and a fine mist.
- **Threads.** Neighbours pull with pi times the surface tension times the radius of the neck between them, no faster than a loose end runs back (Taylor
  and Culick). The tension is that of blood drawn a third larger than it is. A piece of thread longer than 4.5 times its radius begins to neck and one of nine
  does so at full speed, which grows with the root of tension over radius cubed (Rayleigh and Plateau; Eggers and Villermaux, "Physics of liquid jets", 2008). By nature it is
  over in three pictures; here it takes some seven times as long, so that one sees it. Most necks are slow and a few quick: a thread tears here and there and
  its pieces run together. Were they alike it would become a dotted line. A loose end gathers a drop. At a full neck the thread tears; between two that part a small
  drop is left. Two that run together become one.
- **Drops.** Each has two ends that swing about its round shape with the frequency of a drop of its size (Lamb) and calm down; an end that was just torn is
  pointed. Drag is quadratic, by size. Mist is stopped by the air within a tenth of a second and is gone after half of one.
- **The way ahead.** The map is not known here. Up to five neighbours in a thread share a way, small single drops go along with a larger one near by. For
  each way the next 0.12 s is asked for as a straight piece; what stands in it becomes a plane, and each drop that crosses it has come down. With many of them
  the pieces are up to 0.25 s long. Whoever will be farther than 8 units from its leader by then, or does not meet that plane, gets a way of its own: near a corner
  neighbours meet different surfaces. A landing is looked for along the drop's own last 0.06 s. A drop whose surface turns out not to reach so far flies on, but each
  such miss takes half a second of its four: where nothing is ever found it would come down for ever.
- **Splash.** A drop larger than 0.15 units throws a crown: a ring of up to twelve knots that widens and rises, fingers on it that let their drops go; then the ring
  tears. It leans ahead where the drop came in flat. Smaller ones throw a few drops, by radius times speed squared. Its drops know the
  surface that they came from; of a flat splash it is also asked once what stands ahead, or they would go through the next wall.
- **On a surface.** At most 160 wet spots, beads and runs. More than the wall holds (each place holds more or less) runs down by fits and starts, leaves a
  film of its volume, and stops when the wall holds the rest. Over an edge and on an underside it hangs and drips, each drop later than the one before. After 38 to
  70 seconds a spot sinks into its stain. The way of a run is asked for in pieces of 2.4 units, halved to find an edge.
- **Rest.** When nothing moves `busy()` is false and `rests()` says when the first spot will dry. Lying spots are one still mesh, made anew at most four times a
  second, only when one came, went or changed.

Limits: 1,500 drops in the air, 48 threads a hit, 384 ways, 160 spots, 8 streams, 20,000 triangles in a picture.

## The surface (`blood_mesh.cpp`)

A thread is a tube round a smooth curve through its drops, thick at each and thin between them, as thick as its volume makes it; its ends and a drop's are
round or pointed as the simulation says. Rings of 5 to 24 corners by its size on the screen (30 to 432 triangles for a single drop; a double pyramid of 10 where it is less than two pixels wide), widened so that the
polygon has the area of the circle. What is thinner than a pixel is drawn up to 2.6 times as thick, for it would flicker. When a picture would have too many
triangles all have fewer. Each corner is worked out a second time from the shape of the picture before, along the same thread, also across a tear: that is its motion.

Spots are domes with a level top and an uneven outline, a running bead is a tear that is round below, its film a flat strip. Their rims go 0.02 units into the
surface. Triangles are clockwise seen from outside, the renderer's front.

## The renderer (`blood_view.cpp`)

`rtxwater_CreateMovingMesh`, `rtxwater_DestroyMeshLater` and `rtxwater_CreateMaterialLater` of the package's `d3d9.dll`, and persistent instances of the
Remix API, all looked for when the first blood flies. One moving mesh a picture, one still mesh for what lies, a surface in them for each colour. A colour's
material: opaque, roughness 0.08, the colour of thin blood raised to a power (blood is darker the thicker it is), light through thin parts.
Subsurface scattering follows the strongest channels of the selected linear RGB, including blue,
green and neutral colours. A changed palette rebinds the affected still mesh on the next worker
step. An unchanged colour does not recreate it. The API is named as
version 0.1000.1, as every client of the package must ([ADR 0445](../../docs/decisions/0445-old-api-clients-material-extensions-read-at-their-own-size.md)).

## Beside the game (`blood_flow.cpp`)

A picture is made on a thread of its own, which is there from the first blood on: what was said since the last one is done, then come the steps, the surface, the
hand-over and the next questions. The game's thread waits for the picture before, which is long done, takes back what it left, answers and starts the
next. So a hit is in the picture of its own frame, and an answer counts from the next. At rest the thread sleeps.
Between two pictures the game thread reserves space for each hit and each single drop using its own count.
The worker can reduce a hit if secondary drops took the space. Even if a pool emptied while
the hit was queued, the worker cannot exceed the count for which Lua reserved its budget.

The worker reports a bit for every colour still in use by a drop, pending landing, stream, pool or
surface awaiting replacement. Lua also reserves the colours of orders still in the queue.
Only the game thread edits that queue. Multiple edits of the same colour before a step take
one order. No readback from the graphics card is needed.

## Functions for Lua (`blood_lua.cpp`)

In the module's table. Numbers in and out, no garbage. What is wrong with a call is answered as `false, reason`; no Lua error is raised, and nothing of the simulation is held
while a string or table is pushed ([ADR 0454](../../docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)). Places and directions are three numbers each.

| Function | Arguments and answer |
|---|---|
| `BloodOpen` | `()` -> true, or false and why the renderer cannot show it |
| `BloodColour` | `(number, r, g, b)`: thin blood of that number (0 to 31), linear light |
| `BloodStyle` | `(rough, deep, through)`: for tuning. 0.08, 0.9 and 1 as made |
| `BloodHit` | `(at, way, gain, drops, colour, seed)` -> number of drops admitted for this throw. Zero means no room. |
| `BloodDrop` | `(at, velocity, radius, colour)` -> boolean |
| `BloodStream`, `BloodEnd` | `(id, at, way, strength, seconds, beat, colour, seed)` -> boolean / `(id)`. At most 8 |
| `BloodStep` | `()` -> whether another picture is wanted, count of landings, count of questions, seconds until something stirs, live colour mask as an unsigned 32-bit value. The first four results retain their meanings for older Lua. |
| `BloodGo` | `(seconds, eye, pixels, asks)`: the next picture. All the time that passed, after a rest too |
| `BloodAsk`, `BloodAnswer` | `(i)` -> from, to / `(i, share, normal)`; share: how much of the way is free, 1 all, less than 0 it lies in something solid. Unanswered ones are asked again |
| `BloodLanding` | `(i)` -> kind (1 a drop, 2 a run that ended), colour, radius, place, normal, velocity (of a run its way), thing, seconds it was surely in the air before |
| `BloodLanded`, `BloodMissed` | `(i, at, normal, thing, stays)` / `(i)`: there is a surface, or not |
| `BloodLetGo` | `(thing, velocity)`: it moved or is gone, its blood comes off |
| `BloodRetire` | `(unsigned colour mask)` drops only the chosen streams, drops, pending contacts and wet pools after the current replies reach the worker. The still mesh updates in that step. |
| `BloodClear`, `BloodStats` | all of it goes / a table of counters |

## Tests

`nl_fluid_blood_tests`: volume, tearing, the same seed, a closed skin with normals outwards at five distances, motion, limits and time in a storm of hits, a hit in a corner (every
large drop comes down, none behind a wall), splashes at 90 and 20 degrees, a run, drips, things that go, drops that nobody answers for, the thread beside the game, and the
Lua functions. The palette tests also cover wet surfaces at rest, rapid palette edits, the highest
colour slot and release after clearing.
