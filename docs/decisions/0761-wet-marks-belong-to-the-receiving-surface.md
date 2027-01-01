# 0761. Wet marks belong to the receiving surface

- **Status** Proposed 31 December 2026.
- **Scope** RTX Water, its lake material and the renderer. Extends the
  [wet edge](0557-white-water-rings-and-a-wet-edge-in-the-renderer.md) and the
  [per-body water rules](0713-each-water-of-a-map-by-itself.md).

## Ground

A dripper could enlarge its own puddle on the floor below before the client traced for the nearer
floor. Two drippers could put separate quads at the same depth. A body's wet material has a separate
job and remains independent of those marks.

Trace first. Use the receiving entity and its [creation ID](https://wiki.facepunch.com/gmod/Entity:GetCreationID),
or the world and its static prop ID from [TraceResult](https://wiki.facepunch.com/gmod/Structures/TraceResult),
with the local plane and surface property. Look in a 48-unit grid on that receiver. A drop hitting an
existing spot grows it by area up to a 16-unit radius and renews its drying time even at that limit.
A repeated sole must match its side, position and direction.

Rank contacts by their remaining wetness. If a stronger print dries faster, their two linear fades
can cross once. Recheck that pair at the crossing or when either is rewetted. A refreshed impression
can reclaim its patch from a fading sole. Clip the lower mark against a convex outline of the
other's visible texture. The full atlas rectangle had cut a square hole in a puddle around a shoe.
Both renderers use the resulting triangles at one fixed offset. A moving receiver changes its draw
matrix. When the game reports a platform under the character, measure stillness and travel in its
frame too. The contact trace at the foot still decides which floor receives the print.

Test for ground along every side of the growing footprint and empty space above it. A
[swept hull](https://wiki.facepunch.com/gmod/util.TraceHull) follows the ground along its steeper
axis and catches walls, prop dividers and raised rims between the point samples. When
[world contents](https://wiki.facepunch.com/gmod/util.PointContents) cannot show
the floor, check the corners with rays. On a moving platform the tested corners travel with
the floor. Sweep in world space before any further growth. A full puddle needs no new sweep.

Hull and corner probes share the existing 12 droplet traces per second. Repeated drops on one
established puddle aim for seven samples per second to leave room for a sweep and four platform
rays. A pending sole gets room for a second, shorter sweep near a wall. An unconfirmed footprint
waits for another contact without spending a step. Limits remain 14 steps per wet walk, 160 marks
and five mesh updates per second. A dense intersection can lose fragments after 24 pieces or 48
triangles on one mark. Only affected neighbours need new clipping.

The floor stays wet when an actor disappears. Removing the floor, cleaning the map or disabling the
effect releases the marks. They dry after half the time set for bodies.

## Lake colour

The native material and the mod layer use transmission (0.73, 0.82, 0.80) over 100 game units.
This keeps a green lake distinct from [Clear spring](0397-rtx-water-looks-like-water.md),
the swimming pool and the ocean. The lake asks for scattering of 0.17 per metre. Lowering scattering
alone made the deep water darker and left the cast strong. In a matched noon view of the stock lake,
the former preset gave a deep-water mean RGB of 98, 168, 129. With both changes it was 91, 120, 103.
The shallow sand retained more red. The map profile, manual choice and saved custom values stay intact.

Custom appearance takes effect with the native material. Its scattering request stays at 0.08.
The renderer adjusts the amount using the chosen absorption. The fallback uses the water type
for both transmission and scattering.

## Bank

[Patch 0266](../../runtime/patches/0266-Blend-open-water-into-the-actual-bank.patch) uses the spare
channel in the world-aligned cover grid to record how gently the ground rises through the
last 12 units of open water. A short ray measures depth. Two nearby rays estimate slope only for
shallow cells. The ordinary update covers 1,024 cells, with a full refresh on first use or after a
large jump. The bank needs no new image or pass. The foam grid alone cannot serve calm water
because it sleeps when no foam is present.

The bank reduces the strength of long waves, the foam film and near-normal reflection. Wet ground
blends through the waterline. Steep walls keep a narrow edge. Pools and water under roofs keep
their rules. The camera's medium, index of refraction and the ripples made by bodies stay as before.

The renderer extends a ray for decals by 0.1% so a wall can catch a nearly coplanar overlay.
Where all the candidates are behind the first water surface, the refracted ray handles the bed's
layer. An actual foreground candidate or an incomplete search keeps the ordinary path. In the
matched overhead view the bright ridge went from 24.2 red levels above neighbouring sand to 3.5
out of 255. The same test with a near-neutral, high-clarity custom material went from 23.9 to 3.5.
