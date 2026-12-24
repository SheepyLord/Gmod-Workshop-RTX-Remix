# secondary_collision.lua

The Model Hotloader loads this file on the client and the host. It reads the hair and clothing
collision flags. The client reports demand in single player. Each active host tick supplies
owners, exclusions, living players and NPCs to the native physics scene. It has no standalone
command or exit code.

Players are considered first. Each overlapping box feeds the same classifier, so each nearby
entity is checked once. The classifier empties its table before making the storage available for
another tick. Ordinary props in single player need no network owner. A server still supplies
the owners needed by other clients. The visibility schedule and collision shapes stay the same.
If an initial whole-map capture or a crowded area leaves a large table behind, a much smaller
capture drops that table. Stopping the scene also releases the storage.
