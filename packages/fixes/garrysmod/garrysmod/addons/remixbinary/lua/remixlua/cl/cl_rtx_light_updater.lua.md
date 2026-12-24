# RTX light updater

The client render hook draws one hidden studio model at each selected light position so the
engine sends its local lights to RTX Remix. It reads the map's light data and tracks moving lamps.
The normal setting for `rtx_lightupdater_all` is 0. Below 256 lights the hook draws every helper
in every eligible view. On larger maps it uses the light updater's bounded list.

Set `rtx_lightupdater_fast 1` for the one-triangle helper or `0` for the original editor cone.
The setting takes effect during play. `rtx_lightupdater_debug 1` draws visible full-size cones.
`rtx_lightupdater_status` prints the number of selected helpers and the model in use. A different
mounted cone or unavailable compact model selects the original path. Shutdown and disabling
`rtx_lightupdater` release the helper entities.

When a map loads or the positions are recalculated, the updater temporarily indexes static props in
256-unit cells after seven searches. The exact 3D distance check and prop order are unchanged.
Tiny, oversized or malformed lists keep the full scan. The index is released after placement.

The helpers are drawn without the fixes' draw fix (`cl_rtx_misc.lua`), which every entity is given: they have one
material and no overrides, so the state that fix sets around a draw is set once around all of them, with the same
flags (static lighting) and `rtx_disablevertexlighting`. Under `rtx_experimental_manuallight` nothing is drawn, as before.

Every helper opts out of the Model Hotloader's player copy detection before its first draw. It can only
show the cone or the one-triangle model. The flag has no effect without the Hotloader.
