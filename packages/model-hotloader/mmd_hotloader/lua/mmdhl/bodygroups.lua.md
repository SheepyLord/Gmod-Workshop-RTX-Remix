# bodygroups.lua

The Model Hotloader client reads and saves each character's material visibility presets in its
library settings. The panel passes the chosen visibility flags to the spawn and the local player
keeps the chosen preset on respawn. If a preset disappears, the saved default applies.

The bodygroup editor asks `mmdhl.pictures.Preview` for the selected model and draws its preview
once the textures are available. Closing the editor releases its preview. A pending load can finish
without loading more textures. The client loads this file through the add-on. It has no command-line
arguments or exit code.
