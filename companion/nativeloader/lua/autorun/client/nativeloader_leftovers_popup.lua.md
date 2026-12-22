# nativeloader_leftovers_popup.lua

[ADR 0235](../../../../../docs/decisions/0235-a-window-when-rtx-is-left-without-its-loader.md),
[ADR 0459](../../../../../docs/decisions/0459-the-leftovers-window-names-the-missing-loader-file.md): a window that
tells the player RTX Remix is still in the game while its loader, or one of the loader's two files, is gone, and what to
do.

- **Why.** A player who removes the loader from `bin\win64`, often while unsubscribing from the RTX package, keeps every file
  the loader deployed: Garry's Mod mounts the add-on folders by itself, but without the loader RTX Remix neither starts
  nor removes itself (the loader removes the package only in a start it runs, ADR 0025).
- **When.** Garry's Mod runs no add-on code in its main menu: the menu state loads a fixed list of its own files, and
  only the loader adds the companion's menu scripts there. So the first moment is a map. This file runs in the client
  realm and stops at once in a start where this machine's loader started RTX (`NativeLoaderRTXStart()`).
  It stops as well when the loader can start in this game, which `file.Exists` in `BASE_PATH` tells: the x86-64
  branch's game needs `bin/win64/winmm.dll` alone; the default, prerelease and dev branches' 64-bit game needs that file
  and `bin/win64/wsock32.dll`, which hands the start to it. `garrysmod/bin/win64/lua_shared.dll` tells those branches
  (the x86-64 branch keeps its Lua engine in `bin/win64`). An error checking a path also ends the autorun. Otherwise,
  four seconds after `InitPostEntity`, in a single-player game or for a listen server's host, it shows the window
  unless the player chose **Don't show this again** (`data/nativeloader_companion/leftovers_popup.txt`). On another
  machine's server it shows nothing and reads nothing: a player without the loader who joins a listen server hosted
  with the RTX package runs this file as that server sends it (a client autorun), and that server sends the
  translations without their content.
- **What the server did.** The server's [`nativeloader_leftovers.lua`](../server/nativeloader_leftovers.lua.md) has
  tried to remove the package at `Initialize` and wrote the outcome to
  `data/nativeloader_companion/leftovers_state.json` (`outcome`, `error`, `at`). When it removed the package
  (`removed`, `partly removed`), it shows the short window itself and this file does nothing (it may not even be there
  any more). A state written more than ten minutes ago belongs to another game and is ignored. With one of the loader's
  files still there the server does nothing, so the state is not read.
- **The window** ([`nativeloader/leftovers_window.lua`](../../nativeloader/leftovers_window.lua.md), long form).
  Its instructions always name both of the loader's files.
  - the title "RTX Remix is still in this game, but its loader is gone", what happened, and the server's reason when
    it gave one ("It could not remove itself now: ..."). With one file still there: "RTX Remix is still in this game, but
    a file of its loader is missing", and which one;
  - **Recommended: put the native loader back**: download the loader's zip from the latest release and put both
    `winmm.dll` and `wsock32.dll` from it into `GarrysMod\bin\win64`; to keep RTX, stay subscribed and start the game;
    to remove it, unsubscribe, start once and quit (the loader removes everything it installed and puts the player's own
    files back), then delete both files;
  - **Or remove it by hand, with Garry's Mod closed**: the package's folders in `garrysmod\addons`, its files in
    `garrysmod\lua\bin`, its Remix mods in `rtx-remix\mods` and its folders in `garrysmod\data`, read from the
    loader's journal (`native-loader/state.json`, `current.files` of the package `gmod-rtx-remix`; another package's
    files are left out); without the journal, the main folders by name and the uninstall steps on GitHub
    (`README.md#uninstalling`). The loader's other file, when one is still there. Last `GarrysMod\native-loader` (its
    backup folder holds the player's own files the loader had moved aside), and the console commands that put the sky and
    lighting back;
  - buttons: **Open the release page** (the latest release on GitHub), **Copy these steps** (everything as text, with
    the release page), **Don't show this again**, **Close**.
- **Language.** The player's, from the companion's translations (`nativeloader/i18n_data.lua`, `nativeloader_language`
  else `gmod_language`), without loading `nativeloader/i18n.lua`, which is made for RTX starts. The translations are
  read once, when the window is about to show, never at load: on a client that joined another machine's listen server
  the include failed (the server sends the 1.2 MB file without its content, "datapack file entry has no data") and
  Garry's Mod showed that player "The addon "nativeloader" is creating errors" (2026-12-17). Edit the English text in
  `TEXT`; the translations are in `companion/i18n/<language>.po`.

Tested by [`tools/tests/test_leftovers_popup.py`](../../../../../tools/tests/test_leftovers_popup.py.md).
