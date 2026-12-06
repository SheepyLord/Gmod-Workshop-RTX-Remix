# Physgun colour synchronization

The RTX fixes use `cl_weaponcolor` when a gamemode provides it. Some remote
gamemodes omit that Sandbox convar. The script now uses its existing default
physgun colour values in that case, so its delayed initialization does not
raise a Lua error. This is part of the separately licensed RTX fixes payload.

On remote maps where an effect material never gets a Remix hash, the early
`Think` callback may keep firing even after `hook.Remove` in a replacement
hook library. A local stopped flag and map generation make that callback inert
after one terminal notice. The first HUD frame has the same guard. Periodic
checks use one timer chain per map; stale callbacks return without logging,
and a manual refresh starts a new bounded chain. A newly found material still
updates the physgun colour during the check window.
