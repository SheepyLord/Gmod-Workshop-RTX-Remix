# The RTX package in a game without the loader: a design (2026-12-11)

Status on 2026-12-21: **the loader reads both layouts since 1.1.0; the notice and the switch are open.** The user chose
option 1 on 2026-12-11 (one archive GMod mounts), with a loader update that reads both layouts, and on 2026-12-12
extended it to the content packs too (map and model enhancements), where the answers below say the RTX package only.
Loader 1.1.0, released on 2026-12-13, reads both layouts ([ADR 0391](../decisions/0391-two-package-layouts.md)); older
loaders read layout 1 only. The builders write layout 2 behind `--layout vanilla`, and layout 1 stays the default.
Still open: the Lua that tells a player in a game without the loader what is missing is not built, and the items are
still in layout 1; the user will switch them themselves. Nothing is in the main menu without the loader. Their answers
are in [The user's answers](#the-users-answers-2026-12-11). The evidence (scripts, consoles, screenshots) is in the
git-ignored `out\vanilla-notice\` of the checkout that ran it.

## The request

The user (2026-12-11), word for word: "Our workshop package does not currently meet the workshop standard. It only
contains a payload folder and it does nothing in the vanilla game. Findout whether we could keep the package gma's
organization, at least partially follow the standard gma structure, so it not trigger a failed to load in vanilla
game. (Like some lua script and some material files) When native loader dll is not installed, it should prompt user
in main menu and in game that the binary module is needed. Please design this part and ask questions if needed."

## Short answers

1. **What vanilla Garry's Mod does today.** It refuses the whole archive at its first file outside the game's
   whitelist, `native/manifest.json`. The console says `Not loading addon '...' - File not on whitelist:
   native/manifest.json` and `Couldn't mount addon file '...' (3829070317)`. The Addons page shows the item in red with
   "Failed to parse addon file" where its description would be. Nothing in the archive is mounted or run, and GMod
   raises no Problems entry for it. In a vanilla start of the user's account, 41 of 858 subscriptions were refused,
   each one a package of this project: the RTX package and 40 content packs.
2. **Keeping `native/` and adding a standard part to the same archive does not work.** GMod refuses an archive for any
   single file it does not take, so a `lua/` part next to `native/` is never mounted (probe B below). Every released
   loader (0.16.0, 1.0.4 and 1.0.5) recognises a package only by an index entry named exactly `native/manifest.json`.
   No single archive can satisfy both.
3. **Keeping the organisation under a whitelisted prefix does work** (probe C). The manifest goes under
   `data_static/.../manifest.json` and every other file gets `.dat` added to its name, next to an ordinary `lua/` and
   `materials/` part. GMod mounts that archive by reading its index only (a 1.9 GB file mounted in 3 ms) and runs its
   Lua. Released loaders cannot read this layout, so it needs a loader release and a planned switch. Two facts protect
   players who stay on an older loader:
   - When a package's source becomes unreadable, all three released loaders keep their last deployment, so RTX keeps
     working.
   - 1.0.4 and 1.0.5 take their update offer from that deployment, so the offer survives the switch.
4. **Two of GMod's limits stay in any layout.** It refuses an archive with more than 4 GiB of data, or one holding a
   file larger than 2,000,000,000 bytes (probe G).
   - The RTX package holds 3.27 GiB, 786 MB under the limit; its largest file is 593 MB.
   - 6 of the 41 refused packages are over 4 GiB (Genshin Impact, Site 19 and the four HSR packs). GMod refuses those
     whatever their layout, unless they are split.
5. **The main menu: no prompt is possible without the loader.** No add-on code runs there:
   - The menu runs GMod's own Lua files. An add-on's copy of one of them (`lua/menu/openurl.lua`) never ran, even from
     a folder add-on mounted before the menu (probe D).
   - An add-on cannot change the menu's own texts (probe E).
   - The one thing an add-on can show there is a picture. An image in `gamemodes/sandbox/backgrounds/` replaced the
     menu background (probe F), and GMod rescans the backgrounds after the Workshop has mounted its items. That picture
     would show for every player, those with the loader too, and would replace their own backgrounds. Not recommended.
   - Once the item mounts, the Addons page shows it normally, with the Workshop description the user writes.
6. **In game it is straightforward**: a client autorun, in a local game (single-player, or a game the player hosts). On
   a server with `sv_allowcslua 0` no local add-on's client Lua runs ([ADR 0336](../decisions/0336-rtx-packages-lua-and-debugging-in-multiplayer.md)),
   so the notice never shows on other people's servers.
7. **Staying out of the way.** The notice decides from files a vanilla client can read: the loader's DLL, its journal
   and its report. It shows nothing in starts of a current loader, leaves the RTX-left-behind case to the companion's
   leftovers window ([ADR 0235](../decisions/0235-a-window-when-rtx-is-left-without-its-loader.md)), and shows only to a
   player who subscribed to the item. It uses names of its own, so it shadows none of the companion's files.

## Evidence

### Garry's Mod's add-on mount, read from `filesystem_stdio.dll`

The loader-free test copy of the public branch (`<overflow>\nl\gmod\GarrysMod_Pub27124575`) has a
`bin\win64\filesystem_stdio.dll` byte-identical to the field game's current public build 27128702
(SHA-256 `18d53be8edaab3f1...`). The x86-64 PoC's copy, an older x86-64 build, has the same strings and limits.

- **The game checks its own whitelist when it mounts**, not only gmad when it packs. The table is in this DLL, for
  example `lua/*.lua`, `materials/*.vmt`, `materials/*.png`, `resource/localization/*/*.properties`,
  `gamemodes/*/backgrounds/*.jpg`, `data_static/*.txt`, `data_static/*.dat`, `data_static/*.json`,
  `data_static/*.xml`, `data_static/*.csv` and `shaders/fxc/*.vcs`. A `*` matches `/`, as in
  [`tools/gmapack`](../../tools/gmapack/gmapack.py.md)'s `WHITELIST`.
- **Messages**:
  - `Not loading addon '%s' - %s`, here with `File not on whitelist: <path>`;
  - `Couldn't mount addon file '%s' from '%s' (%llu)`;
  - `Not loading addon '%s' - %s is too large! (%s)`;
  - `Not loading addon '%s' - file size too large (above 4GB)`.
- **Limits.** GMod refuses the archive for a file over 2,000,000,000 bytes (`cmp rcx, 0x77359400`) and for a file
  table whose running offset passes 0xFFFFFFFF.
- **The invalid reason.** A refused Workshop archive gets the reason "Failed to parse addon file": in the x86-64 build,
  the 26-character string copied into the add-on's record at rva 0x44482, just before the `Couldn't mount addon file`
  line. The Addons page shows that reason in place of the description (`html/js/menu/control.Addons.js:482-500`).
- **No Problems entry.** GMod's Problems entries come from a missing file (`missing_addon_file`), a failed download,
  a conflict between add-ons, Lua errors and settings (`lua/menu/problems/problems.lua:190-205`), never from a refusal.

### Run A: the account's subscriptions in a vanilla start

`out\vanilla-notice\run_probes.py` held `out\r10\poc.lock` and ran `tools\poc_session.py --root <copy> --evidence
out\vanilla-notice\evidence run --reference --workshop --addons --menu-shot --map gm_construct --lua
probe_in_map.lua` on the loader-free copy: no `winmm.dll`, no `wsock32.dll`, no add-on folders.

- `Mounted 817 of 858 workshop addons!`, and 41 `Not loading addon` lines. Each reads `File not on whitelist:
  native/manifest.json` and names a package of this project. For the RTX package:

  ```
  Not loading addon 'RTX Remix for Garry's Mod (native loader package)' - File not on whitelist: native/manifest.json
  Couldn't mount addon file '<SteamLibrary>\steamapps\workshop\content\4000\3829070317/gmod-rtx-remix-0.0.0-dev.20261211212330_f9ceb15b.gma' from 'NVIDIA RTX Remix Runtime for Garry's Mod [Win64] (Effects)' (3829070317)
  ```

- Other Workshop add-ons' Lua ran (Draconic Base, AdvMat, Zippy's library and others). The user's own Model Hotloader
  item printed `[Model Hotloader / server] Missing lua/bin/gmsv_mmdhl_win64.dll. Reinstall the native package and
  restart.` That is a standard add-on saying its native part is missing: the pattern this design proposes.
- In the map, `steamworks.IsSubscribed("3829070317")` was true. In the client realm, `engine.GetAddons()` listed all
  858 items as mounted: the client's list does not carry the refusal, only the menu's does.

### Run B: probe archives mounted at run time

This build does not mount loose `.gma` files from `garrysmod/addons` at start. So the probes were mounted from client
Lua in the map with `game.MountGMA`, the way a Workshop save's content is mounted.

| Probe | Contents | Result |
|---|---|---|
| A | `lua/autorun/...` only | mounted (2 files) |
| B | Lua, `native/manifest.json`, `native/payload/runtime/d3d9.dll` | refused: `Not loading addon 'nlprobe B lua + native' - File not on whitelist: native/manifest.json` |
| C | Lua, `materials/nlprobe/notice.png`, `data_static/nativeloader/nlprobe-c/manifest.json`, `.../payload/runtime/d3d9.dll.dat`, `.../root/rtx-remix/mods/x/mod.usda.dat` | mounted (5 files); the material loads; the `data_static` files are visible under the `GAME` path as `data_static/...` (not under `DATA`); nothing is written to disk |
| G | Lua and one 2,000,000,001-byte `data_static/nlprobe/big.dat` | refused: `... data_static/nlprobe/big.dat is too large! (1.9 GB)` |

### Run C: the main menu, the cost of a mount, real file names

Folder add-ons are mounted at start, before the menu (`Adding Filesystem Addon 'addons/nlprobe_d_menu'` and so on):

- **D**: `lua/menu/openurl.lua`, GMod's own file with `print("NLPROBE D menu override ran")` in front. The line never
  printed: the menu's Lua comes from GMod's own files.
- **E**: `resource/localization/en/nlprobe.properties`, with a new key and `new_game=Start New Game [NLPROBE
  override]`. The new key resolves in the client realm; the override does not, and the menu still shows "Start New
  Game".
- **F**: `gamemodes/sandbox/backgrounds/nlprobe.jpg`. The main menu's background became the probe's picture
  (`evidence\C-folders\menu.png`).
  - `lua/menu/mainmenu.lua:142-158` scans the active gamemode's `backgrounds/` first, and uses GMod's own pictures
    only when it finds none there.
  - The `GameContentChanged` hook (`:653-664`) rescans once the Workshop has mounted, so a Workshop item can do the
    same.

Run-time mounts read only the archive's index:

- H, one 1,900,000,000-byte file, mounted in 0.0030 s; C in 0.0002 s.
- I mounted. It uses the RTX package's kind of names: spaces, `!`, and 149 characters before the prefix.

### The released loaders

- `kManifestPath = "native/manifest.json"` in v0.16.0, v1.0.4 and v1.0.5 (`loader/core/include/nl/manifest.h`).
  - A Workshop archive is a package only when its index has that entry (`discovery.cpp`, `lists_native_manifest`).
  - Reading an archive without it throws "not a native package" (`package.cpp`).
- **All three keep the last deployment** when a deployed package's source is unavailable or invalid
  (`keep_last_good_reason` in `startup.cpp`). They report "kept <id> <version>: allowlisted source ... is unavailable
  or invalid (...)", and RTX keeps running on what was deployed. Items already deployed are probed even when their
  archive lists no manifest (`discovery.cpp`, the `deployed_workshop` loop), so content packs are kept the same way.
- **Update offers and reminders survive the switch.**
  - 1.0.4 and 1.0.5 take their update offer from the deployed generation
    (`updater::package_offer(root, *journal->current, ...)` in `loader/proxy/startup.cpp`).
  - 0.16.0's reminder comes from the deployed companion's `loader-release.json`
    ([ADR 0115](../decisions/0115-released-loader-record-and-reminders.md)).
  - Both outlive a source the loader can no longer read.

### The package

The published archive, `gmod-rtx-remix-0.0.0-dev.20261211212330_f9ceb15b.gma`:

- 2,447 files and 3,508,658,979 bytes of data (3.27 GiB), all under `native/`; not one is on the whitelist;
- the largest file is `native/payload/runtime/d3d9.dll`, 593,163,264 bytes;
- the longest path has 149 characters, 179 with the prefix proposed below.

## Options

### 1. One archive GMod mounts: the native tree under `data_static/` (recommended; needs a loader release)

The layout ("layout 2"):

```
data_static/native-loader-package/<id>/manifest.json       the manifest, byte for byte as today
data_static/native-loader-package/<id>/payload/<path>.dat  native/payload/<path>
data_static/native-loader-package/<id>/root/<path>.dat     native/root/<path>
lua/autorun/client/nativeloader_notice_<id>.lua            the notice (below)
lua/nativeloader_notice/<id>/*.lua                         its window and texts
materials/nativeloader_notice/<id>/*.png                   its pictures
```

- **The manifest does not change.** Its `files` table keeps the `native/...` names, sizes and SHA-256 values; the
  loader maps `native/<x>` to `data_static/native-loader-package/<id>/<x>.dat`. The manifest's SHA-256, which names
  the package version in the journal, is the same in both layouts. So a player who updates the loader keeps the
  deployment as it is, and nothing is unpacked again at the switch.
- **Every name is on GMod's whitelist**: `data_static/*.json`, `data_static/*.dat`, `lua/*.lua` and `materials/*.png`.
  Each package has its own folder and its own notice file, so two packages never mount the same path. For that GMod
  would raise an add-on conflict in its Problems window.
- **In a vanilla game**, the item mounts, the Addons page shows it with its Workshop description, and its notice runs
  in a local game.
- **In a start of the new loader**, the loader deploys as it does today. GMod also mounts the archive, which costs it
  an index of about 2,450 entries, a matter of milliseconds. The notice stays quiet.
- **In a start of a released loader after the switch**, the loader finds no `native/manifest.json` and keeps the last
  version it deployed: RTX keeps working, frozen at that version. GMod now mounts the archive, and the notice tells the
  player that updates need the new loader.

**What the loader change takes.** It needs the user's approval, and would join the next loader release's bookmarked
items in the [ROADMAP](../ROADMAP.md):

1. Discovery and the subscribed-content scan also recognise an index with exactly one
   `data_static/native-loader-package/<id>/manifest.json`, besides `native/manifest.json`.
2. The package reader maps names both ways. `check_contents` applies to the prefix as it does to `native/`: every
   file there must be listed, and nothing unlisted rides along. A file under the prefix without `.dat`, or a folder
   whose id is not the manifest's, fails the package.
3. Deployment, the journal, activation and the updater stay as they are. `nlctl` reads both layouts, since the
   package build checks its result with it.
4. Tests cover discovery, reading, `check_contents`, a full deployment of layout 2, a content-only package in layout
   2, and the switch itself: a generation deployed from layout 1, then the same manifest in layout 2, with no
   redeployment.

No schema change and no new manifest key.

**What the package change takes:**

1. The combiner (the build in `tools/publish_workshop.py`) writes layout 2 behind a switch. The build checks that
   every path is on the game's whitelist, that the data stays under 4 GiB with a margin, and that no file is over
   2,000,000,000 bytes. `tools/package_content.py` (content packs) stays on layout 1, as the user chose.
2. The notice: its Lua, its window and its texts in the six languages. The window is the leftovers window's module,
   copied under the notice's own name.
3. The update record names the loader version layout 2 needs. README, [PACKAGE_FORMAT](../PACKAGE_FORMAT.md), an ADR,
   CHANGELOG and RESEARCH (the facts above) are brought up to date.

**The switch, so that no released loader is stranded:**

1. Release the loader that reads both layouts (the user's approval and a release, as for 1.0.4).
2. Keep publishing layout 1 for a while, carrying that release's signed update record and its `loader-release.json`.
   Players on 1.0.4 and 1.0.5 see the update offer; players on 0.16.0 see the reminder.
3. Then switch the item to layout 2; the content packs stay on layout 1, as the user chose. A player who never updated
   keeps the last version deployed before the switch. They keep seeing the offer or the reminder, because both come
   from that deployment, and they now also get the notice in a local game.

**Risks to check when it is built:**

- Steam updating the item while a game has it mounted. Today GMod refuses the archive, so it never holds it open.
- How Windows Defender and Facepunch read DLL bytes inside `.dat` files. The bytes are the same as today's. GMod never
  runs them, and Lua can neither write a `.dll` nor `require` anything from `data_static`. The names stay readable,
  for example `d3d9.dll.dat`. The Workshop rules have no rule about file types (RESEARCH section 14), but a reviewer
  could read renamed DLLs as hiding them; the Workshop description can say what they are.
- Growth past 4 GiB. Past that, vanilla GMod refuses the archive again, and a split into two items would be needed.

### 2. A separate notice item (no loader change)

A small standard add-on holding the notice only. It goes up as its own Workshop item, and the user lists it as a
required item of 3829070317 and of the content packs, on their Workshop pages; Steam then offers it to anyone who
subscribes.

- **For it**: quick, and nothing changes for any loader.
- **Against it**:
  - The RTX package and the content packs are still refused ("Failed to parse addon file").
  - Existing subscribers do not get it.
  - It is one more item, kept for good: nothing is removed from the Workshop until the user says the project is done.

### 3. Option 2 now, option 1 with the next loader release

New subscribers get the notice now, and the item itself stops failing at the switch. After the switch both notices
meet; they share one guard, so only one window shows.

### 4. Leave the archive as it is

Only the Workshop description, which the user writes, says the loader is needed. The Addons page keeps showing
"Failed to parse addon file", and a player without the loader sees nothing in game.

### Not recommended

- **A main-menu background picture** that says RTX Remix needs its loader. It works (probe F), but it replaces every
  player's menu backgrounds in every start, with or without the loader, and it cannot be dismissed or translated.
- **Overriding GMod's menu texts or menu Lua.** It does not work (probes D and E).
- **Index tricks**, so that GMod and the loader see different files in one archive. That evades GMod's check, and it
  is fragile.
- **One container file for the whole tree.** The package would need at least two of them (the 2,000,000,000-byte
  limit), and the loader a nested reader. Mapping each file's name is simpler and stays readable.

## The notice (options 1 to 3)

- **Where and when**:
  - the client realm (`lua/autorun/client`), in a local game: single-player, or the game's host;
  - only for a player subscribed to the item (`steamworks.IsSubscribed`);
  - four seconds after `InitPostEntity`, once a start, as ADR 0235 does.
- **What it reads**, all of it readable from a vanilla client:
  - `bin/win64/winmm.dll` and `bin/win64/wsock32.dll`, through `BASE_PATH`;
  - the loader's journal, `native-loader/state.json`, through `BASE_PATH`;
  - its report, `data/native-loader/status.json`, through `DATA`: `loader_version`, and `utc` set against the time
    the game rewrote `steam_appid.txt` at this start;
  - the companion's `NativeLoaderRTXStart()`, when the companion is there.
- **What it says**:

| State | What the player sees |
|---|---|
| No loader, never installed (no `winmm.dll`, no journal) | "RTX Remix needs its native loader": what it is, the two files and where they go. Buttons: Open the download page (the latest release, with the mirror the release record names), Copy the steps, Don't show this again, Close |
| No loader, but a journal (RTX was left behind) | Nothing: the companion's leftovers window (ADR 0235) explains that case |
| A loader older than the layout needs (the report's `loader_version`) | Updates need loader X; RTX keeps the version it has until then; the download page |
| A current loader, RTX on or off | Nothing |

- **Texts and settings.** The texts are in English and the companion's six languages. "Don't show this again" is kept
  under `data/nativeloader_companion/`: the client realm can write there, the menu realm cannot.

## Questions for the user

Asked in the session that wrote this document:

1. Which option: 1 (one archive GMod mounts, with a loader release), 2 (a separate notice item), 3 (both), or 4 (leave
   it)?
2. For options 1 and 3: how long should layout 1 keep carrying the new loader's offer before the switch?
3. Which packages: the RTX package only, or also every content pack under 4 GiB? The six over 4 GiB stay as they are
   unless split.
4. The main menu: accept that nothing can show there without the loader, or add the background picture anyway?

## The user's answers (2026-12-11)

1. **Option 1**, one archive GMod mounts ("One mountable archive").
2. **The switch is theirs**, word for word: "Prepare the loader update to make the loader be able to phase both kinds
   of addon layout. I will switch after weeks. The new package (implemented under data_static) should have some lua to
   let user download new loader update after I switch".
3. **The RTX package only** (item 3829070317). The content packs keep the `native/` layout and stay refused in vanilla
   games.
4. **Nothing in the main menu**; the notice shows in game.

What that changes in the design above:

- **The loader update reads both layouts, for good.** It reads layout 1 (`native/`) and layout 2 (`data_static/`). The
  content packs stay on layout 1, so its support never goes away.
- **The build writes either layout, layout 1 by default.** Until the user switches, the published item stays on layout
  1 and carries the new loader's signed record and its `loader-release.json`, so players on 1.0.4 and 1.0.5 are
  offered it and players on 0.16.0 are reminded. Switching is a separate publish of layout 2, done at the user's word.
- **After the switch, the layout-2 package's Lua is how a player gets the new loader.** The in-game window has a
  download button (the latest release, and the mirror the release record names) in two states:
  - with no loader at all;
  - with a loader too old to read layout 2. That player keeps the RTX version deployed before the switch until they
    update.

  Players on 1.0.4 and 1.0.5 also keep the self-update offer from their last deployment, provided they started the
  game while layout 1 carried the new record.
- **Building it needs** a branch, the user's approval of the loader code (given above for preparing it), and later
  their word for the loader release and for the switch. None of those is done yet.

## Reproducing the evidence

All under the git-ignored `out\vanilla-notice\`. Each run holds `out\r10\poc.lock` and leaves the copy's add-on
folder as it found it.

- `make_probes.py`, `make_probes2.py` build the probe archives A to I. The two big ones go to
  `<overflow>\nl\vanilla-notice\`; they were deleted after the runs, and these scripts rebuild them.
- `run_probes.py <repo> <copy> B A` runs the probes (B), then the account's subscriptions (A).
- `run_probes2.py <repo> <copy>` runs the folder add-ons (C).
- `probe_in_map.lua` and `probe_in_map2.lua` hold the checks in the map.
- `evidence\A-workshop`, `evidence\B-probes` and `evidence\C-folders` hold each run's `console.log`, `menu.png`,
  screenshot and module list; `evidence\session.json` holds the run records.
