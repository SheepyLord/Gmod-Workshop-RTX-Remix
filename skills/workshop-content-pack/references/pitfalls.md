# Pitfalls: how to recognise them and what to do

Other files cite these by number, so the numbers stay: a new pitfall gets the next one. Dates are UTC. What is marked
**inferred** follows from the code and was not seen in a game. "Diagnosing", at the end, says where to look when a pack
does not show up.

## The pack does not show up in the game

### 1. No model in the library and no PBR: the loader did not deploy the item

- **Symptom.** Neither `garrysmod\addons\mmdhl_<n>` nor `rtx-remix\mods\pbr_<n>` exists, `loader.log` says
  `deployment.change_count=0`, and `nlctl plan <game root>` lists the item as `skipped ...: <reason>` or not at all.
- **Causes.** The item is not subscribed or was only downloaded (23), or is switched off for the signed-in account
  (41); the player turned content packages off (`"allow": {"subscribed_content": false}` in `native-loader\config.json`);
  the package holds more than content (14); its folders or its id belong to another package (15); the game was not
  started again since the download (2); an allowlisted source is missing (36).
- GMod never mounts the archive itself (16). Model Hotloader finds the models only in the deployed add-on folder.

### 2. The loader deploys only at start-up

- **Symptom.** After an upload or an update the game still shows the old build.
- **Cause.** Deployment runs when the game starts, and a session keeps the build it started with. Steam may fetch an
  update only while the game starts or runs, after the loader has deployed: such an update needs a second start.
- **Fix.** Tell the user; never restart their game yourself. `nlctl plan` shows the version the next start will deploy,
  which is the old one until Steam has fetched the update.

## The PBR is missing on some sheets

### 3. Live texture hashes changed

- **Symptom.** Most of the model has PBR, single sheets (the face, the mouth) do not.
- **Cause.** The layer holds the hashes rpai recorded in another session or install, and in this one a sheet uploads
  with another hash. Why is not established: the two imports' VTF textures were byte-identical, and the import's asset
  id does not matter (the PBR targets texture hashes).
- **Fix.** Before packing, refresh the hashes in the running game with the model spawned (`rpai hashes`, then `rpai
  publish` if any changed; rpai keeps every hash it has seen). On a layer that is staged already:
  `add_hashes.py <layer> OLD=NEW`, where OLD is the sheet's hash in the layer, then rebuild and update. Check the
  coverage with `add_hashes.py --check-json`.
- **A map's or the game's own textures, for one player only:** at GMod's Texture Detail below High the game halves
  textures without the `NOLOD` flag, and their hashes change. RTX starts raise the setting to High (ADRs 0425, 0426).

### 4. Hidden parts have only predicted hashes

- **Symptom.** `rpai hashes` marks textures `predicted`: parts behind morphs or bodygroups.
- **Cause.** Remix reports a texture's hash only once it is drawn, and a prediction can be wrong (on one character 8 of
  13 agreed).
- **Fix.** Show those parts in the game and run `rpai hashes` again, or pack them as predicted and say so in the
  report. `check_pack.py --hashes-json` lists them.

### 5. Sheets that another character's layer covers

- **Symptom.** On the author's machine everything looks right; a player with only this pack gets plain Remix on some
  sheets.
- **Cause.** Characters of one game share byte-identical sheets. rpai gives such a sheet to one model's layer, so the
  other models' layers have no material for it.
- **Fix.** `add_hashes.py <game root>\rtx-remix\mods --check-json <hashes.json>` reads every mod of the install and
  prints `only in <mod>:<layer>`. Stage the other character's layer into the same mod as well (its textures ship with
  it), or tell the user which sheets players get as plain Remix.

### 6. On the author's machine, `ai_pbr` hides the packaged layer (inferred)

Remix takes each hash from the first authored mod in path order: `!advanced_material_editor`, `ai_pbr`, `pbr_<n>`
(`~gmod_topbr` always last). The PBR seen on the author's machine is therefore rpai's live layer, not the packaged one,
and later tuning shows there before the item is updated. Check the packaged layer by its hashes
(`add_hashes.py <staged pbr_<n>> --check-json ...`) or on the PoC.

