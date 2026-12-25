GMod native loader: RTX Remix for Garry's Mod (64-bit)
=======================================================

This zip holds the loader and its settings:

  bin\win64\winmm.dll          the loader on the x86-64 beta
  bin\win64\wsock32.dll        starts the loader on the default branch: it hands the start to the
                               winmm.dll beside it, so both files go together
  native-loader\config.json    its settings: allows the RTX Remix Workshop item 3829070317

Install
-------

1. Close Garry's Mod.
2. Extract this zip into your Garry's Mod folder, the one that holds gmod.exe, for example
   C:\Program Files (x86)\Steam\steamapps\common\GarrysMod
   Windows may ask whether to merge the folders: say yes. If bin\win64 already holds a winmm.dll
   or a wsock32.dll (another mod's loader), the zip replaces it: keep a copy first, to put back
   when you remove this loader.
3. Subscribe to the RTX Remix item on the Steam Workshop:
   https://steamcommunity.com/sharedfiles/filedetails/?id=3829070317
4. Start the 64-bit game. On the default branch (in Steam: Properties, then Betas, Beta
   Participation None) that is gmod_win64.exe in your Garry's Mod folder; RTX Remix does not run
   in the 32-bit game. On the x86-64 beta, start the game as before: the loader works there too.
   - Moving from the x86-64 beta with loader 0.16.0: close the game, copy winmm.dll and
     wsock32.dll from this zip into bin\win64 (keep your native-loader\config.json), set Beta
     Participation to None and start the 64-bit game. Loader 0.16.0's own update window says to
     replace winmm.dll only: the default branch needs both files.
   - Loader 0.8.0 detects a supported previous RTXLauncher/Remix installation and backs up its
     replaced files under native-loader\backup\legacy before deploying our shipment. user.conf,
     personal mods and data stay intact. The backup stays after uninstall. Links in its folders
     (such as those of Mount HL2 RTX) are never followed or moved; they stay where they are.
   - Known old changes to Steam files are restored only from hash-verified vanilla copies, and only
     on the GMod build the loader knows. On another build, or next to a change it does not
     recognize, every Steam file stays as it is (the rest is still backed up) and the loader log
     says so: verify the game in Steam to undo those changes. If a vanilla copy is missing, the
     previous installation stays as it is, the package deploys anyway, and the log names the file.
     Steam verification (then the next start), or nlctl apply <game root> --legacy-source
     <verified vanilla root>, completes the migration.
   - The first start after a download, or after an update of the package, unpacks it: about 3.5 GB,
     which takes a minute or more (longer on a hard disk) before the game's window opens. Keep the
     game running. Loader 0.16.0 and later show a window with the progress until the game opens.
     This shipment needs this loader (0.10.0 or later); an older loader keeps the version it has.
   - The package also brings Model Hotloader (with its native files), Advanced Material Editor,
     Advanced Bodygroup Tool, Procedural Bodygroup Destruction and the Character Motion Importer for
     RTX sessions. If you put copies of them into garrysmod\addons or their files into
     garrysmod\lua\bin yourself, the loader (0.6.0 or later) moves the files in the package's way
     to native-loader\backup\originals and puts them back when the package is removed. An older
     loader stops at them: move them out first.
   - The package's files stay as the package has them: one you change is put back at the next
     start, and your copy is kept in native-loader\backup\edits.
   - With loader 0.7.0 or later, deployed native packages have blue cards in the Addons menu and show
     their Workshop descriptions. Their native-container mount warnings are suppressed. The loader
     still deploys their payloads; other addon errors remain visible.
   - Loader 0.9.0 initializes this allowlisted RTX bundle's verified client scripts when joining
     multiplayer servers, including servers with sv_allowcslua 0. The package no longer adds
     -insecure. Other local add-ons follow the server's normal rules; server-side tools still need
     the matching server add-on. RTXDebug supports client rendering diagnostics in multiplayer.
   - Loader 0.10.0 starts the verified rendering compatibility guard before third-party autoruns
     on supported game builds. RTX sessions use the stock Direct3D 9 backend even if your launch
     options select a different shader API. Your Steam options and graphics DLL files stay as they
     are; the alternate backend choice applies again when RTX is off. Guarded effects can use a
     limited fallback when their rendering path is unsupported. Coverage depends on the add-on
     and renderer; custom DX11 effects need a compatible implementation.
     The guard also runs in multiplayer through the verified RTX payload. That path starts after
     the client is ready, so earlier server scripts and their cached API references remain outside it.
   - Loader 0.10.1 keeps RTX on when a game update changes the files the early guard is built from:
     the guard then starts with the add-ons instead, and a note in native-loader\logs says why.
     A listen server you host no longer passes the guard to friends without RTX, and the RTX
     scripts no longer run twice on servers that already send them.
   - Loader 0.14.0 starts the guard only in a start that runs RTX. A start with -nonativeloader
     right after an RTX session used to get it from that session's old report.
   - Loader 0.15.0 shows a main-menu reminder when the Workshop package knows a newer loader
     release. Older loaders show it after a map loads. Later skips this start; Don't remind me
     remembers only that release, so a newer one asks again. From loader 1.0.4 the package brings
     the new release and installs it: a box in the main menu says what is new, and the loader
     replaces itself when you close the game (see "Loader updates" below). With loader 0.16.0 or
     older, install the latest release by hand once: close Garry's Mod and copy both winmm.dll and
     wsock32.dll from the release zip into bin\win64.
   - In an RTX session, the Workshop add-on shows a card before opening the multiplayer
     browser. Check the server's rules for RTX Remix and ReShade. "I understand, continue"
     opens the browser once. "Don't show this again" opens it and remembers your choice.
     "Back" returns to the menu.
   - With RTX the game opens as a borderless window covering your main screen. Exclusive fullscreen
     crashes the RTX Remix runtime. For another size, add -w <width> -h <height> to the game's launch
     options in Steam; a -windowed or -fullscreen of yours there is used as it is.
   - In the game: the spawn menu's "RTX Remix" tab holds every RTX setting, and the console command
     nativeloader_guide opens a guide (it opens by itself the first time).

Graphics cards
--------------

- The minimum graphics card is an NVIDIA GeForce RTX 3060 8 GB Laptop GPU or an AMD Radeon RX 6700 XT
  12 GB, or newer, with at least 8 GB of video memory: in the 30 series the RTX 3060 and up, any
  GeForce RTX of the 40 series and later; the Radeon RX 6700 and up, RX 7600 and up, RX 9060 and up.
  The RTX 20 series, the RTX 3050, Intel graphics and integrated graphics are below it; the main
  menu's Problems window (its "RTX Remix" tab) compares your computer with it.
- A card without hardware ray tracing cannot start an RTX session: turn RTX off with
  "remix": { "enabled": false } (Settings, below). The loader then keeps the package's RTX-only
  add-ons out of the game and puts back the console settings that RTX sessions changed.
- Loader 0.11.0 matches Remix's settings to your NVIDIA card (performance tiers). "high" keeps the
  package's settings, tuned on an RTX 5090. "medium" (for example an RTX 4070, or a card with 10 to
  12 GB) and "low" (an RTX 4060, 3060 or 2060, or any card with 8 GB) use fewer light bounces, a
  lighter neural radiance cache and smaller memory budgets, so the frame rate holds up and more
  video memory stays free. The loader takes the lower of what the card's memory and its model
  allow; a laptop GPU counts one step lower. The "RTX Remix" tab's Start here page shows the tier
  and why. Settings you save in Remix's menu (Alt+X) still win over the tier's.
