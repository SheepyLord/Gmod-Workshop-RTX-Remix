# server.lua

Server receiver for Mesh Separator placement. It checks the player, asset, source model, reach and server policy,
then places a generated static prop and replies on `mmdhl_separator_result`. It accepts the optional settings tail
from a new client; older clients still use their userinfo or the local host's own ConVars/defaults.

Loaded only on a server that installed Model Hotloader. Inputs are the validated net request and model asset.
Side effects are a placed prop, undo/cleanup state and a reply. It has no standalone exit code.
