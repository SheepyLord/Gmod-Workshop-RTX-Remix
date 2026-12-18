# requirements.lua

[ADR 0335](../../../../../docs/decisions/0335-the-minimum-specification-and-gmods-warnings-under-rtx.md): RTX Remix's
minimum specification in the main menu, and GMod's own warnings in an RTX start (the user's requests of 2026-11-29);
[ADR 0425](../../../../../docs/decisions/0425-texture-detail-raised-to-high-for-an-rtx-session.md): GMod's Texture detail
raised to High for an RTX session when it is below High, and a warning where it is not.

- **Where it runs.** In the menu realm of an RTX start, run once by the RTX client module (`gmsv_nlrtxclient_win64.dll`,
  [loader/client](../../../../../loader/client/README.md)) with the companion's other verified menu scripts, as
  [`disk_space.lua`](disk_space.lua.md). A start without RTX runs none of it: GMod's menu is then as GMod made it.
  GMod's menu files (`garrysmod/lua/menu/problems/*.lua`, Steam's) are never changed on disk: the script wraps their
  global functions and the Problems window's control table in memory.

## GMod's warnings in an RTX start

GMod's Problems window lists eight warnings in every RTX start, and the main menu's warning sign counted them. They
describe what RTX Remix does on purpose:

| GMod's warning (its id) | Why it shows under RTX |
|---|---|
| Pixel Shaders 1.4, Pixel Shaders 2.0, Vertex Shaders 2.0, HDR lighting (`#problem.no_ps14`, `#problem.no_ps20`, `#problem.no_vs20`, `#problem.no_hdr`; checked once at the menu's start) | The Remix runtime reports no shaders to Source (`d3d9.shaderModel = 0`), so Source draws fixed-function and Remix path traces it |
| DirectX level 80 (`mat_dxlevel`) | The level those capabilities give: `render.GetDXLevel()` is 80 under RTX |
| Specular reflections off, bump mapping off (`mat_specular`, `mat_bumpmap`; each with a Quick fix) | The RTX package's session settings (`cfg/nativeloader_session.cfg`, from the RTX fixes' `autoexec.cfg`): `mat_specular 0`, `mat_bumpmap 0`. The Quick fix would set them back to 1 |
| Multicore rendering on (`gmod_mcore_test`) | The same settings: `gmod_mcore_test 1` |

The script wraps GMod's `FireProblem` and `ClearProblem` (globals of `problems.lua`): these eight ids are not added to
`Problems`, the ones GMod raised before the script ran are cleared (GMod recounts the menu's warning sign), and GMod's
once-a-second checks keep them out. Every other warning (screen resolution, `voice_fadeouttime`, add-on conflicts, ...)
stays as GMod shows it, Quick fix included. What is left out, and GMod's own words for it, is kept while it holds (GMod
clearing one ends its record) and listed on the RTX Remix tab. A timer every five seconds wraps the functions again if
GMod's menu Lua was loaded again (`menu_reload`), which defines them anew.

## The RTX Remix tab

The script wraps the `Init` of GMod's `ProblemsPanel` control table (`vgui.GetControlTable`; `vgui.Create` merges the
table into each window it makes), so every Problems window gets a fourth tab, **RTX Remix**, after Lua Errors,
Problems and Permissions. The tab shows, as GMod's own problem groups look (dark rounded boxes, a coloured bar per
item), in fonts scaled by `ScrH() / 1080`:

- **Texture detail**, first: the line that this start raised it to High, or a warning where it stays below High (its
  own section below); nothing at High or Very High.
- **Minimum specification:** for the operating system, the processor, the memory and the graphics card, whether this
  computer meets the minimum (green), is below it (red) or could not be checked (yellow), what this computer has and the
  minimum. Below it, the warning (next section).
- **GMod's warnings while RTX Remix is on:** why the eight are left out of the Problems tab, and the ones left out in
  this start, in GMod's own words (GMod's language).

The tab's icon is `icon16/error.png` while one of its warnings is on, otherwise `icon16/monitor.png`.

## The warning (the user's choice of 2026-11-29: the tab only)

Below the minimum (any part below; a part that could not be checked never warns), the warning sits in the RTX Remix
tab, and no card opens over the main menu:

- **In the tab:** a red box, "This computer is below the minimum specification for RTX Remix" and that the hardware is
  not supported and RTX Remix is expected to break (crashes, missing images or very low frame rates), with a
  **Dismiss** button. Dismissed, a grey box says so, with **Show the warning again**. The parts above it stay as they
  are.