- Frame generation is off at first. Turn it on in the "RTX Remix" tab (Remix settings > Frame
  generation): DLSS-G needs an RTX 40 or newer, and more than one generated frame (3x, 4x) an RTX 50,
  set in Remix's menu (Alt+X).
- On AMD and Intel: DLSS, DLSS frame generation and Reflex are NVIDIA-only. RTX Remix starts with
  TAA-U there; choose FSR or XeSS, and FSR 3 frame generation, in the "RTX Remix" tab. Radeon
  support is young: a crash and a grey picture that Radeon owners reported were fixed in November
  and December 2026, but we could check the picture only on a Ryzen's integrated graphics. We know
  of no test on an Arc card.
  Without an NVIDIA GPU, Remix picks its graphics preset for your GPU at the start
  (native-loader\remix\non-nvidia.conf); a preset you choose in Remix's menu (Alt+X) and save there
  still wins. The first time each effect is used you may see a short stutter.
- The integrated Radeon graphics of a Ryzen processor could not run an RTX session in a test: the GPU
  was lost about a minute in. With a separate graphics card, Remix uses that card.

Linux (Proton)
--------------

- Garry's Mod's Windows build runs RTX through Proton with an NVIDIA RTX card and NVIDIA's own
  driver (tested with Proton 11.0 on 10 December 2026). You need loader 1.1.0 or newer. With an
  RTX package older than 2026-12-22 the game closes while the first map loads.
  1. In Steam, force Proton 11.0 or newer for Garry's Mod (Properties > Compatibility). Older
     versions lack a Windows library that the Model Hotloader needs.
  2. Put winmm.dll and wsock32.dll in bin\win64 as on Windows, and nowhere else.
  3. Set the launch options (Properties > General) to:
       WINEDLLOVERRIDES="winmm,wsock32=n,b" %command%
     Both names are needed. Without them Proton uses its own winmm.dll and wsock32.dll, the
     loader never starts, and there is no native-loader\logs folder.
