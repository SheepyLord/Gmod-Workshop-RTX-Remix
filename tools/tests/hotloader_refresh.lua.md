# Full update fixture

The [Python runner](test_hotloader_refresh.py.md) supplies a simulated client,
the scenario name and the add-on source directory. The fixture runs the two
removal callback orders through Source and Remix transitions. It checks
the native handle, proxy, morph cache, registry entry and requested shadow.
It also changes identities after a same-frame lookup, transfers an NPC to
a stand-in and back, and lets an owner disappear without a further frame.
Two cases return the same Lua table after destruction and count stale
teleport and bounds calls. A separate case assigns the table to a new
handle before the old one is retired.

`think_first` and `draw_first` change the asset, rig, generation, creation
ID or model during a full update and run `UpdateNativeVisuals(true)` or
`DrawCarrier` before the render boundary. The old handle must not be
measured, dressed, drawn or registered for the new occupant.
`readopted_proxy` loads `instances.lua` again and replaces the proxy, and
`transferred_proxy` hands a world to a body with a world, a leftover proxy
or a lost field. Every live proxy must belong to a live world afterwards.

`reused_npc` and `reused_body` load the server half of `carrier.lua` and
`actors.lua` into an environment of its own. The guest keeps what it was
told last under an entity number until the server says something else. A
new citizen must leave a living one its world, also when it arrives a
packet before its neutral values. A body and a corpse on the slot of a
hidden body must be drawn. Real donors and controllers must stay.

The native stand-ins reject a duplicate destruction or registration over
a stale renderable. Retired callbacks run against newly occupied slots.
A successful scenario prints its pass marker. A failed assertion exits
LuaJIT nonzero. All simulated resources stay in process.
