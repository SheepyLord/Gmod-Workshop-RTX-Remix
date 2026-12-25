# classic_defaults.lua

Generated data, not code to edit: the values the user's classic RTX install saved for the RTX
add-ons' console variables, as `return { version = N, client = {...}, server = {...} }`.
[`tools/classic_defaults.py`](../../../../tools/classic_defaults.py.md) writes it;
[`nativeloader_defaults.lua`](../autorun/nativeloader_defaults.lua.md) applies it
([ADR 0020](../../../../docs/decisions/0020-classic-rtx-settings-as-defaults.md)).

`version` goes up when the table changes, so each player gets the new values once more (only for
settings still at their add-on's default).

RTX Water's settings are not in it (ADR 0540): RTX Water starts with its own defaults.

The glass add-on's settings are not in it (`rtx_glass_*`): the classic install's values belong to another
add-on that used the same names. The table's `version` did not go up when they left it: nobody needs the
other values once more. The glass add-on puts back what a first start had written
([`server.lua`](../../../../glass/addon/lua/nlglass/server.lua.md)).

R11 keeps vanilla ToPBR opt-in and defaults commented-property parsing to 0, respecting active VMT data.
