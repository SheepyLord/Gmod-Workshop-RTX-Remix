# audio

Ray-traced 3D audio for the RTX package ([ADR 0690](../docs/decisions/0690-3d-audio-beside-the-games-mixer.md)): sounds come from where they are, through
the map's walls, openings and rooms, into headphones (measured heads) or loudspeakers.

| Here | What |
|---|---|
| [`native/`](native/README.md) | the module `gmcl_nlaudio_win64.dll` (MIT), its tests and the command-line player |
| [`companion/.../nativeloader/audio.lua`](../companion/nativeloader/lua/nativeloader/audio.lua.md) | feeds the module the map, moving things, places and settings |
| [`companion/.../nativeloader_audio.lua`](../companion/nativeloader/lua/autorun/client/nativeloader_audio.lua.md) | the page **3D audio** in the RTX Remix tab |
| [`packages/audio`](../packages/audio/README.md) | what ships: the module and the head table |
| [`tools/audio/build_heads.py`](../tools/audio/build_heads.py.md) | makes the head table from the SADIE II recordings |
