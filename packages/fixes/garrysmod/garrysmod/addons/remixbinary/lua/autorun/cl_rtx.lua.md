# cl_rtx.lua

GPL-2.0 RTX fixes client entry point. Requires RTXFixesBinary, loads the shared/client
rendering scripts, restores rendering cvars and registers model-reload and shutdown cleanup hooks.
It runs through the engine in ordinary sessions, or through the verified RTX catalog in multiplayer.
It has no standalone command-line interface.

NikNaks is optional. Both the normal and the verified multiplayer initializer check for its Lua module or its folder's
init.lua before calling require. With neither file available, the client goes straight to the built-in map reader.
Calling require on a missing file sent a Lua error to the host even inside pcall. An already loaded NikNaks takes
precedence, and a broken install still has the map reader as a fallback. The [host](sv_rtx.lua.md) sends the map
interface, the client and shared scripts and the runtime patcher alongside the client autorun.

The verified late multiplayer initializer sets NATIVELOADER_VERIFIED_MULTIPLAYER only in its
scoped script environment. In that context the initial/final model hardware-cache flushes are
skipped: the world already holds static-prop mesh references. Existing meshes stay valid and
the native VTX hooks serve subsequent loads. Ordinary early engine loading keeps both reloads.

Loaded normally (outside that environment, once the binary module is installed), it sets the
global NATIVELOADER_RTX_NORMAL_LOAD. The verified initializer then finishes without running the
payload a second time: on a listen host, an sv_allowcslua 1 server or a server that ships these
add-ons, the normal load already ran it.

The final flush (one second after InitPostEntity) runs while the world is drawn. With queued
rendering (mat_queue_mode 2, what gmod_mcore_test 1 picks) it raced the material system's thread
drawing the meshes it discards: about half of the native loader's PoC starts crashed in studiorender
(review R4, 2026-10-31). It now switches queued rendering off, flushes four frames later (leaving
that mode, the material system waits for its thread), and puts the player's mat_queue_mode back; if
the switch does not take, it skips the flush and says so.

Native loader (ADR 0206): this file and the add-on's other autoruns (sh_rtx.lua, sv_rtx.lua, tmc.lua,
matdebug.lua) first return unless the companion's first autorun says this machine's loader activated RTX
(NativeLoaderRTXStart) or the verified multiplayer initializer runs them. A start through an off switch, a game
whose loader was removed, or files a loader left behind therefore run none of the fixes without the runtime.

Native loader (ADR 0261, ADR 0262): the ShutDown hook RTXTextureCleanup_MapExit calls the binary
module's RTX_CleanupMapTextures, which uncaches every material and so destroys their variables at once. A
material setter queued before it (queued rendering keeps the raw variable) then ran on freed memory
when the game left threaded rendering, and the game closed with 0xC0000409 at `disconnect` or a level
change. ADR 0261 had this hook call the engine guard's nlengineguard.RunQueuedRenderCalls() first. Since
ADR 0262 the module's cleanup does that itself, whoever calls it (this hook, any Lua calling the global,
the console command rtx_flush_textures): it asks the engine guard's exported flush to run the calls the
main thread has queued, prints "Ran <n> queued render calls before the purge" when it ran some, and,
when it could not make sure, skips the purge with one line ("Purge skipped: queued render calls could
not be run first (<why>)") and returns false (the textures stay in memory until a later cleanup can run). With a
single-threaded material system nothing is ever queued and the cleanup runs at once. The hook is again
only the pcall of the global and its two outcomes.

The client looks for `garrysmod/bin/win64/lua_shared.dll` through `BASE_PATH`. If present it tries RTXFixesBinaryMain first. Otherwise it tries RTXFixesBinary first. The native engine-line mismatch permits one retry in either direction. If both opens report a mismatch, the client prints the names in the order attempted and raises the second error. Any other error propagates immediately. Multiplayer with neither binary keeps the existing skip message. A successful open publishes RTXFixesLoadNative for the Water and debug adapters. They use the same layout hint and error handling. A fresh or refused fixes open clears the helper. The verified multiplayer initializer sees the normal-load marker only after the selected fixes client opens.

Native loader (ADR 0457): right after the binary module and the map interface are there, the file opens `maps/<map>.bsp`
through `file.Open` and hands its size and a reader to the module's `RTX_FindSkyboxRoom`. The module finds the sealed room
of the map's 3D skybox and leaves it out of the whole-map drawing (`rtx_patch_hide_skybox_room`, on). This happens in the
autorun, before the map's first frame, because Remix keeps what it has once seen while that is out of view. One console
line says what came of it (`[gmRTX-cl] 3D skybox camera at ...`). Whatever goes wrong with the file or in the module costs
that line only: the room is then drawn as before. An older binary module has no such function, and nothing is read.
