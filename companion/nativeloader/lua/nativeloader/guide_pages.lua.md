# guide_pages.lua

The Character menu instructions distinguish waking, reviving and standing. The captions under
`try_menu.jpg` give the current State and Behaviour paths. The picture shows the previous layout.

2026-12-30: Things to try has the section **Bend the light** (`try`, `bend`) with a picture from gm_construct's hangar: a rainbow from a prism, a
magnifying glass in the sun, a prop turned into ice, a flashlight through a glass ball.

2026-12-28: the tab's section Remix settings says what the switch between path tracing and Vanilla (Source) does, that it stops
the game for a few seconds, longer with many add-ons, and which settings belong to Source alone. The legend names the button Clear RTX overrides. Its
pictures (`start_here.jpg`, `remix_settings.jpg`, `tab_overview.jpg`) still show the panel without the switch.

The spawning instructions explain the lifeless default for ragdolls and where to give one life. Things to try covers the use key at close range. Characters explains capturing an expression with Face Poser and resuming it, as well as the difference between pickup and impact reactions after death.

2026-12-24, evening: "Where the switches are" names the page **New effects** first and has a button that opens it.
2026-12-25: the active ragdoll is on by default and stands in the guide: an item of Things to try, the section **Falling and getting up**
(`characters`, `active`) with what follows a deadly hit in three plain sentences, and two questions in Troubleshooting. What it says of
the time that takes names only the group on the page Life and Feelings, not its numbers.

2026-12-24 adds the page `try` (**Things to try**) behind Welcome: what to do with the water, the glass and the imported characters,
in the player's words, and where each of their switches is. Every sentence on it can be tried without the console but the tip about the
game's own gestures, for which the game has no other way. Water and glass, Characters (**Life and Feelings**, **Falls and bullet
holes**) and two questions in Troubleshooting follow the settings of that day, and the tab's list has its groups Blood and VR. What a page
or a menu is called there is held to the add-ons' own texts, in every language, by
[`tools/tests/test_companion_guide_labels.py`](../../../../tools/tests/test_companion_guide_labels.py.md).

The Sky and weather legend distinguishes the shared night sky image, Enhanced's real stars and Standard's
simulated stars. Both source choices are on the Night sky editor page.

R26 adds the Sky and weather picture's legend entry for No horizon, the panel's new checkbox under
Sky: badge 2 of `sky_weather.jpg`, recaptured with it, between Sky (1) and the eight entries after it
(now 3 to 10). No page ids or links change.

R20-B updates the sky caption and paragraph: time passes by default, a whole day takes 20 real
minutes, Time passes stops the clock, and Day length (min) changes its speed. The text also keeps
the map sky add-on ownership exception explicit. No page ids, picture assets or links change.
R20-C adds two paragraphs under Rendering on the RTX-tab page: the moved Dynamic toolgun screen
and entity-tracking tool, and Blood / Blood and impacts, including stock fallback and explicit
decal clearing. Both are in the companion's six catalogs. The sky text is unchanged by this task.

The pages of the in-game RTX Remix guide, as data. [`../autorun/client/nativeloader_guide.lua`](../autorun/client/nativeloader_guide.lua.md)
includes it and draws them; it returns `{ pages = { ... } }`. No hooks, no files, no console commands.
The server sends it to clients with the translations ([`../autorun/nativeloader_i18n.lua`](../autorun/nativeloader_i18n.lua.md)).

Every text a player reads is written `N("...")` (one Lua string literal on one line), so that
[`tools/companion_i18n.py`](../../../../tools/companion_i18n.py.md) `update` puts it into the catalogs
in `companion/i18n`; the guide translates it with `L` when it draws the page. JSON examples are plain
long strings and stay untranslated.

## Pages, in their order

