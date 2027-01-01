# 0786. Keep the guest's character material registries

1 January 2027 UTC · Proposed · Character rendering

The host's normal client scripts can already be following the model's
materials when the verified local package runs. Hook sets are separate
but both see the same material objects and the same runtime settings.
An empty second registry can erase a working one. Client-only models
already created need not announce themselves again.

On the verified pass, keep an existing complete eye-white API. For the
outline, alpha and imported-part scripts, mark completion after the
hooks and commands are installed. Each script checks only its own mark.
This allows missing features to start independently. It also preserves
normal Lua reloads and a guest whose local scripts are the only copy.

The existing scanners still discover new actors. They own restoration of
their own material changes and retain the original per-frame work limits.
The guards share no material data or settings with another player.