- **On the main menu's warning sign:** the warning counts one, at GMod's yellow (severity 1), until it is dismissed.
  GMod sends its count to the main menu through `pnlMainMenu:SetProblemCount(count, severity)` (`mainmenu.lua`, from
  `problems.lua`'s locals); the script wraps that panel's function to add the warning, and sends GMod's count again,
  made as `RecountProblems` makes it from the globals `ErrorLog` and `Problems`, whenever the warning changes. The
  five-second timer wraps a new main menu panel again.
- **Where the warning sign opens:** GMod opens the window on its Lua errors when there are any, else on its Problems
  tab; while the warning is on, the script's wrapper of `OpenProblemsPanel` (the global the menu's JavaScript calls)
  opens it on the RTX Remix tab instead of the Problems tab. Lua errors still come first.
- **Dismiss** keeps the parts that fall short in a menu cookie (`nativeloader.requirements-notice` =
  `dismissed:<parts>`, such as `dismissed:memory,graphics`; empty after Show the warning again): a computer that later
  falls short in another way, or in fewer ways, is warned again.

## Texture detail raised for the session (ADR 0425)

GMod's Texture detail (Options > Video > Advanced... > Texture detail) is the convar `mat_picmip`: -1 Very High, 0
High, 1 Medium, 2 Low. Above 0 the game loads every texture without the VTF flag `TEXTUREFLAGS_NOLOD` without its top
mip, so the Remix hash of each changes and every replacement keyed by a game texture's hash stops matching (map
remasters' materials and PBR, ToPBR's maps, the texture categories). GMod's own Problems window says nothing about it.

