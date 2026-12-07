# mp_bootstrap_harness.lua

Loads the complete production loader/client/bootstrap.lua under LuaJIT with standard-Lua catalog
fixtures and mocked engine APIs. Arguments are production source and scenario. The fixture denies
unrelated local includes/requires, allows one engine-approved fallback, and records every native
catalog read. Cases check scoped file/require/include behavior, owner-relative and cross-owned
resolution, caching, case-insensitive file/directory discovery, unchanged globals, shared/client/
entity initialization order, tracked string/object hook replay, temporary API removal, status/error
completion, and realm/readiness/single-player exits. No game, networking or filesystem writes.
Exit zero with PASS, nonzero on an assertion. Invoked by test_mp_bootstrap.py.

The verified-private-globals scenarios also check that owned scripts share assignments through their own `_G`,
while the real `_G` has neither those assignments nor `NATIVELOADER_CLIENT_PAYLOAD`. The harness' `api.finish`
captures the private table only for assertions. Its older mock entity and loading callbacks are defined outside
the owned script, so the fixture records one owned environment to check their ordering without assuming those
mock callbacks read the real global table.

One owned fixture command is registered through the scoped `concommand.Add`, invoked through the scoped
`RunConsoleCommand`, and absent from the engine's real command table. An unrelated command still reaches the
engine runner with its arguments. This does not test the many real packaged commands or deliberate debug
introspection; the dedicated game probes in the handover report cover those observations.

The network scenario mocks registered/unregistered channels and the original engine message
buffer. It exercises the actual scoped adapter across caller/helper environments: both absent and
registered owned channels suppress Start/Write/BytesWritten/finish, each send/abort resets the
suppression, and a later server registration does not turn an owned send back on. Invalid Start
arguments still get the engine's errors; read fallbacks and global net/util tables remain
unchanged, and an unscoped absent channel still fails. The private completion record separates
missing names from pooled names suppressed by the remote policy.
The same scenario verifies that an owned `net.Receive` callback is not registered in the engine's
receiver table, an invalid registration still gets the engine's error, and the global receiver API
still registers an unrelated server-delivered callback.

Owned include/require/entity code and a replayed callback assert the verified multiplayer marker
is true in their environment and absent from the global table. Six model_reload scenarios also
read the actual cl_rtx.lua supplied as the third argument, extract only its hardware-skinning model
reload section and execute it with queued timer/hook/convar mocks. Normal nil/false markers retain
the initial zero-delay reload and final one-second reload, including a restored-convar retry. The
verified late marker prevents both reloads and further retries with matching, mismatched or missing
convars. Two more (`model_reload_normal_queue_off`, `model_reload_normal_queue_refused`) and the normal
ones check the final flush's queued-rendering switch (R4-28): `mat_queue_mode` goes to 0, the flush
runs at least four frames later with it off, and the player's value comes back; already off, it
flushes at once; a switch that does not take skips the flush and prints why. No production
implementation is copied into the fixture.

The normal-load scenarios set the global NATIVELOADER_RTX_NORMAL_LOAD before the initializer runs.
As a listen host (IsListenServerHost) or with sv_allowcslua 1 it finishes with its reason, reads no
catalog and replays nothing, as it does without hook/CompileString, so the menu stops polling. On
another server (normal_load_server) only the owner of the catalog's autorun/cl_rtx.lua is left out:
its autoruns and entities do not run, a cross-owner include of its file falls back to the engine's
(the server's) copy, the other owners load, and status lists it in normally_loaded. normal_load_marker extracts the one
marker statement from the actual cl_rtx.lua, checks that it follows the binary-module check and
precedes the payload, sets the global in a normal environment and nothing in the verified one.
server_entity makes scripted_ents.GetStored return a server definition for the owned class: the
owned cl_init.lua is not run, the class is not re-registered and status lists it. Every scenario that
loads also replays owned OnGamemodeLoaded, PostGamemodeLoaded and Initialize callbacks once, in that
order, before InitPostEntity, while pre-existing callbacks of those events are not replayed.

other_package (ADR 0336): the API's `packages` names a second verified RTX package (`gm-construct-rtx`) whose
catalog keys are `gm_construct_rtx/...`: its shared autorun runs once among the RTX package's autoruns, includes its own
`cl_main.lua`, which reads `gm_construct_rtx/skybox.lua` through the scoped `file.Read` on the LUA path; the payload's
`packages` lists it. Every other scenario checks that no other package ran and that `packages` is empty.

Scenario `private_hooks` (review of 2026-12-06) gives the bootstrap the module's private-hook flags and a script that
adds, runs and removes a private hook; the stand-in hook library has `Call` and `Run`. The package's command now
reaches the engine's command table, and the harness runs it as the engine would.
