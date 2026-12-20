# materials.lua

The Hotloader uses this module to expose parts and materials through Source's
entity methods and to send visibility and forced opacity to the renderer.
A local edit triggers a check immediately. Other changes are polled every
eight presentation frames after the initial stagger. Clients using bulk bone
capture compare the resulting per-part flags with the last successful visibility
send. Only changed flags need JSON encoding. The original polling path remains
available through `mmdhl_native_bone_capture 0`.

On the server, `SetBodygroup` group 0 set on a player (the start of a pass over every bodygroup: Sandbox's player
class at each spawn, Enhanced PlayerModel Selector) calls `actors.lua`'s `mmdhl.PlayerPartsSwept`, which puts the
player model's chosen preset back the next tick ([ADR 0438](../../../../../docs/decisions/0438-a-player-model-keeps-its-body-group-preset.md)).
