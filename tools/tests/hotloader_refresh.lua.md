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

The native stand-ins reject a duplicate destruction or registration over
a stale renderable. Retired callbacks run against newly occupied slots.
A successful scenario prints its pass marker. A failed assertion exits
LuaJIT nonzero. All simulated resources stay in process.
