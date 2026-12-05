# nativeloader_defaults.lua

R20-B additionally migrates the sky defaults independently of the classic table's version. On
the client it registers `NativeLoaderSkyDefaults`; the sky autorun calls it immediately after
creating its ConVars, before callbacks or clock startup. If both current values are numerically
`nativeloader_sky_time_passes = 0` and `nativeloader_sky_day_minutes = 30`, immediate `ConVar:SetString`
writes `1` and `20`. A changed value in either preserves both. The DATA marker
`nativeloader_companion/sky_defaults_client_v1.txt` records migration or preservation; future choices
are never migrated again. Missing ConVars leave the marker absent. This does not run server-side,
reapply other classic settings or count as a deliberate takeover of a map add-on's sky. See
[ADR 0117](../../../../docs/decisions/0117-startup-upscaling-hint-and-sky-defaults.md). Inputs are the
two client ConVars and marker; outputs are those two values and marker. No exit code (game Lua).

The same hook also turns the sky's chat line off once
([ADR 0253](../../../../docs/decisions/0253-the-skys-chat-line-is-off-by-default.md)): GMod saved the earlier default of
`nativeloader_sky_message` (1) in `client.vdf`, so when no marker
`nativeloader_companion/sky_message_client_v1.txt` exists and the setting is on, immediate `ConVar:SetString` writes
`0`; the marker then records `turned the chat line off` or `the chat line was off`, and a player who ticks "Say which
sky shows" later keeps it. Client only; nothing happens without the ConVar.

The companion's first-run defaults for the RTX add-ons' settings
([ADR 0020](../../../../docs/decisions/0020-classic-rtx-settings-as-defaults.md)). Shared: it runs
on the server and on the client.

- **When:** 5 s after the session is up (`Initialize` on the server, `InitPostEntity` on the client),
  once per table version and realm.
- **What:** for each setting in [`classic_defaults.lua`](../nativeloader/classic_defaults.lua.md) that
  exists in this session, a value still at its add-on's own default (`ConVar:GetDefault()`) is set to
  the classic install's value. A value the player chose is never changed.
- **Marker:** `garrysmod/data/nativeloader_companion/classic_defaults_<realm>_v<version>.txt`, written
  only when the RTX add-ons' settings exist. Without RTX those add-ons are left out of the session
  (ADR 0013), so the next RTX session tries again.
- **Commands:** `nativeloader_rtx_defaults` (client) sets every classic value, also the changed ones.
  It asks `nativeloader_rtx_defaults_server` to reset server settings only in single-player or on
  the listen host. On another player's server it changes local settings only and sends no project
  command to that server. The server command itself remains available to its host and permitted admins.
- **One realm per name.** In single-player the client and the server share one variable of each name.
  The table therefore has a name in the client table or the server table, never both, so the order in
  which the realms apply cannot change the result (table version 3; version 2 had the classic install's
  stale server copies of `rtx_pseudoplayer`, `rtx_pseudoweapon` and `rtx_disablevertexlighting`).

Console output: one line per realm on the first run, `[nativeloader] client: 7 of 176 RTX settings
set to the classic RTX install's values (first run)`.

Only in this machine's RTX starts ([ADR 0206](../../../../docs/decisions/0206-rtx-a-removed-loader-left-removes-itself.md)): its first line of code returns when `NativeLoaderRTXStart()`, set by `!!!!nativeloader_engine_guard.lua`, says the loader did not activate RTX (a start through an off switch, a removed loader, files a loader left behind).
