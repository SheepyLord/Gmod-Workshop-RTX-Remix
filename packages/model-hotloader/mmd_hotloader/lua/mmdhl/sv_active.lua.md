# sv_active.lua

[active.lua](active.lua.md) includes the server controller after its shared settings and properties are ready.
It hooks character creation, hits, the physics gun and cleanup, drives the native simulation and hands the
body back to Source. The server loads the controller locally. It never sends this file to joining clients.
Its settings, inputs, state transitions and shutdown are described in the shared file's guide.

The removal timer and crowd cleanup check both the actual held limb and the selected Face Poser target. A stored snapshot on its own cannot keep a corpse forever.
