# Physgun colour synchronization

The RTX fixes use `cl_weaponcolor` when a gamemode provides it. Some remote
gamemodes omit that Sandbox convar. The script now uses its existing default
physgun colour values in that case, so its delayed initialization does not
raise a Lua error. This is part of the separately licensed RTX fixes payload.
