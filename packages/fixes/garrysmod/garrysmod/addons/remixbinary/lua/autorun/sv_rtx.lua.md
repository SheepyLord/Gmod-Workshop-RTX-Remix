# sv_rtx.lua

Garry's Mod runs this server entry point when the RTX fixes are active. It tries the optional NikNaks library
when its Lua module is present, loads the fixes' shared and server files, and registers the light and sky
editor network handlers. The existing permissions on spawning lights and changing the sky remain in force.

The host registers the Lua dependencies of [cl_rtx.lua](cl_rtx.lua.md) with AddCSLuaFile on every RTX start.
This includes the map interface, shared and client folders and runtime patcher. Guests need those files
even with client-side Lua disabled. The server leaves that setting alone and lists the shipped files explicitly
to keep unrelated add-ons, server code and tests out of the download. The delivery test checks this list
against the package. When adding a new client script, update the list here as well.

There are no command-line inputs or exit codes. The game invokes the file at startup and reports errors
in the console. An off-switch start returns before any of the above.
