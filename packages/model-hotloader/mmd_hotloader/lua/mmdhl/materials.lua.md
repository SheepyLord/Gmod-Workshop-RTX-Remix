# materials.lua

The Hotloader uses this module to expose parts and materials through Source's
entity methods and to send visibility and forced opacity to the renderer.
A local edit triggers a check immediately. Other changes are polled every
eight presentation frames after the initial stagger. Clients using bulk bone
capture compare the resulting per-part flags with the last successful visibility
send. Only changed flags need JSON encoding. The original polling path remains
available through `mmdhl_native_bone_capture 0`.
