# hotloader_sharing_harness.lua

Runs the Model Hotloader's `mmdhl/sharing.lua` as shipped twice, as the server's and as a guest's, with a net between them that delivers one
message after the other and natives over two caches in memory that count what they read. Both sides' frames run until nothing more is said.

Usage: `luajit hotloader_sharing_harness.lua <the add-on's lua/mmdhl folder> <scenario>`. Prints `PASS <scenario>`, or fails with what was
expected. Writes no file.

| Scenario | What it checks |
|---|---|
| `fetched_whole` | Every file of a character arrives; the material archive is made by the guest and read by neither side for it; a second guest makes the server hash nothing, a file written again does |
| `archive_not_made` | A guest who cannot make the archive, and one whose archive comes out another, get the server's with its hash |
| `archive_asked_for_again_and_again` | A crafted guest who asks for archives and takes them back sixty times a second, and an honest one whose disk has no room for one, make the server read one |
| `shown_in_a_menu` | Whom a menu shows comes before all who stand there, of many shown in a row the last; it also undoes a Cancel |
| `slow_build` | A guest whose computer needs nine minutes for the material archive asks once and makes it once; one whose build never ends does not hold the line for ever |
| `told_in_portions` | A guest of a host with 700 characters and 900 carriers is told some 8 kB at a time, everything once, nothing after he has left; the host's own client all at once; a pack approved while he is there: its names alone |
| `nearest_first` | Of five who stand there the nearest is fetched first, also one that comes nearer meanwhile; whom the player asks for goes before all; the hint is said once |
| `gone_again` | Whoever went out of sight before their turn is not fetched, and is when they are back |
| `refused` | A full disk or a refusal: asked for again after 5, 15 and 45 s and not twenty times a second; the label knows why |
| `cancelled` | The player's Cancel holds until they ask for the character themselves; no half file stays |
| `withdrawn` | A character the server edits or removes is let go, whether it is being fetched or waits; the next one comes |
| `left_in_the_middle` | The server lets go of what it was sending to a guest who leaves, and the next guest is served |
| `a_share_of_a_frame` | Files that are here already are hashed a few in a frame, not all in one |

Run by [test_hotloader_sharing.py](test_hotloader_sharing.py.md).
