# cl_prints.lua

Initialization and map cleanup release each receiver mesh and clear the
captured lookup tables in place. Diagnostic counters return to zero.

The water client calls `Drop` with the dripper and the position and radius of the drop. `Walk` gets
contact samples and foot matrices. Both trace for a receiving floor. A platform owns a mesh in its
own coordinates. World geometry shares one mesh. Check the receiver and generation before drawing.

Only overlapping drops or repeated matching soles on the same plane and surface can merge. A new
drop refreshes a full puddle too. A 48-unit grid finds crossed marks. The wetter one covers
each shared area. Refreshing a lower mark can put it on top. A full puddle under another is
clipped again at most every half second while drips go on. A drip in between counts at the
end of that time. When their drying rates differ,
the client checks again at the predicted crossing on its existing refresh clock. The clipping
outlines enclose the atlas ink and omit clear corners and margins. A wet sole therefore cannot
cut a rectangular hole in a full puddle. Only the affected neighbours need new clipping. A mark
keeps at most 24 pieces and 48 triangles, so a dense cluster may lose small fragments.

The client samples the perimeter of each new band of ground to catch unsupported notches.
A swept hull checks the area above it for obstructions between samples. Its solid mask includes
prop dividers and the receiving platform's own raised edges. It clears the supporting face and
ignores the dripper and passing characters. Neighbouring contacts can share a clear patch of
level world ground for 0.65 seconds. On props and where the world contents cannot confirm
support, four rays check the corners. The corner checks stay valid in the platform's coordinates.
Before each increase in size, its mark checks the current world space above it. A mark keeps
its tested extent when the checks cannot run.
Only a confirmed step spends one of the walker's impressions. When the game supplies a platform,
the client measures stillness and travel in its coordinates before tracing the actual foot.

`rtx_water_footprints`, `rtx_water_wet` and the water effects switch must be on. There are at most
160 marks, 14 steps per wet walk and 12 drop, hull and corner traces per second combined. Steps
retain their own floor trace. Repeated drips in one pool target seven samples per second to
leave room for a sweep and four platform rays. A pending sole also gets room to try a shorter
sweep beside a wall. A mesh can change five times a second. Fully wet, unchanged
ground reuses its mesh.
The Source renderer binds a VTF atlas on the same geometry, including the water mirror. The
refraction view omits these dry-ground marks.

Marks last half `rtx_water_wet_seconds` after their last contact. Removal of a dripper leaves
them on the ground. Removing the floor, disabling marks or cleaning the map releases them.
`RTXWater.Prints.count` counts live records at the last refresh. `RTXWater.Prints.stats` gives
trace, step, contents, merge and mesh build counters plus live receiver and triangle counts.
The hull counter is a subset of the trace count.
No extra commands, file writes or process exit codes.
