# mmdhl.lua

Both realms use `life_landing.lua` to resolve velocity at the point of contact. Only
the server module collects contacts and submits a landing for damage.

Garry's Mod loads this autorun entry in each Lua realm. It loads the Hotloader
modules and installs the entity adapters for legacy ragdolls. It records the
identity of its bone-matrix adapter when it chains to the engine's C method.
The client presentation code uses that identity to preserve other add-ons'
custom pose methods.

After the anatomy files it sends and includes the Dynamic Active Ragdoll's
([ADR 0303](../../../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)): `mmdhl/active_model.lua` and
`mmdhl/active.lua` in both realms, `mmdhl/active_ui.lua` on the client.

Both realms load the opt-in [Life trace](../mmdhl/life_trace.lua.md) after the sound layer. A host
who disables protective reaching also releases targets the active body engine had already received.
