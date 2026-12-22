---
name: workshop-content-pack
description: Build, check, upload and update a content pack for Garry's Mod RTX on the Steam Workshop, a hidden item whose package the GMod native loader deploys for its subscribers. It holds a Model Hotloader character package (mmdhl_<name>) with its rpai PBR mod (pbr_<name>), or a map's Remix mod and Lua add-on - a remaster (split or archived when big), a classic RTXLauncher install's map mod, another author's ModDB mod (re-keyed, fitted) or an old Astra RTX companion. Use it whenever a character, model or map with its PBR is to be packed, checked, uploaded or updated on the Workshop, or for gmpublish, hidden or Required items, a pack that does not show up in the game, or items 3829348717, 3829892354, 3830769477, 3797839157, 3803057911, 3838671223, 3838671355, 3840655317, 3840655643, 3840656009, 3840675944. Not for the RTX package itself (item 3829070317, published by tools/publish_workshop.py).
---

# Workshop content packs for Garry's Mod RTX

A **pack** is one Workshop item holding a native-loader package with content only
([docs/PACKAGE_FORMAT.md](../../docs/PACKAGE_FORMAT.md)): for characters a Model Hotloader package add-on and a
Remix mod, for a map a Remix mod and usually a Lua add-on. Garry's Mod itself cannot mount such an item. The native
loader deploys it at start-up for players who subscribe to it, and it relies on the RTX package (item 3829070317)
for the Remix runtime, the RTX fixes and Model Hotloader.

The rules, the names, the set-up block and steps 7 to 11 of the character procedure (build, validate, upload, after
the upload, report) hold for every pack. The map routes follow after "Updating an item". More detail:

- [references/model-hotloader-package.md](references/model-hotloader-package.md): the Hotloader package's files, fields
  and limits, and what an install, an update or a takeover does;
- [references/pitfalls.md](references/pitfalls.md): the numbered pitfalls, and where to look when a pack does not show
  up ("Diagnosing");
- [README.md](README.md): where the items' builds are and what is open about them.

## Find the item first

One pack has one item. Look for it before any `create`:

- `& $nlctl plan $game` (set-up below) lists every pack the user's account subscribes to, with item id, package id
  and version (49 on 2026-12-21);
- the table, each build folder's `gmpublish-create.log`, and the user.

| Item | Holds |
|---|---|
| 3829348717, 3829892354 | one character each |
| 3829347093 | a hidden duplicate of 3829348717 with the same package id: never delete it, never subscribe to it |
| 3830769477 | two characters |
| 3843907092 | ten characters of one game |
| 3829275998, 3840675944, 3850506859 | Modern House RTX, lestnicha3 RTX, Site 19 RTX |
| 3836505482, 3836505733 | The Backrooms - Complex RTX, in two parts |
| 3797839157, 3803057911 | Cathedral of Mercury RTX, Korolevskiy Theater RTX: converted Astra companions, **public** |
| 3838671223, 3838671355 | Pool Day RTX, Safehouse RTX: a classic install's mods |
| 3839835474, 3840655317, 3840655643, 3840656009 | BigCity, Valley View Mall, Funkis and Country Estate RTX: another author's mods |

## Rules (the user's)

