# sv_32_rtx_tool.lua

Server RTX tool dispatch for the Advanced Material Editor. `RTXTool.UsesMode` now uses the existing positive HELLO
state and protocol version rather than the client's userinfo ConVar. A withdrawn, absent or mismatched HELLO keeps
the Source/VMT tool route; a matching active HELLO enables the RTX route.

Loaded only by a server with this editor. Inputs are the player's HELLO state, tool action and material targets.
Side effects are server-backed material edits and replies through the editor's existing channels. No standalone
exit code.
