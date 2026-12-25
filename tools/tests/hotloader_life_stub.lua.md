# hotloader_life_stub.lua

A stand-in for the natives' half of life and feelings (`mmdhl.native.SetLife`, `LifeMood`, `LifeEvent` and the rest) with the same names
and rules: it checks every argument as the natives do, draws nothing and remembers the calls.
[hotloader_life_harness.lua](hotloader_life_harness.lua.md) gives it to the client's half. Not part of the package.
