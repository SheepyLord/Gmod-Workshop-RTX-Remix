# 0459. The leftovers window names the loader file that is missing

- **Status** Accepted 2026-12-21, in the round the user asked for that day ("Review and merge all items, and also review
  the repo's current state"). Found when the documents were checked against the code.
- **Scope** The companion's window for a game without its loader, and its texts. Package only: no change to the loader or
  to a native module.
- Amends [ADR 0235](0235-a-window-when-rtx-is-left-without-its-loader.md), decision 3, and
  [ADR 0308](0308-the-loader-on-the-main-branches.md), decision 8, for the window. The automatic removal of
  [ADR 0206](0206-rtx-a-removed-loader-left-removes-itself.md) keeps its rule.

## Context

- The loader is two files in `bin\win64`. The x86-64 branch's game loads `winmm.dll`, the loader itself. The 64-bit game
  of the default, prerelease and dev branches loads `wsock32.dll`, which from loader 1.0.5 on only hands the start to
  `winmm.dll` ([ADR 0324](0324-wsock32-forwards-and-winmm-starts-the-loader.md)). There one file alone starts nothing.
- The window told a player whose loader was gone to download `winmm.dll` and put it back. On the default branch RTX then
  neither started nor removed itself.
- After that the window stayed away, because either file counted as an installed loader.
- Two more ways lead there: a player who moves from the x86-64 beta with `winmm.dll` alone, and an antivirus program that
  takes one file (Windows Defender removed loader 1.0.4's `wsock32.dll`).

## Decision

1. **Every text names both files.** The first step says to download the loader's zip and to put both files from it into
   `bin\win64`, as the release page tells players to.
2. **The window shows when the loader cannot start in this game**: without `winmm.dll` on every branch, and without
   `wsock32.dll` where the game keeps its Lua engine in `garrysmod\bin\win64` (the default, prerelease and dev branches).
   On the x86-64 branch `winmm.dll` alone is still a whole loader.
3. **With one file left, the window says which one is missing**, and its list for a removal by hand has the other one. It
   does not read what the server wrote about its removal: the server did nothing in that start.
4. **The automatic removal still waits until both files are gone.** One file left can mean a player who wants RTX back,
   and a removal would take 3.5 GB of files away from them. The RTX client module checks the same (`loader_installed`).
5. **The two chat lines after a removal name no file.** `Player:ChatPrint` takes at most 255 bytes, and the Russian line
   had 253. The window that opens with them names both files.

## Consequences

- A player who put back `winmm.dll` alone now learns what is missing, at the next map of a single-player game.
- Loader 1.0.4's `wsock32.dll` holds the whole loader and can start without `winmm.dll`. With an off switch such a game
  shows the window although the loader could start. Its advice is right all the same: the two files belong together.
- **Don't show this again** covers both forms of the window.
- [`test_leftovers_popup.py`](../../tools/tests/test_leftovers_popup.py.md) runs each branch with each file, and fails when
  a text in any language names only one of the two files. The window was not run in a game.

## Alternatives considered

- **Remove the package when one file is left.** It would help a player who deleted `winmm.dll` alone to be rid of RTX, and
  harm one who has not yet copied the second file. The window tells both what to do.
- **Tell the branches apart by `BRANCH`.** It names the beta the Steam account chose, not the build that runs
  ([ADR 0329](0329-the-rtx-fixes-tell-the-64-bit-game-by-its-architecture.md)).
