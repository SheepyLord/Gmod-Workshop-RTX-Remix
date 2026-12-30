# server.lua

R7-C: after an authoritative impact actually releases pieces, register its bounded recent-break
region with `NLGlass.Bullets` (when present). Cracking hits register nothing. This supplies the
server's bounded final-pellet forwarding without any moving-piece server state.

The pre-movement player sweep uses the shared 250-unit/s default/fallback contact-speed gate.

Player contact also uses a pre-movement hull trace in SetupMove, with incoming movement velocity;
this includes GetBaseVelocity (the QA SetVelocity push), just as the engine's mover does.
R14 (the user's item 41): `S.Ghost` is true for a player in noclip (`MOVETYPE_NOCLIP`, flying through
walls) or spectating (`MOVETYPE_OBSERVER`). Touch, physics contact and the SetupMove sweep all go through
`S.Body`, which ignores such a player, so passing through a pane never cracks or breaks it.
On load `MigrateSettings` repairs saved settings, each step once (`rtx_glass_settings_version`). 1: the two settings
Glass-Rewrite-Remix archived under the same names with other meanings (`rtx_glass_player_break_speed` 100,
`rtx_glass_velocity_transfer` 2; with them a walk broke glass). 2: exactly 80, 80 kg and 2 together, which the companion's
first-run defaults wrote until 2026-12-24, go back to 250, 85 and 1. 3: a chosen `rtx_glass_map_kind` tempered moves to
`rtx_glass_windows`. Later choices are kept.

**Kinds of windows** (ADR 0551): `WindowKind(frame, outline)`: what `rtx_glass_windows` says, or with `auto` wired where the
material's name says so and over people's heads, tempered where the pane is 84 units or taller and 28 or wider, annealed
otherwise.

**What broke a pane goes on** (ADR 0552): `Motion` keeps how each part of a thing moved before the physics engine threw it back, `GoOn`
gives it back one tick later, less what the glass cost; not to what a hand or the physics gun holds. A player's sweep opens
the pane at once, so they never feel it.

**`BlastWindows(origin, radius)`** (ADR 0552): the nearest forty panes within two and a half times a blast's radius (1,500 units at
most) break or crack as the wave reaches them (13,500 units a second), one a tick. A window the engine owns behaves like ours: it
cracks, and is told to `Break` where one of ours would break, unless its health is more than the wave's strength; one that no
damage breaks, or only a trigger, is left alone, and so is every pane with `OnBreak` outputs or a name. Off with
`rtx_glass_blast_windows` 0. What somebody suffers in a blast only lets one guess its radius; what the engine or Lua says of it replaces the
guess, up or down, also for windows that still wait. Where a player, an NPC or a weapon is named as the cause, the blast is where the
damage says, and nowhere if it does not say.

**Late falls**: after a break that leaves window glass standing, one to three shards that hang by a thread (`F.Weak`) come
down within some ten seconds, one message each (`nlglass_fall`: pane, revision, cell, seed). At most three wait for a pane;
another hit or the pane's end makes them ask again or not at all. Of what a whole break left in the frame six in ten, within 25 seconds.

**What stays in a frame** (ADR 0567): the shards a whole break leaves are cells of the pane, solid, the same for everybody and in every later
snapshot. A window the engine owned goes with its entity; `take` gives its record an `nlglass_pane` of its own a tenth of a second later
(`nlglass_take`: pane, entity; none where the window hung in something that moves). `S.open` lists the panes with a hole: only
for these a player's movement (`SetupMove`) and a character's touch are looked at more closely, `S.Touch`: what their hull meets
goes at any pace from 20 units a second, with the weight of an arm, or with all of theirs when they run; who only leans has it out within a
second, and never what still holds. It costs them 4 % of their speed. `S.Grain` collects the pellets of a shot, which the engine tells as one
damage. The collision is rebuilt at once for a body on its way through and otherwise 0.04 s later, once for all hits (`S.Rebuild`): until
then nothing but bullets meets it, and those go on. Off: `rtx_glass_leftovers` 0, `rtx_glass_touch` 0.

**`S.Stir`** switches what is asked in every movement, swing and explosion on with the first pane and off with the last ([`config.lua`](config.lua.md), `Hook`).

