# Testing a map remaster

The user decides changes to a standard from measured evidence. Pick the level that fits:

| Situation | Tool | Evidence |
| --- | --- | --- |
| A build or a fix, quick look | `tour.py <map> <label>` | the contact sheet of every region |
| The look, exposure and tone against the original | `helpers/orig_tour.py`, `evcmp.py`, `tmcmp.py`, `compare.py` | EV per camera (median, spread), stacked pairs |
| What the remaster changes under RTX | `stock.py on/off`, `tour.py`, `compare.py` | stock and remaster pairs, the gallery |
| A material, light or grade choice | an A/B from fixed cameras with repeats (below) | the difference against the repeat noise and the drift |
| Tiling textures after the OpenAI stage, before the tour | `band_audit.py <work dir>` and a 2x2 sheet of each texture it lists, beside its source | what it still lists is a tone change or a near-flat panel, each looked at (lessons, "Bands moved by the tileable step") |
| Frame time | `perf.py`, `abtest.py`, `wallclock.py`; `poc_session.py --fps` | median and 99th percentile per camera, stock in the same session, the run-to-run noise |
| What reaches the ray tracer | `cullcheck.py`, `vischeck.py` | entity counts per room, locked-PVS views from above |
| Loading | the log's times, `loadprof.py` | seconds from `map` to the add-on's `created` line, the longest silences |
| A shipped package | "A package alone" (below) | the same tour with nothing but the package's files |

## A session on the PoC

The PoC, `<PoC install>`, is a copy of the public build, refreshed by a scheduled task at 06:30 under the shared test
lock (ADR 0422). Its game is `gmod_win64.exe` at its root. Between uses it usually holds no loader.

This repository's `tools\poc_session.py` installs the loader, launches, times, shoots and quits, and ends only what it
started. For the pipeline's drivers it holds one long session open, on a desktop of its own that never shows
(`tools\lib\hidden_desktop.py`), so no window appears on the user's screen or takes the keyboard. Each map's session
scripts in `<map work>/<name>/helpers` wrap that. From the main checkout:

```powershell
$h = '<map work>\<name>\helpers'; $e = 'out\poc-sessions\<map>-rtx'
# 1. the lock: wait until poc_hold.py's log says "holding"
Start-Process python "-I $h\poc_hold.py <task> <stop file> 6" -WindowStyle Hidden -RedirectStandardOutput <log>
# 2. the loader with the RTX package; other remasters' links out, this map and its development build in
python tools\poc_session.py --evidence $e install --allow-local <RTX package .gma> --remix on
python -I $h\links.py setup
# 3. the game: poc_session.py run --addons --width 3840 --height 2160 --map <map> --settle 30000 --hang-grace 900
#    --timeout 14400 --extra=-insecure, on the hidden desktop
& $h\launch.ps1 -Name 01-look
python -I $h\hd.py python -I $h\ready.py
python -I $h\hd.py python -I $h\settle.py 14 --addon
# 4. every driver on the same desktop, through hd.py
python -I $h\hd.py python -I $h\session.py tour v1          # also night, stock, perf, vis, workshop
# 5. back as it was
python -I $h\hd.py python -I $h\quit.py
python -I $h\links.py restore
python tools\poc_session.py --evidence $e uninstall
New-Item <stop file>
```

- **`--addons` is needed.** Without it the game starts with `-noaddons` and path traces nothing.
- **The lock** is `out\r10\poc.lock` in the main checkout: take it before you change anything on the PoC, give it to a
  peer that asks at a natural pause.
- **A loader that is already there** belongs to another session: `install` refuses to replace its `config.json`. Change
  only the config's `allow.local`, put the found bytes back afterwards (`helpers/set_pkg*.py`), and do not `uninstall`.
- **Workshop maps.** With Workshop add-ons mounted, never put `+map` on the command line or send `map` while "Fetching
  Subscriptions" and the mounting run: the game hangs. `links.py` mounts the extracted map as a folder add-on, so `+map`
  is safe (give its `.ain` and `.nav` the BSP's file time, or Source rebuilds the node graph and freezes for 40 s after
  the spawn; FA); `poc_session.py run --mount-workshop <id> --change-map <map>` mounts just the item.