- **Workshop work means no repository edits.** Build in the git-ignored `out\packages\<n>\` of your checkout, or in
  the folder the user names. `git -C $repo status --short` stays as it was. Never import a pack into `packages\`
  (the RTX package's input, which the repository's hooks publish to 3829070317), never commit a `.gma`, never start
  GitHub's package workflow (`package.yml`: only a person starts it, ADR 0108). Record an item in the repository
  (handover, CHANGELOG) only when the user asks.
- **Upload only the pack the user asked for, and keep it hidden.** `gmpublish create` makes an item hidden. Making
  one public (after a review of licence and content) or updating a public one needs the user's go-ahead.
- **Never edit an item's page** (2026-11-26: a change of the page sends the item to Steam's review). The title after
  creation, the description, Required items, screenshots and visibility are the user's; you run only `gmpublish`.
- **Never remove or delete a Workshop item**, duplicates included (AGENTS.md rule 5). So never `create` twice for one
  pack: every later build goes to `update -id`.
- **Names: the character's own name only** (2026-11-08). See "Names".
- **Model Hotloader packages are built in Workshop mode, no exceptions** (2026-11-21): the package manifest's
  `install` is `"workshop"`, never `"user"` (a demo pack), and it has no `folder`. A demo pack leaves a player's own
  import of the same model alone, so where the models are imported already, as on the user's machine, it installs
  nothing (pitfall 37). `mmdhl_pack.py` and `hotloader_export.py` write only Workshop packages; never tick the export
  dialog's demo-pack option. Model Hotloader lists a pack under Workshop > its title, so a category the user names
  for a pack is its title.
- **Each map's package stands alone** (2026-11-20): it holds every texture its materials name, also one another
  remaster ships, and needs no other remaster's item.
- **Before every upload** (2026-12-14,
  [ADR 0399](../../docs/decisions/0399-releases-checked-on-the-dev-branch-and-scanned-whole.md)) the package is started
  on the dev branch's test copy, and Windows Defender scans the archive and its unpacked files (step 8). A break or a
  detection goes to the user before anything is uploaded.
- **What may be public.** R18 models (nude base bodies, explicit morphs) stay hidden, and no icon shows adult content,
  not even a hidden item's. Models whose terms restrict redistribution (禁止二配 and the like), game rips and textures
  made from another author's map are the user's call. Never upload someone else's map: it is a Required item.
- **Games and subscriptions.** The loader deploys only when the game starts. Do not close or restart the user's game
  unless they allowed it; tell them a restart is needed. Test on the test copies (`<PoC install>`, the dev copy:
  [docs/ENVIRONMENT.md](../../docs/ENVIRONMENT.md)). The field install is the user's game: read it freely, change
  nothing there unless the user asks in this conversation, after backing up what you touch. Never write
  `GarrysMod_RTX_c`. Subscribing changes the user's Steam account: only when they asked for a test.
- Never edit `rtx-remix\mods\!advanced_material_editor`, `rtx.conf` or `user.conf`. `ai_pbr` is rpai's (it overwrites
  edits at the next publish): stage copies.
- Read only your own session's part of the user's `console.log`. The loader's own logs are fine.

## Names

A model's recorded name is the character's own name as the user uses it, never a PMX or source folder name with its
tags: of `鸣潮-<name>` or `<name>2.0` only `<name>` stays. Ask when unsure which name the user uses. It sets everything a
player sees or the loader deploys:

| What | Form |
|---|---|
| `<n>` | the character's name in lowercase ASCII with underscores; `<name1>_<name2>` for two |
| folders | `mmdhl_<n>`, `pbr_<n>` |
| package id, archive | `<n with hyphens>-rtx`, `<package id>.gma` |
| package name | `<Name> RTX` |
| title of the Hotloader package and of the archive | `<Name> (Model Hotloader + RTX PBR)`. The archive's becomes the Workshop title at `create`, and `update` never changes it |
| display name in Model Hotloader | the character's plain ASCII name |
| default bodygroup preset | a real name: `Default` |
| description, reports | the character's name; no game named |

Refused in all of them: a game or franchise tag (原神, 星穹铁道, HSR, WuWa, `[Arknights]`), a version, build or edition
tag (`2.0`, `v1.2`, `Ver.3`, `合体7`, a number after the name), an author or uploader tag (`by_<author>`, `Tda式`), a
rating or format tag (`R18`, `NSFW`, `MMD`, `PMX`), a bracketed tag, and pack words in a display name. The rule is
code ([model_names.py](scripts/model_names.py.md)): the packing, exporting and staging scripts refuse a tagged name
with exit 1 before they write anything, and `check_pack.py` reports one as an error. An rpai layer key inside the mod
(`<name>_<id8>.usda`) follows the rule too.

**A title the user names themselves** (2026-11-20), such as a pack of one game's characters called after the game, is
the one exception: pass `--keep-title` to `mmdhl_pack.py` and `check_pack.py`, never on your own. `hotloader_export.py`
has no such option, so build that pack with `mmdhl_pack.py`. Ask the user what a pack of many characters is called.

## What a pack holds

| In the archive | Deployed to | Made by |
|---|---|---|
| `native/manifest.json` (kinds `lua-addon`, `root-files`) | read by the loader | `package_content.py` |
| `native/root/garrysmod/addons/mmdhl_<n>/`: `addon.json`, `data_static/mmdhl/packages/<32 hex>.json`, `data_static/mmdhl/files/<sha256>.dat` | `garrysmod\addons\mmdhl_<n>\` | `hotloader_export.py` or `mmdhl_pack.py` |
| `native/root/rtx-remix/mods/pbr_<n>/`: `mod.usda`, `models/<rpai key>.usda`, `textures/<rpai key>/*.dds` | `rtx-remix\mods\pbr_<n>\` | `stage_pbr_mod.py` or `pbr_mod.py` |

**The path into the game.** Steam puts the item in
`<SteamLibrary>\steamapps\workshop\content\4000\<item id>\<uploaded file name>.gma`. At the next start the loader reads
the manifest in it, checks that the package is content only and subscribed (below), and deploys both folders. GMod
mounts the add-on folder; Model Hotloader (the RTX package's copy) finds the package in the first map and installs its
models into its cache and library; Remix loads `pbr_<n>`. In GMod's add-on list a deployed item is a blue card with its
Workshop description. A red entry and the console line `Couldn't mount addon file` mean that this start did not deploy
it (pitfall 16).

## Dependencies and deployment rules

- **Content only, no allowlist** (ADR 0027): kinds `lua-addon` and `root-files`; root files under
  `rtx-remix/mods/<mod>/` that are Remix data (`.usd .usda .usdc .usdz .dds .png .jpg .jpeg .tga .bmp .exr .hdr .mdl
  .json .txt`) and under `garrysmod/addons/<add-on>/` that gmad's whitelist takes (plus `addon.json`). Anything else
  (payload files, binary modules, patch sets, session variables, module dependencies, root files elsewhere) needs the
  allowlist, which players do not edit: such a pack is skipped. So packs use only `--addon` and `--mod`.
- **Subscribed items only** (ADRs 0111, 0313). Steam's record (`steamapps\workshop\appworkshop_4000.acf`,
  `subscribedby`) must name a subscriber. Since loader 1.0.4 the signed-in account's own list decides too, whenever the
  loader can read it: an item this account does not subscribe to, or has switched off, is skipped, and what it had
  deployed is withdrawn. An item that a server or a script only downloaded never deploys.
- **Precedence.** An allowlisted source of the same package id wins. Of two subscriptions with one id the first found
  deploys and the other is "shadowed". A pack whose folders overlap an active package's is skipped. Hence unique
  `mmdhl_<n>`, `pbr_<n>` and `<n>-rtx`.
- **In Remix** `pbr_<n>` is an authored mod: it beats the RTX fixes' automatic materials (`~gmod_topbr`, ranked last)
  and loses to mods that sort before it (`ai_pbr`, `!advanced_material_editor`) where they replace the same hash.
- **What a player needs:** the loader (`bin\win64\winmm.dll` and `bin\win64\wsock32.dll` from the release bundle on
  https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases, not a Workshop item; 1.1.0 is the newest on
  2026-12-21, and 0.16.0 and older run only on GMod's x86-64 beta), and subscriptions to the RTX package 3829070317, to
  the pack and, for a map, to the map's own item.
- **Required items** are the owner's to set on the page ("Add/Remove Required Items"). `gmpublish` cannot set them and
  the loader ignores them, so the description names them too.
- **`--requires-remix`** hides the pack's add-on in starts without RTX. For a map with a Lua add-on, yes: on a server
  that blocks client Lua only the Lua of such a package runs (ADR 0336). For a character pack, no: in starts without
  RTX a standalone Model Hotloader (item 3810025467) runs and can use the installed models (pitfall 22).
- **A player's own import of the same model** is taken over by the pack and put back when the pack goes (pitfall 25).

## Procedure for a character pack

Set the paths once (PowerShell). `docs/ENVIRONMENT.md` names this machine's installs.

```powershell
$repo  = '<repo>'                    # a checkout at current main, with a current Release build
$main  = Split-Path (git -C $repo rev-parse --path-format=absolute --git-common-dir)   # the main checkout
$nlctl = "$repo\out\build\win64-release\loader\cli\nlctl.exe"
$game  = '<field install>'           # the install with the import and rpai's live mod
$K     = "$repo\skills\workshop-content-pack\scripts"
$P     = "$repo\skills\mmd-remix-pbr\scripts"
$py    = "$env:USERPROFILE\.rpai\venv\Scripts\python.exe"    # rpai's Python, for the scripts in $P
$B     = "$repo\out\packages\<n>"    # the build folder, new
& $nlctl version                     # 1.1.0 or later
```

An older version, or no `nlctl.exe`: run `tools\build.ps1 -Config Release` in `$repo` first. `package_content.py`
checks with the build of the checkout it lies in, and `poc_session.py` installs that build's loader (pitfall 39).

1. **Scope.** Get the character(s) (PMX path or Model Hotloader asset id), the name(s) the user uses, the rpai model
   keys (`rpai status`; `<slug>_<id8>`), the default preset and the audience (8 GB cards: the 2048 variant,
   mmd-remix-pbr "Publishing for 8 GB GPUs"). If the pack has an item already, follow "Updating an item". Load the
   mmd-remix-pbr skill. The layers are in rpai's live mod `ai_pbr`; those of a character packed long ago may be only in
   the last build's `pbr_<n>` and in the field's deployed `rtx-remix\mods\pbr_<n>`.
2. **Refresh the live hashes.** In the running game, in a map, with the model spawned and every part shown that should
   get PBR: `rpai hashes "<pmx>"` (mmd-remix-pbr's `reveal_hashes.py` shows hidden parts and puts them back), then
   `rpai publish "<pmx>"` if a hash changed. Spawn from client Lua with `mmdhl.RequestSpawn('<asset>', {}, function(state,
   message, index) end)` and remove only what you spawned. Then list what the pack will lack:
   `python -I $K\add_hashes.py $game\rtx-remix\mods --check-json $env:USERPROFILE\.rpai\work\<key>\hashes.json`
   reads every mod of the install. `only in <mod>:<layer>` marks a sheet that only another character's layer covers,
   on this machine only (pitfall 5). Predicted-only parts are listed too; painted shadows, which the RTX package leaves
   out of the draw, stay predicted and need no PBR. With no game running, pack the recorded hashes and say so.
3. **Name and preset.** Read `$game\garrysmod\data\mmd_hotloader\library\<asset>.json` (`name`, `bodygroups.default`,
   `presets`). Ship the user's default preset under a real name (`Default`) and the character's plain ASCII name. An
   update changes neither for a player who installed an earlier build, so get them right in the first upload.
4. **The Model Hotloader package**, into `$B\mmdhl_<n>`. Write `$B\description.txt` first ("The description").
   - With the game running and the models in its library under clean names. It skips the terms-of-use dialog, so
     only for a hidden item:
     `& $py "$P\hotloader_export.py" --game-root $game --asset <id8> [--asset <id8>] --title "<Name> (Model Hotloader + RTX PBR)" --description-file "$B\description.txt" --file-name <n> --tag cartoon --out "$B\mmdhl_<n>"`.
     It takes the library's names and presets as they are and refuses a tagged name: ask the user to rename the model
     in Model Hotloader, or pack offline. The archive stays in `$game\garrysmod\data\mmd_hotloader\exports\`.
   - Offline, from any install's cache, with the names on the command line (Windows only; the same packets as Model
     Hotloader's exporter writes):
     `python -I $K\mmdhl_pack.py $game\garrysmod\data\mmd_hotloader <id8> "$B\mmdhl_<n>" "<Name> (Model Hotloader + RTX PBR)" "<Name>" "SheepyLord" "$B\description.txt" [--item "<id8>=<Name2>"] [--prop "<id8>=<Name>'s Sword"] [--model-key "<id8>=<key>"] [--default-preset-name Default]`.
   - **Keep updates possible.** An update finds the model it replaces by the pack's add-on folder and the item's key,
     else by its source file name. Where several characters' files share a name (`Weapon.pmx`) or a name may change,
     give each a permanent `--model-key`, and never rename `mmdhl_<n>`.
   - **A character's weapons and held objects** go in as static props of Model Hotloader's props library: import each
     as a static prop, then `--prop`. They get no PBR of their own: the imported game PBR converts characters only.
   - **No game at hand?** Model Hotloader's import worker makes the cache offline
     (`references/model-hotloader-package.md`, "Importing without the game"), and the RTX fixes' converter, built on
     its own, the PBR of a game rip's own maps (mmd-remix-pbr's `references/runtime-notes.md`, "Imported game PBR").
5. **The PBR mod**, into `$B\pbr_<n>`: only the DDS the layers reference, every copy SHA-checked.
   - `& $py "$P\stage_pbr_mod.py" --src $game\rtx-remix\mods\ai_pbr --dest "$B\pbr_<n>" --layer <key> [--layer <key2>] --doc "<Name> RTX PBR, packaged for the Workshop."`
     (`--src ...\ai_pbr_2048` for the 8 GB variant; keep rpai keys out of `--doc`);
   - without rpai's Python: `python -I $K\pbr_mod.py $game\rtx-remix\mods\ai_pbr <key> "$B\pbr_<n>" "<Name>" [--layer <key2>]`;
   - a layer that is no longer in `ai_pbr`: copy the last build's `pbr_<n>` and edit the copy (`add_hashes.py`,
     mmd-remix-pbr's `set_adaptive_emission.py`);
   - a hash that changed after staging, with no rpai at hand:
     `python -I $K\add_hashes.py "$B\pbr_<n>\models\<key>.usda" OLD=NEW`.
6. **Icon** `$B\icon.jpg`: the face(s) from a tuned in-game shot (rpai's `work\<key>\aabb_*\...\results.json` lists the
   shots). `gmpublish` takes only a 512x512 baseline JPEG under 1 MB. Cropping is fine here; the never-crop rule is
   for test evidence.
   `& $py -I -c "from PIL import Image; im = Image.open(r'<shot>').convert('RGB'); im.crop((<l>, <t>, <r>, <b>)).resize((512, 512), Image.LANCZOS).save(r'$B\icon.jpg', 'JPEG', quality=92, progressive=False)"`
7. **Build.**
   ```powershell
   $d = (Get-Content -Raw -Encoding utf8 "$B\description.txt").Trim()
   python -I "$repo\tools\package_content.py" --id <n>-rtx --name "<Name> RTX" --addon "$B\mmdhl_<n>" --mod "$B\pbr_<n>" `
     --title "<Name> (Model Hotloader + RTX PBR)" --type model --tag cartoon --description $d --gma "$B\<n>-rtx.gma" --link
   git -C $repo status --short    # unchanged
   ```
   It writes the archive and `<archive>.inventory.txt`; `--force` replaces earlier ones. `--layout vanilla` writes
   layout 2, which vanilla GMod mounts ([ADR 0391](../../docs/decisions/0391-two-package-layouts.md)) and loader 1.1.0
   reads: only at the user's word, because an older loader keeps its whole deployment when a pack it deployed
   switches, and so stops the RTX package's updates too until the loader is updated.
8. **Validate.** Every check, before every upload:
   - **The files.** `python -I $K\check_pack.py $B --nlctl $nlctl --deep --hashes-json $env:USERPROFILE\.rpai\work\<key>\hashes.json`
     must end with 0 errors; it runs `nlctl manifest` (`OK: valid native package`) and `nlctl verify`
     (`OK: gmad, <n> files`) too. Carry its warnings into the report. Correct an error at its source and build again:
     rename the model, record its terms, repair the script that wrote a layer (Remix skips a layer USD cannot parse,
     with every material in it). Never edit the package or a layer by hand. For an item whose published name the user
     keeps, `--keep-name <id8>` turns that name's error into a warning.
   - **The install of characters, on the PoC** (never the user's install):
     `python -I $repo\tools\qa\pack_install_session.py --evidence $repo\out\<purpose>\run1 --package <RTX package .gma> --pack "$B\<n>-rtx.gma" --keep-field-game`
     installs the pack into an empty library, holds the shared test lock and puts the PoC back. `<label>\results\result.json`
     must list every model under `installed`. The RTX package is
     `<SteamLibrary>\steamapps\workshop\content\4000\3829070317\*.gma`.
   - **The look, on the PoC:** `$repo\tools\poc_session.py --evidence $B\poc install --allow-workshop 3829070317
     --allow-local "$B\<n>-rtx.gma" --replace-config`; `& $nlctl plan <PoC install>` must show every source `ACTIVE`
     (pitfall 36); then `... run --name 01-pack --addons --map gm_construct --settle 40 --screenshots 1` with a `--lua`
     file that spawns a model: it shows its PBR. A local archive needs no subscription. Put the PoC's `config.json`
     back from the copy the install step names (`config_backup`).
   - **On the dev branch's test copy:** the same session with `--root <dev copy>` and the RTX package as a second
     `--allow-local`, then `uninstall` with the copy's `--manifest` files
     ([docs/TESTING.md](../../docs/TESTING.md#before-an-upload-or-a-loader-release-the-dev-branch-and-windows-defender-2026-12-14)).
     It passes when the map loads, the game quits normally, RTX is active and there is no Lua error.
   - **Windows Defender:** `python -I $repo\tools\av_check.py --copy --wait 300 --remove-copies "$B\<n>-rtx.gma"`; exit
     0 is clean, exit 1 a detection: stop and tell the user.

   `poc_session.py` does not take the shared lock: create `$main\out\r10\poc.lock` exclusively with your own owner
   record (its existence is the lock) and remove only your own. Start every session through
   `python $repo\tools\lib\hidden_desktop.py -- python -I ...`.
9. **Upload.** Before a `create`, make sure once more that the pack has no item and that the title is final. Steam runs,
   signed in to the user's account. Use the reviewed `gmpublish.exe` that the main checkout's git-ignored
   `out\workshop\local.json` names, from its own game root (which holds `steam_appid.txt`): the PoC follows the public
   build, whose `gmpublish.exe` is another one, not tried with packs.
   ```powershell
   $gmpublish = (Get-Content -Raw "$main\out\workshop\local.json" | ConvertFrom-Json).gmpublish
   Push-Location (Split-Path (Split-Path (Split-Path $gmpublish)))
   & $gmpublish create -addon "$B\<n>-rtx.gma" -icon "$B\icon.jpg" *> "$B\gmpublish-create.log"
   "exit $LASTEXITCODE"
   Pop-Location
   Get-Content "$B\gmpublish-create.log" | Select-String 'Success|item ID|hidden|failed|Couldn'
   ```
   Expect `Success! Your new item ID is <id>!` and `currently marked as hidden`. The log is the record of the id: keep
   it in `$B`. Its first lines carry the account's Steam ID: do not quote them. A `NativeCommandError` around
   `Setting breakpad minidump AppID = 4000` is harmless. 0.5 GB took 23 s and 3.85 GB about a minute; give the call 10
   minutes. `Couldn't initialize Steam!` while Steam runs: pitfall 13, ask the user.
10. **After the upload.**
    - Steam's public lookup answers `result 9` for a hidden item (the command is under "Diagnosing").
    - Once the user subscribed: the download's SHA-256 equals the build's (`Get-FileHash`), and `& $nlctl plan $game`
      prints `ACTIVE  workshop <id> (subscribed, content only) [enabled] -> <n>-rtx <version>`.
    - After the next start of the game: `$game\native-loader\logs\loader.log` deployed it, both folders exist, the
      model is in Model Hotloader's library under Workshop, and with it spawned `rpai hashes` and
      `add_hashes.py $game\rtx-remix\mods\pbr_<n> --check-json ...` show its hashes covered. On the author's machine
      `ai_pbr` wins the hashes it shares with the pack (pitfall 6).
11. **Tell the user**, in plain words with numbers: the item link
    (`https://steamcommunity.com/sharedfiles/filedetails/?id=<id>`) and that it is hidden; package id, version, size;
    the models with display names and default preset; layers, materials, DDS count and size; the checks and their
    results; what is not verified (the PBR in their game until a restart, predicted-only parts, sheets that only
    another character's layer covers); what only they can do on the page (paste the description, add the Required
    items, decide on public); that players must subscribe and restart; why it must stay hidden (R18, terms); where the
    build is.

## The description

Plain text, no straight double quotes (PowerShell 5.1 drops them on the way to `package_content.py`), at most 8000
bytes, no game named, no local path. `package_content.py --description` puts it in the archive; the user pastes it on
the page. Template:

```
<Name>, imported with Model Hotloader, with RTX Remix PBR materials made for this model (rpai: upscaled
albedo, normal, roughness and metallic maps; <style notes>). Spawns with the 'Default' bodygroup preset.

Required items:
- RTX Remix for GMod, Workshop item 3829070317: the Remix runtime, the RTX fixes and Model Hotloader.
- The GMod native loader: bin\win64\winmm.dll and bin\win64\wsock32.dll from its release bundle on
  https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases (not a Workshop item).

Subscribe to this item: the loader deploys content packages only from subscribed items. At the next
start it deploys the Model Hotloader package add-on garrysmod\addons\mmdhl_<n> and the Remix mod
rtx-remix\mods\pbr_<n>; Model Hotloader then installs the model into its library. GMod cannot mount the
item itself: without the loader the add-on list shows it red and the console prints Couldn't mount
addon file. Private test item.
```

## Updating an item

1. Find the id ("Find the item first") and the last build.
2. Rebuild what changed (steps 2 to 7, in a fresh folder or on a copy of the last build's parts: `mmdhl_pack.py
   --replace`, a fresh stage folder, `package_content.py --force`). Keep the package id, the folder names, the model
   keys and the display names, except a name that the naming rule refuses: ask the user before renaming. A
   description that still names a game (the packs of before 2026-11-08) is corrected now.
3. **Pass the item's own type and tags** to `package_content.py` (`--type`, at most two `--tag`): `gmpublish update`
   replaces the item's tags with the archive's. The earlier archive shows them
   (`python -I $repo\tools\gmapack\gmapack.py list -f <gma>`); if the user changed them on the page, ask.
4. Every check of step 8, then from the same folder and with the same `gmpublish.exe` as in step 9:
   `& $gmpublish update -id <id> -addon "$B\<n>-rtx.gma" [-icon "$B\icon.jpg"] -changes "<version>: <what changed>" *> "$B\gmpublish-update.log"`;
   expect `Success!`. `-changes` is ASCII without double quotes, at most 8000 characters. The title and the description
   stay as they are.
5. **Subscribers stay subscribed.** The first start after Steam has downloaded the new archive deploys it. Steam may
   fetch it only while the game starts or runs: then it takes two starts. Model Hotloader puts a revised character in
   the place of the earlier one, with the player's library choices (ADR 0278); one that is already in memory shows its
   earlier mesh until a restart. How to trace a delivery is under "Diagnosing".

## A remastered map

The route is the same with a Lua add-on (`--addon <folder>`) and the Remix mod (`--mod <folder>`). The pack is named
after the map only, with no author or version tag:

```powershell
python -I "$repo\tools\package_content.py" --id <map>-rtx --name "<Map> RTX" --requires-remix `
  --addon <the map's add-on folder> --mod <its mod folder> --title "<Map> RTX (native loader package)" `
  --type effects --tag scenic --tag realism --description $d --gma "$B\<map>-rtx.gma" --link
python -I "$K\check_pack.py" $B --addon <add-on folder> --mod <mod folder> --gma "$B\<map>-rtx.gma" --nlctl $nlctl
```

- **The map is a Required item.** Never ship it or its files (the Workshop bans re-uploads). The description names its
  item beside 3829070317 and the loader, and credits its author.
- **The package alone.** Before packing, every asset the layers name is inside the package. In step 8 the map runs with
  nothing but the package's files (remix-map-pbr's `references/testing.md`, "A package alone"): `run --name <step>
  --addons --mount-workshop <map item> --change-map <map> --lua <tour> --lua-shots <s>`.
- **The add-on's Lua.** It does nothing in a start without RTX (2026-12-13; remix-map-pbr, "Nothing without RTX"). It
  also runs on other people's servers (ADR 0336): it registers no console command whose name contains `x_reload`, as
  `<map>_rtx_reload` does, since a server's anti-cheat takes it for a cheat (pitfall 38).
- **A sky of its own without Lua** ([docs/MAP_SKY.md](../../docs/MAP_SKY.md), ADR 0249): a pack whose sky is a picture
  (the map's skybox, its faces replaced in the mod, or a skybox it ships) adds
  `data_static/nativeloader/sky/<map>/<id>.json` (`{"version": 1, "sky": "map", "title": ...}` or
  `"sky": "skybox", "skyname": ...`). It shows above the RTX sky by default, and the player can choose the RTX sky for
  that map.
- **Size.** Ask the user for the limit. 4 GB is the advice of the Workshop's rules page, not a limit: archives of 4.5
  to 7.8 GB were uploaded, and loader 1.1.0 deployed them (2026-12). `check_pack.py` warns above 4 GB. Only layout 2
  has a hard limit: vanilla GMod refuses more than 4 GiB of data or a file over 2,000,000,000 bytes.
- **Screenshots.** The ten Workshop screenshots (2026-11-21; remix-map-pbr, "Workshop screenshots") lie beside the
  package in `workshop_screenshots\`. The user adds them on the page; `gmpublish` takes only the icon.

### A remaster larger than one item

[fit_map_mod.py](scripts/fit_map_mod.py.md) splits a remaster's mod by map and fits each part under a budget (3.85 GB
by default; `--budget`), what shows least first and without re-encoding: a cut texture is the remaster's own lower mip.

- **One map per part, each complete** (the stand-alone rule). The script itself gives the first part everything its map
  draws and a later part only what its own map alone uses, as the Backrooms' two items were split on 2026-11-09, before
  that rule. A later part then needs the first as a Required item: do that only when the user chooses it.
- **Name a part's mod `<remaster>_<map>`**, never the remaster's own mod name: a package takes over files at its paths
  (ADR 0035), so it would replace the author's full-size build with the cut one. Named apart, the full build wins.
- **Check what the cut costs in the game:** the full mod against the part on the PoC, the same cameras, each view wide
  and zoomed 3x, each shot twice for a noise floor.

```powershell
python -I $K\fit_map_mod.py --mod <remaster mod> --textures-json <work\textures.json> --inventory-json <work\inventory.json> `
  --part "$B\<part>\<remaster>_<map>=<map>" [--part ...] --mod-name "<remaster>_<map>=<title>" --report "$B\fit-report.json" --dry-run
# then without --dry-run, and one package_content.py run per part
```

### A pack with more than about 5,500 files

The manifest lists every file, and `package_content.py` writes 177 to 187 bytes for one with a short name, up to 240
with a long one. Loader 1.1.0 reads a manifest of 4 MiB; 1.0.5 and older read 1 MiB, which 4,400 to 5,900 files fill.
`nlctl` 1.1.0 passes what they refuse, so look at the last line of the inventory: `native/manifest.json` stays under
1,048,576 bytes. A mod with more textures keeps them in `.usdz` archives at its top folder
([ADR 0340](../../docs/decisions/0340-textures-in-usdz-archives.md)), which every loader deploys and the RTX package's
runtime reads:

```powershell
python -I $K\texture_archives.py pack <staged mod> --out <stage>\<mod name> --link
python -I $K\texture_archives.py verify <stage>\<mod name> --against <staged mod>
# then package_content.py with --mod <stage>\<mod name>, and check_pack.py
```

An archive holds at most 1 GiB (`--max-bytes`). The layers keep their references (`./textures/wall.dds`), and a loose
file of the same name wins over an archived one. Site 19: 11,985 textures in five archives, a manifest of 3,276 bytes.

### An Astra companion

In September 2026 two of the user's maps got RTX companions for the old RTXLauncher route: a Workshop archive with
`data_static/astra/<map>/rtx/startup.json` (that file is how to recognise one), published through a Lua bridge that the
native loader does not have, so its Lua waits and nothing loads. Both are converted since 2026-11-09 and public:
Cathedral of Mercury RTX (3797839157, map 3797706957) and Korolevskiy Theater RTX (3803057911, map 3798883815). Facts:
docs/RESEARCH.md, "After R24: the Astra map companions under the native loader".

```powershell
python -I "$K\astra_companion.py" --gma <the companion's .gma> --profile "$K\astra_companion\<map>.json" --out "$B\build" --bc4
# then package_content.py --requires-remix --addon "$B\build\addon\<map>_rtx" --mod "$B\build\mod\<map>_rtx", as above
```

- **The converter** ([astra_companion.py.md](scripts/astra_companion.py.md)) writes the mod as it was published, every
  payload SHA-checked; `--bc4` halves the one-channel maps where BC4 loses little. The add-on runs
  [runtime.lua](scripts/astra_companion/runtime.lua.md) with the map's profile
  (`scripts/astra_companion/<map>.json`: lights, options, tints, categories, the base map's hooks to switch off).
  `<prefix>_status` prints it all: every light there, no refused option, every material "hashed as the mod expects".
- **Close the map's gaps with a `shell`.** An Astra map is a mesh in a skybox box, closed only where the Blender
  cameras looked. In a gap Remix shows the skybox as a lit sky. Take the mesh's bounds from its collision
  (`data_static/astra/<map>/collision/`), put the profile's `shell` box halfway to the skybox and pick its colour in
  the game: a dark neutral (20 20 22) reads as ground, a sky's own colour comes out bright.
- **An add-on change after the upload:** a Workshop update has replaced Steam's copy of the companion with the pack.
  Run `--gma <the folder it was extracted to> --mod-from <the earlier build>`.
- **The base maps stay as they are**: never repack or re-upload them. An update of the two public items needs the
  user's go-ahead.

### A classic install's map mod

A map the user finished for the old RTXLauncher install has its look as loose folders in that install's
`rtx-remix\mods` (ask where its backup lies; never write there): often a main mod plus fix mods, no Lua. Porting packs
what exists: the textures stay as they are, and the pack must show on each hash exactly what the classic install
showed ([ADR 0191](../../docs/decisions/0191-classic-map-mods-ported-as-content-packs.md); docs/RESEARCH.md, "Classic
map mods as content packs").

1. **Find every folder of the map.** Fix mods replace hashes of the same map under their own names. Read their layers'
   comments, and compare copies placed by hand in the field with the backup's. The map's `.gma` gives its item, BSP
   name and title (`tools\gmapack\gmapack.py list -f <file>`; for an old LZMA `_legacy.bin` see
   [vtf_hash.py](scripts/vtf_hash.py.md)).
2. **Port** with [port_classic_mods.py](scripts/port_classic_mods.py.md) into `$B\<map>_rtx`, `--dry-run` first. It
   ranks the folders as the runtime did (by name, byte order), copies each unchanged, writes a `mod.usda` with them as
   sub-layers, and refuses a merge that would change a hash (pitfall 26). `--blank-missing` sets references to files
   the mod never had to `@@` (no texture, as before); `--drop-unreferenced` leaves out files no layer reaches.
3. **Name it after the map**, with no game in it. First compare its `mat_`, `mesh_` and `light_` hashes with every
   folder in the field's `rtx-remix\mods`: where two mods replace one hash, the name that sorts first wins it, on
   every map. Say in the report which hashes the pack loses or takes there.
4. **Global hashes.** A port has no Lua to scope it to its map: a texture shared with other maps changes there too. Name
   them in the description. A fix may target what the RTX package draws another way now (an old water stand-in): keep
   it and say so.
5. **Build and check** as for any map, without `--addon` and `--requires-remix`.
6. **Check it in the field,** if the user asked for that: back up `native-loader\config.json`, move hand-placed copies
   of the mod out of `rtx-remix\mods` (they win every hash), put the archive in `allow.local`, and hold the shared lock
   (step 8) while the game runs. The session is the one of "A remastered map" with `--root <field install>
   --allow-steam-managed` before `run` and `--no-window` after it:
   - Shoot each view with the pack and with Remix's replacements off, and blame the pack only for what the second shot
     does not show. From Lua only the debug module switches them off
     (`RTXDebug.Remix.SetConfig("rtx.enableReplacementMaterials", "False", "True")` in a single-player game started with
     `-insecure`, `sv_cheats 1`).
   - Compare the live hashes with the pack's (`RemixMaterial.GetCachedMaterials`, `GetAllTextureHashes`). Mesh and light
     hashes have no Lua view: look at the replaced props and lamps.
   - Wait 20 s at the first view and 15 s at each later one: Remix streams its textures in.
   - Afterwards put the config and the folders back, then `nlctl apply <field install>` (after `--dry-run`: only the
     pack's files go).

### Another author's map mod (ModDB)

The same route for a Remix map mod someone else made, once the user has the author's permission to release it on the
Workshop (theirs to get). Six things differ
([ADR 0211](../../docs/decisions/0211-other-authors-map-mods-as-content-packs.md); docs/RESEARCH.md, "Other authors' map
mods").

1. **Get the files and match each folder to its map.** Ask the user first: they may have them. ModDB refuses scripts;
   download through a browser with the user's go-ahead and check the MD5 (pitfall 30). Folder names say little:
   match by texture hashes, `rekey_mod_hashes.py --dry-run --source <map item>` for each candidate. A map can move to
   another item (pitfall 31), and one item can hold two maps: one pack per item.
2. **Check the hash function.** The dry run prints `materials N: R re-keyed XXH3 -> XXH64, A already XXH64, U not
   explained`. A mod with R above 0 was made with Remix's default hash and does nothing under the RTX package until the
   ported copy is re-keyed ([rekey_mod_hashes.py](scripts/rekey_mod_hashes.py.md), pitfall 29). Sources: the map item
   and the `*_dir.vpk` of GMod and of each mounted game.
3. **Fit it with [fit_mod.py](scripts/fit_mod.py.md)**, not fit_map_mod.py, which needs this project's pipeline.
4. **Check its displacement depths** (`displace_in` with a height map). One deep value everywhere draws floors as
   stacked blocks and tears props along their seams. [tune_displacement.py](scripts/tune_displacement.py.md) sets models
   and decals to 0 and caps world materials at 0.008 (pitfall 32). Look at the ground at a grazing angle on every map.
5. **Check its roughness.** A mod made with PBRFusion ships PBRify's raw roughness, near 0.5 on brick, concrete and
   plaster, which looks like plastic (the user rejected BigCity RTX for it on 2026-11-14, pitfall 34). If its masonry
   maps average below about 0.7, run [retune_roughness.py](scripts/retune_roughness.py.md) `--restore-grain`. Compare a
   sunlit facade and the near ground with Remix's replacements off.
6. **Check its relief and what the fit cuts.** Measure the normals at the top mip. A mod whose relief is nearly flat
   (mean slope 0.01-0.03 on drywall and tile), or whose main floors the fit would cut, gets new maps instead of steps 3
   and 5 ([ADR 0225](../../docs/decisions/0225-other-authors-map-mods-get-new-maps-by-class-sized-by-the-map.md),
   pitfall 35). Run [repbr_map_mod.py](scripts/repbr_map_mod.py.md) on the full-size re-keyed port with rpai's Python,
   not while a game runs (both use the GPU):
   - write a rules file for the map's style ([rules/README.md](rules/README.md)), read `--plan-only`, look at
     `--preview` for the most important materials, then build;
   - check that the layers stay byte-identical to the author's outside the `mat_` blocks;
   - in the field, look at the floors at a grazing angle, a near wall, the trees and every region, against the build
     before and Remix's replacements off.

Port with `port_classic_mods.py --blank-missing --drop-unreferenced` (a pack may name maps it never shipped), build
without `--addon`, and check in the field as above. The description credits the map's author, the mod's author and its
ModDB page, says that the author gave permission, and says when textures were fitted or re-keyed.

## Scripts

They lie in `scripts/`, run with `python -I`, and each has a `.md` beside it with its options, needs, exit codes and
side effects. Not named above: `gma_diff.py` compares two archives member by member; `map_usage.py` tells where each
texture of a map shows; `model_names.py`, `usd_refs.py` and `vtf_hash.py` are modules (the naming rule, a mod's layers
and references, the Remix hashes of VTFs). Tests: `python -I -m unittest discover -p "test_<name>.py"` in `scripts\`.
