# hotloader_depth_harness.lua

The extracted source also registers shadow cleanup callbacks. The harness
captures both expected events and invokes them with no registered shadows.
The [refresh fixture](hotloader_refresh.lua.md) covers live registrations.

Runs actual material registration and DrawCarrier code extracted by test_hotloader_depth.py. Engine
stubs reject DepthWrite on Remix, simulate renderer initialization and delayed Source textures, and
record draw/material calls. Checks cache invalidation, both Source depth-view flags, public material
names, color/flashlight draws, Source alpha/cull/texture preservation and render-state restoration.
Counts lighting and flashlight calls on empty and populated translucent passes, including soft
triangles, edits between passes and a network override due for a new poll.
Also makes a character's materials ahead of it (`mmdhl.ReadyMaterials`), a step at a time: they must be the ones
a first draw makes, that draw must then make none, and a draw in the middle of it must not change anything.
No game or user files are accessed. Run through the Python test runner.
