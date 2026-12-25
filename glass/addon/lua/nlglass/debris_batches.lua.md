# debris_batches.lua

Client-only helper included by `debris.lua`. Owns immutable settled meshes in 1024-unit XYZ areas,
offset half a cell around zero and grouped by material and tint. Each part of a pile is a mesh of glass and one of broken
edges, the edges drawn up to 1,600 units. `Add`, `Remove`, `Tick`, `Draw`, `Count`, `Clear` are manager-internal calls.
Additions retain old valid meshes. A trailing 200 ms debounce, with a 750 ms maximum delay during
continuous arrivals, schedules a snapshot. One job shares two flat arrays of numbers across all areas. Transforms stop at
4,000 vertices or a measured 0.7 ms allowance per frame, checking time after each whole piece; at least one piece can
progress. One part (4,000 vertices at most) is uploaded a frame, through the mesh library: a quarter of a microsecond a
vertex, where tables of vectors took 0.65 (ADR 0520).

A snapshot takes the pieces that lie in no valid mesh and the smallest meshes that fit into the last one with
them. The other meshes stay: a piece that comes to rest later, or one that is woken, costs one part of its pile
and not the whole of it, and two meshes that fit into one become one the next time.

A shard is one thin sheet, in the air as in a pile ([`debris_mesh.lua`](debris_mesh.lua.md)): its walls go to the mesh of edges.

Replacement publishes only after every mesh of the snapshot exists. New arrivals request a later revision;
removal cancels staging. Wake/removal/shrink immediately hides its affected immutable chunk;
other chunks remain drawn, and survivors draw individually until replacement. Failed builds
retain old valid geometry and retry after one second. Superseded/canceled GPU meshes retire at
most four/frame instead of all at publication; cleanup frees all outstanding meshes immediately.
`Count` uses maintained counters. `tick_ms`, `upload_ms` and the retirement queue feed
manager QA metrics. Ready areas schedule oldest-due first to prevent continuing arrivals from
starving other piles. `Draw(view)` conservatively culls area spheres and returns draw/culled
piece counts. Tick/upload peaks are retained until `Clear`. No file, server or network operations;
exceptions are caught, no exit code.

Only dirty/in-progress areas enter the rebuild work set. An unchanged settled area is never
visited by Think; drawing still visits its visible batches.
