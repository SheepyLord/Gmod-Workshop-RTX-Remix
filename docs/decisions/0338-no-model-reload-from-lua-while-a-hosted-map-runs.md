# 0338. No model reload from Lua while a map this game hosts runs

- **Status** Accepted 2026-12-04, after ADR 0337's guard was published and the user's field game still closed on
  gm_gmall_2.
- **Scope** The RTX package's Lua (the render guard and one server autorun); RTX starts only; package only.

## Context

With ADR 0337 the Model Hotloader no longer touched the broken collision shape, and the field game then closed in
VPhysics's own physics step (`vphysics.dll+0x80724`, three dumps), reading a collision vertex from freed memory.
Field runs with probes found the cause:

- A scan of every physics object at the map's start read all 4,276 of them; the same scan at the player's first
  spawn ended the game on the first ragdoll it reached, `prop_ragdoll` `models/lamarr.mdl` (a "pure virtual" dump, as
  on 2026-12-04 01:19). Its collision data had been freed in between, while the client was loading.
- In that window wOS DynaBase (Workshop 2916561591) runs, in the client realm, `game.MountGMA` of its own package and
  `RunConsoleCommand("r_flushlod")` (`lua/wos/dynabase/core/sh_model_operations.lua`, `FixConflictingBases`). Its
  server realm does the same at the server's start, before the map's objects exist. `r_flushlod` reloads studio
  models; in a game this process hosts (single player, a listen server's host) the client and the server share one
  model cache, so the client's reload freed the collision data of models whose server physics objects lived on: the
  map's ragdolls. DynaBase's own setting warns of it (`wos_dynabase_live_reload`: "If you are experiencing crashing
  issues, disable this").
- Maps without ragdolls placed in them load; gm_gmall_2 places 24 (Lamarr, headcrabs, corpses, skeletons). A copy of
  the public build without DynaBase never crashed.

## Decision

- **The client.** The render guard, which runs before any add-on's autorun in an RTX start, refuses `r_flushlod` from
  client Lua (`RunConsoleCommand`, `Player:ConCommand`, an alias or bind that contains it) while this process hosts
  the game: `game.SinglePlayer()`, a `loopback` server address, or the local player as the listen server's host. The
  console names the add-on once per call site, as for the guard's other refusals. The server's own reload at its
  start has already reloaded the shared cache, so nothing is lost in single player.
- **The server.** A server autorun (`nativeloader_model_reload.lua`, not on a dedicated server, RTX starts only)
  refuses `r_flushlod` from Lua (`RunConsoleCommand`, `game.ConsoleCommand`) once `InitPostEntity` has run, and names
  the add-on once per call site. A reload before the map's objects exist, DynaBase's own at its start, passes.

A player who types `r_flushlod` in the console is not affected. An add-on that reloads models mid-game to show a
change (DynaBase's live reload) shows it from the next map on.

## Evidence

In a copy of the public build (its `vphysics.dll` byte-identical to the field game's) with gm_gmall_2 and its own
add-on, a stand-in that does what DynaBase does (`game.MountGMA` of DynaBase's package and `r_flushlod`, at the
server's start and in the client while it loads) and the Half Life 2 Animation Fix's models (Workshop 3022183926, the
field's source of `models/lamarr.mdl`): with the package before this change the scan at the player's spawn ended the
game on the same ragdoll (`models/lamarr.mdl`, an access violation); with this change the guard refused the client's
flush and named its file, the client's mount still ran, and all 4,289 physics objects were read at the spawn and on
the next five ticks, with no crash in two minutes. A client flush alone, without the mount and with the stock Lamarr,
did not crash; which of those two the crash also needs was not separated. The flush is necessary: refusing it alone
kept the game running with everything else the same.

## Limits

A listen server's host is recognised from the client only by the `loopback` address or once the local player
exists; if neither holds when an add-on flushes, the flush passes as before. Other routes that reload models from
native code are not covered. ADR 0337's guard stays: it keeps the Model Hotloader from ending the game on a shape
freed some other way.