| `id` | Title | What it covers |
|---|---|---|
| `welcome` | Welcome | What runs; the three places (the RTX Remix tab, Alt+X, the guide), with the spawn menu pictured; first steps; the words used (path tracing, DLSS, frame generation, graphics preset, PBR, Remix mod, Remix API, VRAM) |
| `try` | Things to try | Making a splash and standing on the water; breaking windows; meeting an imported character; its voice and temper (the right-click menu); listening; where the switches are, with links to their sections |
| `tab` | The RTX Remix tab | The tab's groups, pictured, then one section per group: Start here, Remix settings, Sky and weather, Rendering (Base Options and Performance pictured), Lights (Flashlight pictured), Water and glass (RTX Water and Glass settings pictured) |
| `remix_menu` | The Remix menu (Alt+X) | The simple menu and the developer menu, pictured; keeping changes (Custom first, View Changes, the two Save buttons, pictured); the Migrate button; the preset and the loader's tier |
| `characters` | Characters | Importing with the Model Hotloader and spawning, pictured; loading on first use; Life and Feelings, pictured; falling, getting up and what follows a deadly hit (the active ragdoll); falls and bullet holes, and how to turn them off; automatic PBR for game characters and manual choices (Imported game PBR, pictured); eye whites (Rendering > Eye whites and the chooser, pictured); painted shadows and solid hair (R15); motions |
| `memory` | Performance and memory | What a computer needs; the performance tier and the memory profile; choosing them in `config.json` (the complete example); tips for 8 GB / 16 GB; reading memory; after a crash |
| `troubleshooting` | Troubleshooting | `nativeloader_status`; symptoms and what to do; the files to look at; turning RTX off; the game window |

`nativeloader_stability_guide` opens `memory`. Section ids (each heading's `id`) are what
`nativeloader_guide <page> <section>` and the `link` items open.

## Items

| Item | Shown as |
|---|---|
| `{ "h", text, id = section }` | A heading; with an `id` it is listed under its page in the navigation |
| `{ "p", text }` | A paragraph |
| `{ "steps", text, ... }` | Numbered steps; an entry may be `{ text, when = ... }` |
| `{ "list", text, ... }` | A list; entries as in steps |
| `{ "image", path, legend, ... }` | A picture from `materials/`, with its legend: entry *n* explains badge *n* in the picture. The numbers are drawn, so they need no translation |
| `{ "term", word, meaning }` | A word and what it means |
| `{ "q", text }` | A symptom (bold), followed by a paragraph saying what to do |
| `{ "tip", text }`, `{ "warn", text }` | A note, a caution |
| `{ "code", literal }` | Text shown as it is |
| `{ "button", label, command, ... }` | A button that runs the console commands |
| `{ "link", label, page, section }` | A button that opens another part of the guide |

Any item may carry `when`: `"r6"` (the loader reports a performance tier: 0.11.0 or later), `"legacy"`
(it does not), `"r13"` (it reports a memory profile: 0.13.0 or later) or `"pre13"` (it does not). The
guide reads that from `garrysmod/data/native-loader/status.json` at every opening, so an older
`winmm.dll` is never told to write a configuration key it would reject.

## Pictures

No picture shows an imported game's character that the package does not bring: where one is needed it is Linlong, who comes with the
Model Hotloader (`imported_pbr.jpg` and `eye_whites.jpg` are older). She is never shown hurt.

The pages of the RTX Remix tab are taken in a screen of 1920x1080 at the spawn menu's own width, as a player sees them. A page longer than
the screen is laid together from several screens where they meet, and is shown in two columns where one would be too high for the guide:
`new_effects.jpg`, `glass_settings.jpg` and `rtx_water_effects.jpg`. RTX Water's page fills three pictures (`rtx_water.jpg`,
`rtx_water_bodies.jpg`, `rtx_water_effects.jpg`), Life and Feelings two (`life_settings.jpg`, `life_after.jpg`). `active_settings.jpg` is the
upper part of Dynamic Active Ragdoll, `try_menu.jpg` the right-click menu of a ragdoll.

Each picture's badges are drawn by [`tools/guide_annotate.py`](../../../../tools/guide_annotate.py.md)
from the spec in `tools/guide_pictures.json`; the number of badges there equals the number of legend
entries here, which [`tools/tests/test_companion_guide.py`](../../../../tools/tests/test_companion_guide.py.md)
checks.

GitHub issue 6 ([ADR 0212](../../../../docs/decisions/0212-topbr-kept-and-publishes-past-unreadable-mods.md)): the
Rendering list names the fixes' renamed page (now Surface materials (PBR)), and no longer says it needs a map reload.

The settings guide names the Post-processing page and the effects it controls.
