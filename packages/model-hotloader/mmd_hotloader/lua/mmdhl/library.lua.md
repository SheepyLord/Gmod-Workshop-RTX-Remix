# library.lua

Client Model Hotloader library and request lifecycle. `RequestSpawn` validates a selected asset, combines local
spawn defaults with explicit options, includes the saved NPC-health choice in that one request, and waits for the
server's acknowledgement. The server must have the Hotloader's pooled channels for a spawn to proceed.

Loaded by the client autorun; no standalone exit code. Reads local library data and ConVars; updates the client
library UI/cache and sends requested model actions. It does not publish player-wide defaults as userinfo.
