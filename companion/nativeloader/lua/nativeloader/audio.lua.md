# audio.lua

The Lua side of the 3D audio ([ADR 0690](../../../../docs/decisions/0690-3d-audio-beside-the-games-mixer.md)); `include` returns its table. The module
[`nlaudio`](../../../../audio/native/README.md) is loaded when the setting is first on in a map and stays until the map ends.

- **The map** (`Think`, 0.7 ms a frame): the module names the stretches of `maps/<map>.bsp` it wants, 1 MB at most is read at a time; then the `$surfaceprop` of
  each texture and the `.phy` of each static prop's model. Building runs on the module's thread. A map that cannot be read costs walls and rooms, not the direction.
- **Ten times a second while something sounds:** doors, crates and vehicles within 1,600 units that are large enough to hide a sound (160 at most); where voices, shots and
  props really sound and which entities are the player's own. Source already places the package's
  secondary NPC voice channel at the head. Its ragdolls start at the pelvis, so a valid mouth
  position supplies their offset. Without the active rig the usual centre remains available.
- **Settings:** `rtx_audio` (1), `rtx_audio_output` (0), `rtx_audio_head` (1), `rtx_audio_head_size`, `rtx_audio_room`, `rtx_audio_walls` (100), `rtx_audio_quality` (1),
  `rtx_audio_weapons`, `_voices`, `_steps`, `_objects`, `_ambience` (1). All on this computer; no server is told or asked.
- **The module's table** `nlaudio` leaves the game's globals as soon as it is loaded, also when a guest's verified scripts, which have globals of their own, load it:
  a server's Lua does not get at it.
- `state`: `off`, `missing` (no DLL), `failed` (an engine the module does not know; `reason`), `running`. `Test()`, `Testing()`, `Stats()`, `Playing()` for the page and for measuring.

No sound is started, stopped or changed here. Tested by [`test_audio_lua.py`](../../../../tools/tests/test_audio_lua.py.md).
