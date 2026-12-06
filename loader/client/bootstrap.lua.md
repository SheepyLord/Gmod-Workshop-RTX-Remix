# bootstrap.lua

On a remote RTX client the verified package keeps its `hook.Add` callbacks in a
private table. One real engine carrier per event invokes them; the server view
omits those carrier IDs while retaining ordinary hook behavior. Synthetic
depth, `Think` and private-event probes and their console lines run only when
the local `NL_ORIGIN_TRACE` diagnostic setting is present.
The carrier calls each callback once, even when it returns nil, and gives an entity ID as
the first argument only for entity-keyed hooks, matching the stock hook dispatcher.

Verified package `CreateClientConVar` and client-side `CreateConVar` calls now mark only
newly created names in the module's exact ownership set. A pre-existing server or
local convar of the same name is not claimed. The original constructors still supply the
real ConVar object to verified RTX Lua.
The verified bootstrap asks the client module to
refresh the server view once its own Lua is loaded, before it reports completion.

Private client initializer embedded in gmsv_nlrtxclient_win64.dll (menu-side, never a server initializer). It receives only an immutable,
hash-verified RTX script catalog from native code. It executes shared/client autoruns and local
RTX entity definitions with scoped include/require/file helpers. All unrelated operations fall
back to the original engine APIs; sv_allowcslua and server state are not changed. Arbitrary-source
developer automation is excluded. Native API callbacks accept catalog keys only, never source.
Status and errors are local. No files, clipboard or network changes are made by the loader itself.
On another player's server, verified package scripts share a private global table containing the client realm's
globals as they existed when the bootstrap began. Their ordinary global assignments and explicit `_G` writes stay
in that table, and later owned scripts and callbacks read the same values. Ordinary server-sent client Lua still
runs in GMod's real global table. Native module exports and mutations of shared library tables are outside this
boundary. The completion record `NATIVELOADER_CLIENT_PAYLOAD` is private to the owned scripts; `api.finish`
receives it without publishing it to the real `_G`.

The experimental remote command adapter keeps `concommand.Add` callbacks from verified scripts in one shared
table instead of registering them in GMod's public command table. The owned environments' `concommand.GetTable`
includes those callbacks, and their `RunConsoleCommand` calls invoke a matching callback locally; unrelated
commands still go to the engine. Single-player and listen-host normal loading are unchanged. The adapter does
not cover native module commands or all ways GMod can invoke a client command. A deliberate server-sent script
can recover its table through an owned callback's environment or `debug.getupvalue`, so it is a measured
reduction of public command names, not a secure server-Lua boundary.

The scoped net adapter keeps every owned client-to-server message local on another player's server,
including when that server has registered the same channel. Write/send/abort calls for a suppressed
message do nothing and BytesWritten returns 0, 0; the next Start resets that state. Invalid Start
arguments still use the engine and retain its errors. All verified scripts share the adapter, including
included helpers. The original global net functions used by server-delivered scripts remain untouched.
The owned completion record separates absent channels in `missing_server_channels` from pooled channels
in `suppressed_server_channels`. Server-backed tools in a remote verified session cannot use these sends;
single-player and listen-host normal loading keep their server cooperation.

Owned `net.Receive` calls on that remote verified path are also kept out of GMod's shared
`net.Receivers` table. A registered client callback cannot be invoked by a colliding server channel,
and a server-sent client probe cannot enumerate it there. Invalid Receive arguments retain the
original engine behavior. The global `net.Receive` used by server-delivered scripts is untouched.
Server-backed enhancement responses no longer reach the owned callbacks on this path; local RTX
rendering and the tested map lights still run from their other hooks.

It returns without finishing while the realm is not ready (no GAMEMODE or no valid local player),
so the module tries again later; it finishes at once, and is not run again, when the realm lacks
hook or CompileString and in single-player. The packaged cl_rtx.lua sets the global
NATIVELOADER_RTX_NORMAL_LOAD when normal loading ran it; a second run would register its hooks,
convar callbacks and entities again. On a listen host or an sv_allowcslua 1 server, where every
local add-on loads normally, the initializer then finishes without running anything. On another
server, which delivered its own copy of that add-on, only the add-on holding autorun/cl_rtx.lua is
left out (its autoruns and entities, and cross-owner includes of its files, which the engine then
serves) and listed in NATIVELOADER_CLIENT_PAYLOAD.normally_loaded
([ADR 0056](../../docs/decisions/0056-guard-and-startup-fallbacks.md)). An entity class the server
already delivered (scripted_ents.GetStored) keeps its definition; the owned copy is not run and the
class is listed in NATIVELOADER_CLIENT_PAYLOAD.server_entities. Whether the server delivered other
individual files is not detectable reliably on the client, so autoruns are not filtered one by one.

Owned OnGamemodeLoaded, PostGamemodeLoaded, Initialize and InitPostEntity registrations made while
the payload loads are tracked and, if still registered with the same function, replayed once each
in that order (those events happened before this late initialization). Registrations of other code
are never replayed. The remote bootstrap runs only its owned tab, category and
panel callbacks after the stock Sandbox menu exists, then recreates only its
ToolMenu panel through the server-view refresh callback, which can reach the
server-owned `g_SpawnMenu` panel. It leaves the rest of the spawn menu and the
server's gamemode callbacks alone. A protected failure is recorded in the
private payload errors. The refresh checks twice a second for 30 seconds to
follow server libraries that rebuild their tool table late. It carries the
private tab table captured after the owned callbacks, so a later stock menu
reset cannot erase the source of those entries.

ADR 0336: the catalog may hold other verified RTX packages' add-on Lua (their own add-on folders); the initializer runs every owned key in the same order and scope, so a package's Lua meets the RTX package's globals as in single player, and `NATIVELOADER_CLIENT_PAYLOAD.packages` copies the API's `packages`, the ids of the other packages that joined.

The private table also adopts four known guard/model-preview hook IDs after
their verified environments register them. The remote client uses the carrier
route by default on the two checked Lua builds. A controlled Nova/DLib/ULib
server and map-change test exercised the route; other hook libraries and
unknown engine builds remain outside that evidence.
