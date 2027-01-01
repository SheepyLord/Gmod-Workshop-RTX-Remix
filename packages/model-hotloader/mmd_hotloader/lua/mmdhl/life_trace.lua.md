# Local Life diagnostics

Host reports include binding generation, selection token, accepted head hit
count, most recent rest cause, rest flags, discomfort and faint deadline. The state events
show the hit draw and its result. The bounded trace stays opt-in.

Garry’s Mod loads this module in both realms after the Life controller. There is no capture until the
local console asks for one. Only the host or server console can run the server command.

Use `mmdhl_life_trace on` on the client or `mmdhl_life_trace_sv on` on the host. Append an entity index
to capture just that actor. Reproduce the event, then use `off` to stop recording. `show` prints the
counters, a current snapshot and the last eight matching events. `save` writes the report to
`data/mmd_hotloader/life_trace_client.json` or `life_trace_server.json` and replaces the previous
report in that realm. `clear` stops recording and discards the memory buffer. It leaves saved files alone.

The last 384 events retain their time, entity index, owner, state, request, outcome and measurements.
The running totals include older events. A filter on `show` or `save` narrows the event list and current
snapshots. The counts cover the whole recording. A capture across an NPC handoff needs both entity
indices, so start without a filter. A reused index may refer to different actors at different times.

The host reports scheduled work, settings, held and sleeping bodies, nearby listeners, deadlines and
physical budgets. The client reports the selected voice, lip times, active controls, expression weights,
hand ownership and the native face analysis when available. Native failures are identified by category.
The module stores no references to actors and does no polling. It writes only on an explicit local save.
The command prints a status, and has no process exit code.

The `crowd` domain includes selection of witnesses and voice competition.
`estimated_db` is the distance model's projected level relative to a take,
when available. It does not measure the sound card. A focus flag describes
the current selection. An eligible cue can still fail to start.
