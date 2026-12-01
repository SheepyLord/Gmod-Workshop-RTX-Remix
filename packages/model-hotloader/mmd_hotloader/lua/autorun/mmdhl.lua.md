# mmdhl.lua

Garry's Mod loads this autorun entry in each Lua realm. It loads the Hotloader
modules and installs the entity adapters for legacy ragdolls. It records the
identity of its bone-matrix adapter when it chains to the engine's C method.
The client presentation code uses that identity to preserve other add-ons'
custom pose methods.
