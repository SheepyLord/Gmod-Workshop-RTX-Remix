# debris_detail.lua

MIT pure numeric client planning helper. `Pack(fragments, first, last, coarse, localEye)` validates
bounded positive-area polygon metadata and returns ordered groups referencing every retained input
once. Does not modify any polygon or authoritative pane state, build geometry, read engine objects,
send messages or write files. Geometry validation still runs before any mesh/native allocation.

When crowded, fragments whose bounds lie fully beyond 256 units of the viewer may share one rigid
transform. Groups stay in a 32-unit pane-local cell, contain at most eight fragments/512 hull points,
and only include fragments whose width/height are at most 64. Thickness must match. All original
polygons/sub-hulls remain intact, including disjoint outlines and holes. Nearby and large fragments
remain separate. Groups respond to subsequent damage by moving; fine pieces retain binary fracture.
No exit code or side effects; invalid metadata is omitted.

`Preview` draws what has no body yet: a few meshes a break, from the receiving frame on, while the bounded queue of bodies
drains. `Add(rows, context)`, `Remove(row)`, `Offset(group)`, `Impulse(origin, radius, speed)`, `Draw(retire)`,
`Clear(retire)`. Up to 24 rows that let go at the same moment share a ballistic trajectory; bodies start at the exact pose
of the mesh. A piece may wait (`delay`): clumps of tempered glass stand a moment, white, and what lay beside a shard that went
lets go within the next second. A blast shakes them loose (`Impulse` then answers true). The
clock of a flight is capped at 0.5 seconds during an import; eight kicks a group. No network, files or physics.
