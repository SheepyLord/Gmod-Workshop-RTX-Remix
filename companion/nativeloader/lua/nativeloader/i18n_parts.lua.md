# i18n_parts.lua

The companion's translations for the client realm, put together from the parts the RTX package's build writes beside
the whole table: `nativeloader/i18n_data/<language>_<n>.lua` and `nativeloader/i18n_data/addons_<language>_<n>.lua`
in lower case ([`tools/companion_i18n.py`](../../../../tools/companion_i18n.py.md) `build_parts`). Each part names what
it holds: `{ language = "zh-CN", addons = true (add-on parts only), phrases = { [english] = translation, ... } }`; the
package's archive keeps file names in lower case, so a language code cannot come from the name.
[ADR 0417](../../../../docs/decisions/0417-client-lua-files-stay-under-garrys-mods-64-kb-limit.md).

**Why parts.** A server sends a client Lua file LZMA-compressed and refuses one over 64 KB compressed. The whole table,
`nativeloader/i18n_data.lua`, is about 320 KB compressed. A player whose copy of the package is the same as the host's
runs their own file and never needed it sent; a player whose copy differs (the host or the player updated the package
since the other started their game) got an entry without data ("This should never happen - datapack file entry has no
data!"), the include failed and the companion showed English only. Each part is at most 100,000 bytes of entries,
about 25-34 KB compressed.

**What it does.** Lists `nativeloader/i18n_data/*.lua` on the `LUA` path (what the server sent, or the add-on's own
files in a local game), sorted; includes each part with `pcall`; merges each part's `phrases` into
`data[language]`, or into `data.addons[language]` for an add-on part. A part that is not such a table is left out.
Returns
`{ <language> = {...}, addons = { <language> = {...} } }`, the table `i18n_data.lua` returns. A part that fails to load
is left out; no parts give `{ addons = {} }` (English everywhere). Uses only `file.Find`, `include`, `pcall`,
`table.sort` and Lua's own functions, so it also works in the early view of `includes/init.lua`.

**Who reads it.** [`i18n.lua`](i18n.lua.md) (the RTX Remix tab, the guide, the notices) and
[`engine_guard_words.lua`](engine_guard_words.lua.md) (the start-up watchdog's message). The server sends it with the
parts ([`nativeloader_i18n.lua`](../autorun/nativeloader_i18n.lua.md)). The menu scripts and the server's scripts
read the whole table from their own disk; the leftovers window still reads the whole table in a local game.

Side effects: none beyond the includes. Tests: `test_companion_i18n.py` runs [`i18n.lua`](i18n.lua.md) with this file
over parts the build wrote; `test_client_lua_size.py` checks that the parts fit and that this file puts the whole
table back together from them under lower-case names.