- Under Proton there is no DLSS frame generation and no Reflex (NVIDIA does not offer Reflex
  there), and no Neural Radiance Cache: RTX Remix uses its other method for indirect light. DLSS
  upscaling works. AMD cards are not tested, and the Steam Deck is too slow for path tracing.
- Model packages you export under Proton are not compressed, so they are larger. They open on
  Windows, and packages from Windows open under Proton.
- For more frames, choose Frame generation: FSR 3 in the RTX Remix tab's Remix settings, or in
  Alt+X. In our test (an RTX 4090 Laptop GPU, gm_construct) it took the frames on screen from 42 to
  70 at 3840x2400, with DLSS on as the default settings have it.
- With fractional display scaling (GNOME at 125 %, 133 %, 150 % or 175 %), Windows games get a
  screen larger than your panel and the game draws all of it. On that laptop's 2560x1600 panel at
  133 % the game drew 3840x2400 at 42 fps; at the panel's own size it drew 82. Set the display to
  100 % or 200 % while you play.
- To report a problem, add DXVK_LOG_LEVEL=info to the launch options first:
    WINEDLLOVERRIDES="winmm,wsock32=n,b" DXVK_LOG_LEVEL=info %command%
  Without it Proton turns RTX Remix's log (rtx-remix\logs\remix-dxvk.log) off.

Memory and smaller computers
----------------------------

- The minimum is a graphics card with 8 GB of video memory (VRAM) and 16 GB of system memory
  (RAM). 16 GB and 32 GB are recommended. Smaller computers are not supported: the game may stutter
  or run out of memory.
- Loader 0.13.0 sizes what the game keeps in memory to your computer. It picks a memory profile from
  whichever is smaller, VRAM or RAM:
  - "minimum": 8 GB and 16 GB.
  - "recommended": 16 GB and 32 GB.
  - "high": 24 GB and 64 GB or more.
  The "RTX Remix" tab's Start here page shows the profile.
  - Characters you imported load when you first use them on a map; the first spawn of each one can
    take a moment. On a dedicated server, recommended keeps your five most recently used characters
    ready from a map's start, high ten. In single-player and on a server you host none is loaded
    ahead, so a map's first minute stays smooth. With an older loader none is kept ready.
  - Game textures that nothing has drawn for a minute leave the graphics card once they take more
    than a quarter of its memory, and come back when they are used again. A minimum computer keeps
    one copy of each texture instead of two.
  - When the graphics card runs short, RTX Remix's own textures that nothing has drawn for a few
    seconds shrink until something draws them again.
- What takes the most memory:
  - Many imported characters in one session.
  - Hundreds of Workshop subscriptions: every map and model adds textures.
  - RTX Remix mods in rtx-remix\mods: most load all their textures at start, used or not. Remove
    the ones you no longer use, and keep each character's PBR in one mod only.
  - The resolution: 4K needs far more than 1920x1080.
- On an 8 GB card, play at 1920x1080 with the "low" performance tier (the loader picks it for you)
  and unsubscribe from Workshop add-ons you no longer use.

Settings (native-loader\config.json)
------------------------------------

- native-loader\remix holds copies of the package's Remix settings, written again at every RTX start
  (0.6.0 or later). Change your own dxvk.conf, rtx.conf and user.conf in the Garry's Mod folder
  instead: they win over the package's.
