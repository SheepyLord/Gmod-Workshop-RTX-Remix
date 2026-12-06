# client.lua

Client Mesh Separator editor and placement request. After a player selects a piece, it builds or shares the
static-prop asset and sends `mmdhl_separator_place` to a cooperating server. The request now appends the locally
saved collision, gravity and surface choices after the established fields; an older server can ignore the tail.

Loaded with the Model Hotloader client. Inputs are the selected model, pose, asset and local prop settings. Side
effects are local preview/import work and a message only when the player places the piece. No standalone exit code.