## Names and settings

### 7. An installed model keeps its old name, presets and settings

- **Symptom.** The item was rebuilt with a corrected name, and the game still shows the old one.
- **Cause.** Either the game still runs the previous build (2), or Model Hotloader installed the model from an earlier
  one: it writes a model's library entry, presets, default preset, spawn size, arm parts, fit and terms only when the
  file does not exist (`writeIfMissing`), so no later build of that model changes them.
- **Fix.** Get them right in the first upload. Where the entry exists, the user renames the model in Model Hotloader.
  At the user's request, with the game closed and the file backed up, set `name` in `library\<asset>.json` (a running
  game can write its own copy back).

### 8. A non-ASCII name shows as something else

To an English reader Model Hotloader shows, instead of a non-ASCII name, the PMX's English name from the terms record,
which can be the PMX editor's default or carry a rating tag, or else a machine translation (`names.lua`; the original
stands beside it). The cure is a plain ASCII name from the first upload (7). `check_pack.py` reports a non-ASCII name as
an error. The user kept the published name of one item (2026-11-01): its updates pass `--keep-name <id8>`, the id the
error line gives.

### 9. A default bodygroup preset named "1"

`util.TableToJSON` writes presets named `1`, `2` as a JSON array, so the preset ships as `1`. `mmdhl_pack.py` turns the
array into named presets, and `--default-preset-name Default` renames the default one. `hotloader_export.py` ships the
library's names as they are: ask the user to rename the preset in the bodygroup editor first, or pack offline.

### 10. A rating tag in names

A PMX's rating tag must not reach a folder name, the package id, a title, a display name or an rpai layer key (24).
Correcting a package id between builds is fine: the loader replaces the old deployment.

## gmpublish and the Workshop

### 11. `gmpublish update` keeps the old title

`create` sets the page's title from the archive. `update` changes the file, the tags (40) and the icon, never the
title, the description or the visibility. Get the title right before `create`; afterwards only the owner can rename the
item on its page. Tell the user.

### 12. Two items for one pack

- 3829347093 is a hidden duplicate of 3829348717: an agent created one item, the user published the same build as
  another. It stays (AGENTS.md rule 5). Both have the same package id: with both subscribed, the loader would deploy the
  first it finds and skip the other as `shadowed by ..., which provides the same id`.
- Before any `create`, look for the pack's item (SKILL.md, "Find the item first"). Afterwards every build goes to
  `update -id`. Never subscribe to the duplicate.

### 13. "Couldn't initialize Steam! Make sure it is running!" while Steam runs

- **Cause.** An early check of gmpublish reads the process id under `HKCU\Software\Valve\Steam\ActiveProcess`. This
  Steam client no longer refreshes that value (it keeps its own id in
  `HKLM\SOFTWARE\WOW6432Node\Valve\Steam\SteamPID`), so it names a process that is gone. Only gmpublish minds: games
  start normally. Restarting Steam or the computer does not clear it, and it can come back at any Steam start.
- **Recognise it.** From the game root,
  `python -I -c "import ctypes; f = ctypes.CDLL(r'bin\win64\steam_api64.dll').SteamAPI_IsSteamRunning; f.restype = ctypes.c_bool; print(f())"`
  prints `False` while `steam.exe` runs. When Steam is really closed gmpublish says the same: then ask the user to start
  it.
- **Do.** Stop, tell the user what it is and ask, **each time**: a choice they made on an earlier occasion does not
  carry over. Never write Steam's registry, and never patch or copy gmpublish, unasked. Do not ask for a Steam restart.
  `publish_workshop.py`'s reviewed fallback (ADR 0058) is for the RTX package's item only.

### 14. A pack that needs the allowlist

- **Symptom.** `nlctl plan`: `skipped workshop <id> (subscribed, content only) ... not in the allowlist, so it may hold
  only Remix mods and Lua add-ons, but ...; to deploy it, add Workshop item <id> to allow.workshop`.