- RTX off, without uninstalling:  { "schema": 1, "allow": { "workshop": ["3829070317"] }, "remix": { "enabled": false } }
  This is how to play without RTX: the loader keeps the package's RTX-only add-ons out of the game
  and puts back the console settings RTX sessions changed.
- With loader 1.0.4 or later, to use the load accelerator while RTX is off
  ("remix": { "enabled": false } above), add "load_accelerator": { "without_rtx": true } to
  config.json. It is off by default.
  The loader checks the package's accelerator files on each such start. Acceleration begins
  when the add-on runs on a map. Its own nativeloader_load_accel setting still applies.
- "performance": { "processor_set": "one-cache" } asks Windows to prefer, for the game, the
  cores sharing one last-level cache; Windows may not follow it. It helps some scenes and
  costs performance in others.
  "off" is the default and leaves scheduling to Windows. The startup report gives the
  selected processor count or the reason Windows scheduling was kept.
- On a computer with several Steam accounts, loader 1.0.4 and later follow the Workshop
  subscriptions of the account signed in to Steam: an item that account has switched off or is not
  subscribed to is set aside (with a copy, so it comes back when the account switches it on again).
  If Steam is closed or its list cannot be read, the loader uses the shared Workshop record as
  before. To change that, add "workshop": { "account": "required" } (no Workshop package is used
  in a start where the list cannot be read) or "workshop": { "account": "off" } (the account is
  never looked at). "auto" is the default.
  Leave these three optional sections ("load_accelerator", "performance", "workshop") out of a
  config used with the released 0.16.0 loader.
- The loader off:                  add "enabled": false
- Nothing else in the file is needed. Native code comes only from what "allow" lists.
- -nonativeloader in the launch options (or the environment variable NATIVE_LOADER_DISABLE=1, or a
  file named native-loader\disable) skips the loader for that start: a session without RTX, with
  nothing deleted or moved. The loader then deploys, hides and puts back nothing. The package's
  add-ons stay mounted but stand down by themselves: no RTX Remix tab, no RTX fixes, none of the
  bundled add-ons' Lua, tools, entities or modules (with a package from 2026-12-13 on; RTX map packs
  as each is updated for it). A few textures the RTX fixes carry over the game's own stay mounted,
  console settings an RTX session changed stay as they are, and a Workshop update waits for the next
  start with the loader. It uninstalls nothing. "remix": { "enabled": false } hides the package
  completely instead.
- Loader 0.11.0 also reads these, all optional. An older loader rejects them and starts without
  RTX, so update the loader first.
  - "remix": { "performance_tier": "low" } picks the tier yourself: "high", "medium" or "low";
    "auto" (the default) lets the loader choose.
  - "diagnostics": { "gpu_crash_dumps": "next_start" } turns on NVIDIA's GPU crash diagnostics for
    the next RTX start, so a GPU crash leaves a dump in native-loader\logs\gpu; "always" turns them
    on at every start, "off" (the default) never. They cost some speed while they are on.
  - "diagnostics": { "memory_telemetry": "off" } stops the memory history the loader keeps in
    native-loader\logs\memory.csv (on by default; the last one to two hours; never uploaded).
  For example, the low tier:
  { "schema": 1, "allow": { "workshop": ["3829070317"] }, "remix": { "performance_tier": "low" } }
- Loader 0.13.0 also reads "remix": { "memory_profile": "minimum" }. It picks the memory profile
  yourself: "minimum", "recommended" or "high"; "auto" (the default) lets the loader choose. As
  above, an older loader rejects it.

Long loads
----------

- A big map, or hundreds of Workshop add-ons being mounted, can keep the game busy for minutes.
  Loader 0.12.1 stops Windows from greying out the window and adding "(Not Responding)" to its
  title meanwhile: the game is still working, and Remix and the menu keep drawing. A game that
  really froze no longer offers "Close the program"; end gmod.exe in Task Manager instead.
  Set NATIVE_LOADER_WINDOW_GHOSTING=1 to keep Windows' usual behaviour.

RTX does not start
------------------

- No native-loader\logs folder means that the loader never ran. Check that winmm.dll and
  wsock32.dll are both in bin\win64, not in the main game folder, and that you start the 64-bit
  game (gmod_win64.exe on the default branch). On Linux, check the launch options too: both names
  must be in WINEDLLOVERRIDES (see "Linux (Proton)" above).
