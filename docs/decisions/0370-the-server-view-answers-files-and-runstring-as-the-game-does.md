# 0370. The server view answers files and RunString as the game does

- Status: Accepted 2026-12-07, from the review the user asked for before the upload ("Perform a round of code review
  for all changes, fix potential issue you found, then push to GitHub and Workshop").
- Builds on the server view ([ADR 0364](0364-the-server-view-is-a-live-window-on-the-game.md)); corrects two of its
  answers and one of [ADR 0356](0356-filtered-server-lua-view-with-gamemode-exception.md)'s file rules, and closes
  one way round it.

## Context

The review read every change since the item's last upload (`75752c1b`). In the view a server's own client Lua runs
in, these answers differed from the game's in ways an ordinary server add-on meets:

1. **Every file in another search path was hidden.** `OwnedPaths::hidden` knew `GAME`, `MOD`, `LUA`, `LCL`, `LSV`,
   `DATA` and `BASE_PATH` and answered "hidden" for every path in any other (a comment said so: "unsupported search
   paths never reveal owned files"). GMod has more: `WORKSHOP`, `DOWNLOAD`, `THIRDPARTY`, `BSP`, each mounted game's
   folder (`cstrike`, `hl2`, `tf`) and each Workshop add-on's title. Sandbox's own spawn menu lists a game's and an
   add-on's models with `file.Find(path, <game folder or add-on title>)`, and it runs in the view: its Games and
   Addons trees were empty. A content check such as `file.Exists("sound/x.mp3", "DOWNLOAD")` was always false.
2. **`RunString` raised a chunk's error into its caller.** GMod's `RunString(code, identifier, handleError)` with
   error handling on, the default, reports a runtime or syntax error and returns; the calling function goes on. The
   view's did `return chunk()`, so a receiver that runs sent code stopped at the first chunk that failed.
3. **`file.Find` judged a listed name alone as well as its path.** A file or folder whose bare name matched an owned
   path was left out of the listing of any folder.

Two ways the package still showed:

4. Every native loader package's archive is mounted by GMod with its `native/` folder (the manifest and payload),
   which `file.Exists("native/manifest.json", "GAME")` finds.
5. `package.loaded._G` (and the registry's `_LOADED._G`) was the game's own global table, and `package.loaded.debug`
   the game's `debug`: one read, and a script had everything the view leaves out.

## Decision

1. A search path the view does not project is judged as the game's own (`GAME`): the package's deployed files stay
   hidden there, every other file is the server's to find. In the game's search paths the folder `native` and what
   lies under it are hidden; GMod has no folder of that name.
2. The view's `RunString` (and `RunStringEx`) with error handling on runs the chunk protected, reports its error
   through GMod's own `ErrorNoHalt` with the chunk's stack and none of the view's frames, and returns nothing. A
   syntax error is reported the same way. With `handleError` false it returns the error text, as before.
3. `file.Find` judges each listed name by its whole path.
4. What `package.loaded` answers names the view's own tables: `_G` is the view, and a library the view answers
   through a facade (`file`, `util`, `debug`, `string`, `jit`, `package` and the others) is that facade.

## Considered and left: hook tables that take a server's edits

GMod's `hook.GetTable()` answers its live table, and a script may edit an event's entries there
(`hook.GetTable().HUDShouldDraw.SomeAddon = nil`). The view answers a copy of the table and of each event's entries,
so such an edit changes nothing. Handing over an event's own table where it holds nothing of the package's was
built and taken out again: a server's files run before the package's late start, so at that moment no event holds a
package hook, every event's table would be the game's own, and a script that kept one would find the package's hook
in it later. Leaving the package's hooks out of what a server's Lua reads is what the view is for; the copies stay.

## Consequences

- Server add-ons that read other search paths or run sent code with `RunString` behave as without RTX on the two
  builds the view runs on.
- Still different from the game, and known: an edit of `hook.GetTable()`'s, `concommand.GetTable()`'s or
  `package.loaded`'s answer does not reach the game (an add-on that registers a module by writing
  `package.loaded[name]` does not find it again; `module()` and `require` work); a server's own hook, command or
  module whose name contains one of the package's words (`rtx` inside `StartXP`) is missing from what its own Lua
  lists; the package's add-on files are visible in `GAME` under their mounted names (`lua/autorun/...`), since some
  of them replace stock files a server may rightly look for. None of these is a promise the view made (ADR 0356).
- The RTX client module is rebuilt (`owned_paths.cpp`, the view's Lua is compiled into it).

## Verification

`test_owned_paths.cpp` (a mounted game's models, an add-on's by its title, downloads, a map's embedded files are
there; the package's files and `native/` are not, in any search path; the old "everything hidden" check is gone).
`server_view_harness.lua`: `compile` (a handled error is reported once with its stack and no view frame, the chunk's
earlier statements ran, nothing is returned, a syntax error is reported), `facades` (a folder called `native` inside
another folder is listed, the packages' `native` at the root is not), `globals` (`package.loaded._G` and the
registry's `_LOADED._G` are the view, a facaded library's entry is the facade) and `hooks` (a table kept from
`hook.GetTable()` before the package hooked that event never shows the package's hook). Each new check fails on the
code before its change. The full Release gate. Not tested in a game: the checks are the unit tests and the harness.
