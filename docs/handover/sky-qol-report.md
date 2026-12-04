# The weather and the sun at night, and the user's QoL report of 2026-12-03

The user's four items of 2026-12-03, after confirming the spawn menu's Derma errors were gone (ADR 0332):

> 1. The weather setting in Sky and weather does not do anything, make it link to the "start from" dropdown in the
>    Enhanced sky editor setting. Rename the "Start from" to "Preset weather"
> 2. In field game, with RTX for gm construct, the map is lit at night by the map's default sun. This is linked to
>    https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/22
> 3. The diagnostics shows the main branch as "unknown branch"
> 4. We had worked on this before, but currently the problems menu does not have a description saying the 8 issues are
>    not a problem (or hiding the 8 issues shown).

Done by Claude on the branch `sky-qol` (items 1 and 2, package only), the local branch `loader-diagnostics-main`
(item 3, a loader change awaiting the user's approval) and, for item 4, an Opus subagent on the branch `problems-tab`
that brought the uncommitted 2026-11-30 work onto `main` ([requirements-report.md](requirements-report.md)).

## 1. Weather and Preset weather (ADR 0333)

**Cause.** In the Enhanced sky the clouds and air come from the weather or, with **My own look** on, from the Enhanced
sky editor's controls. Any edit in the editor and every **Start from** pick turned My own look on, and from then on
`E.selectWeather` kept the own look across a weather change: the Sky page's Weather changed only the rain, snow and
sand. With My own look off, the controls kept their last look, so the first edit made the clouds jump to it.

**Change.** Start from is **Preset weather**, the same choice as the Sky page's **Weather**
([ADR 0333](../decisions/0333-the-weather-setting-and-the-editors-preset-weather-are-one-choice.md)). A weather chosen on
either page sets `nativeloader_weather`, its look fills the editor's controls (written as the editor's own), My own
look turns off and the sky changes to it; the weather the sky already has, chosen again, and **Reset to current
weather** do the same, and "(leave to Remix)" turns the own look off too. A choice made in the editor blends in two
seconds, as its looks do; the Sky page's in **Weather change (s)**. The built-in and saved looks stay below the
weathers and fill the controls as the player's own look. The box shows what the sky shows. Three new texts in the six
languages; the old Start from texts are gone.

## 2. The map's sun at night (ADR 0334, GitHub issue 22)

**Causes.** Two lights stood in for the map's sun:

- With Remix API lights (the light updater off: the 64-bit game's default, and since ADR 0329 again on the public
  branch, where the user's game had it forced on until that day), the RTX fixes' map lights (Light2RTX) turn the
  map's `light_environment` into a distant light of the map's direction and brightness, at every map start. Nothing
  tells it the time: at night it lights the map, by day it is a second sun beside the RTX sky's own. This is the
  issue's case (only the RTX Remix item enabled).
- gm_construct RTX (the user's item; its installed Lua equals its fork source) follows the companion's clock by watching
  `RemixConfig.SetConfigVariable` for `rtx.atmosphere.sunElevation`/`sunRotation`. The Enhanced sky (the default since
  2026-11-26) sends its sun as `rtx.atmosphere.numos.*` only, so the remaster kept its own 40-degree afternoon: its
  haze sun, a distant light along the mapper's sun, stayed lit all night and its night lights never came on. This is
  the user's field case (the remaster clears Light2RTX's lights at its start and three times in its first minute).

**Change** ([ADR 0334](../decisions/0334-the-rtx-sky-keeps-the-maps-sun-dark-at-night.md)). While the companion shows the
RTX sky it mutes the map lights' environment light for the session (`Light2RTX.SetEnvMuted("nativeloader_sky", true)`,
the per-asker mute the RT light tool's distant light already used); the map's own sky, or a map add-on's, lifts it.
Under Enhanced it also sends its sun on the Standard sky's two options, which the runtime does not draw from there
(`RtxAtmosphere::updateFrame` returns before `syncDistantLights` outside the Standard sky mode). `nativeloader_sky_status`
says whether the map lights' sun is muted.

## 3. "unknown" in the diagnostics (loader branch, not merged)

GMod's `BRANCH` is "unknown" on its default branch: its own menu names a branch only when it is not
(`html/menu.html:40` of build 27124575). The diagnostics panel is the loader's own (`loader/proxy/ui/mainmenu.js`,
compiled into `winmm.dll`), so the label cannot change without a loader release. The fix (the panel says "main" for
"unknown"; other branches keep their names) is commit `1db57e8a` on the local branch `loader-diagnostics-main`, with a
check in `menu_diagnostics_harness.js` that fails without it. Not merged, pushed or released. The user's answer:
"Bookmark it and release in the loader update in the future, currently the main label is not causing any issue." It
is listed in the ROADMAP's row of bookmarked changes for the next loader release.

## 4. The Problems window

