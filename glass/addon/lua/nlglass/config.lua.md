# config.lua

The server's settings of glass, in both realms: names, defaults, ranges (`Settings`), which words a setting of several
choices may hold (`Choices`), and the client settings that Reset to Defaults puts back (`Debris`). Creates the replicated,
archived convars, so that a remote client reads the server's values; creates `rtx_glass_debris_collide_with` on the client.

`Number(name, default)` and `Kind(name)` read them; a word nobody knows counts as the default. The place in `Settings` is the
number an administrator's change travels under. `rtx_glass_windows` and `rtx_glass_shard_size` are new names since
2026-12-24 (ADR 0551), because what they mean changed; [`server.lua`](server.lua.md) takes a chosen kind over. All settings:
[glass/README.md](../../../README.md#settings).

`Hook(event, name, f)` answers a switch: `switch(true)` adds the hook, `switch(false)` takes it away, and asking again for what is so does nothing.
What glass asks for in every frame, tick or movement hangs on one, so that a map without glass pays nothing.