- **The add-on is up** when its line is in the log (`[<PREFIX>] created ...`) without Lua errors. Read only your
  session's `console.log`; the run moves the earlier one aside.
- **`--extra=-insecure`** with `sv_cheats 1` opens the debug module's developer gate (debug views, replacement switches;
  ADR 0237) in a single-player game.
- **What outlasts a session.** The run puts the field's `config.cfg` settings back at the quit (Steam Cloud shares that
  file between installs). It does not restore `garrysmod\cfg\client.vdf` and `server.vdf`, where archived Lua settings
  live (the sky, the weather, the clock, `<prefix>_vis`): save both before a session and put them back after.
- **The sky.** `settle.py` freezes the clock at an hour. A change of any `nativeloader_sky_*` setting counts as the
  player taking the sky over: where the map brings its own sky, pass `--keep-sky`. Test the player's settings too: time
  passing, another weather, Standard sky (`nativeloader_sky_enhanced 0`), and a map sky kept until such a change.
- **After a crash** the next start shows Remix's crash-report prompt; `poc_session.py` declines it. Never set
  `RTX_AUTOMATION_DISABLE_BLOCKING_DIALOG_BOXES`: it also gives upload consent.
- **Other sessions.** Tell sessions that use the same game before a capture (camera hooks, Remix toggles, texture
  reloads and debug views spoil captures), and when it is free again. Quit the game when you do not need it.
- **The menu or the console open pauses a single-player game**, and timers and `rtx_agent_frames` with it (CF).

The field game is the user's: use it only when they ask. It mounts hundreds of Workshop add-ons, so start it at the
menu, wait for "Mounted N of M workshop addons!" and a quiet log, then send `map`. A big map then takes minutes.

The GMod MCP server (`tools/gmod_mcp`, ADR 0402) is another way to a test copy: `gmod_start`, `gmod_map`, `gmod_lua`,
`gmod_screenshot`, `gmod_remix` and more, with the same lock and hidden desktop. The pipeline's drivers need the session
above.

## Cameras

`tools/cameras_<map>.json` maps a camera name to:

```json
{"living": {"region": "living", "pos": [x, y, z], "ang": [pitch, yaw, 0], "fov": 90, "settle": 4.0}}
```

`fov`, `settle`, `player` (where the player stands) and `hour` are optional. One camera per region at least, inside the
lit part of the room, looking along its longest open line, and a `region` name of its own for each place whose exposure
differs (`gen_zones.py` keys on it). Ways to get them:

- `anchor_cams.py [--pick N GAP] [--shots <label>]`: the map's soundscape origins and teleport destinations, dropped to
  the floor, each looking down its longest sightline and kept off the walls; `--pick` keeps up to N per region at least
  GAP units apart.
- `survey.py <label> [count] [--box x0 y0 z0 x1 y1 z1]`: the centres of the larger floor faces, a farthest-point spread,
  shot in game; writes `work/survey_cameras.json` as a starting point.
- `place_cams.py [--pick N GAP K OGAP] [--grid 1024] [--shots <label>]`: a large outdoor map's soundscapes and a grid
  over its terrain.
- By hand from `getpos` in the console.

`util.PointContents` (1 everywhere) and `render.GetLightColor` (0) were useless for placing cameras on the Backrooms.
Drop a camera that sits outside the map or faces a wall. The maps used 8 to 47 cameras.

## Tours

`python tour.py <map> <label> [camera ...]` hides the HUD, switches to the physics gun (the tool gun's panel ignores
`cl_drawhud`), moves the noclipping player to the camera (the server sends props and other entities by the player's
area: a camera held far from the player shows rooms without them), holds each camera with `RTXAgent.View`, points the
remaster's light manager at it (`viewPos`), waits `settle` seconds (4 by default; a camera cut needs about 4 s for the
denoiser, a big change of light about 8 for the auto-exposure), captures the window and writes
`work/shots/<map>/<label>/<camera>.jpg` and `_sheet.jpg`. Keep labels free of slashes.

