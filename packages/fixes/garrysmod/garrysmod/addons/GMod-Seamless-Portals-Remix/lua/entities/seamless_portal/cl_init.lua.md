# cl_init.lua

Client drawing and lifecycle of Seamless Portals. `seamless_portals_drawdistance` controls only the local portal
render distance and is now a saved client-local ConVar, not player userinfo sent at join. The add-on's separate
portal tool settings still use their server-backed tool protocol when a player uses them.

Loaded as the portal entity's client file. Inputs are portal entities, camera and local draw settings; side
effects are local rendering and client hooks. No standalone command or exit code.
