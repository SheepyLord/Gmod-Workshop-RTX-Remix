# sharing.lua

How characters and static props get from a server to its players and, by an administrator, from a player to the server. Both realms, `mmdhl`.
No command line; the console command `mmdhl_share_cancel` ends the transfer under way.

**What may be shared.** Only what is approved (`mmd_hotloader/approved.json`), and only model data, pictures and the carriers generated from
them: no DLL, no Lua, no path of anybody's choosing (`sharedPath` in the natives). Every file is checked against its SHA-256 before it is
put into the cache, a half-received one is thrown away.

**The messages** (`mmdhl_share`): `request` (a carrier's key or an asset), `offer` (the manifest: path, size and hash of each file), `file` (one the
receiver has not got), `fileinfo`, `chunk` (48 KB, three under way), `ack`, `done`, `cancel`, `error`. `mmdhl_catalog` tells what is approved.

**What a guest fetches** ([ADR 0584](../../../../../docs/decisions/0584-a-guest-fetches-the-characters-that-stand-there.md)). `mmdhl.RequestSharedRig(key, callback, ent)`:
`ent` is who stands there and has nothing to be drawn with, asked for again at every look ([instances.lua](instances.lua.md)); a `callback` says that
the player asked. One transfer at a time: whom the player asked for, then whoever stands there, the nearest first, then the rest. Out of sight
for ten seconds is out of the line. A refusal is asked about again after 5, 15, 45 seconds and so on up to five minutes, a cancelled one only when the
player asks; a withdrawn character is let go. `mmdhl.ShareOf(key)`: `'fetching'` and how much, `'waiting'`, or `'refused'` and why.
`MMDHL.CharacterFetched` runs when a carrier has arrived.

**What it costs the server.** `mmdhl.CharacterManifest` hashes a character's pictures, model and carriers (some 40 MB) on the game's thread, once for as
long as the files keep their size and time. Her material archive, 150 to 850 MB made of the same pictures, is named with its size alone: the guest
makes its own (`StartSharedMaterialBuild`), and only one who cannot, or whose archive has another size, gets the server's, with its hash.

Tests: [test_hotloader_sharing.py](../../../../../tools/tests/test_hotloader_sharing.py.md),
[test_hotloader_library_refresh.py](../../../../../tools/tests/test_hotloader_library_refresh.py.md).