- **Cause.** The package holds more than content: payload files, binary modules (`--lua-bin`), `--load-first`, root
  files outside `rtx-remix/mods` and `garrysmod/addons`, or a file in the mod that is not Remix data.
- **Fix.** Packs use only `--addon` and `--mod`. `check_pack.py` checks that the manifest is content only.

### 15. Overlapping folders or a reused package id

The loader skips a package whose root files overlap an active package's (`root file ... overlaps ...`), and one whose id
an earlier source provides. Give every pack its own `mmdhl_<n>`, `pbr_<n>` and `<n>-rtx`; never reuse `ai_pbr` or
another pack's folder name.

### 16. A red entry in the add-on list and "Couldn't mount addon file"

GMod cannot mount an archive whose files lie under `native/`. For a package that the loader deployed in this start,
GMod's list shows a blue card with the item's Workshop description and the console prints nothing (ADR 0039). Red, with
the console line, means GMod met the archive itself: the game started without the loader, the item was downloaded while
the game runs (until the next start), or the loader did not deploy it (1). The description says so (ADR 0015), so that
players do not report it.

## Building

### 17. `package_content.py` reports "not checked (no nlctl built)"

It checks with the `nlctl.exe` of the checkout it lies in, and this one has no loader build. Build it
(`tools\build.ps1 -Config Release`), or check the archive yourself with a current `nlctl manifest` and `nlctl verify`.
An old build is worse than none: 39.

### 18. Run every script with `python -I`

So no module in the current folder can shadow one the script imports. The repository's and the skill's scripts put
their own folder on `sys.path` themselves.

### 19. Double quotes vanish from the description

PowerShell 5.1 does not escape embedded double quotes when it passes a string to a native program. Write the
description without straight double quotes ('single' or typographic ones are fine). The Model Hotloader package reads
the file itself and keeps them.

### 20. A reused add-on folder keeps an old manifest

Each build of the Hotloader package gets a new random id, so building into an existing folder leaves the old
`<id>.json` and stale `.dat` files beside the new ones. `mmdhl_pack.py` refuses an existing folder unless `--replace`,
which replaces it whole; `check_pack.py` warns about a second manifest and about unlisted `.dat` files.

### 21. `hotloader_export.py` refuses

It needs the game in a map with Model Hotloader loaded and the models in its library. It refuses models shared by a
server, models not in the cache, a tagged library name and a Model Hotloader without `StartPackageExport`. It gives up
after 600 s by default (`--timeout`); the export may still finish in the game. It skips the terms-of-use dialog: hidden
items only.

### 22. `--requires-remix` on a character pack (inferred effect)

It hides `mmdhl_<n>` in starts without RTX (ADR 0013). A standalone Model Hotloader (item 3810025467) runs in those
starts; by `workshop.lua` it finds the package gone and deletes the models installed from it, unless they are in use,
and the next RTX start installs them again. So character packs leave the option off (3829348717 and 3829892354 were
built with it). A map with a Lua add-on uses it.

### 23. Downloaded is not subscribed