- **The raise.** At the script's start, before anything is counted, `GetConVarNumber("mat_picmip")` (a whole number cut
  towards zero, as the engine reads it; a value the menu cannot read counts as High) above 0 sends
  `RunConsoleCommand("mat_picmip", "0")`, once. The menu realm may (client Lua may not: GMod's list of refused commands
  in `client.dll` has `mat_picmip`, the menu's in `menusystem.dll` does not). The game saves Texture detail only when
  `mat_savechanges` runs, as its video options do when the player applies them, so the saved setting stays the
  player's and the next RTX start raises it again. The engine runs the command on its next frame: until then the raise
  is under way and nothing is counted; if the game is not at High after `RAISE_WAIT` (3 s), it failed.
- **The player's choice.** Any change after the raise is the player's and is never undone in that session. Their
  latest level in that session, when it is below High, is kept in the menu cookie `nativeloader.texture-detail-kept`
  (the level's number) and not raised at later starts while the game starts at that level; back at High or above, the
  cookie is emptied; another level below High is raised.
- **In the tab:** while this start holds it at High, the group **Texture detail** above the minimum specification has
  one green line, "RTX Remix set Texture detail to High for this session; your saved setting is unchanged.", and
  nothing is counted. Below High (a failed raise, the player's own level, a kept level) it warns: a red box with the
  level ("Texture detail is set to Medium" or "... Low", the game's name for 2 and higher), what breaks ("Below High,
  the game loads its textures at a smaller size, so RTX materials and the PBR of maps no longer match them."), where
  to change it ("Set Options > Video > Advanced... > Texture detail to High or Very High, then load the map again.")
  and its own **Dismiss** button; dismissed, a grey box with the level, the dismissed note and **Show the warning
  again**. At High or Very High without a raise the group is not there.
- **On the warning sign:** the warning counts one more while it is on and not dismissed, at GMod's yellow (severity 1),
  apart from the minimum specification's warning; the sign opens the window on the RTX Remix tab while either is on.
- **Dismiss** is kept for the level shown, in the menu cookie `nativeloader.texture-detail-notice` (`dismissed:medium`
  or `dismissed:low`; empty after Show the warning again): a player who goes lower later is warned again, one who comes
  back to a dismissed level is not.
- **Every second** (timer `NativeLoaderTextureDetail`), as GMod checks its own settings: a change of the level or of the
  raise (taken hold, failed, changed by the player) is counted at once, redraws an open RTX Remix tab (its view's
  `Refresh`) and prints a console line.
- **The words:** the option, its values and the menu path are the game's own in every language (GameUI's
  `GameUI_Texture_Detail`, `GameUI_High`, `GameUI_Ultra`, `GameUI_Medium`, `GameUI_Low`, `GameUI_Video`,
  `GameUI_AdvancedEllipsis`, and the main menu's `options`), so the translations name what the player sees in the
  dialog. A preview's sample computer leaves the Texture detail as it is.

## The minimum specification

As README.md's requirements (the user's of 2026-11-29; the user revised them in `README.md` on 2026-11-28):

| Part | Minimum | The check |
|---|---|---|
| Operating system | Windows 11, 64-bit | Windows' real version (`RtlGetVersion`): major 10 build 22000 or later (or a later major) |
| Processor | Intel Core i5-10600K / AMD Ryzen 5 5600X | At least 6 physical cores, and the named chips' generation or newer: AMD's CPUID family 25 (0x19, Zen 3) or later; Intel's Core generation from the brand string, the 10th or later (`i5-10600K`, `12th Gen ... i7-12700K`; Core Ultra and the Core 3/5/7 names count as later). An Intel name without a Core generation (Xeon, for instance) with 6 cores or more could not be checked |
| Memory | 16 GB | The installed total the firmware reports (`GetPhysicallyInstalledSystemMemory`) at least 15 GiB; when Windows cannot tell, the usable memory at least 13.5 GiB (16 GB less what integrated graphics take) |
| Graphics card | NVIDIA GeForce RTX 3060 8 GB Laptop GPU / AMD Radeon RX 6700 XT 12 GB, at least 8 GB of video memory | Some adapter meets both: at least 7 GiB of dedicated video memory (an 8 GB card reads about 7.8 GiB, a 6 GB card at most 6), and a model of that class or newer: GeForce RTX 3060 and up in the 30 series, any GeForce RTX of the 40 series and later, professional RTX cards (RTX A-series, RTX Ada, RTX PRO); Radeon RX 6700 and up in the 6000 series, RX 7600 and up in the 7000 series, RX 9060 and up in the 9000 series (which names its class in the third digit), Radeon PRO W alike. Below: the RTX 20 series, Quadro RTX and TITAN RTX (that generation), RTX 3050, GTX, GT and MX cards, Radeon RX 6650 XT and lower, RX 5000 and older, integrated Radeon graphics, Intel graphics and any other adapter. A later Radeon numbering could not be checked |

The card RTX Remix can use is the one shown: the first that meets the minimum, else one that could not be checked, else
the one with the most video memory (on the PoC the RTX 5090, not the processor's integrated Radeon). Sizes show as
people name them: whole GB, rounded up from a little under (32,187 MiB shows as 32 GB), MB below 1 GB, tenths for usable
memory.

**The facts** come from the RTX client module's menu API, `system()`: Windows' version and build, the processor's
brand string, vendor, family, model, physical cores and threads, the installed and usable memory, and each hardware
graphics adapter's name, vendor and dedicated video memory (DXGI). An older module has no `system`: then the loader's
start-up report gives the usable memory (`activation.memory.ram_mib`) and the largest NVIDIA card
(`activation.performance_tier`), and Windows and the processor are not checked.

## Text and console

- **The text.** English in `TEXT` at the top, marked `N"..."`; product names (the tab's name, the minimum chips and
  cards, "Windows 11") stay as they are. Its translations are in `companion/i18n/<language>.po`
  (`tools/companion_i18n.py update`). The language follows the companion's saved `nativeloader_language`, else
  `gmod_language`, as the other menu scripts read them; GMod's left-out warnings are in GMod's language.
- **Console:**
  - `nativeloader_requirements` prints this computer's facts, each verdict, the warning's state, the Texture detail
    (`texture detail mat_picmip <n> (<name>)`, then what this start did: `raised from <n> (<name>) for this session`,
    `being raised to High for this session`, `could not be raised to High`, `kept at the player's choice` or
    `changed by the player after the raise`, then `no warning`, `warning on the warning sign` or `warning dismissed`),
    the warnings left out and what GMod's own Problems tab lists by id (`GMod's problems: ...`);
  - `nativeloader_requirements_reset` counts both warnings again after Dismiss and forgets a kept Texture detail, so
    the next start raises it;
  - `nativeloader_requirements_open [problems|gmod]` opens the Problems window on its RTX Remix tab, with `problems` as
    the main menu's warning sign opens it (Lua errors, else the warnings' tab, else GMod's Problems tab), with `gmod` on
    GMod's own Problems tab;
  - `nativeloader_requirements_preview [dismiss|off]` shows a sample computer below the minimum in every part
    (Windows 10, a Core i5-8400, 8 GB, a GeForce GTX 1660 SUPER with 6 GB) instead of this one, to look at the layout
    and translations: it closes an open Problems window, so the warning sign shows the sample's count, and the sign (or
    `nativeloader_requirements_open problems`) opens the window on the tab with its warning. `dismiss` clicks the
    sample's Dismiss, as its button does. Neither keeps anything; `off` (or the next start) ends it and leaves the real
    state as it was (`NativeLoaderRequirements.Preview(mode)`).
- One line goes to the console at the start: the facts, the verdicts, the warning's state, the Texture detail, the
  warnings left out and GMod's own problems; another whenever the Texture detail or its raise changes.

Tested by [`tools/tests/test_requirements_notice.py`](../../../../../tools/tests/test_requirements_notice.py.md) (the menu
realm under LuaJIT) and the module's `system` by `loader/client/tests/test_system_facts.cpp`.
