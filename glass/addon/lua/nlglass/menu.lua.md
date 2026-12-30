# menu.lua

R7-C adds a local interaction checkbox and explanatory help in all seven languages. Reset to
Defaults restores `rtx_glass_debris_interact=1`, independently of administrator permissions.

Player break speed reads/resets to the shared 250-unit/s default. A translated help line explains
that walking stays below that default threshold; its six catalogs and generated Lua are updated.

2026-12-24: the kinds of map windows (automatic, annealed, tempered, wired) with a line that explains automatic, blasts that
break windows farther away, shard size, and crumbs and glitter; 21 controls for an administrator of a listen server.

The debris budget slider caps at 8,192, matching the debris manager's convar/native limit.

Translated glass settings page and glass_open_panel command.

Client-only bootstrap include after I18n. Retains Utilities > Glass Rewrite Remixed / GlassSettings, so the companion relocates it to RTX Remix > Water and glass, and registers a standalone scrollable window. Reads replicated convars, debounces admin setting requests and binds G1-B client debris settings. Reset applies player defaults and asks the server to reset gameplay defaults for admins. No native/private debris access or direct disk writes.

This is a runtime Lua module, not a process: it has no exit code. Engine/load errors propagate to the caller. See the glass README for the full setting and frame contract.

R8-G replaces the obsolete piece/piece switch with four independent client Source-contact checkboxes. They read the mask on Think, so console changes and non-admin Reset stay synchronized. Map/piece contacts are always enabled; living targets default off. All labels/help are translated in seven languages.


R9-G adds the archived local sound checkbox, local Clear broken glass button and an everyone-clear
button for an admin on a single-player or listen server. The server validates the everyone request and limits
it to once a second. Both clear paths retain pane state. All labels have seven-language catalogs.
Non-admin Reset includes the local sound switch and never sends an admin request.

The listen-server UI capability is replicated by the server, so remote admins can also use the
everyone button. Dedicated-server clients keep local clear; server authorization is independent.

The group "Light through glass" at the end of the page is [`caustics.lua`](caustics.lua.md).