- If the folder is there, native-loader\logs\loader.log says why RTX did not start.

After a crash
-------------

- Loader 0.12.0 starts a separate observer from the loader. After an abnormal game exit it shows
  one message with the known or likely reason, what to try, the exit code and the evidence folder,
  in your game language. Remix's own crash prompt finishes first. A normal quit shows nothing.
  The evidence folder also holds exit-report.json, and the next start shows the same conclusion.
  For unattended runs, set NATIVE_LOADER_EXIT_REPORT=quiet to keep the JSON report without a window.
  Set it to off only to skip the observer entirely. These switches never grant crash-dump consent.
- Loader 0.11.0 keeps what a session left behind before the next start overwrites it: Remix's
  log, the crash dumps already on your disk and the memory history, copied into
  native-loader\logs\sessions (the last five sessions, at most 200 MB). Nothing is uploaded, and the
  originals stay where they are. The home menu shows what probably went wrong last time and where
  the copies are.
- The in-game guide (console command nativeloader_guide) has a "Performance and memory" page: the
  performance tier and the memory profile, what to try with an 8 GB card or 16 GB of RAM, and what
  to send with a crash report.
- The runtime keeps unused static managed textures in CPU memory and creates their GPU images
  when first sampled, uploaded or explicitly preloaded. A large imported-model catalog therefore
  does not need GPU storage for every character before you use it. Texture detail, captured hashes
  and NPC/player-model registrations stay the same. The catalog can still use substantial RAM.
  The compatibility override is d3d9.deferManagedTextures = False in your game-root dxvk.conf.

RTX content from other Workshop items
-------------------------------------

