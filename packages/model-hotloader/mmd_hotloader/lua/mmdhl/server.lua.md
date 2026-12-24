# server.lua

The Model Hotloader's server receives character actions and runs spawn and replacement requests.
It checks model approval, applies the saved fit and the player's choices, waits for the native model
and fit, and creates the requested character when its pictures are ready. Cleanup and disconnected
players cancel outstanding spawns.

In single player, a repeat request for a character whose pictures the client has acknowledged checks
the model and fit on the next tick of each stage. A missing or evicted model still waits for the worker.
Subsequent polls of that worker keep the 50 ms interval. The first appearance, multiplayer, and ordinary
calls to `mmdhl.LoadAsset(id, callback)` keep their original timers.

The server loads this file through the add-on. It reads saved settings, invokes native work, creates
game entities, and sends status messages. There is no command-line entry point or exit code.
