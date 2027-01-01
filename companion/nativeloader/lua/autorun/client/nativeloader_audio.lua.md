# nativeloader_audio.lua

Starts the [3D audio](../../nativeloader/audio.lua.md) in RTX starts (nothing in others) and builds its page, **Sound > 3D audio** in the RTX Remix tab: the switch, a line that
says what runs, the sound that circles the listener, output, ears and head size, rooms, walls, rays, the kinds of sounds, defaults. Texts go through the companion's
catalogs (six languages and English). `NativeLoaderAudio` is the table of `audio.lua`.

A guest keeps a controller that the normal client scripts already started.
When the server did not supply it, the verified local scripts can still start
one. A page without a Lua controller returns before it can install a broken
panel. A host from before that check still hooks the menu with such a page,
and the verified scripts take its hook and its entry in the menu that
was built already out before they add their own.
A controller without a native module keeps the status page and the
game's ordinary sound. See [ADR 0784](../../../../../docs/decisions/0784-one-audio-controller-per-listener.md).