- Subscribe to an RTX content package (Remix materials and mods, such as a character's PBR textures)
  and it loads at your next start, with loader 0.4.0 or later. No change to config.json is needed.
- Loader 0.14.0 takes such packages only from items you subscribed to. A server you join can make
  the game download Workshop items without a subscription; those are never deployed, and a content
  package an older loader deployed from one is removed at the next start. If Steam's list of your
  Workshop items cannot be read, nothing new is deployed and what is deployed stays.
- Such a package may only hold Remix mods and Lua add-ons. A package that also carries native code
  is skipped until you add its Workshop id to "workshop" under "allow".
- To use only what "allow" lists: add "subscribed_content": false under "allow".

ReShade
-------

- Press Home or your chosen shortcut to open the overlay. The RTX package supplies ReShade
  6.8.0 by crosire (BSD 3-clause) as a Vulkan layer. Your standalone setup stays in place.
- Loader 1.1.1 looks for bin\win64\ReShade.ini on first launch. If the game starts from
  gmod_win64.exe in the game folder, it also checks beside that executable. If both have
  settings, bin\win64 takes priority. An explicit [INSTALL] BasePath can prevent the loader
  from isolating your settings, so it leaves ReShade off in that case.
- RTX sessions keep their own copy in native-loader\reshade. Changes to that copy survive
  updates. If Home does nothing, check KeyOverlay under [INPUT] in that copy's ReShade.ini.
  Run nativeloader_status in the game console. "requested" means the loader asked Vulkan
  to load the layer. Check native-loader\reshade\ReShade.log for this launch.
- ReShade costs some frame rate. Measured on an RTX 5090: nothing measurable at 1280 x 720; at
  3840 x 2160 a light effect cost about 0.9 ms a frame (7 %) and a heavy full-screen blur 2.8 ms.
  With "auto", the default, it is on only where ReShade is set up for the game. Setting
  "remix": { "reshade": "off" } in config.json turns it off; "on" turns it on for a game without a
  ReShade of its own.
- To import your game settings again, close the game and move the native-loader\reshade
  folder to a backup outside the game. The next launch can then make a fresh copy.

Updating
--------

- The RTX package updates through the Workshop. Steam downloads a new version, and the next start of
  Garry's Mod deploys it. An in-game message says when a restart is needed.
- From loader 1.0.4, a new loader comes with the RTX package and installs itself when you close the
  game. Don't install in the main menu's box keeps the loader you have (see "Loader updates").
- From loader 0.16.0 or older, install the latest release by hand once: close Garry's Mod, copy
  winmm.dll and wsock32.dll from the release zip into bin\win64 and keep your
  native-loader\config.json. Those loaders cannot replace themselves.

Removing
--------

- Unsubscribe from the RTX Remix item: Steam deletes it when you next start the game from Steam, and
  the loader (0.3.1 or later) then removes the package and every file it deployed, and puts back
  your own files it had moved aside (0.6.0). Copies of package files you had changed stay in
  native-loader\backup\edits. Subscribing again brings it back.
- Delete bin\win64\winmm.dll and bin\win64\wsock32.dll: the next start is plain Garry's Mod again.
  Do it after the unsubscribed package is gone (one start later), so your own files are back first;
  otherwise they stay in native-loader\backup\originals.
- If the loader's files are deleted before the package is gone, the files the loader deployed stay,
  and Garry's Mod would mount the package's add-ons without RTX. The RTX package removes them itself
  (2026-11 or later): start a single-player game once; the chat says RTX Remix was removed, then
  restart Garry's Mod. Its own files the game had open move to native-loader\backup\in-use, which
  you can delete. With an older package, put the loader back, start the game once, then delete it.

Loader updates
--------------

You can always install the loader by hand. Close the game and copy the two DLLs from the loader release zip into bin\win64. Keep your existing native-loader\config.json. A loader installed by hand simply starts: any earlier update's record is set aside at that start. Loader 0.16.0 and older cannot update themselves; install the latest release by hand once.

From loader 1.0.4 a new loader release arrives with the RTX package from the Workshop and installs by itself. A box in the main menu says what is new and that the update is installed when you close Garry's Mod. Don't install keeps your loader, and that version is not offered again. Clear Install loader updates automatically in the box and it asks each time: Install, Not now or Skip this version.

You can also review an update yourself. Check for a loader update in the diagnostics panel checks the RTX package and the project's GitHub release, and only that click contacts the network; starting the game never does. The window says whether the update was delivered with the RTX package or downloaded from GitHub. A missing or expired release record means there is no update information yet. Open the release page opens the verified release in your browser. Not now closes the window.

Install on restart in that window takes the two DLLs shown (from the package, or downloads them from GitHub) and checks them. It approves only those exact files, as the automatic installation does. Finish playing and close the game normally. A helper checks the signed release again, backs up your old loader and replaces its two DLLs in a moment. If you start the game again while it is still checking, the game starts normally and the helper waits for the next exit. While an approval waits, Don't install in the main menu's box withdraws it, and so does Withdraw the approval in the review window; nothing has been replaced then. If the release was withdrawn by the project, or the helper cannot install it after several exits, the approval is cancelled and the review says why. On the next start the new loader tests its own startup. After two failed starts, the following start runs without the loader while the previous loader is restored. That version is then not offered by itself again; the review window lets you try it again if you choose. Look in native-loader\updates\update.log for the result.

Repairing an update
-------------------

Close the game and its exit report window. From PowerShell in your Garry's Mod folder, run this one command to restore the previous loader. It works even with the loader switched off, checks and runs the saved helper of your previous loader and prints what it did or why it did nothing.

& { $u = 'native-loader\updates'; $j = @('journal.json', 'last-journal.json') | ForEach-Object { Join-Path $u $_ } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1; if (-not $j) { throw 'No loader update was installed here.' }; $h = (Get-Content -Raw -LiteralPath $j | ConvertFrom-Json).helper; if ($h -cnotmatch '^[0-9a-f]{64}$') { throw 'Invalid repair copy name.' }; $p = Join-Path $u "helper-$h.dll"; if (-not (Test-Path -LiteralPath $p)) { throw 'Nothing to repair: the update was already undone.' }; $f = (Resolve-Path -LiteralPath $p).Path; if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne $h) { throw 'The repair copy has changed.' }; Start-Process -FilePath "$env:SystemRoot\System32\rundll32.exe" -ArgumentList ('"{0}",NativeLoaderRepair' -f $f) -WindowStyle Hidden -Wait; Get-Content -LiteralPath "$u\last-result.txt" }

For manual repair, open native-loader\updates\backup\<old version> and copy winmm.dll and wsock32.dll back to bin\win64. Copy back any saved PDBs too. Put the backup's bootstrap-install.json back in native-loader; if the backup has none, move the update's receipt aside. The next start sets the update's record aside by itself. Keep the backup and your config. If the installed or backup files were independently edited, keep those copies before making a manual change.
