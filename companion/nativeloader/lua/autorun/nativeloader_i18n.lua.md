# nativeloader_i18n.lua

Shared autorun file. On the server it sends the companion's translations to clients:
`AddCSLuaFile("nativeloader/i18n.lua")`, `nativeloader/i18n_parts.lua` and every part in
`nativeloader/i18n_data/` (the RTX package's build writes them, [`tools/companion_i18n.py`](../../../../tools/companion_i18n.py.md)).
It no longer sends the whole table, `nativeloader/i18n_data.lua`: a server sends no client Lua file over 64 KB
compressed, and that one is about five times as large, so a player whose copy of the package differs from the host's
got an entry without data and a failed include
([ADR 0418](../../../../docs/decisions/0418-client-lua-files-stay-under-garrys-mods-64-kb-limit.md)).
Files under `lua/autorun/client` reach clients by themselves; the module they include does not, so
without this a client joining a server would run the tab and guide without their translations.
R14-H: it also sends `nativeloader/guide_pages.lua`, the guide's pages, which the guide includes.
It sends `renderer_options.lua`, too, which the page New effects includes at once and the pages of water and glass when it is there.

The server sends [the audio controller](../nativeloader/audio.lua.md) alongside
the other available modules so the host's own client and joining players can
start the 3D audio page. This carries Lua only. Native audio remains local.

R15: it also sends the rule modules the client controllers include: `eye_white_names.lua` and
`eye_white_vtf.lua` (steady eye whites, which a joining client lacked until now), `painted_shadows.lua`
and `solid_hair.lua` ([`nativeloader_imported_parts.lua`](client/nativeloader_imported_parts.lua.md)),
each when the add-on has it. R23: also `notice.lua`, the top-right notice
([`../nativeloader/notice.lua.md`](../nativeloader/notice.lua.md)).

On the client it does nothing. See [`../nativeloader/i18n.lua.md`](../nativeloader/i18n.lua.md) and
[ADR 0029](../../../../docs/decisions/0029-companion-translations.md).

The server registers `nativeloader_localized_chat` and exposes `NATIVELOADER_LOCALIZED_CHAT(player,
format, arguments)` for bundled glass notices. It sends only a format string and argument table to
that player. The client translates and formats the notice with `pcall` before showing local chat
text. It never executes received text, writes a file, or sends a message from the client.

Only in this machine's RTX starts ([ADR 0206](../../../../docs/decisions/0206-rtx-a-removed-loader-left-removes-itself.md)): its first line of code returns when `NativeLoaderRTXStart()`, set by `!!!!nativeloader_engine_guard.lua`, says the loader did not activate RTX (a start through an off switch, a removed loader, files a loader left behind).
