# sounds_harness.lua

Runs the add-on `nlsounds` as it ships under LuaJIT with the game's API stubbed, for [test_sounds.py](test_sounds.py.md).

Usage: `luajit tools/tests/sounds_harness.lua <scenario> <packages/sounds/nlsounds/lua>`

| Scenario | It checks that |
|---|---|
| `tables` | every group and every voice's every moment has clips with sound numbers and a mouth as long as the sound; prints them (`NAME <path> <ms>`, `TAKES <voice> <moment> <count>`) |
| `choose` | the same dice give the same take, strength picks the tier, a take is never played twice running |
| `voices` | the same clip on every computer, a bag that goes through all takes, breaths from the timbre, a missing moment from the nearest relative at her own height |
| `play` | nothing is mounted by loading, the map's load mounts it once; what is too far, too much or unknown; the engine's own loss with distance |
| `loops` | a loop costs nothing while nothing changes, ends when it is forgotten or its entity goes, and leaves no timer; one patch of a file on an entity: handed back while it runs, ended where it still fades |
| `ahead` | the few clips that come first are handed over to the engine: one in a frame, twenty a second at most and for a hundredth of the time, so slower on a slow disk, nothing while the map loads or while something of ours sounds, each once, never through `file.AsyncRead`; the first play takes the one that was handed over; of a voice the eight its first dice mean; nothing runs once the list is empty |
| `absent` | without the archives the game's own files still play, the rest answers `none`, and there are no voices; one of the three voice archives missing counts as all |

Prints `PASS <scenario>`; a failed check raises `FAIL <scenario>: <why>` (exit code 1). Writes no file.
