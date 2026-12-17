# 0406. Pending web requests and streams no longer hold the main thread when Lua closes

- **Status** Accepted 2026-12-17 (the user's choice after the [gmod-turbo validation](../handover/gmod-turbo-validation-report.md));
  built on the branch `claude/gmod-turbo-validation-4adea4` and merged into `main` on 2026-12-17 at the user's word; first numbered 0402 there,
  renumbered at the merge (0402 is the GMod MCP server).
- **Scope** The engine guard (`engine_guard/threaded_cancel.{h,cpp}`, `module.cpp`), every realm, both module copies.
  No loader, Lua or package-setting change.

## Context

Leaving a game (`disconnect`, a map change, quit) closes each realm's Lua. lua_shared's `CLuaInterface::Shutdown` calls
`Cancel`, slot 3 of the `ILuaThreadedCall` sub-object at `+0x20`, on every pending `CLuaCurlHTTPRequest` (`http.Fetch`,
`HTTP`; `client.dll` and `server.dll`) and `CPlaySoundThread` (`sound.PlayURL`; `client.dll`). The engine's `Cancel` sets
the request's cancel flag (HTTP only), joins its worker thread and deletes the request, on the main thread. The HTTP
worker reads the flag between selects of at most 1 s, so each pending download costs up to 1 s, one after another; a
PlayURL worker waits in `BASS_StreamCreateURL`, which nothing cancels, and GMod's BASS settings have no read timeout, so
a stream that answers and then sends nothing holds the main thread until its server closes. Measured under RTX in the
copies of the public and dev builds and the PoC: `disconnect` 25.6-25.8 s with such a stream (server holding 30 s), 3.7-3.8
s with three hung downloads, 0.8-1.1 s with nothing pending. gmod-turbo ("FastDisconnect", MIT) runs every engine
`Cancel` on a detached thread of its own, claiming the requests' destructors never touch Lua.

## Decision

The engine guard wraps the three slots. The wrapper sets the cancel flag as the engine's first step does, starts a
thread that runs the engine's own `Cancel` (flag, join, delete) and waits for it at most 50 ms: a request that ends
within that is cancelled as before; the rest finish in the background, and the main thread goes on. The DLL whose code
such a thread runs is pinned at the first hand-over (the engine unloads `client.dll` and `server.dll` only at quit), and
the console says once that it happened.

Safe for these reasons, read in the binaries: nothing after `Cancel` touches the request (Shutdown frees only its list
nodes); the worker and the deletion touch only the request, curl and BASS (`gmod_audio`'s channel `Stop` and `Destroy`
are BASS calls, which BASS allows from any thread); and gmod-turbo's claim is wrong but its conclusion holds: both
destructors do free a Lua reference, through a holder that calls `ReferenceFree` only when the reference's state id
equals the realm's current one, and `client.dll` and `server.dll` increment that id before `CloseLuaInterface` in both
of their shutdown functions (public, dev and x86-64 builds). A late destructor therefore leaves Lua alone, in the
closed state and in the next.

Found only where sure, as the guard's other parts: each class's vtable by RTTI (exactly one with the complete object
locator at `0x20`), slot 3's exact code (the same on the public builds 25375506 and 27128702, the dev build 27072695 and
the x86-64 builds of 2026-11-12 and 2026-12-02, call offsets apart), both classes of a DLL calling the same join; one
aligned store per slot; a slot the other copy wrapped counts as installed; a slot not found at the first realm's load
is looked for at the next. `-nl_threaded_cancel_off` leaves the slots alone. Lua sees `nlengineguard.threaded_cancel`
and `nlengineguard.ThreadedCancel() -> quick, handed, finished, slots` (read only).

Not gmod-turbo's code: no thread for a request that ends at once, no detached thread without a pin, no write of a flag
the engine does not write (its PlayURL path also sets Bootil's closing flag by hand), and no byte patch.

## Consequences

- A stalled stream or hung download no longer freezes leaving a game: prototype measured 0.84-0.87 s and 1.04-1.25 s
  for the cases above (the main thread blocked 50 ms per pending request).
- Such a request keeps one thread and one socket until its server closes or the game ends. Quitting with one pending
  was clean in four tests (exit 0, no crash report).
- A future build whose `Cancel` differs is left as it is and says why; nothing else changes then.
- Not tested on a server the player joins (the shutdown path is the same) or beside gmod-turbo.