`times_tour.py [afternoon|golden|dusk|night ...]` shoots an open-air map at the times of day. Its done criteria hold
them all, with the night lights' cost measured (lestnicha3: rect lights 7-11 ms at night, spheres about 4).

Go through every region on the sheet; fix what is wrong and shoot again. The good maps took five to nineteen tours.

## The original and stock RTX against the remaster

- **The original** is the map without RTX: `poc_session.py config --remix off` (or `helpers/set_remix.py off`), then
  `helpers/orig_tour.py <label> [--views]` at every tour camera. The engine's `jpeg` takes those shots: a window capture
  of the plain D3D9 frame on the hidden desktop is black. Look and exposure are compared with these.
- **Stock GMod RTX:** `python stock.py on` turns the running map into it (the add-on's lights, options and engine
  settings off, the mod's `mod.usda` rewritten without its sublayers, which the runtime reloads), `stock.py off` brings
  the remaster back. `--all-vis` hands the visibility back as well; that ended the game on Garry's Mall 2. Pipelines
  older than gm_csgoagency's set `rtx.enableReplacementMaterials` instead, which `RemixConfig` refuses: their "stock"
  keeps every replacement. If a stock tour comes out black, the package's map lights did not come back: shoot it in a
  session of its own (`links.py setup --no-dev`).
- `python compare.py <after> [before]` reads `gallery.json` (`"gallery"`: cameras, entries like `time_dusk/lawn` taking
  a shot from another label; `"compare"`: cameras for pairs) and writes `docs/<map>_rtx/gallery/<camera>.jpg`, the
  contact sheet `gallery.jpg` and `compare/<camera>.jpg`, the before shot above, labelled, after clearing the old
  images.

## A/B of a material, light or grade choice

Tour sheets and the user's eye settle most recipes. For a change you want to call a standard, measure it as the
character work does (`mmd-remix-pbr/references/testing-protocol.md`):

1. Build each variant as a complete mod (`build_mod.py --no-prune`, a copy of `materials.usda` per variant), or as one
   Remix option or Lua switch.
2. From each fixed camera, shoot A twice back to back, then B twice, then A again (A2). Swap with one `mod.usda` reload
   per variant, not per view, and wait after each swap: auto-exposure re-adapts for several seconds (20 s after a swap
   and 6 s after a camera cut kept the repeat noise at 1-2 of 255; after 8 s the first shot came out 8 darker than its
   repeat).
3. Quote the change |B - A| with the repeat noise |A - A'| and the drift |A2 - A| next to it, on the region that matters
   (a mask or a crop for measuring; the frames themselves stay whole).
4. Present the pairs and the numbers, recommend the conservative option when nothing beats the original by more than the
   noise, and let the user choose.

## Noise floors

- **The user's block difference** (`tools/compare_frames.py` in this repository): the mean absolute difference of 32x32
  block means over the RGB channels, 0-255. The user's reading: about 1 between repeated captures of one install,
  1.5-3.6 "close", 16-26 "broken". `--mask x0,y0,x1,y1` leaves out regions expected to differ; it also prints mean RGB
  and luminance percentiles (exposure and black frames show there first).
- **`cullcheck.py`'s measure:** each shot reduced to 480 px wide; the largest mean difference over 15x15 blocks, next to
  the same number for a repeat.
- Clouds move, light drifts over minutes, and frame times vary by about 2 ms from run to run: repeat every capture that
  you compare, only within one run, and bracket (A..B..A2) when the effect is small.

## Frame times

`python perf.py <map> [label] [camera ...]` holds each camera, lets it settle, runs `rtx_agent_frames 4 <name>` (engine
frames: median, 99th percentile, hitches), prints a table with the median of medians and the worst, and writes
`work/perf_<map>_<label>.json`.

- Measure stock and remaster in the same session (`stock.py on`, `perf.py <map> stock`, `stock.py off`).
- **Say which start a number is from.** A console start (`+map`, or `map` in the console) keeps `sv_cheats 1` and the
  cheat variables the package sets (`mat_softwareskin 1`, `r_novis 1`, ...). GMod's New Game sets `sv_cheats 0`, which
  puts them back to their defaults; the whole map is still drawn (`rtx_patch_forcenovis`). Players use New Game. On a
  map of props the two differ by half: gm_frutiger_aero 72 ms against 36-42 (ADR 0401). To measure a menu start's
  variables in a console start, send `sv_cheats 0`, then `sv_cheats 1`.
- **Engine frames, not the overlay.** The user plays with DLSS frame generation 4x; an FPS overlay shows four times the
  engine rate. Measure with frame generation off, or count engine frames as `rtx_agent` does.
- **A quiet machine.** No other game, build, AI batch or NVTT encode: one encode put stock modern_house at 90 ms against
  37. Look at `nvidia-smi`'s process list first. Other programs never block or delay a test session: launch anyway,
  report ratios of stock and remaster from one session, and say that the timings are skewed.
- **Not right after a reload, a load or a restart**: streaming read 18 fps against a steady 12.7 ms.
- **Slow frames:** GMod clamps `FrameTime()` at 100 ms, so slower cases are timed by wall clock: `wallclock.py <label>`,
  and `poc_session.py --fps`.
- With `poc_session.py run ... --fps 30`, add `--console "engine_no_focus_sleep 0" --console "fps_max 0"` (a window
  without focus sleeps between frames).

`python abtest.py [camera ...] [--variants base,pas,pvs,cull,nolights,noglass,fast] [--reps 2]` holds each camera and
measures the variants in turns, `base` first and last in each round; it writes `work/ab_<cameras>.json` with the spread
of the base repeats. A variant that sets an option Lua may not (`nopom`) is reported and left out. `helpers/perf_ab.py`
compares any console or Lua states the same way.

When the frame is CPU-bound (low GPU use, game threads busy), profile: `stackprof.py <seconds> <out.json> auto` and
`--report`, or this repository's `tools/qa/cpu_sampler.py`.

To set expectations: at 4K with DLSS on an RTX 5090 and a Ryzen 9 9950X3D the remasters of October and November 2026 ran
at a median of 13-20 ms over their cameras, 17-38 ms at the slowest one, against stock's 12-18 ms on compact maps and
37-150 ms on maps of fill lights or whole-map visibility.

## Visibility checks

- `python vischeck.py <map> <label> [camera ...] [--shots] [--frames]`: per camera, the map's networked props and brush
  entities the client has and draws under the visibility in force, with shots and frame times.
- `python cullcheck.py <label> [room ...] [--views] [--lights] [--ab]` (written for one house, Modern House): the same
  counts per room; `--views` also shoots the room and, with the client's vis locked there (`r_lockpvs 1`), the house
  from above: whatever is missing there was missing from the ray-traced scene. `--lights` compares the light manager on
  and off, `--ab` culling on and off, each against a repeat.
- The engine recomputes the visible set only when the view enters another cluster: after changing visibility settings,
  move the camera to another room and back before you judge or measure.

## Load time

Take it from the log: from the `map` command to the add-on's `created` line, on a quiet machine, cold and warm.
modern_house in the user's game, with hundreds of add-ons, took 92 s, and 30 s since ADRs 0238 and 0239. The package's
load overlay names the slowest Lua callbacks in its last line; `loadprof.py --no-restart` profiles the part of a load
that stalls. "Couldn't write cache/map_pack.bsp to mount embedded content!" is harmless.

## What to present

- The gallery and the pairs against the original and stock RTX (sent as files), named by region.
- Per region: what changed, what still looks wrong, and what was not checked (times of day, rooms you did not visit,
  multiplayer).
- The frame-time table with the noise, stock and remaster from one session; the cost of each feature from `abtest.py`
  when it matters.
- Hash coverage, the light count, the visibility counts, the load time.
- For a choice: the options with their measured trade-offs, the conservative one first.
- The ten Workshop screenshots, with the package.

Keep evidence frames whole: no cropping in place of the full frame (an enlarged inset beside it is fine).

## Workshop screenshots

Every map port ends with ten screenshots the user can post on the item's page (the user, 2026-11-21). The tour's cameras
check the map (eye height, a 90-degree lens, every region); these are framed for people. `workshop_shots.py`:

- **Views.** `tools/workshop_<map>.json`, `{name: {pos, ang, fov, player?, settle?}}`, about twenty candidates for ten.
  Start from the tour's best cameras and frame them: the eye lower over wet or glossy floors (26-58 units above the
  floor instead of 64), a narrower lens down long rooms (58-75 degrees), a few degrees of pitch, and in each the
  remaster's best (puddles, lit fixtures, mirrors, glass) or a landmark. The player stands at the camera by default, so
  a camera below eye height puts the body under the floor, out of the frame; `player` stands it elsewhere (a mirror).
