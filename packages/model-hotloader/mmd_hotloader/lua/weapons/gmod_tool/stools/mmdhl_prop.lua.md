# mmdhl_prop.lua

Server-backed Static Prop tool for imported Model Hotloader assets. A click validates the chosen shared asset,
then places it with the player's scale, turn, freeze, collision, gravity, surface and color choices; right click
opens attachment and reload selects an existing prop.

The collision, gravity and surface settings are saved client-local. On a single-player or listen host, the tool's
server half reads that host's ConVars in-process. A remote server may still read old clients' userinfo through the
tool framework; a new client on an older server uses that server's defaults for these three choices. The client UI
and the library's explicit prop-spawn request keep their choices.

Loaded by Sandbox as the `mmdhl_prop` tool. Inputs are the owner, aim trace, asset and local/tool settings. Side
effects are server prop placement and notices only on tool use. No standalone command-line exit code.
