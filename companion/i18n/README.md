# Translations of the companion

The RTX Remix tab of the spawn menu, the RTX Remix guide (`nativeloader_guide`) and the package
update notice can be shown in Simplified Chinese, Traditional Chinese, Japanese, Korean, French and
Russian ([ADR 0029](../../docs/decisions/0029-companion-translations.md)). The language follows
Garry's Mod's own (`gmod_language`, the game's language option). "Start here" in the RTX Remix tab has
a "Language" choice that sets another one (the client setting `nativeloader_language`: empty, `en`,
`zh-CN`, `zh-TW`, `ja`, `ko`, `fr`, `ru`).

Labels must be short: GMod gives a combo box label about 100 pixels and a slider label about 114
(Tahoma 13). A label that does not fit is cut off, so the tab keeps labels short and puts the rest on
a help line below the control.

Console output stays English: it goes into bug reports. The labels of the other RTX add-ons in the tab
are theirs and are not translated here; the labels of Remix's own menu (Alt+X) are translated in the
runtime ([the runtime's `i18n` folder](https://github.com/SheepyLord/dxvk-remix-gmod)).

## Files

| File | What |
|---|---|
| `nativeloader.pot` | The English text, taken from the companion's Lua. Generated: do not edit |
| `zh-CN.po`, `zh-TW.po`, `ja.po`, `ko.po`, `fr.po`, `ru.po` | One UTF-8 file per language: each English `msgid` with its `msgstr` |

[`tools/companion_i18n.py`](../../tools/companion_i18n.py.md) makes and checks them, and the RTX
package's build ([`package_fixes.py`](../../tools/package_fixes.py.md)) puts them into the add-on.

## Reviewing and editing a translation

Edit the language's `.po` file in any text editor (UTF-8) or a PO editor such as Poedit. An entry:

```po
#: nativeloader/lua/autorun/client/nativeloader_menu.lua:105
msgid "Use the classic RTX settings"
msgstr "使用经典 RTX 设置"
```

- `#:` is where the text is in the companion's Lua (`companion/nativeloader/lua/...`).
- Change `msgstr` only. `\"` is a quote and `\\` a backslash: file paths such as
  `native-loader\\config.json` keep their doubled backslashes.
- An empty `msgstr` shows the English. `#, fuzzy` above an entry also keeps the English until you
  remove the flag.
- `#, c-format` marks text with a `%s`: keep it, once.
- Keep console commands, file names, key names and product names (DLSS, XeSS, ReSTIR GI) as they are.

Then check the files:

```powershell
python tools\companion_i18n.py check
```

It names the file and line of any problem, for example
`error: companion\i18n\fr.po:12: printf conversions [] must match the English ['%s']`. The next RTX
package built from this repository (a commit on `main` publishes it, [AGENTS.md](../../AGENTS.md)
rule 5) carries the edited text; no Lua changes.

## When the companion's text changes

Text the companion shows is written in its Lua as `L("...")` (translated where it is shown) or
`N("...")` (marked only, translated later where it is drawn). After changing such text, run

```powershell
python tools\companion_i18n.py update
```

It rewrites `nativeloader.pot` and merges it into every `.po`: translations of unchanged text stay,
new text comes in untranslated, and text no longer used is dropped (the command says how many
translations that dropped).

## Release checks

`check` and package `build` now require complete catalogs: missing, blank, fuzzy, duplicate or
unreviewed English entries fail. Use `--allow-incomplete` only for local translation drafts.
The [bundled interface catalogs](addons/README.md) are a separate namespace and are embedded in the
same generated Lua file. Long RTX slider and combo labels receive a full-width line above the control.

## Enhanced sky

The ground colour round (ADR 0302) adds **Ground colour** and its help line in the Enhanced sky editor's Light and
mist section. Claude translated both for the six languages with the catalogs' terms for the horizon and for colour
("Cloud colour"). Human review is pending.

Task NC revises the Sky page, Night sky editor and guide for the shared image, lunar glow, shooting stars,
solar eclipse and the **Real stars** choice. Codex translated the fourteen new or revised messages for all
six languages using the catalogs' existing star, moonlight and airglow terminology. Human review is pending.

Task H adds the shared Mist slider's help and updates the help for the map Off choice. Both use the existing
Mist and Off labels. The six catalogs were written in UTF-8 and checked for question marks absent from the
English. The two new translations per language await human review.

Task E3 adds **Haze darkness** and its help line with the 0.1, 1 and 3 examples. The six translations
use the terms from the adjacent haze controls and await human review.

Task E2 replaces the haze-density help and adds the lamp-glow checkbox, its help and five look names.
All eight new messages are translated in the six catalogs and await human review.

Round 2 adds the Enhanced sky editor's control labels and help, look management, four built-in look names and
the shared Moon controls. All six translations were written by Codex. Human review is pending.

The Enhanced sky round adds eight messages to the companion catalogs. They use the existing terminology for
the RTX sky, the night sky editor, eclipses and the horizon. Codex translated the six catalogs. Human review is pending.

## R6 T3 translation review

The R6 messages for the performance-tier line/source placeholders, the **Memory and stability**
guide page and its Start here button, including the independent-review fixes, are **agent-written
by Codex and not yet human-reviewed** in all six non-English catalogs (`zh-CN`, `zh-TW`, `ja`, `ko`,
`fr`, `ru`). The English source and POT supply the seventh language. Review the technical advice
and UI terminology as well as wording; preserve paths, configuration values, console commands and
printf conversions. `companion_i18n.py update` drops agent-written `#.` comments when regenerating
catalogs. This durable note records provenance until a human review is recorded. The fix pass also
corrected Russian Start here references to **С чего начать** and tier adjectives to masculine
**Высокий / Средний / Низкий**, agreeing with **Уровень**.

R11's Imported game PBR checkbox/help translations are agent-written and not yet human-reviewed
in all six non-English catalogs. English supplies the seventh language.

R14-H rewrote the guide (`guide_pages.lua`) and reworded help lines of the RTX Remix tab, the Sky and
weather panel and the eye-white chooser. Its new and changed English messages were merged in
untranslated (they show in English meanwhile); their translation and a text check are R14-T's (Codex),
and `check` and the package build fail until then. Unchanged messages kept their translations.

R28 added three messages to the guide's Performance and memory page ("When add-ons slow the game": the
`nativeloader_lag_report` command and why post-processing add-ons' repeated screen reads are stopped). Their
translations in all six catalogs are agent-written by Claude and not yet human-reviewed; the console command, the
file names and `nativeloader_guard_readbacks 1` are kept as they are.

VR-V1-E adds the VR category/page, start/exit/status messages, GPU warning, frame measurements and wrist HUD
labels. All 44 new messages in each of the six non-English catalogs are machine translations written by Codex
and await human review. The English source is authoritative. UTF-8 round trips and printf conversions were
checked; preserve `nl_vr_*`, the product names, dimensions and units when reviewing.

VR-V2-M adds 40 page/panel messages per language, agent-written by Codex and awaiting human review.
`vr_ui_catalog.py` reproduces them from ASCII-escaped data using the UTF-8 catalog writer, checks for lost
characters and validates complete catalogs. Existing translations are retained.

VR V8 adds seven page messages (the Frame generation switch's help, the Auto help naming its rate, four Motion
Smoothing status lines and the grab help line) and drops the old Auto help line. Their translations in all six
catalogs are agent-written by Claude and not yet human-reviewed; "Frame generation" reuses the existing entry, and
SteamVR's menu path is given in each language's SteamVR words.
ADR 0206 adds two messages, the chat notice of the clean-up of a removed loader's files
(`autorun/server/nativeloader_leftovers.lua`). Their translations in all six catalogs are agent-written by Claude and
not yet human-reviewed; the path `bin/win64/winmm.dll` is kept as it is.
ADR 0208 adds six texts to the bundled add-ons' catalogs (`addons/`): the RTX flashlight's Automatic Brightness section
(the heading, the switch, its help line, Strength, Normal Distance, Max Boost). ADR 0209 adds nineteen keys to the
character motion importer's own catalog (`sh_core.lua` in its part, not here), in all eight of its other languages
including Arabic and Spanish. Both sets are agent-written by Claude and not yet human-reviewed; the unit K and
the ranges are kept as they are.
ADR 0217 adds eleven messages, the main menu's note on PBR for maps and its card (`menu/pbr_note.lua`). Their
translations in all six catalogs are agent-written by Claude and not yet human-reviewed; "Workshop" stays in English
as in the other notices, and the spawn menu's Utilities tab takes each catalog's existing word for it.
ADR 0459 names both of the loader's files, `winmm.dll` and `wsock32.dll`, in the texts for a game whose loader is gone or
incomplete: eight texts changed and three new ones, by Claude in all six catalogs and not yet human-reviewed. The two chat
lines must stay within 255 bytes (`Player:ChatPrint`); the Russian ones are the longest.
GitHub issue 6 (ADR 0212, 0213) renames the RTX fixes' ToPBR page Map and prop PBR (ToPBR) and adds seven add-on
messages (that page, the Auto-Categorization page's rtx.conf line and World Geometry help), one line in the Imported
game PBR panel's own table and one guide message (Rendering). Their translations in all six languages are
agent-written by Claude and not yet human-reviewed; the path rtx-remix/mods/~gmod_topbr and rtx.conf are kept as they
are. Nine add-on messages of the old ToPBR and World Geometry help left the catalogs.

ADR 0214 and 0215 add fifteen messages to the load overlay (`menu/loading_status.lua`): the line after the engine's
load, what the main thread is doing (RTX Remix, add-on scripts, the spawn menu, game files), the Workshop's work and
the estimate ("about %s s left", its rough and minute forms, "Taking longer than usual", the line without an
estimate). Their translations in all six catalogs are agent-written by Claude and not yet human-reviewed. They are
short because the overlay gives each one line; "Workshop" stays as the other messages keep it (创意工坊 in zh-CN), and
the spawn menu and add-ons use the catalogs' own words.
ADR 0207 adds two messages, the Sky and weather panel's Moon by day slider and its help line. Their translations in all
six catalogs are agent-written by Claude and not yet human-reviewed; the phase names reuse the catalogs' own (First
quarter, Waxing crescent). The runtime's two new menu entries (Daytime Brightness and the option's description, patch
0090) are likewise agent-written in the runtime's catalogs.
ADR 0227 adds 31 messages, the Night sky editor's page (its title, the layer and moon labels, the help lines, Go to
night and Reset the night sky) and one help line on the Sky and weather panel that points to it. Their translations in
all six catalogs are agent-written by Claude and not yet human-reviewed; they reuse the catalogs' own words for the
night sky, the night sky image, the simulated stars, the moon and Time passes. French keeps "Constellations" (in the
script's `UNCHANGED` table).
The main menu's NikNaks note (`menu/niknaks_note.lua`) adds three messages: its title, its line and **Open NikNaks**
(**Hide** and **Don't show again** are the PBR note's). Their translations in all six catalogs are agent-written by
Claude and not yet human-reviewed; "Workshop" is written as in the PBR note (创意工坊 in zh-CN, 工作坊 in zh-TW, the
English word elsewhere), and NikNaks and Nak2 stay as they are.

The switch **Recalculate normals for RTX** came to the companion from the Model Hotloader's catalogs on 2026-12-22: its
label is theirs, its help line and the guide's question and answer are new. All four texts in all six catalogs are
agent-written by Claude and not yet human-reviewed.

The guide's page **Things to try** and its new texts on water, glass, Life and Feelings and bullet holes (2026-12-24) add
or change 88 messages. Their translations in all six catalogs are agent-written by Claude and not yet human-reviewed;
the names of pages, menus and switches are the add-ons' own in each language, which
[`test_companion_guide_labels.py`](../../tools/tests/test_companion_guide_labels.py.md) checks.
