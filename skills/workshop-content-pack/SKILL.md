---
name: workshop-content-pack
description: Build, check, upload and update a native-loader content pack on the Steam Workshop - one hidden item holding a Model Hotloader character package (mmdhl_<name>) with its rpai PBR mod (pbr_<name>), package id <name>-rtx, or a remastered map's Lua add-on and Remix mod - that the GMod native loader deploys for players who subscribe; a map remaster bigger than one item (about 4 GB) is split by map into items with fit_map_mod.py; a map's old Astra RTX companion (made for the Astra startup loader and AstraRTXBridge, data_static/astra/<map>/rtx/startup.json) is converted with astra_companion.py; a map's finished Remix mod from the classic RTXLauncher install (one or several rtx-remix\mods folders, no Lua: Poolday, SafeHouse) is ported into one <map>_rtx mod with port_classic_mods.py, keeping what each hash showed; another author's map mod (ModDB, with the author's permission) is matched to its map by texture hashes, re-keyed from Remix's default XXH3 texture hash to the package's XXH64 with rekey_mod_hashes.py when needed, and fitted under one item with fit_mod.py. Covers the naming rule (the character's own name only), live hashes, hotloader_export.py or the offline mmdhl_pack.py, staging referenced DDS, package_content.py, nlctl, check_pack.py, a PoC check, the icon, the description with Required items, gmpublish create (hidden) and update -id, and post-upload checks. Use it whenever a character, model or map with its PBR is to be packed, uploaded or updated on the Workshop, or for gmpublish, hidden items, Required items, a Model Hotloader package, a pack's deployment, or items 3829348717, 3829892354, 3830769477, 3797839157, 3803057911, 3838671223, 3838671355, 3840655317, 3840655643, 3840656009, 3840675944. Not for the RTX package itself (item 3829070317, published by tools/publish_workshop.py).
---

# Workshop content packs for Garry's Mod RTX

A **pack** is one Workshop item holding a native-loader package with content only
(`docs/PACKAGE_FORMAT.md` in the repository `H:\BACKUP_20260815\Modding\!NVIDIA-RTX-Remix`): a Model
Hotloader package add-on and a Remix mod for a character, or a Lua add-on and a Remix mod for a
remastered map. GMod cannot mount such an item. The native loader deploys it at start-up, **only for a
player who subscribed to it** (loader 0.14.0 or later, ADR 0111; 0.4.0-0.13.x took any installed
item), and it relies on the RTX package (3829070317) for the Remix runtime and Model Hotloader.

Items made this way (all hidden; dates UTC):

| Item | Package id | Holds | Last upload | Open |
|---|---|---|---|---|
| 3829348717 | `guinaifen-rtx` | Guinaifen: Model Hotloader package + 18 PBR materials, 44 DDS (about 696 MB) | `0.0.0-dev.202611010517+7ccac1bb`, 2026-11-02 (C-16 adaptive eye emission) | display name `Guinaifen (桂乃芬)` kept by the user (2026-11-01): updates pass `check_pack.py --keep-name 1c2ed2fc` |
| 3829347093 | `guinaifen-rtx` | the first build of the same pack | 2026-10-29 | a hidden duplicate: never delete it, never subscribe to it |
| 3829892354 | `robin-rtx` | Robin: preset `Default`, name `Robin`, 17 materials, 30 DDS (about 453 MB) | `0.0.0-dev.202611010515+3a6d9e61`, 2026-11-01 (C-16) | the Workshop page title is still the creation's, with the PMX's rating tag: only the owner can rename it on the page (to `Robin (Model Hotloader + RTX PBR)` by the naming rule) |
| 3830769477 | `evernight-march7th-rtx` | Evernight and March 7th: two models, two layers (about 1.22 GB) | `0.0.0-dev.202611010518+103fde9b`, 2026-11-01 (C-16) | display names `Evernight` and `March 7th` with both terms records since the R5 rebuild (uploaded 2026-10-31 22:13 UTC); Evernight's terms forbid redistribution: stays hidden |

Related: 3829275998 Modern House RTX (a map remaster, ADR 0023), 3836505482 and 3836505733 the
Backrooms remaster ("A remaster larger than one item"), 3838671223 Pool Day RTX and 3838671355 Safehouse
RTX (hidden; "A classic install's map mod"), 3840655317 Valley View Mall RTX, 3840655643 Funkis RTX and
3840656009 Country Estate RTX (hidden; "Another author's map mod (ModDB)"), 3840675944 lestnicha3 RTX (hidden;
"A remastered map"), 3797839157 and 3803057911 the two converted
Astra companions (public; "An Astra companion"), 3829070317 the RTX package. The
last builds are in the main checkout's `out\packages\guinaifen`, `out\packages\robin` and
`out\packages\evernight-march7th` (each with a `pre-c16` copy of the earlier archive and layers).

## Rules (the user's)