- **Symptom.** The archive is in `steamapps\workshop\content\4000\<id>\`, but `nlctl plan` does not list the item, or
  skips it as `not subscribed with this Steam account`.
- **Cause.** A content package comes only from an item that Steam's record names a subscriber for
  (`appworkshop_4000.acf`, `WorkshopItemDetails`, `subscribedby`; ADR 0111), and, since loader 1.0.4, that the signed-in
  account subscribes to (ADR 0313). An item fetched by a server or a script (`steamworks.DownloadUGC`) is not a
  candidate, and what an older loader deployed from one is withdrawn. While the record cannot be read, the loader keeps
  what it had and adds nothing.
- **Fix.** The user subscribes (their account; never on your own). Without a subscription, test on a test copy:
  `poc_session.py install --allow-local <gma>` (a local archive is allowlisted).

### 24. A name with a game, version or author tag (the user, 2026-11-08)

Source folders and PMX files are named `<game>-<character><version>_By_<author>`, and Model Hotloader names an import
after its PMX, so the tags arrive with the model and would reach everything the pack records. The scripts refuse them
(SKILL.md, "Names"). On a tagged library name, ask the user to rename the model in Model Hotloader, or pack offline with
a clean `<item name>` or `--item`. Never rename a model in the user's library yourself.

### 25. The pack takes over the author's own import

Where the cache already holds the model as the player's own import (the author's machine), the first start with the pack
takes it over: the pack's name, presets, arms and fit replace the player's, which are kept once under
`data\mmd_hotloader\workshop\own\<asset>\` and put back when the pack goes. This is intended. Tell the user before they
subscribe to their own pack, and do not "repair" the library entry.

### 26. A port of several mod folders shows something else

Between mod folders the first one takes a hash whole; inside one folder the sub-layers compose attribute by attribute
(remix-map-pbr's `references/remix-hashes-and-layers.md`). Merged, a later folder's override that never applied would
apply. `port_classic_mods.py` refuses such a merge: take the dead override out of the later folder, or ship the folders
apart under names that keep their order.

### 27. Layers written by the Remix Toolkit need a real reader

They hold `customData = { asset default = @@ }` on every texture input, and `@@` is an empty asset, not a reference: a
search such as `@([^@]+)@` runs across lines and reports nonsense. Binary `.usd` layers have no text at all. Read a
mod's references through `usd_refs.py`, as `check_pack.py` does.

### 28. The field game ends at once during a check

Other sessions' test drivers quit any field game before their PoC runs, after taking the main checkout's
`out\r10\poc.lock`. So hold that lock while the field game runs (exclusive create, your own owner record, removed only
if it is still yours), one map per hold. Copies of the pack's mod placed by hand in `rtx-remix\mods` win every hash: move
them out for the check and back afterwards.

## Other authors' map mods

### 29. The mod changes nothing in the game

It was made with Remix's default texture hash, XXH3; the RTX package's runtime keys replacements by XXH64
(`rtx.useObsoleteHashOnTextureUpload = True`), so no material matches. `rekey_mod_hashes.py --dry-run` shows it
(`R re-keyed XXH3 -> XXH64`): re-key the ported copy.

### 30. ModDB refuses the download, or it arrives several times

ModDB answers scripts with 403, for pages and mirror links. A browser works; the built-in one saves straight to
`%USERPROFILE%\Downloads`, and every "Your download is starting" page it opens starts a download of its own. Open each
start page once, check the MD5 that the file page lists, move the file under `out\downloads`, and remove only the copies
you caused.

### 31. The map item on the mod's page is gone

The item answers `result 9` (hidden or removed), but the map may live on under another id. Find it by its BSP name in
the installed archives' indexes, and name the item that exists as the Required item. An item the user does not subscribe
to can be fetched without an account, after asking them (name, source, size), into a folder under `out\`:
`steamcmd +login anonymous +workshop_download_item 4000 <id> +quit`.

### 32. Floors look like stacked blocks, props tear

The parallax displacement is too deep: a height map on nearly every material, props and decals included, at one
`displace_in` such as 0.05. `tune_displacement.py` sets models and decals to 0 and the world to at most 0.008. The hash
and texture checks cannot see this: look at the ground at a grazing angle in the field shots, with the pack and with
Remix's replacements off.

### 33. Binary layers and ToPBR

The RTX fixes' ToPBR once published nothing when a deployed mod held a file it could not read, such as a binary `.usd`
of the Remix Toolkit. That is fixed (ADR 0212): ship binary layers as they are.

### 34. Walls and streets look like plastic

- **Symptom.** Brick, concrete, plaster and cobbles have a pale, sky-blue sheen and look washed out next to Remix's
  replacements off. The user rejected BigCity RTX (item 3839835474) for it on 2026-11-14: "it makes everything looks
  plastic".
- **Cause.** Mods made with PBRFusion ship PBRify's raw roughness: it follows the albedo's brightness and sits near 0.5
  on everything (brick 0.42-0.57, where this project's remasters use 0.68-0.95). The upscaled albedo has also lost the
  ground textures' grain (cobbles kept 0.53 of it), and smooth stone reads as plastic too.
- **Fix.** `retune_roughness.py --restore-grain`: roughness by material class, glossy panes on facades with a window
  mask, and the source's grain put back. Before shipping any third-party mod, look at the mean roughness of its brick,
  concrete and plaster maps (above 0.7 is right), and at a sunlit facade and the near ground beside Remix's replacements
  off.

### 35. Flat relief, one roughness, and the best surfaces cut by the fit

- **Symptom.** The map looks flat and matte: polished floors have no sheen, walls no relief, and in the fitted pack the
  main floors and walls are at half resolution (Valley View Mall, Funkis and Country Estate RTX, 2026-11-15).
- **Cause.** PBRify's 1x normal model ran on the 4x-upscaled albedo, where every feature is four times the size it
  knows. Measured as the mean |xy| of the unit normals at the top mip, drywall came out at 0.009 and floor tile at 0.027.
  A 256 px mip hides this: averaging flattens any normal map. `fit_mod.py` then cuts by size, not by what shows. The
  author may also have given a surface the wrong scan.
- **Fix.** `repbr_map_mod.py` with a rules file for the map ([rules/README.md](../rules/README.md)): new maps by material
  class at the game texture's scale, every texture sized by where it shows, a wrong scan rebuilt from the game texture.
- **Unknown usage is not no usage.** Overlays, decals and detail textures are not BSP faces, and Hammer can store a
  material from the root (`/<name>`): given no weight, such a texture is planned at 256 px. Read `map_usage.py`'s "faces
  whose material has no VMT" line and `repbr_map_mod.py`'s warning, and before building list the materials planned
  smaller than the build they replace.
- **A mesh's own material is not the material before it.** A layer can follow a material's block with a mesh replacement
  that has the same inputs. Take a material's inputs from inside its own braces only (`usd_refs.prim_spans`).

## Tests and checks

### 36. The PoC ignores the local pack: its old deployment is kept

- **Symptom.** The map loads without the pack's folders. `loader.log` says `deployment.outcome=kept`, `change_count=0`,
  `deployment.skipped="local ...: file not found"`.
- **Cause.** Another allowlisted source in the PoC's `config.json` is missing, such as a local RTX package that has been
  replaced since. The loader then keeps the whole previous deployment rather than deploy part of the plan.
- **Fix.** `nlctl plan <PoC install>` before the run: every source must be `ACTIVE`. For the test, allow the published
  RTX package (`"workshop": ["3829070317"]`) and the archive. Afterwards write the config without the archive, `nlctl
  apply <PoC install> --dry-run` (only the pack's files go), then `apply`, and put the original config back byte for
  byte.

### 37. A subscribed character pack installs nothing where the models were imported already

- **Symptom.** The loader deployed the pack and Model Hotloader accepted the package, yet the library keeps the user's
  own entries and nothing installs (item 3843907092's first upload, 2026-11-21).
- **Cause.** A demo pack (`install: "user"` with a library `folder`). `W.Reconcile` leaves a model alone when a demo
  pack provides it and the player has it already.
- **Fix.** Workshop mode (`install: "workshop"`, no `folder`), which takes the import over (25) and lists the pack under
  Workshop > its title. The user's rule since then: Workshop mode only, no exceptions. `check_pack.py` reports any other
  mode, or a `folder`, as an error.

### 38. A console command that a server's anti-cheat takes for a cheat

- **Symptom.** Players of a server are reported or banned while they have the pack.
- **Cause.** An anti-cheat such as Nova Defender looks for known cheats' names inside the names of the client's console
  commands, and `x_reload` is one of them: `<map>_rtx_reload` contains it. Two of the RTX package's own commands did it
  (ADR 0343). Since ADR 0336 a pack's Lua runs on other people's servers too.
- **Fix.** No console command whose name contains `x_reload` in a pack's client Lua. Offer the action as a menu item
  (ADR 0361) or name it otherwise.

### 39. An old `nlctl.exe` or loader in the checkout

- **Symptom.** `nlctl plan` lists items as `ACTIVE` that the game skips, or refuses a package that players' loaders
  read; a PoC session runs an old loader.
- **Cause.** `out\build` keeps the last build however old it is, and the main checkout can lie behind `main`. The tools
  use their own checkout's build: `package_content.py` to check, `poc_session.py install` to install the loader. On
  2026-12-21 the main checkout still held a 0.16.0 build, which does not know a signed-in account's list or layout 2.
- **Fix.** `nlctl version` first. Work from a checkout at current `main` and build it (`tools\build.ps1 -Config Release`).

### 40. `gmpublish update` changes the item's tags

It sets the item's type and tags from the archive's `addon.json`, over what the user chose on the page. Build the
update with the item's present ones (`package_content.py --type`, `--tag`). The previous archive shows them
(`python -I tools\gmapack\gmapack.py list -f <gma>`); a hidden item cannot be looked up, so ask when in doubt.

### 41. The item is switched off for the signed-in account

`nlctl plan` prints `skipped workshop <id> (subscribed, content only) [disabled]: switched off for this Steam account`.
The user disabled the item in GMod, and since loader 1.0.4 that withdraws the package (ADR 0313). Enabling it again is
theirs to do. A loader or an `nlctl` from before 1.0.4 takes the item all the same (39).

## Diagnosing

| Question | Where to look |
|---|---|
| Will the next start deploy the pack? | `nlctl plan <game root>` (read only, a current build: 39): `ACTIVE  workshop <id> (subscribed, content only) [enabled] -> <package id> <version>`, or `skipped workshop <id> ...: <reason>`. A local archive shows as `ACTIVE  local <path> -> ...`. The first line says whether the account's list was read (`Workshop subscriptions: known (...)`) |
| Is the archive valid? | `check_pack.py`, which also runs `nlctl manifest <gma>` (`OK: valid native package`) and `nlctl verify <gma>` (`OK: gmad, <n> files`) |
| What did the last start do? | `<game root>\native-loader\logs\loader.log` (`deployment.outcome`, `.change_count`, `.blocked_by`, `.error`, `.note`, `.skipped`); `<game root>\garrysmod\data\native-loader\status.json` (`loader_version`, `deployment.packages`, `deployment.skipped` with each package and reason); `nlctl status <game root> [--verify]` (the journal) |
| Did Steam download it, and is it subscribed? | `<SteamLibrary>\steamapps\workshop\content\4000\<id>\*.gma` (its SHA-256 against the build's); `steamapps\workshop\appworkshop_4000.acf` (`WorkshopItemsInstalled` with the update time and size, `WorkshopItemDetails` with a `subscribedby`; 23). A first download shows in the details before the folder exists |
| Did an update arrive? | The item's update time in `appworkshop_4000.acf`, the version in `nlctl plan`, `loader.log`, then the asset, its hashes and its replacement in `garrysmod\data\mmd_hotloader\workshop\state.json` |
| Is the item hidden? | gmpublish's log (`currently marked as hidden`). Steam's public lookup answers `result 9` for a hidden item: `(Invoke-RestMethod -Method Post -Uri 'https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/' -Body @{itemcount=1; 'publishedfileids[0]'='<id>'}).response.publishedfiledetails` (look at `result`, `title`, `visibility`). An unlisted item answers like a public one (`result 1`, `visibility 0`): ask the user before you call an item public |
| Did Model Hotloader install the model? | `garrysmod\addons\mmdhl_<n>\` exists; `garrysmod\data\mmd_hotloader\library\<asset>.json`, `terms\<asset>.json` and `assets\<asset>\`; the library under Workshop. Its errors are console lines that begin with `[Model Hotloader workshop]`: read only your own session's part of the user's console log |
| Does the PBR apply? | `rtx-remix\mods\pbr_<n>\` exists; with the model spawned, `rpai hashes`, then `add_hashes.py <that folder> --check-json <hashes.json>` |