The 2026-11-30 work (GMod's eight warnings left out of the Problems window in RTX starts and an RTX Remix tab with the
minimum specification, the user's "Tab only") had never been committed. An Opus subagent brought it onto today's
`main` as ADR 0335 (commit `eddf49bd`, the RTX client module rebuilt with its `system()` facts) and checked it in a
copy of the public build 27124575; it was merged with this round's work for one publish. See
[requirements-report.md](requirements-report.md#brought-onto-main-2026-12-03).

## Evidence

- **Tests.** `test_companion_sky.py`, 69 tests, two of them new: with a stand-in Light2RTX, the RTX sky (Enhanced and
  Standard) mutes the map lights' sun under its own name; the map's own sky, a fixed add-on sky and an add-on that
  claims the sky later lift that mute; another asker's mute stays; a reloaded library is asked again; under Enhanced
  the night and noon sun also go out on `rtx.atmosphere.sunElevation`/`sunRotation`, equal to the NUMOS sun. The
  editor harness drives Preset weather and the Sky page's Weather through the real panel code. Five deliberate breaks
  of the change (the mute, the Standard sun options, following a new weather, ending an own look with the same weather,
  the editor's quick blend) each fail a test. `companion_i18n.py check`: 984 texts in each of the six languages.
- **A test copy of the x86-64 build** (27102206, outside the Steam library, the issue's branch) with the package built
  from `sky-qol` (`0.0.0-dev.20261204001008+e94c1341`), gm_construct, single player, a scratch probe; brightness is the
  mean luma (0-255) of each screenshot, the same camera for each pair; evidence in `out/skyqol/ev` (not tracked).
  - **Light2RTX's sun** (runs a1, a2, b1): Light2RTX made 137 lights, the map's sun among them (`light_environment`,
    brightness 560; radiance about 1.2, 1.1, 1.0 unmuted, `rtx_api_map_lights_debug_env`). The companion muted it at the
    map's start, before Light2RTX made it, so it was made dark (`map lights' sun: muted for the RTX sky`). Made unmuted,
    as the old package left it, the map at 23:00 measured **122.1** (lit like day); made muted, **6.1** (b1). The mute
    also reaches a light that already exists (the companion's case when it takes a map add-on's sky over later):
    through Light2RTX's update path alone, the same camera went from 54.8 to **112.9** unmuted and back to **54.1**
    muted (c1). Run a2's toggles showed no change because its views were not lit by that light.
  - **gm_construct RTX's haze sun** (run b1, the user's item deployed beside the package): with the fix, at 23:00 the
    remaster read the companion's sun (-25 degrees), its night level 1, its haze sun gone; with the companion's Standard
    sun writes blocked (the old package's behaviour) it held its 40-degree afternoon and the haze sun was made again:
    the same camera measured **110.8** against **5.9**.
  - **The real pages** (runs a2, b1, Derma panels built in a frame and driven through their boxes): Preset weather
    picked Overcast, then the Sky page's Weather picked Rain; each time the weather setting followed, the editor's
    controls took that weather's values (cloud density 25, then 30), My own look stayed off and both boxes showed the
    weather. An edit then turned My own look on and the box showed "My own look"; Rain chosen again ended it (density
    30 again). Screenshot `b1/shot-15-pages_editor_overcast.png`.
  - **GMod's convar callbacks** (a2): `ConVar:SetString` runs a Lua convar's change callbacks at once, a
    `RunConsoleCommand` change in the next frame. A convar-bound check box's first frame echoes the value it saw through
    the console, which undid a probe's edit made in the same step the panel was built (a1); a player cannot hit this.
  - Afterwards the loader was uninstalled from the copy, its saved settings put back, and the copy verifies against
    build 27102206's two depot manifests (2,878 files, nothing missing or changed, no extra file in `garrysmod/addons`
    or `bin/win64`). The PoC and the user's field game were not used (another session held the PoC; the user's game was
    running).

## Published

After the merge with the Problems window's work, the full Release gate passed (conventions, CTest 63/63, Python 29 + 29
+ 2,624 tests, "All checks passed"), and the combined package was checked in a copy of the public build 27124575:
RTX active with it, "menu scripts 9" (the Problems window's script among them), the map lights' sun muted for the RTX
sky, a weather chosen after an own-look edit followed (own look off, cloud density 9 to 25), no Lua error; the copy
was uninstalled and verifies against that build's manifests. Pushed to `main` as `94949052` and published as
`0.0.0-dev.20261204005643+f5884e8c`, content digest `069550351dbbaf11…`, the digest of the build checked in the game.

## Not done or not verified

- **The user's own game.** The fixes reach it with the next package; nothing was run in it. Their field case (the
  remaster's haze sun) was reproduced with their installed item in the test copy, on the x86-64 build, not on the
  public build 27124575 their game runs (the sky's Lua is the same on both).
- **The diagnostics label** waits for the next loader release (bookmarked at the user's word).
- **Light2RTX's sun under the map's own sky** keeps the map's own brightness and direction, as before: the map's own sky
  is the player's choice of the map's look.