- **Workshop work means no repository edits.** Build under the main checkout's git-ignored
  `out\packages\<n>\`; `git -C <repo> status --short` stays as it was. Never import a pack into
  `packages\` (that is the RTX package's input, published to 3829070317 by the repository's hooks),
  never commit a `.gma`, never start GitHub's package workflow (`package.yml`: the RTX package's
  release build, started only by a person, ADR 0108). Record an item in the repository (handover,
  CHANGELOG) only when the user asks.
- **Upload only the pack the user asked for, hidden.** `gmpublish create` makes the item hidden; keep
  it so. The page's title after creation, its description, Required items and visibility are the
  user's to set on the item page. Making an item public needs the user's go-ahead after a licence and
  content review.
- **Never remove or delete a Workshop item**, duplicates included (AGENTS.md rule 5). So never
  `create` twice for one pack: look for its item first; every later build goes to `update -id`.
- **Names: the character's own name only** (the user, 2026-11-08). See "Names".
- **Model Hotloader packages are built in Workshop mode, no exceptions** (the user, 2026-11-21). The package
  manifest's `install` is `"workshop"`, never `"user"` (a demo pack), and it carries no `folder`. A demo pack
  leaves a player's own import of the same model alone, so where the models are imported already, as on the
  user's machine, it installs nothing (pitfall 37). A Workshop package takes such an import over (R5) and lists
  the pack under Workshop > its title, so a category the user names for a pack is its title ("Silver Palace",
  "Genshin Impact"). `mmdhl_pack.py` writes only Workshop packages, `hotloader_export.py` exports only them
  (never tick the export dialog's demo-pack option), and `check_pack.py` reports any other mode, or a
  `folder`, as an error.
- **Public limits.** R18 models (nude base bodies, explicit morphs) stay hidden. The icon is free of
  adult content even for a hidden item. Models with restrictive terms (Evernight's record: 禁止二配，
  禁止非法使用, "Secondary matching and unauthorized use are prohibited"), game rips and another
  author's map are the user's call; never re-upload someone else's map: make it a Required item.
- **Games.** The loader deploys only at start-up. Do not close or restart the user's game unless the
  user gave a standing permission for that; otherwise tell them a restart is needed. Test on the PoC
  install (`GarrysMod_PoC`). The field install (`H:\SteamLibrary\steamapps\common\GarrysMod`) is the
  user's game: read it freely (`nlctl plan`, library entries), change nothing there unless the user
  asks in this conversation, after backing up what you touch. Never write `GarrysMod_RTX_c`.
- **Subscriptions are the user's.** Subscribing changes their Steam account: only when they asked
  for a test.
- Never edit `rtx-remix\mods\!advanced_material_editor`, `rtx.conf` or `user.conf`. `ai_pbr` is rpai's
  (it overwrites edits at the next publish): stage copies.
- Read only your own session's part of the user's GMod console log. The loader's own logs are fine.

## Names

The recorded name of a model is the character's own name as the user uses it, never a PMX or source
folder name with its tags: source folder `鸣潮-千咲` → `Chisa`; `星穹铁道-桂乃芬` → `Guinaifen`;
`阿芙2.0` → `Alf`. Ask when unsure which name the user uses. It sets everything a player sees or the
loader deploys:

| What | Form | Example |
|---|---|---|
| `<n>` | the character(s) in lowercase ASCII with underscores | `robin`, `evernight_march7th` |
| folders | `mmdhl_<n>`, `pbr_<n>` | `mmdhl_robin`, `pbr_robin` |
| package id, archive | `<n with hyphens>-rtx`, `<id>.gma` | `evernight-march7th-rtx` |
| package name | `<Name> RTX` | `Robin RTX` |
| titles (Hotloader package and archive; the archive's becomes the Workshop title at `create` and `update` never changes it) | `<Name> (Model Hotloader + RTX PBR)` | `Evernight and March 7th (Model Hotloader + RTX PBR)` |
| display name in Model Hotloader | the character's plain ASCII name | `Robin`, `March 7th` |
| default bodygroup preset | a real name | `Default` |
| description, reports | the name; no game named | `Chisa, imported with Model Hotloader ...` |

Refused anywhere in them: a game or franchise tag (鸣潮, 星穹铁道, 原神, 崩坏, 明日方舟, 终末地, 白银之城,
HSR, WuWa, Genshin, ZZZ, `[Arknights]`), a version, build or edition tag (`2.0`, `v1.2`, `Ver.3`,
`合体7`, a number after the name), an author or uploader tag (`by_mobius`, `Tda式`), a rating or format
tag (`R18`, `NSFW`, `MMD`, `PMX`), a bracketed tag, and pack words in a display name. The rule is code:
`scripts/model_names.py`. `mmdhl_pack.py` and `pbr_mod.py` (and mmd-remix-pbr's `hotloader_export.py`,
`stage_pbr_mod.py`, `package_characters.py`) refuse a tagged name with exit 1 before writing anything;
`check_pack.py` reports one as an error. An rpai layer key inside the mod (`robin_f9c3e4b4.usda`)
is rpai's identifier: it follows the rule too and is never shown as a name.

## What a pack holds

| In the archive | Deployed to | Made by |
|---|---|---|
| `native/manifest.json` (kinds `lua-addon`, `root-files`) | read by the loader | `package_content.py` |
| `native/root/garrysmod/addons/mmdhl_<n>/` with `addon.json`, `data_static/mmdhl/packages/<32 hex>.json`, `data_static/mmdhl/files/<sha256>.dat` | `garrysmod\addons\mmdhl_<n>\` | `hotloader_export.py` or `mmdhl_pack.py` |
| `native/root/rtx-remix/mods/pbr_<n>/` with `mod.usda`, `models/<rpai key>.usda`, `textures/<rpai key>/*.dds` | `rtx-remix\mods\pbr_<n>\` | `stage_pbr_mod.py` or `pbr_mod.py` |

**The path into the game.** Steam puts the subscribed item in
`H:\SteamLibrary\steamapps\workshop\content\4000\<item id>\<n>-rtx.gma` (the uploaded file's name). At
the next start the loader finds `native/manifest.json` in it, checks Steam's
`steamapps\workshop\appworkshop_4000.acf` names a subscriber (`subscribedby`), checks it is content
only, and deploys both folders. GMod mounts the add-on folder; Model Hotloader (the RTX package's
copy) finds `data_static/mmdhl/packages/*.json` in the first map and installs the model into its cache
and library; Remix loads `pbr_<n>`. GMod refuses the archive itself (`Couldn't mount addon file`, red
in the add-on list): expected. Format and install rules: `references/model-hotloader-package.md`.

## Dependencies and deployment rules

- **Subscribed content, no allowlist** (ADR 0027, ADR 0111): kinds `lua-addon` and `root-files` only;
  root files under `rtx-remix/mods/<mod>/` that are Remix data (`.usd .usda .usdc .usdz .dds .png .jpg
  .jpeg .tga .bmp .exr .hdr .mdl .json .txt`) and under `garrysmod/addons/<add-on>/` that gmad's
  whitelist takes (plus `addon.json`). Only an item an account on that computer subscribed to deploys;
  one the game or a server only downloaded (`steamworks.DownloadUGC`) is not a candidate, and a package
  it deployed under an older loader is removed. A player turns content packages off with
  `"allow": {"subscribed_content": false}` in `native-loader\config.json`.
- **Needs the allowlist**, which players cannot edit (only 3829070317 has native code): payload files,
  binary modules, patch sets, module overrides, session variables, module dependencies, root files
  anywhere else. Such a pack is skipped, so packs use only `--addon` and `--mod`.
- **Precedence.** An allowlisted source of the same package id wins; of two subscriptions with one id
  the first found (item order) deploys and the other is "shadowed"; a pack whose folders overlap an
  active package's is skipped. Hence unique `mmdhl_<n>`, `pbr_<n>`, `<n>-rtx`.
- **In Remix,** `pbr_<n>` is an authored mod: it beats the RTX fixes' automatic materials
  (`~gmod_topbr`, ranked last by runtime patch 0020) and loses to mods that sort before it (`ai_pbr`,
  `!advanced_material_editor`) where they replace the same hash.
- **What a player needs:** the loader (`bin\win64\winmm.dll` from its release bundle on
  https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases, not a Workshop item; 0.16.0 is the
  newest, 2026-11-07), the RTX package 3829070317 (runtime, fixes, Model Hotloader with its natives), the
  pack, subscribed; for a map remaster also the map's own item. In starts without RTX the RTX
  package's Model Hotloader is hidden; a subscription to the standalone Model Hotloader (3810025467)
  runs then.
- **Required items** are set by the owner on the item page ("Add/Remove Required Items"); `gmpublish`
  cannot set them, and the loader ignores them. Put them in the description too.
- **`--requires-remix`:** for a map whose Lua only makes sense with Remix, yes (Modern House). For a
  character pack, no (the current recipe, Evernight): with it the model add-on is hidden without RTX,
  and by `workshop.lua` (inferred) a standalone Model Hotloader would then delete and later reinstall
  the model (`references/pitfalls.md` 22).
- **A player's own import of the same model** is taken over by a `workshop` package (R5): installed
  from the pack (differing files only), labelled as the pack's, the pack's settings written over the
  player's, whose files are kept under `workshop/own/<asset>/` and put back if the pack goes.

## Procedure for a character pack

Set the paths once (PowerShell):

```powershell
$repo  = 'H:\BACKUP_20260815\Modding\!NVIDIA-RTX-Remix'
$nlctl = "$repo\out\build\win64-release\loader\cli\nlctl.exe"
$game  = 'H:\SteamLibrary\steamapps\common\GarrysMod'          # the install with the import and the live mod
$K     = '<this skill>\scripts'
$P     = '<mmd-remix-pbr skill>\scripts'                         # $repo\skills\mmd-remix-pbr\scripts, or the installed copy
$py    = "$env:USERPROFILE\.rpai\venv\Scripts\python.exe"       # rpai's Python, for the mmd-remix-pbr scripts
$B     = "$repo\out\packages\<n>"                              # the build folder
```

1. **Scope.** Get the character(s) (PMX path or Model Hotloader asset id), the name(s) the user uses,
   the rpai model keys (`rpai status`; `<slug>_<asset8>`), the default preset, the audience (8 GB
   cards: the 2048 variant, mmd-remix-pbr "Publishing for 8 GB GPUs"). Look for an existing item for
   this pack (the table above, `$B\gmpublish-create.log`, the user); if there is one, follow "Updating
   an item". Check `git -C $repo status --short` and that `$B` is new. Load the mmd-remix-pbr skill.
   Find the layers: `rpai status` names rpai's live mod; on 2026-11-08 the field's `ai_pbr` holds none
   of the four packed imports' keys (Guinaifen's, Robin's, Evernight's and March 7th's): their current layers are in the builds
   (`$B\pbr_<n>`) and deployed as the field's `rtx-remix\mods\pbr_<n>`. `GarrysMod_RTX_c` holds none.
2. **Refresh the live hashes.** In the running game, in a map, the model spawned with every part shown
   that should get PBR: `rpai hashes "<pmx>"` (mmd-remix-pbr's `reveal_hashes.py` shows hidden parts and
   puts them back), then `rpai publish "<pmx>"` if a hash changed. Spawn with `mmdhl.RequestSpawn(id,
   {}, cb)` and remove with `lua_run Entity(idx):Remove()` only what you spawned. Then list what the
   pack will lack:
   `python -I $K\add_hashes.py $game\rtx-remix\mods --check-json $env:USERPROFILE\.rpai\work\<key>\hashes.json`
   reads every mod of the install: `only in <mod>:<layer>` marks a sheet another character covers on
   this machine only; predicted-only parts are listed too (painted shadows the companion leaves out of
   the draw stay predicted and need no PBR). No game running: pack the recorded hashes and say so.
3. **Name and preset.** Read `$game\garrysmod\data\mmd_hotloader\library\<asset>.json` (`name`,
   `bodygroups.default`, `presets`). Ship the user's default preset under a real name (`Default`) and
   the character's plain ASCII name. Model Hotloader never changes either for a player who installed an
   earlier build (`writeIfMissing`), so get them right in the first upload.
4. **The Model Hotloader package**, into `$B\mmdhl_<n>`. Write `$B\description.txt` first (below).
   - Preferred, game running, the models in its library with clean names, private items only (it skips
     the terms dialog):
     `& $py "$P\hotloader_export.py" --game-root $game --asset <id8> [--asset <id8>] --title "<Name> (Model Hotloader + RTX PBR)" --description-file "$B\description.txt" --file-name <n> --tag cartoon --out "$B\mmdhl_<n>"`.
     It takes the library's names and presets as they are and refuses a tagged library name: then
     ask the user to rename the model in Model Hotloader, or use the fallback. The archive stays in
     `$game\garrysmod\data\mmd_hotloader\exports\`.
   - Fallback, offline (any install's cache), names on the command line:
     `python -I $K\mmdhl_pack.py $game\garrysmod\data\mmd_hotloader <id8> "$B\mmdhl_<n>" "<Name> (Model Hotloader + RTX PBR)" "<Name>" "SheepyLord" "$B\description.txt" [--item <id8>=<Name2>] [--default-preset-name Default]`.
     It reproduces Model Hotloader's exporter byte for byte (`scripts/mmdhl_pack.py.md`). Windows only.
5. **The PBR mod**, into `$B\pbr_<n>`, only the DDS the layers reference, every copy SHA-checked:
   - preferred: `& $py "$P\stage_pbr_mod.py" --src $game\rtx-remix\mods\ai_pbr --dest "$B\pbr_<n>" --layer <key> [--layer <key2>] --doc "<Name> RTX PBR, packaged for the Workshop."`
     (`--src ...\ai_pbr_2048` for the 8 GB variant; keep rpai keys out of `--doc`);
   - fallback: `python -I $K\pbr_mod.py $game\rtx-remix\mods\ai_pbr <key> "$B\pbr_<n>" "<Name>" [--layer <key2>]`;
   - for a pack whose layer is no longer in `ai_pbr`: start from the last build's `pbr_<n>` (copy it to
     the new `$B`, then `add_hashes.py` / `set_adaptive_emission.py` on the copy).
   - A hash that changed after staging, with no rpai at hand: `python -I $K\add_hashes.py "$B\pbr_<n>\models\<key>.usda" OLD=NEW`.
6. **Icon** `$B\icon.jpg`: a 512x512 baseline JPEG of the face(s) from a tuned in-game shot (rpai's
   `work\<key>\aabb_*\...\results.json` lists the shots), no adult content. Cropping is fine here; the
   never-crop rule is for test evidence.
   `& $py -I -c "from PIL import Image; im = Image.open(r'<shot>').convert('RGB'); im.crop((<l>, <t>, <r>, <b>)).resize((512, 512), Image.LANCZOS).save(r'$B\icon.jpg', 'JPEG', quality=92, progressive=False)"`
7. **Build** (call the main checkout's script by its absolute path so it checks with the main
   checkout's `nlctl`; it runs with `python -I`):
   ```powershell
   $d = (Get-Content -Raw -Encoding utf8 "$B\description.txt").Trim()
   python -I "$repo\tools\package_content.py" --id <n>-rtx --name "<Name> RTX" --addon "$B\mmdhl_<n>" --mod "$B\pbr_<n>" `
     --title "<Name> (Model Hotloader + RTX PBR)" --type model --tag cartoon --description $d --gma "$B\<n>-rtx.gma" --link
   git -C $repo status --short    # unchanged
   ```
   Add `--force` to rebuild an existing archive. It writes `<n>-rtx.gma` and `<n>-rtx.gma.inventory.txt`.
   `--layout vanilla` writes layout 2, which vanilla GMod mounts ([ADR 0391](../../docs/decisions/0391-two-package-layouts.md));
   only at the user's word, once a loader that reads it is released: a released loader keeps its whole deployment
   when a pack it deployed switches, so a switch also stops that player's RTX package updates until they update.
8. **Validate.** `& $nlctl manifest "$B\<n>-rtx.gma"` (`OK: valid native package`), `& $nlctl verify
   "$B\<n>-rtx.gma"` (`OK: gmad, <files> files`), then
   `python -I $K\check_pack.py $B --hashes-json $env:USERPROFILE\.rpai\work\<key>\hashes.json --deep`:
   no errors; carry its warnings into the report. A tagged, non-ASCII or placeholder display name, a
   tagged title, folder or package id, a description naming a game and a model without a terms-of-use
   record are errors: rename (in Model Hotloader, or `--item <id8>=<Name>`), record the terms, build
   again. A package that is not in Workshop mode is an error too: rebuild it with either route, never
   edit its mode by hand. An update of an item whose published name the user keeps (Guinaifen) passes `--keep-name
   <id8>`, which reports the name as a warning. A mod layer USD cannot parse (braces that do not balance), or a
   material outside `/RootNode/Looks`, is an error too: Remix skips such a layer and every material in it, so fix
   the script that wrote the layer, never the layer by hand. With the RTX Remix Toolkit installed, USD itself also
   opens every layer.
   - **Check it in the game before the upload,** on the PoC, never the user's install:
     `python -I $repo\tools\poc_session.py --evidence $B\poc install --allow-workshop 3829070317 --allow-local "$B\<n>-rtx.gma" --replace-config`,
     then `python -I $repo\tools\poc_session.py --evidence $B\poc run --name 01-pack --addons --map gm_construct --settle 40 --screenshots 1`:
     the console shows Model Hotloader installing the models, the library lists them under the pack's
     title, and one spawned shows its PBR. Put the PoC's `config.json` back from the copy the install
     step kept (its record's `config_backup`). A local archive is allowlisted, so no subscription is
     needed here.
9. **Upload** (Steam running, signed in to the user's account; from a game root holding
   `steam_appid.txt`: the PoC, as the repository's `tools\workshop.json` names its `gmpublish.exe`):
   ```powershell
   $root = 'H:\SteamLibrary\steamapps\common\GarrysMod_PoC'
   Push-Location $root
   & "$root\bin\win64\gmpublish.exe" create -addon "$B\<n>-rtx.gma" -icon "$B\icon.jpg" *> "$B\gmpublish-create.log"
   "exit $LASTEXITCODE"
   Pop-Location
   Get-Content "$B\gmpublish-create.log" | Select-String 'Success|item ID|hidden|rror|fail'
   ```
   Expect `Success! Your new item ID is <id>!` and `currently marked as hidden`. The log is the record of
   the id: keep it in `$B`. Its first lines carry the account's Steam ID; do not quote them. Robin's
   452 MB took 23 s and Guinaifen's 696 MB 28 s; give the call a 10-minute timeout.
10. **After the upload.**
    - Steam's public lookup cannot see a hidden item (`result 9`):
      `(Invoke-RestMethod -Method Post -Uri 'https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/' -Body @{itemcount=1; 'publishedfileids[0]'='<id>'}).response.publishedfiledetails | Select-Object result, title`.
    - Once the user subscribed: the download's SHA-256 equals the build's (`Get-FileHash`), Steam's
      `appworkshop_4000.acf` lists the item with a `subscribedby`, and `& $nlctl plan $game` prints
      `ACTIVE  workshop <id> (subscribed, content only) -> <n>-rtx <version>`. An item Steam has but no
      account subscribed to is not listed at all.
    - After the next start of the game: `$game\native-loader\logs\loader.log` deployed it, both folders
      exist, the model is in Model Hotloader's library, and with it spawned `rpai hashes` plus
      `add_hashes.py $game\rtx-remix\mods\pbr_<n> --check-json ...` shows the hashes covered. On the
      author's machine `ai_pbr` wins hashes it shares with the pack (`references/pitfalls.md` 6).
11. **Tell the user** (plain words, numbers): the item link
    (`https://steamcommunity.com/sharedfiles/filedetails/?id=<id>`) and that it is hidden; package id,
    version, size; models with their display names and default preset; layers, materials, DDS count and
    size; the checks run and their results; what is not verified (the in-game install and PBR until a
    restart; predicted-only parts; sheets only another character's layer covers); what only they can do
    on the item page (paste the description, add 3829070317 as a Required item, rename the title, decide
    on public); that players must subscribe and restart; why it must stay hidden (R18, terms); that the
    repository is unchanged and where the build is.

## The description

Plain text, no straight double quotes (PowerShell 5.1 drops them on the way to `package_content.py`),
at most 8000 bytes, no game named. `package_content.py --description` puts it in the archive; the
Workshop page's description is pasted by the user. Template:

```
<Name>, imported with Model Hotloader, with RTX Remix PBR materials made for <her/him/them> (rpai:
upscaled albedo, normal, roughness and metallic maps; <style notes>). Spawns with the 'Default'
bodygroup preset.

Required items:
- RTX Remix for GMod, Workshop item 3829070317: the Remix runtime, the RTX fixes and Model Hotloader.
- The GMod native loader: bin\win64\winmm.dll from its release bundle on
  https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases (not a Workshop item).

Subscribe to this item: the loader deploys content packages only from subscribed items. At the next
start it deploys the Model Hotloader package add-on garrysmod\addons\mmdhl_<n> and the Remix mod
rtx-remix\mods\pbr_<n>; Model Hotloader then installs the model into its library. GMod cannot mount the
item itself: its console line Couldn't mount addon file and the red entry in the add-on list are
expected. Private test item.
```

## Updating an item

1. Find the id (the table above, `$B\gmpublish-create.log`, the user) and the last build in
   `out\packages\<n>`.
2. Rebuild what changed (steps 2-7 into a fresh folder, or a copy of the last build's parts:
   `mmdhl_pack.py --replace`, a fresh stage folder, `package_content.py --force`), then step 8
   (Guinaifen: `--keep-name 1c2ed2fc`). Keep the item's package id, folder names and display names
   unless the user asks for new ones, except a name the naming rule refuses: ask the user before
   renaming (Robin's rename to `robin-rtx` was the user's request; the user kept `Guinaifen (桂乃芬)`).
3. `& "$root\bin\win64\gmpublish.exe" update -id <id> -addon "$B\<n>-rtx.gma" [-icon "$B\icon.jpg"] -changes "<version>: <what changed>" *> "$B\gmpublish-update.log"`
   from `$root` as in step 9; expect `Success!`.
4. Keep each character's model key or its unique source filename across builds. For repeated filenames
   such as `Weapon.pmx`, give each character a permanent key with `mmdhl_pack.py --model-key <asset>=<key>`.
   Keep the deployed add-on folder name. Subscribers can stay subscribed. The first start after Steam
   downloads the archive deploys it. If Steam downloads it during play, restart once and enter a map.
   The Model Hotloader installs the revised character under its existing library choice. A character
   already in memory can show its earlier mesh until that restart.
   To trace delivery, check the item's manifest and update time in `appworkshop_4000.acf`, the active
   build in `nlctl plan <game root>` and `native-loader/logs/loader.log`, then the asset, hashes and
   replacement ID in `garrysmod/data/mmd_hotloader/workshop/state.json`. Edit the Workshop page itself
   when a title, description or visibility change is intended.

## A remastered map

The same route with a Lua add-on (`--addon <folder>`, its own folder name), the Remix mod
(`--mod <folder>`), `--requires-remix` when the Lua only makes sense with Remix, and the map's own
type and tags; the pack is named after the map only (`modern-house-rtx`, `Modern House RTX`), with no
author or version tag. Modern House RTX (ADR 0023, item 3829275998, 3.3 GB):

```powershell
python -I "$repo\tools\package_content.py" --id modern-house-rtx --name "Modern House RTX" --requires-remix `
  --addon <modern_house_rtx add-on> --mod <modern_house_rtx mod> --title "Modern House RTX (native loader package)" `
  --type effects --tag scenic --tag realism --gma "$repo\out\packages\modern-house-rtx.gma" --link
```

Never ship the map or its files (the Workshop bans re-uploads): it is a Required item (Modern House:
3495468649). Textures derived from another author's map keep the item hidden until the user decides.

lestnicha3 RTX went up this way at the user's request ("Pack and upload the enhancement to the
workshop", 2026-11-16 UTC) as the hidden item **3840675944**: package `lestnicha3-rtx`
`0.0.0-dev.202611090538+e93c7cb0`, the add-on `lestnicha3_rtx` and the mod `lestnicha3_rtx` (14 materials,
51 DDS), 648,811,424 bytes, SHA-256 `ae2c235b...`, `check_pack.py` 0 errors and 0 warnings. Its fork worktree
had been removed by then: the field's deployed copy, checked file by file against the fork branch
`claude/lestnicha3-rtx` (`E:\Modding_Backup\garrys-mod-rtx-remixed`), was the source of the build folder
(this worktree's `out\packages\lestnicha3-rtx`, with the icon, the description and `gmpublish-create.log`).
On the PoC the loader deployed it beside the published RTX package and the add-on started on the map
(pitfall 36 for the first run). `gmpublish create` from the PoC root; Steam's public lookup answers
`result 9`. The page description, the Required items (3756151906 and 3829070317) and visibility are the
user's.
Keep packs under about 4 GB (the Workshop's guideline). `check_pack.py --addon <folder> --mod <folder>
--gma <file>` checks a plain Lua add-on without the Hotloader rules.
A remaster's ten Workshop screenshots (remix-map-pbr, "Workshop screenshots"; the user's rule of
2026-11-21) lie beside its package in `out\packages\<map>-rtx\workshop_screenshots\`, numbered, 1920x1080
and under 1 MB. The user adds them on the item's page; `gmpublish` takes only the 512x512 icon.

### A remaster larger than one item

The user allows a set number of items per remaster; each holds about 4 GB. `scripts/fit_map_mod.py`
splits the remaster's mod by map and fits each part under 3.85 GB (room for the add-on and the
archive's index), without re-encoding: a cut texture is the remaster's own lower mip, constant maps
keep a 16 px tail, identical files are stored once. It cuts in a fixed order of what shows least
(roughness, metal and height maps to half their albedo; models to twice their source; the largest world
textures that cover least of the map to 2048; then normals; `fit_map_mod.py.md`), each tier on the
least important textures first and only as far as the part needs.

- **Split by map, first part complete for its map.** The first part takes everything its map draws
  (shared textures included) and carries the Lua add-on for every map; a later part holds only what
  its own map alone uses and names the first as a Required item. Players of the first map need one
  item; players of the second need both. One item per map, each standalone, would store the shared
  textures twice and cut far deeper (Backrooms: gm_br_pitfalls alone used 12.3 of the 14.25 GB).
- **Name the parts' mods `<remaster>_<map>`** (`gm_br_rtx_complex`, `gm_br_rtx_pitfalls`), never the
  remaster's own mod name: since loader 0.6.0 a package takes over someone else's files at its paths
  (ADR 0035), so a part named `gm_br_rtx` would replace the author's own full-size build (hand-placed
  in the field) with the cut one. Named apart, both sort after `gm_br_rtx` and the full build keeps
  priority on the author's machine; the add-on, byte-identical, is merely adopted.
- **Check what it cost in the game:** an A/B on the PoC with the full mod linked into
  `rtx-remix\mods` (and the add-on into `garrysmod\addons`) against the parts deployed by the loader,
  the same cameras (the pipeline's `cameras_<map>.json`), each view wide and zoomed 3x, each shot twice
  for a noise floor (`poc_session.py run --mount-workshop <map item> --change-map <map> --lua <tour>
  --lua-shots <s>`, under the shared PoC lock).

```powershell
$W = '<the remaster''s fork worktree>'; $O = '<repo>\out\packages\gm-br-rtx'
python -I scripts\fit_map_mod.py --mod "$W\garrysmod\rtx-remix\mods\gm_br_rtx" `
  --textures-json "$W\source\gm_br_rtx\work\textures.json" --inventory-json "$W\source\gm_br_rtx\work\inventory.json" `
  --part "$O\complex\gm_br_rtx_complex=gm_br_complex" --part "$O\pitfalls\gm_br_rtx_pitfalls=gm_br_pitfalls" `
  --mod-name "gm_br_rtx_pitfalls=The Backrooms - Complex RTX: gm_br_pitfalls" --report "$O\fit-report.json" --dry-run
# then without --dry-run, and one package per part (the first with the add-on):
python -I "$repo\tools\package_content.py" --id gm-br-complex-rtx --name "Backrooms Complex RTX" --requires-remix `
  --addon "$W\garrysmod\garrysmod\addons\gm_br_rtx" --mod "$O\complex\gm_br_rtx_complex" `
  --title "Backrooms Complex RTX (native loader package)" --type effects --tag scenic --tag realism `
  --description $d --gma "$O\complex\gm-br-complex-rtx.gma" --link
```

The Backrooms remaster (The Backrooms - Complex, 2821179466; 14.25 GB) went out this way on
2026-11-09 as two hidden items (the user allowed two; `gmpublish create` from the field root while
another session held the PoC, the field's `gmpublish.exe` being byte-identical). Their build folder,
with the archives, icons, descriptions (`description-page.txt` names the other item), the fit report
and the A/B evidence, was the worktree `pbr-enhancement-workshop-upload-73b6af`'s
`out\packages\gm-br-rtx`; `fit_map_mod.py` and `package_content.py` rebuild it in a minute.

| Item | Package id | Holds | Archive |
|---|---|---|---|
| 3836505482 | `gm-br-complex-rtx` | add-on `gm_br_rtx` (both maps' lights and settings) and mod `gm_br_rtx_complex`: the 540 materials gm_br_complex draws, shared ones included | 3,845,663,403 bytes, SHA-256 `0780490f...` |
| 3836505733 | `gm-br-pitfalls-rtx` | mod `gm_br_rtx_pitfalls`: the 587 materials only gm_br_pitfalls draws; requires the first | 3,842,173,711 bytes, SHA-256 `720c2ac5...` |

On the PoC, the full mod against the two packages at 16 cameras (32 views, each shot twice): the
median difference was 0.94 of 255 in wide views and 0.81 zoomed 3x, where the full mod in a second
game session differed from the first by 0.78 and 0.68 (and one session from itself by 0.60 and 0.58).
The packages kept a median 99.3% of the full mod's fine detail (mean luminance gradient; between the
two full-mod sessions 100.2%); half the views were within the session-to-session noise, and the
cistern's pipe and water (92.6%), the grey rooms and the conference room in wide view (94.5%) and
nullzone4 (96.4%) lost the most.

### A pack with more than about 6,000 files

A content package's manifest lists every file, and released loaders read at most 1 MiB of it: about 6,600 files with
a map's usual names, 8,000 with the shortest. A Remix mod with more textures keeps them in `.usdz` archives at its
top folder ([ADR 0340](../../docs/decisions/0340-textures-in-usdz-archives.md)). The RTX package's runtime reads them
from patch 0138 on: upload such a pack only after the RTX package that carries it is published.

```powershell
python scripts\texture_archives.py pack <staged mod> --out <stage>\<mod name> --link
python scripts\texture_archives.py verify <stage>\<mod name> --against <staged mod>
python <repo>\tools\package_content.py <the usual arguments> --mod <stage>\<mod name> --gma <gma> --link
python scripts\check_pack.py --mod <stage>\<mod name> --gma <gma>
```

Archives hold at most 1 GiB each (`--max-bytes`). The layers keep their references (`./textures/wall.dds`), and a
loose file of the same name wins over an archived one. `check_pack.py` counts an archived texture as present and
reports archived textures no layer references. Site 19 (2026-12-05): 11,985 textures in five archives, a manifest of
3,276 bytes instead of 1.9 MB.

### An Astra companion

In September 2026 two of the user's maps got RTX companions in the Astra format: Cathedral of Mercury
RTX (3797839157, for the map 3797706957) and the Korolevskiy Theater's PBR resources (3803057911, for
3798883815). Both items are **public** with subscribers. They were made for the old RTXLauncher route:
the Astra startup loader (a `d3d9.dll` proxy and `astra_rtx_prepare_assets.exe` in
`bin\win64\astra-startup\`, which the native loader's legacy migration removes) unpacked their Remix
mod from `data_static/astra/<map>/rtx/` (`startup.json`, `mod.usda.dat`, `<sha256>.dds.dat`), and a
large client runtime published it through `AstraRTXBridge`. Under the native loader neither exists, so
the old Lua waits for the bridge and nothing loads. Recognise one by
`data_static/astra/<map>/rtx/startup.json` in the archive.

`scripts/astra_companion.py` converts one into a content pack's two halves, from the Workshop's own
copy of the item (`workshop\content\4000\<id>\*.gma`); the map's profile in
`scripts/astra_companion/<map>.json` holds what the old Lua did by hand (tone curve, haze, tints,
categories, the base map's hooks to switch off), with notes on where each came from.

```powershell
$K = "$repo\skills\workshop-content-pack\scripts"; $B = '<worktree>\out\packages\gm-cathedral-of-mercury-rtx'
python -I "$K\astra_companion.py" --gma 'H:\SteamLibrary\steamapps\workshop\content\4000\3797839157\gm_cathedral_of_mercury_rtx.gma' `
  --profile "$K\astra_companion\gm_cathedral_of_mercury.json" --out "$B\build" --bc4
$d = (Get-Content -Raw -Encoding utf8 "$B\description.txt").Trim()
python -I "$repo\tools\package_content.py" --id gm-cathedral-of-mercury-rtx --name "Cathedral of Mercury RTX" --requires-remix `
  --addon "$B\build\addon\gm_cathedral_of_mercury_rtx" --mod "$B\build\mod\gm_cathedral_of_mercury_rtx" `
  --title "Cathedral of Mercury RTX (native loader package)" --type effects --tag scenic --tag realism `
  --description $d --gma "$B\gm-cathedral-of-mercury-rtx.gma" --link
python -I "$K\check_pack.py" $B --addon "$B\build\addon\gm_cathedral_of_mercury_rtx" --mod "$B\build\mod\gm_cathedral_of_mercury_rtx" --gma "$B\gm-cathedral-of-mercury-rtx.gma"
```

- **The mod** is the companion's as it was published (every payload SHA-checked); `--bc4` re-encodes
  BC7 roughness, metallic and height maps as BC4 (Remix reads one channel; half the size and memory),
  keeping BC7 for any map whose BC4 loses more than 36 dB PSNR on some mip. The PNG fallback atlases
  stay out.
- **The add-on** (`<map>_rtx`, folder and mod named after the map, package id `<map with hyphens>-rtx`)
  runs `astra_companion/runtime.lua` on its map only, in RTX sessions: the scene's Remix API lights,
  map-scoped Remix options put back on leaving, the map's own sky and haze against the companion's
  physical sky and weather (yielding the sun to a player who chose their own sky), Light2RTX kept from
  adding a second sun, the vanilla bake's tint off the replaced materials, hash categories, the base
  map's raster stand-ins off. Nothing per frame but the shell's one draw. `<prefix>_status` prints it
  all and the mod's coverage (`mercury_rtx_status`, `theater_rtx_status`).
- **A map pack's own sky without Lua** (the native loader's ADR 0249, `docs/MAP_SKY.md`): a pack whose
  sky is a picture (the map's own skybox, its faces replaced in the mod, or another skybox it ships)
  adds `data_static/nativeloader/sky/<map>/<id>.json` (`{"version": 1, "sky": "map", "title": ...}` or
  `"sky": "skybox", "skyname": ...`). The companion shows it above the RTX sky by default, its chat line
  at the map's start names the pack, and the player can choose the RTX sky for that map.
- **Close the map's gaps with a `shell`.** An Astra map is a mesh in a BSP that is only a skybox box
  128 units around it, and the mesh is closed only where the Blender cameras looked. In a gap (noclip
  under the stage) Remix shows the skybox as a lit sky: a flat lavender sheet in the theater, its
  "ground has no mesh". Find the mesh's bounds from its collision (`data_static/astra/<map>/collision/`,
  the same triangles, `index.json` chunk origins plus 36-byte triangles), put the profile's `shell` box
  halfway to the skybox and pick its colour in the game: a sky's own colour comes out bright there
  (lit like everything else), a dark neutral (20 20 22) reads as ground.
- **The archive gone?** A Workshop update replaces Steam's copy of the companion with the pack, so an
  add-on change after the upload runs `--gma <the folder it was extracted to> --mod-from <the earlier
  build>`: the add-on from the manifests, the mod copied (the theater's shell, 2026-11-09).
- **Check it on the PoC** as a local archive (`allow.local` in the PoC's `config.json`, backed up and
  put back after), with the base map from its Workshop item:
  `poc_session.py run --addons --mount-workshop <map item> --change-map <map> --lua <tour>`. The status
  must show every light, no refused option and every material "hashed as the mod expects".
- **The base maps stay the user's**: never repack or re-upload them. Their descriptions still point
  RTX players at the old route; suggest an update to the user, never edit an item page yourself.
- **Updating the public items** goes to `gmpublish update -id`, only with the user's go-ahead
  (AGENTS.md rule 5): the update turns a mountable add-on into a native-loader package, so players
  without the loader see `Couldn't mount addon file`. The page's description (the build's
  `description.txt`) and Required items (the map, 3829070317) are the user's to paste and add.

Converted on 2026-11-09 (the builds in the worktree `addon-migration-optimization-44b7dd`'s
`out\packages\gm-cathedral-of-mercury-rtx` and `out\packages\gm-korolevskiy-theater-rtx`):

| Item | Package id | Archive | Was | Uploaded |
|---|---|---|---|---|
| 3797839157 | `gm-cathedral-of-mercury-rtx` | 2.21 GB: 176 materials (1056 hash aliases), 680 DDS, 33 lights, 21 options | 3.38 GB, 1.17 GB of it PNG fallbacks | `0.0.0-dev.202611090454+2b73d976`, 2,207,392,338 bytes, SHA-256 `3f3b29c4...`, 2026-11-09 05:14 UTC (`gmpublish update`, 17 s) |
| 3803057911 | `gm-korolevskiy-theater-rtx` | 1.10 GB: 144 materials (1068 aliases), 513 DDS (189 BC4, 236 MiB less), 26 lights, 22 options | 1.75 GB, 0.40 GB of it PNG fallbacks | `0.0.0-dev.202611090457+a377ad1c`, 1,101,297,938 bytes, SHA-256 `0d25c95c...`, 2026-11-09 05:14 UTC (22 s); with the shell (`--mod-from`): `0.0.0-dev.202611091044+494cf32b`, 1,101,303,302 bytes, SHA-256 `5afae4ad...`, 10:48 UTC |

Both items stayed public; the update set their tags from the archives (Effects, Scenic, Realism). The page
descriptions (each build's `description.txt`) and the Required items (the map, 3829070317) are the
owner's to set.

On the PoC (2026-11-09) both deployed, every light and option applied, and every material uploaded
with a hash the mod replaces (176/176, 144/144). Two sky pitfalls found there, both handled in the
runtime: the companion writes its own `nativeloader_sky_hour`/`_direction` while following the map, and a
callback added before the companion creates its convars sees their saved values arrive as changes, so the
runtime watches the sky settings only from `InitPostEntity` and leaves those two out. The old Cathedral
runtime, driven to its published state in LuaJIT with mocks, cost 0.6 ms of Lua and 750 KB of garbage
per frame (two `Think` hooks deep-copying its whole status); the Theater's 5 us. The new runtime has no
per-frame hook.

### A classic install's map mod

A map the user finished for the old RTXLauncher install has its look as loose folders in that install's
`rtx-remix\mods` (the backup `E:\RTX_c_backup\GarrysMod_RTX_c`; never write there or in `GarrysMod_RTX_c`):
often a main mod plus fix mods, no Lua. Porting it is packing what exists, not remastering: the textures
stay as they are, and the pack must show on each hash exactly what the classic install showed. Copies of
such folders may also sit hand-placed in the field (`rtx-remix\mods\Poolday`); they are the user's files.

1. **Find every folder of the map**, not only the one named after it: fix mods replace hashes of the
   same map (`Poolday_mirror_fix`, `gmodrtx_poolday_fix`). Read their layers' comments, and compare the
   field's copies with the backup's (`git diff --no-index --stat` or SHA-256: on 2026-11-12 they were
   identical). Map item, BSP name and title: the map's `.gma` (`tools\gmapack\gmapack.py list -f`; an old
   item is an LZMA `_legacy.bin`: 5 property bytes, an 8-byte size, a stream without an end marker;
   `lzma.LZMADecompressor(format=lzma.FORMAT_ALONE).decompress` gives the `.gma`).
2. **Port** with `scripts/port_classic_mods.py` into `<B>\<map>_rtx` (`--dry-run` first). It ranks the
   folders as the runtime did (by name, byte order), copies each unchanged under its old name, and writes a
   `mod.usda` with them as sub-layers, strongest first. It refuses when a merge would change a hash: the
   runtime takes each hash whole from the first folder that replaces it, while one folder's sub-layers
   compose attribute by attribute (`port_classic_mods.py.md`). `--blank-missing` sets references to files
   the mod never had to `@@` (no texture, as before, minus Remix's `err:` lines); `--drop-unreferenced`
   leaves out files no layer reaches. One folder is a plain copy under the new name.
3. **Name it after the map** (`pool_day_rtx`, `safehouse_rtx`; package `pool-day-rtx`, `Pool Day RTX`):
   the map's own name, no game in it (the Safehouse map's title is `Safehouse (CSGO)`). Before choosing,
   collect every `mat_`/`mesh_`/`light_` hash of the pack and of each folder in the field's
   `rtx-remix\mods`: where another mod replaces the same hash, the earlier name wins it on that machine.
   Safehouse shares 8 stock prop textures (tree bark, a door, dish soap, wood furniture, a patio chair, a
   bed, a kitchen sink, a riverbed rock) with `gm_br_rtx`, `gm_brmovie_complete_rtx` and
   `modern_house_rtx`. The classic `SafeHouse` (upper case) would have taken them from those remasters,
   on their maps too; `safehouse_rtx` sorts after all three and only adds. Say in the report which hashes the pack loses on
   the user's machine.
4. **Global hashes.** A port has no Lua to scope its replacements to its map: a texture shared with other
   maps changes there too. Name them in the description. A classic fix may also target what the RTX
   package now draws another way: Pool Day's water layer replaces the RTX fixes' old water stand-in, which
   is not drawn while RTX Water handles the water (the live hash probe never saw it); keep it, and say so.
5. **Build and check** as for any remastered map: `package_content.py --mod <B>\<map>_rtx` (no `--addon`,
   no `--requires-remix`), `check_pack.py <B>`, which reads nested and binary (`.usd` crate) layers.
6. **Check it in the field** (the user's request for these ports) with the hand-placed copies moved out of
   `rtx-remix\mods` (else they win every hash and the test proves nothing), the archive in `allow.local` of
   the field's `native-loader\config.json` (backed up first), `-noworkshop` and the map mounted from the
   user's subscription (`poc_session.py --root <field> --allow-steam-managed run --addons --no-window
   --mount-workshop <map item> --change-map <map>`), each view with the pack and with Remix's replacements
   switched off, and the map's live hashes against the pack's (`RemixMaterial.GetCachedMaterials`,
   `GetAllTextureHashes`). Mesh and light hashes have no Lua view: look at the replaced props and lamps.
   Wait about 20 s at the first view after the map load (Remix streams textures in; Valley View Mall's first
   view was blurry after 5 s), and blame the pack only for what the replacements-off shot does not show
   (gm_backrooms' main hall draws without walls or ceiling in RTX sessions either way).
   **Hold `out\r10\poc.lock` while the field game runs:** the VR labs quit any field game before their
   PoC runs and take that lock first (2026-11-12, a first Pool Day run ended this way, exit 1, no dump).
   Put the config and the hand-placed folders back afterwards, then `nlctl apply <field>` (after
   `--dry-run`: only the packs' files are removed) takes the packs out without a game start.

Ported on 2026-11-12 (builds, with each `gmpublish-create.log`, in the worktree
`gmod-pbr-maps-packaging-b6de9c`'s `out\packages`) and uploaded the same day as hidden items at the user's
request: Pool Day RTX **3838671223**, Safehouse RTX **3838671355** (`gmpublish create` from the PoC root,
44 s for Safehouse's 2.8 GB; Steam's public lookup answers `result 9` for both). The page descriptions
(each build's `description.txt`), the Required items (the map and 3829070317) and visibility are the
user's to set.

| Package | Map | From | Archive |
|---|---|---|---|
| `pool-day-rtx` | New Pool Day 2 (`gm_new_pool_day2`, 3096281917) | `Poolday` (20 materials, 4 lights), `Poolday_mirror_fix`, `gmodrtx_poolday_fix`; 39 dangling references blanked, 5 dead files left out | 347,191,685 bytes, SHA-256 `91ca1d25...`; since 2026-11-14 the tuned 347,191,703 bytes, `a068526b...` (below) |
| `safehouse-rtx` | Safehouse (`gm_csgosafehouse`, 944959992) | `SafeHouse`: 60 materials, 23 mesh and 31 light overrides, 13 Poly Haven models (binary `.usd`), ambientCG textures (both CC0) | 2,818,224,776 bytes, SHA-256 `0de8223b...` |

In the field (2026-11-12, loader 0.16.0, the RTX package of that day): Pool Day drew 19 of its 22 texture
hashes (the water stand-in and two plain textures not), Safehouse 59 of 60, and its Poly Haven models and lamp
lights appeared, so a classic mod's texture and mesh hashes still match the current runtime. Every view changed
against Remix's replacements off; no surface went black or missing. The mods' own looks stay as authored:
Pool Day's loungers are solid plaid slabs (its plaid albedo is opaque where the stock texture is see-through),
Safehouse's table lamps are a marble bust. Evidence: the worktree's `out\pbr-maps\field`.

### Another author's map mod (ModDB)

The same route for a Remix map mod someone else made (ModDB's "RTX Remix" mods for GMod), once the user
has the author's permission to release it on the Workshop (theirs to get; record it in the description).
Six things differ from the user's own classic mods.

1. **Get the files and match each folder to its map.** The user's old downloads may sit in
   `E:\RTX_remix_mods\*` and `E:\RTX_c_backup\GarrysMod_RTX_c\rtx-remix\mods` under folder names that say
   little (`Cabin` is the Old Russian Sauna, `Medieval Dust2` is de_gold_dust). ModDB refuses scripts (403 for
   pages and mirrors); read pages in a browser, and download through one with the user's go-ahead (name, size
   and MD5 from the file page; the built-in browser saves to `%USERPROFILE%\Downloads`, and each "Your
   download is starting" page it opens starts its own copy: open each start page once, then check the MD5
   and remove only the duplicates you caused). Prefer the released archive over an old copy. Match folders to
   maps by texture hashes: `rekey_mod_hashes.py --dry-run --source <map item>` per candidate (its counts say
   how many materials the map's textures explain), and a map pack's page lists its maps in the author's
   comment. Find the map item by its BSP in the installed archives: a map can move (Valley View Mall's
   3417387329 answers `result 9`; the map lives on as 3624445216) and one item can hold two maps (The
   Backrooms, de_gold_dust and de_gold_dust2): one pack per item.
2. **Check the hash function.** The dry run's line `materials N: R re-keyed XXH3 -> XXH64, A already
   XXH64, U not explained` tells it. A mod with R re-keyed was made with Remix's default XXH3 hash and
   applies to nothing under the RTX package (classic XXH64) until it is re-keyed: run it without
   `--dry-run` on the ported copy, with the map item and the VPKs of GMod and of each mounted game it may
   reuse (`garrysmod\garrysmod_dir.vpk`, `sourceengine\*_dir.vpk`, Half-Life 2's and Counter-Strike:
   Source's `*_dir.vpk`). Valley View Mall, Funkis and Country Estate (skurtyyskirts, 2025) were XXH3;
   BigCity's "Gmod Hashes Update" and HamzaPOPO's Map Pack RTX were XXH64.
3. **Fit it with `fit_mod.py`**, not fit_map_mod.py (that one needs this project's pipeline): over 3.85 GB
   it leaves out top mips, aux maps first, the biggest upscales of small game textures before others.
4. **Check its displacement depths** (`displace_in` with a height map): a mod with one depth everywhere
   (HamzaPOPO's 0.05, up to 0.145, on props and decals too) draws floors as stacked blocks and tears props
   along their UV seams. `tune_displacement.py` sets models and decals to 0 and caps world materials at
   0.008 (the remasters' range); the user pointed at Abandoned Mall's ground on 2026-11-13. Look at the
   ground at a grazing angle in the field shots of every map, not only at whether the textures changed.
5. **Check its roughness.** A mod made with PBRFusion ships PBRify's raw roughness, which follows the albedo's
   brightness and sits near 0.5 on brick, concrete and plaster. The path tracer draws that as a plastic
   sheen: the user rejected BigCity RTX for it on 2026-11-14 (pitfall 34). If the mean roughness of the
   mod's masonry maps is below about 0.7, run `retune_roughness.py --restore-grain`. It remaps each
   material's roughness into its class's range and makes facades' window panes glossy. It also puts back
   the game textures' grain where the upscale smoothed it: BigCity's cobbles had kept half of it, and
   smooth stone reads as plastic too. Compare a sunlit facade and the ground near the camera with Remix's
   replacements off in the field shots, and measure the ground's local contrast.
6. **Check its relief and what the fit cuts.** Measure the normals at the top mip, since any 256 px mip looks
   flat. PBRify's 1x models run on 4x upscales give nearly flat relief (pitfall 35: Valley View Mall's
   drywall 0.009, its floor tile 0.027 mean slope). `fit_mod.py` then cuts the most visible textures too,
   because it orders by size, not by what shows. For such a mod, or when the user wants it to look better,
   leave out steps 3 and 5 and run `repbr_map_mod.py` on the full-size re-keyed port:
   - Write a rules file for the map's style (`rules/<map>.json`,
     [rules/README.md](rules/README.md)).
   - Read `--plan-only`.
   - Look at `--preview` for the most important materials: the author's normal and the new one, both lit by
     a grazing light.
   - Then build.

   It sizes every texture by where it shows (`map_usage.py`), so the main floors and walls keep 4096 within
   3.85 GB, and rebuilds a surface the author gave the wrong scan from the game texture.
   - Run it with rpai's Python, before the field check rather than beside it: the AI step and the game share
     the GPU.
   - Check that the layers stay byte-identical to the author's outside the `mat_` blocks.
   - Field tours wait 15 s per view (`NL_TOUR_WAIT`): at 7 s a 4096 texture can still be streaming in and
     look blurry.
   - In the field, check the floors at a grazing angle, a near wall, the trees and every map region,
     against the build before and Remix's replacements off.

Then `port_classic_mods.py --blank-missing --drop-unreferenced` (HamzaPOPO's pack names roughness and
`metallness` maps for nearly every material and ships none: Remix drew the material's constants, and an
empty `@@` gives the same result, the runtime returning no texture for both,
`UsdMod::Impl::getTexture`), `package_content.py`, `check_pack.py`, and the field check under the PoC
lock. The description credits the map's author, the mod's author and its ModDB page, says the author gave
permission, and says when the textures were fitted or re-keyed.

Built on 2026-11-13 (the worktree `gmod-pbr-maps-packaging-b6de9c`'s `out\packages\<id>`, each with its
description, port, re-key and fit reports; `out\pbr-maps\build_round2.py` rebuilds them; nothing uploaded).
The HamzaPOPO archives below are the ones after `tune_displacement.py`; Pool Day RTX was tuned the same way
(347,191,703 bytes, `a068526b...`) and, at the user's request, went to its hidden item 3838671223 on
2026-11-14 (`gmpublish update` from the PoC root, 11 s: Steam uploaded only the changed chunks; the build
folder keeps the first upload as `pool-day-rtx.uploaded-3838671223.gma`):

| Package | Map item | Mod (author) | Hash | Archive |
|---|---|---|---|---|
| `valley-view-mall-rtx` | 3624445216 gm_vvmall | ValleyViewMallRTX (skurtyyskirts) | re-keyed 418/420 | made again by class 2026-11-15 (step 6, `rules/vvmall.json`): 3,849,358,511 bytes, `298bf1ee...`, hidden item **3840655317**; the round-2 fit (3,848,099,905, `86cedf98...`) kept as `valley-view-mall-rtx.round2.gma` |
| `funkis-rtx` | 3380651069 gm_funkis | FunkisRTX (skurtyyskirts) | re-keyed 440/448 | made again by class 2026-11-15 (`rules/funkis.json`): 3,849,371,569, `0c6d15f0...`, hidden item **3840655643**; round 2 3,849,898,264, `157c65eb...` |
| `country-estate-rtx` | 3394600058 rp_countryestatev1 | CountryEstateV1RTX (skurtyyskirts) | re-keyed 402/413 | made again by class 2026-11-15 (`rules/estate.json`): 3,849,341,493, `8fe2116a...`, hidden item **3840656009**; round 2 3,848,492,875, `54030f28...` |
| `bigcity-rtx` | 105982362 gm_bigcity | BigCityRTX (skurtyyskirts) | XXH64 | 3,848,266,155, from 3.99 GB, `97dfbbae...`; the user uploaded it as item 3839835474, then rejected its plastic look. Since 2026-11-14 the item holds the `retune_roughness.py --restore-grain` build: 3,848,266,837 bytes, `a39206e5...` (pitfall 34). The update before it, `38aad5cd...`, had blotchy gloss on `building_template006b`'s panels |
| `jupiter-underground-rtx` | 2381557019 | Jupiter (HamzaPOPO) | XXH64 | 3,037,424,854, `8513b8da...` |
| `abandoned-mall-rtx` | 2878375438 | Abandoned | XXH64 | 1,605,512,947, `5e2768f6...` |
| `alley-triste-rtx` | 3289201411 | Alley | XXH64 | 1,365,745,403, `7c99fe9f...` |
| `gold-dust-rtx` | 214281320 de_gold_dust, de_gold_dust2 | Medieval Dust2 | XXH64 | 1,322,761,718, `37b091a3...` |
| `old-russian-sauna-rtx` | 2847541813 gm_banya | Cabin | XXH64 | 804,494,155, `665dd25a...` |
| `backrooms-rtx` | 2732733089 gm_backrooms, gm_backrooms_classic | Backroom | XXH64 | 335,002,917, `b757a24e...` |
| `dark-forest-rtx` | 3284067939 | dark forest | XXH64 | 191,609,744, `ec63228c...` |

On 2026-11-15, at the user's request ("Upload hidden"), the three packs made again by class went up as
hidden items from the PoC root (`gmpublish create`, 51-56 s each for 3.85 GB; each build folder keeps its
`gmpublish-create.log` and `icon.jpg`, an in-game shot of the new build): Valley View Mall RTX 3840655317,
Funkis RTX 3840655643, Country Estate RTX 3840656009. The page descriptions (each build's
`description.txt`), the Required items (the map and 3829070317) and visibility are the user's.

## Scripts

| Script | Route | Does |
|---|---|---|
| `scripts/mmdhl_pack.py` | fallback for `hotloader_export.py` | the Model Hotloader package add-on folder, offline, from a cache; names on its command line |
| `scripts/pbr_mod.py` | fallback for `stage_pbr_mod.py` | the Remix mod folder with only the referenced files |
| `scripts/add_hashes.py` | both | add hashes to a staged layer; `--check-json` coverage of rpai's live hashes |
| `scripts/gma_diff.py` | diagnosis | compare two archives member by member (two imports' textures, a build and a download) |
| `scripts/check_pack.py` | both | read-only preflight of a build folder: names, Hotloader package, mod (every layer as USD reads it, opened by the Toolkit's USD when installed), archive, nlctl, icon, description |
| `scripts/texture_archives.py` | a pack over about 6,000 files | a mod folder's DDS in stored `.usdz` archives the runtime reads (patch 0138, ADR 0340); verify and list them |
| `scripts/fit_map_mod.py` | map remasters over about 4 GB | split a remaster's Remix mod by map into parts and fit each under a budget: top mips left out (no re-encoding), constant maps as 16 px tails, identical files once |
| `scripts/test_fit_map_mod.py` | tests | `python -I -m unittest discover -p "test_fit_map_mod.py"` in `scripts\`: the split, the lossless step, the tier order, refusals |
| `scripts/astra_companion.py` | an Astra companion | its Remix mod (SHA-checked, optional BC7 to BC4 for one-channel maps) and a new add-on from `astra_companion/runtime.lua` and the map's profile `astra_companion/<map>.json` |
| `scripts/astra_companion_harness.lua` | tests | the converted add-on against mocked GMod and Remix APIs (LuaJIT): lifecycle, restores, sky and haze ownership, the shell, no other per-frame hook |
| `scripts/test_astra_companion.py` | tests | `python -I -m unittest discover -p "test_astra_companion.py"` in `scripts\`: a synthetic companion with real BC7 blocks, the conversion, the BC4 encoder, refusals, the harness |
| `scripts/port_classic_mods.py` | a classic install's map mod | one mod folder from the mod folders a map was played with, ranked as the runtime ranked them; refuses a merge that would change a hash; blanks references to files the mod never had |
| `scripts/usd_refs.py` | module | every layer and file a mod references, text and binary crate layers alike, and a text layer's prims as USD nests them (no `pxr`); used by `check_pack.py` and `port_classic_mods.py` |
| `scripts/rekey_mod_hashes.py` | another author's mod | renames a mod's XXH3-keyed materials to the XXH64 keys the RTX package's runtime uses; its dry run says which hash a mod uses and how many materials a map explains |
| `scripts/vtf_hash.py` | module | both Remix hashes of every VTF in a map item, legacy .bin, BSP pakfile, VPK or folder, with a cache |
| `scripts/tune_displacement.py` | another author's mod | no parallax on model and decal textures, world depth capped at 0.008 |
| `scripts/retune_roughness.py` | another author's mod | roughness remapped into each material class's range (the texture's path picks the class), normal gains, glossy window panes on facades; a new hard-linked mod folder, NVTT-encoded maps |
| `scripts/test_retune_roughness.py` | tests | `python -I -m unittest discover -p "test_retune_roughness.py"` in `scripts\`: classes, the remap, window masks, octahedral normals, dry run, refusals, a run (with NVTT) |
| `scripts/repbr_map_mod.py` | another author's mod with AI-made maps | new normal, roughness and height maps per material class from a per-map rules file (`rules/<map>.json`), made at the game texture's scale; every texture sized by where it shows on the map, under one item's budget; the game texture upscaled 4x where the author's albedo is wrong for the surface; runs with rpai's Python |
| `scripts/test_repbr_map_mod.py` | tests | `python -I -m unittest discover -p "test_repbr_map_mod.py"` in `scripts\`: the size plan, classes, layer edits, the composition, plan-only, refusals, a build (with NVTT; AI maps given) |
| `scripts/map_usage.py` | module and command | where each texture of a map shows: world area by floor, wall and ceiling, and props (instances times model box), from the BSP, VMTs and MDLs |
| `scripts/test_map_usage.py` | tests | `python -I -m unittest discover -p "test_map_usage.py"` in `scripts\`: a synthetic BSP, VMTs and a model |
| `rules/<map>.json` | data | the material classes of a map's style and the rules that pick them ([rules/README.md](rules/README.md)): Valley View Mall, Funkis, Country Estate |
| `scripts/fit_mod.py` | any mod over 3.85 GB | fits any mod folder under a budget by leaving out top mips (no re-encoding), ordered by role and by upscale factor |
| `scripts/test_rekey_fit.py` | tests | `python -I -m unittest discover -p "test_rekey_fit.py"` in `scripts\` (needs `xxhash`) |
| `scripts/test_port_classic_mods.py` | tests | `python -I -m unittest discover -p "test_port_classic_mods.py"` in `scripts\`: the reference reader, the LZ4 and crate decoder, the port's order, overlaps, blanks and refusals |
| `scripts/model_names.py` | both | the naming rule, imported by the scripts above |
| `scripts/test_names.py` | tests | `python -I -m unittest -v` in `scripts\`: the naming rule and every refusal |
| mmd-remix-pbr `scripts/hotloader_export.py` | preferred | Model Hotloader's own export through the running game |
| mmd-remix-pbr `scripts/stage_pbr_mod.py` | preferred | the Remix mod folder from `ai_pbr` |

Each script has a `.md` beside it. This skill's scripts need only the standard library and run with
`python -I`; `mmdhl_pack.py` and `check_pack.py --deep` need Windows; `astra_companion.py --bc4` needs
numpy and Pillow (the system Python has both), and its harness LuaJIT. The mmd-remix-pbr scripts run
with rpai's Python. `tools\package_content.py` and `tools\poc_session.py` run with `python -I` too.

## References

- [references/model-hotloader-package.md](references/model-hotloader-package.md): the package's files,
  fields, limits and packet format; what Model Hotloader does on install and takeover; display names.
- [references/pitfalls.md](references/pitfalls.md): every failure so far with its cause and fix, and
  where to look when a pack does not show up.
- The repository's `docs/PACKAGE_FORMAT.md`, ADRs 0015, 0016, 0023, 0024, 0027, 0111, and
  `tools/package_content.py.md`, `tools/poc_session.py.md`, `tools/gmapack/gmapack.py.md`.