- **Session.** Freeze the sky clock (`nativeloader_sky_time_passes 0`, `nativeloader_sky_hour 14`), hide the upscaling
  hint (`nativeloader_upscaling_hint 0`) and close the loader's update window (its `DFrame`, from Lua); `ready.py` and
  `settle.py 14` do it, `quit.py` puts the settings back. Draw every prop (`<prefix>_cull 0`). `shoot <map> [view ...]`
  holds each view 12 s, three times the tour's, and captures the window into `work/shots/<map>/workshop/` with a sheet.
- **Pick ten** by eye, one per region or feature: no blown-out sky, no black frame, nothing in front that fills a third
  of the frame, no HUD or hint. Look at the best one at 1:1 for noise.
- **Export.** `export <map> <view> ... [--out DIR] [--no-overlay]` writes them numbered in the order given (put the best
  first: it is the natural preview), 1920x1080 from the 4K capture, at the highest JPEG quality under 1 MB (Steam's
  limit for an item's images is believed to be 1 MB), into `docs/<map>_rtx/workshop/` with a sheet and into `--out`, the
  package's `workshop_screenshots` folder. It paints out an overlay's green FPS counter in the corner first; with
  `--no-overlay` it does not: use that for captures from the hidden desktop, where green leaves in the corner passed for
  a counter. Look at the corners.

Send them to the user with the package; they add them on the item's page themselves (`gmpublish` uploads only the icon).

### A package alone

A map's package must work with nothing but the map, the RTX package and Remix (the user, 2026-11-20: "the gma must be
standalone"). Two steps:

1. **Read the `.gma` itself.** workshop-content-pack's `check_pack.py` and `tools/gmapack`'s reader: every `@...@` path
   in its USD layers resolves to a file inside the package under its own mod folder (Remix's `AperturePBR_*.mdl` shaders
   are the only names from outside), every texture is named by a layer, and every model or material the add-on's Lua
   names is in the package, in the map's Workshop item or in the game's own VPKs (GMod ships Half-Life 2 and
   Counter-Strike: Source content).
2. **Run the map on the PoC with only the package's files.** Under the lock: save `client.vdf` and `server.vdf`,
   `links.py setup --no-dev` (every remaster's development links out, the map alone mounted), the RTX package's and this
   package's `.gma` in the config's `allow.local` (`install` or `config` with two `--allow-local`, or
   `helpers/set_pkg*.py`, which keeps the found config), launch, the add-on's `created` line, tour every camera, compare
   with the development build's tour, count Lua errors. Shoot a few cameras twice for the noise floor:
   cmdr_office_summer's 24 cameras stood 0.93 of 255 apart on average against a repeat's 0.75 to 1.72. The newest map's
   `helpers/final_*.ps1` runs all of it and puts everything back in its `finally`.

If a local package the config names no longer exists, the loader keeps its last deployment at every start
(`deployment.outcome=kept`, "allowlisted source ... is unavailable") and a new package never arrives: point the config
at one that exists. The package's folders stay deployed until the loader's next start without it: put the development
links back only after that, and as links (the fork's `deploy.py` replaces a link with copies).

An upload has checks of its own (`tools/av_check.py`, a start on the dev branch's copy; ADR 0399):
workshop-content-pack.