**A pane is glass to the engine** (`S.MODEL`): a trace answers with what the *model* of a scripted entity is made of, whatever its physics object says. The stand-in was
a tile until 2026-12-24. What the engine would add at a hit is left out by the entity itself (`ENT:ImpactTrace`, `nlglass_pane/shared.lua`).

**Tempered glass that comes down** is not worked out here: nobody needs its pieces on the server (`F.Apply`, last argument).

**`S.Retake`**: a change of `rtx_glass_windows`, strength, shard size or velocity transfer takes every map window that nothing has hit yet at
once; `game` gives each without a hole back to the engine.

**`PropBreak`**: bottles and jars of a glass material tell the clients around them where they broke, at most sixteen a second.

**`NLGlassBreak`** runs once for each pane and tick, a moment after the break ([glass/README.md](../../../README.md#hook)).
A physics collision whose hitter is a player or NPC (their physics shadow) goes through the same
body rule and its speed gate, never the prop energy rule: 85 kg at a 200-unit/s walk is several
times the breaking energy, so in game a walk broke out part of a pane before this (G1 QA run 07).
Idle panes have no polling. All hits record the native pane's last impact before crack filtering.
Deduplicated blast messages are deferred until after synchronous pane break messages.

The blast deferral also waits for one-turn native-removal/physics breaks, then sends the impulse.
Client readiness is the only initial push. nlglass_sync reads a uint32 pane ID (0 = initial list, and with it all props of "Glass & Optics", `optics_server.lua`).
There is no PlayerInitialSpawn timer.

R19 (glass F-02): nothing is written inside the request handler. A player gets **one full initial
sync per connection** (`ply.NLGlassFullSync`; the player entity lives exactly one connection, so a
later 0 is ignored); it queues every current pane ID, sorted. Targeted requests keep their limit (at
most 16 different IDs in two seconds, each once) and go to the front of the same per-player queue
(`S.syncQueues`). A `timer.Simple(0)` chain, alive only while a queue holds something, sends each
waiting player at least one pane per tick, then more while that tick's bytes for the player stay under
`S.SYNC_BYTES` (16,000; `net.BytesWritten`, or one pane per tick without it). A near-cap snapshot is
about 10 KiB in game, so a tick sends at most the budget plus the pane that crossed it. A pane gone by
its turn is sent as `nlglass_remove`; a player who left is dropped; `PreCleanupMap` clears every queue
(each pane registered after cleanup is broadcast). `S.Snapshot` returns the bytes it wrote.

Captures map OnBreak keys via EntityKeyValue, mirrors their raw values to an unused OnUser1–4
output of the original surface and fires its FireUser input once. It never sends engine Shatter
or Break to the hidden original. Missing keys (e.g. Lua hot reload) or four occupied user channels
cannot be bridged; see ADR 0074. No engine sound/shard effects are requested by the bridge.

Authoritative pane registry, map glass adapters, network state and admin settings.

Server-only bootstrap include. Registers damage/input/entity/map/cleanup/movement hooks and network handlers. Inputs are engine callbacks and validated definitions; outputs are compact impacts, bounded state, blasts and removals. Builds frozen remaining-cell collision, hides original surface brushes as output bridges, and removes fully broken panes. Native glass remains engine-owned. No per-tick pane polling, per-piece server entities or direct filesystem writes.

This is a runtime Lua module, not a process: it has no exit code. Engine/load errors propagate to the caller. See the glass README for the full setting and frame contract.


R9-G owns a bounded blast observer, which observes exact Lua API calls and native
signals independently of damage victims, with bounded duplicate/rate handling and original OnBreak
ordering. Optional Observe callbacks report damage and sent times. The validated nlglass_clear_debris
admin route broadcasts debris-only cleanup, limited to once per second and refused on dedicated
servers. Panes, Source damage and trusted package policy remain authoritative and unchanged.

The embedded InstallBlastObserver observes exact Lua APIs, native env_explosion/env_physexplosion
inputs and BaseGrenade.Explode without changing arguments/returns or Source damage. Refresh
disables old observers even below another wrapper and restores only owned wrappers. Nearby
signals coalesce over 32 units/0.1 seconds; pending 32, 32/s burst 16, radius 2048, speed 1800.
Two turns preserve OnBreak order and epochs cancel cleanup work. A global replicated listen-server
boolean advertises menu availability for remote admins; the server still validates every request.
