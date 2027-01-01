# nativeloader_menu.lua

**Start here** is first in its category, immediately followed by **New effects**. Sandbox sorts the labels
while building the buttons, so the menu sets their docking order in `SpawnMenuCreated` and on a late load.
The IDs work in every language. Filtering and selecting a page still use its original button and label.

**Eye whites**, a page of its own in Rendering (the user's request of 2026-12-14, "please give its own tab"), registered
right after Model outlines as `nativeloader_eye_white_settings`: **Steady eye whites for imported characters**
(`nativeloader_eye_whites`), **Eye-white brightness** (`nativeloader_eye_white_brightness`, 0-200) and **Choose
eye-white materials** (`nativeloader_eye_white_materials`), each with its help line, as R10 and R12-D put them into
Model outlines (below). Model outlines keeps Hide outline meshes, Imported game PBR, Hide painted shadows and Solid hair.
Since the user's request of 2026-12-22 it also holds **Recalculate normals for RTX**
(`nativeloader_imported_model_normals`, off by default, [`nativeloader_imported_normals.lua`](nativeloader_imported_normals.lua.md)),
which sat under the import button of the Model Hotloader's window: like its neighbours it is about how imported models
look under RTX and acts at once on all of them, with no new import.
A move in the menu only: the settings, their defaults, the chooser and its saved choices are unchanged
([`nativeloader_eye_whites.lua`](nativeloader_eye_whites.lua.md) owns them). The page's label is the guide's heading
"Eye whites", already in every catalog. [`remix_settings_harness.lua`](../../../../../tools/tests/remix_settings_harness.lua.md)'s
`rendering_pages` checks both pages.

The fog preset also supplies the [Enhanced sky](../../nativeloader/enhanced_sky.lua.md) with its transmittance
colour, measuring distance, scattering albedo and anisotropy. The sky converts these to height fog on selection
or replay and brings the current look's fog back when cleared. In Enhanced the menu leaves the global volumetrics
switch to the player. The runtime decides how to combine near Remix fog with Enhanced mist.

R20-B adds **Show upscaling and frame generation hint at startup** immediately after the Frame
generation choice. The archived setting `nativeloader_upscaling_hint` (default on) belongs to
[`nativeloader_upscaling_hint.lua`](nativeloader_upscaling_hint.lua.md). Opening the panel does not
change it or any Remix option. The current native build lacks a live settings readout; the hint's
documented consumer stays silent until that optional interface exists. `cl_showhints 0` hides only its sandbox hint; the top-right notice (R22) still shows.
R20-C adds Blood as a category for the translated Blood and impacts panel. With the packaged screen
marker present, the Dynamic Toolgun Screen tracking tool and full settings move from Main / Render
to RTX Remix / Rendering, beside Toolgun screen. The additional `dts_settings` Utilities shortcut is
suppressed. The tool command, preview and thirteen-language controls are preserved. Other tools and
a standalone-only screen installation keep their existing locations. No duplicated panel is added.

R15 adds two checkboxes at the end of Model outlines, after **Choose eye-white materials** (so the
guide's picture of the panel's top stays right): **Hide painted shadows**
(`nativeloader_hide_painted_shadows`, default on) and **Solid hair** (`nativeloader_solid_hair`, default
on), each with a help line. [`nativeloader_imported_parts.lua`](nativeloader_imported_parts.lua.md) owns
both settings and acts only in RTX sessions
([ADR 0104](../../../../../docs/decisions/0104-painted-shadows-and-solid-hair.md)).

R14-H rewords the help lines in the guide's terms, keeping their meaning: Start here (the opening
line, the classic settings, the guard's help after its checkbox, the Alt+X note), Common Remix
settings (saving in Alt+X, the startup replay and the numeric override), Player models, Toolgun screen
and Model outlines. The
stability button is now **Performance and memory guide**, after the guide's page, and an unapplied
tier line points to that page. Labels, controls, ConVars and behaviour are unchanged.

R12-D registers **Choose eye-white materials** beside the eye-white brightness slider, invoking
`nativeloader_eye_white_materials`. The controller owns the translated material chooser and saved choices.

R10 adds the archived, live character controls beside Model outlines: “Steady eye whites for imported
characters” (`nativeloader_eye_whites`, default on) and “Eye-white brightness”
(`nativeloader_eye_white_brightness`, 0–200 percent, default 100). The companion eye-white controller
owns their transient runtime writes; this panel is present only in an RTX session. The checkbox
controls the automatic fallback; the slider also scales existing scene-adaptive PBR eye emission.

R6 adds an optional performance-tier help line to **Start here**. It reads
`garrysmod/data/native-loader/status.json` `activation.performance_tier` (interface I2), showing the
translated tier/source, adapter description, dedicated VRAM in MiB and the configuration/restart
instructions. Missing fields on older loaders, unreadable JSON, unsupported schemas and invalid
tiers show no line. Non-NVIDIA activation and absent/empty adapter descriptions also show no line
(T1 still writes a high/auto I2 object with empty hardware data in those cases). A medium/low tier
without a layer shows its loader-provided reason as **not applied**; high correctly has no layer.
Unknown memory/source values use explicit placeholders. It reads the report only when the panel
opens and never applies a tier or writes settings. The adjacent **Memory and
stability guide** button runs `nativeloader_stability_guide` to select that guide page directly.
These strings use the companion gettext catalogs; new translations are agent-written.

The maximum-bounce draft defaults to 12 and is bounded at 15, matching the runtime. It remains
an opt-in numeric override: opening the panel cannot replace the user's saved Remix setting.

Since ADR 0044, Remix's saved files take precedence at launch unless the player explicitly enables
`nativeloader_remix_reapply` (default 0). Changes made in this panel still apply immediately during
the session; use Remix's Save Settings in Alt+X to save them in its user layer. The panel shows its
retained override drafts, not live runtime values: the bundled GetConfigVariable reads only a file.

Numeric overrides have an explicit archived `<name>_enabled` flag, default 0. Their unbound sliders
are initialized and synchronized under a write guard. Only an enabled, valid numeric edit sends a
value. Existing numeric ConVars are retained but inactive until explicitly selected, because older
widgets could turn an empty sentinel into an archived zero. Zero remains valid for brightness and
purity; purity now matches Remix's 0–5 range. Draft defaults are 12 bounces, brightness 1 and purity 1.
An unset control displays this draft default without writing it. Invalid, non-finite and out-of-range
values are not sent. Choices and booleans also reject invalid archived strings.

`nativeloader_remix_reset` clears drafts, numeric selections and startup replay; it sends no synthetic
default to Remix. Its saved files take effect next start. The fog selection suppresses weather fog
only after the preset was actually applied, through the `NativeLoaderRemixFogOverride` hook.

Player models under RTX Remix / Rendering adds the archived rtx_pseudoplayer shadow toggle and
rtx_pseudoplayer_offset_z height slider (-32 to 64 units). The RTX fixes own `rtx_pseudoplayer`:
`cl_rtx_misc.lua` creates it with default 1 before this file runs, so the menu does not create it.
Turning the proxy on requests `rtx.playerModel.enablePrimaryShadows = True` through RemixConfig (a
change callback). At map start it is requested only with `nativeloader_remix_reapply` on, like the
other overrides: otherwise a shadow the player turned off in Alt+X and saved stays off
([ADR 0044](../../../../../docs/decisions/0044-remix-settings-persistence.md)). Height affects only
the proxy's render bones. Labels/help are in all six companion catalogs; user.conf is never written.

The companion's "RTX Remix" spawn-menu tab ([ADR 0022](../../../../../docs/decisions/0022-companion-rtx-session-guard.md)).
Client only; it runs in RTX sessions (the companion ships in the RTX-only package). Its text is
translated ([`../../nativeloader/i18n.lua`](../../nativeloader/i18n.lua.md), [ADR 0029](../../../../../docs/decisions/0029-companion-translations.md)):
labels are written as `L("...")`, or `N("...")` in tables and translated where they are shown; the
category names stay English inside, only their labels are translated. "Start here" ends with the
choice "Language" (`nativeloader_language`: same as Garry's Mod, or one of the seven languages, each
named in itself). Labels are kept within GMod's widths (about 100 pixels for a combo box, 114 for a
slider); what does not fit is a help line below the control (an option's sixth field).

- **One tab.** The RTX add-ons register their panels under four Utilities categories: "RTX",
  "RTX Remix", "RTX Remix - API Lights" and "Glass Rewrite Remixed". A wrapper around
  `spawnmenu.AddToolMenuOption` moves them, unchanged, into the tab under these categories:
  - "Rendering": Base Options, Performance, Surface materials (PBR), Auto-Categorization;
  - "Lights": Flashlight, Map, the wrappers, Entity Light HUD;
  - "Water and glass": RTX Water, Glass settings.

  Nothing in the add-ons' code changes. Panels of other add-ons stay where they are.
- **Start here:** opens the guide (`nativeloader_guide`), prints the status (`nativeloader_status`),
  applies the classic RTX settings (`nativeloader_rtx_defaults`), the guard switch
  (`nativeloader_guard`), and a note on Remix's own menu (Alt+X).
- **Remix settings:** common Remix options as menus and sliders:
  - the graphics preset, the upscaler, DLSS quality, frame generation and the indirect-lighting mode;
  - the most light bounces;
  - sky brightness (the map's own skybox only: `rtx.skyBrightness` scales the rasterised sky probe);
  - **fog** (`nativeloader_remix_fog`): Remix's own volumetric presets, the "Volumetric Visual
    Presets" of its menu (`rtx_global_volumetrics.cpp`), applied as its Apply button does
    ([ADR 0032](../../../../../docs/decisions/0032-real-moon-stars-eclipses-and-fog-presets.md)):
    `rtx.volumetrics.enable True`, `enableFogRemap False` and the preset's four values;

    | Choice | `transmittanceColor` | `transmittanceMeasurementDistanceMeters` | `singleScatteringAlbedo` | `anisotropy` |
    |---|---|---|---|---|
    | `default` (Remix default) | 0.999 | 200 | 0.999 | 0 |
    | `heavyFog` | 0.85 | 5 | 0.9 | -0.2 |
    | `lightFog` | 0.93 | 15 | 0.95 | -0.1 |
    | `mist` | 0.96 | 50 | 0.98 | 0.1 |
    | `haze` | 0.9, 0.85, 0.75 | 70 | 0.8 | 0.2 |
    | `dust` | 0.87, 0.73, 0.5 | 60 | 0.85, 0.75, 0.65 | 0.4 |
    | `smoke` | 0.87, 0.73, 0.5 | 20 | 0.85, 0.75, 0.65 | 0.6 |

    While one is chosen the sky's weather leaves the fog alone; "(leave to Remix)" gives it back to
    the weather (or, without one, to Remix's files at the next start). An option whose choice sets
    several Remix values carries the function that sets them (its seventh field);
  - post effects and tone-map purity.

  The sun and the clouds moved to "Sky and weather" ([ADR 0031](../../../../../docs/decisions/0031-physical-sky-time-and-weather.md)),
  and the weather presets set the fog unless a fog preset is chosen here. Saved values of the settings
  that left (`nativeloader_remix_fog_distance`, `_fog_anisotropy`, `_sun_elevation`, `_sun_rotation`,
  `_clouds`) are no longer applied.
- **Sky and weather:** a category of its own, after "Remix settings". Its panel is built by
  [`../nativeloader_sky.lua`](../nativeloader_sky.lua.md).

  How a value reaches Remix:
  - Each choice is saved as a client setting `nativeloader_remix_<name>`.
  - It is given to Remix when deliberately changed, and at session start (4 s after `InitPostEntity`)
    only if `nativeloader_remix_reapply` is enabled,
    through the RTX fixes' `RemixConfig.SetConfigVariable`, which writes into Remix's user layer.
  - With startup replay off, all settings load from Remix's files. With it on, empty choices and
    numeric overrides whose `_enabled` switch is off still leave the option to Remix's files.
  - `nativeloader_remix_reset` clears them all.
  - The option names and their numbers are the runtime's own: `rtx_options.h` and
    `rtx_graphics_preset.h` of the fork.

Moved RTX panels and the companion panels use `i18n.PreparePanel` so long translated slider/combo labels are shown above their controls. Other tabs retain their original builders.

Rendering also contains a translated Toolgun screen panel. Its Keep toolgun text sharp checkbox
controls `nativeloader_toolgun_screen` (default on); see [nativeloader_toolgun.lua](nativeloader_toolgun.lua.md).

Model outlines has a default-on suppression control (`nativeloader_ignore_outlines`: outline
materials of loaded models, by name). The runtime's front-cull shell rule is a separate, console-only
opt-in (`nativeloader_ignore_outline_shells`, default 0; [ADR 0059](../../../../../docs/decisions/0059-outline-shell-rule-opt-in.md)).
Both manage only the companion's nonpersistent native options; see [nativeloader_model_layers.lua](nativeloader_model_layers.lua.md).

R11 adds Imported game PBR to the character/model controls (`rtx_topbr_game_maps`, default 1).
The bundled fixes read existing local hotloader metadata; off retracts generated game-map entries.

Only in this machine's RTX starts ([ADR 0206](../../../../../docs/decisions/0206-rtx-a-removed-loader-left-removes-itself.md)): its first line of code returns when `NativeLoaderRTXStart()`, set by `!!!!nativeloader_engine_guard.lua`, says the loader did not activate RTX (a start through an off switch, a removed loader, files a loader left behind).

## Switching the renderer

The top of **Start here** and **Common Remix settings** share one client switch when
[the controller](nativeloader_renderer.lua.md) is available. Both pages read the last submitted
frame. Input and display sizes can differ. The frame generation label appears only after the
presenter confirms interpolation. The panel itself never writes a Remix preset to switch modes.

With the current controller, **Raytracing Enabled** in Alt+X and both spawn-menu checkboxes share
the same request. A switch stays pending until the controller confirms it. A failure sends the
player to the console for the cause and both checkboxes show the last confirmed choice again.

The status line waits for both the game view and the material family. It shows `DX9`
with the game shaders and `SM 3.0` once the runtime has observed a paired version 3.0
world draw on this visit. When the choice cannot follow at once the line says why: the 20
seconds between two switches on another player's server, with the time that is left, or a
poster that is still being made. In Source it says when MSAA keeps the chosen upscaler or
frame generator from working, and in VR that path tracing is all there is. The line is
read four times a second while the page is open. The help above it says that each switch
stops the game for a few seconds, and for longer with many add-ons. The setting and console
binding are unchanged.

A guest of a host whose package is older runs that host's controller, which knows nothing of
the game shaders. The line then leaves the material family out, which would never change.
If a Garry's Mod update kept the engine guard from its work, the start is not path traced
and the line asks for one restart, as the home page does.

The Post-processing page under Remix settings shares the master and flare controls with
Common Remix settings. It covers depth of field, autofocus, manual focus, motion blur,
colour fringing, vignette and bloom. The default is to leave each setting to Remix.
Opening the page writes nothing. The command nativeloader_remix_reset_post clears only
this page's saved choices for the next map start and leaves the global replay switch alone.

## Renderer profiles

A completed start sets `NativeLoaderRemixMenuReady`. On a server with a
matching menu, the private client replay leaves that menu, its option
wrapper and its saved-value callbacks intact. A host from before this mark
is told by its `PopulateToolMenu` hook, unless that menu runs in the server
view, where it cannot reach Remix. A guest without the host
menu still creates its local tab. See [ADR 0784](../../../../../docs/decisions/0784-one-audio-controller-per-listener.md).

Common Remix settings separates the persistent Vanilla (Source) controls from the existing RTX overrides. The Source selector, quality and frame generation lists and their reset use the [renderer controller](nativeloader_renderer.lua.md). The RTX list also exposes the five standard FSR quality levels. Clearing one set leaves the other intact. The help under the Source lists says what Follow RTX does: DLSS or FSR when RTX uses it, and no upscaler or anti-aliasing with any other choice there.
