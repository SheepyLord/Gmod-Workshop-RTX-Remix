# The standalone Advanced MMD Animation Player: today's fixes, and your own music from a folder

Claude, 2026-12-21, a side session of the coordinating session, from the user's request of 2026-12-21 (item 4 of the
four they picked from their "Unshipped work" list): "Today's MMD player fixes in the standalone item, the music import
and replacer." Two places:

- **The standalone Workshop item 3718373357** (repository Gmod-Mmd-Motion-Importer): branch
  `player-sync-music-import-1221`, the code commit, an "Update mmd_vmd_npc.gma" commit and the review's fixes, not
  pushed. The item holds the code before [the review](#the-review-before-the-merge).
- **The RTX package's copy** (`packages/character-motion-importer`): this branch, `mmd-music-folder`, package only,
  [ADR 0449](../decisions/0449-a-players-music-from-the-music-folder.md). Not merged or published.

## What the standalone item got

The item was synced from the package on 2026-12-19 without the in-game VMD importer (the user's choice). The round of
2026-12-20 ([mmd-player-sync-report.md](mmd-player-sync-report.md), ADRs 0433-0435) changed only the package. Its
`cl_menu.lua` and `sv_commands.lua` were the same before that round in both copies, so the round's versions went in
whole; the autorun includes the new `cl_music.lua`; the nine catalogs got the round's 17 phrases and this branch's 18
(20 since the review).
So the item now has the music back in step after a lag, Play From Frame and Stop Dance in the debug window and the
actors' tags drawn on the screen, and the music import below. Its README says how.

## The music import and replacer

ADR 0434's own music needs the package's importer and the Model Hotloader's native file dialog; the item has neither.
What Lua may do with a player's file decided the design (the wiki, then measured; facts in
[RESEARCH](../RESEARCH.md), "What GMod's Lua may do with a player's audio file"):

- no file dialog; Lua reads only the game's folders, `garrysmod/data/` among them, and writes `.mp3`, `.ogg` and `.wav`
  there;
- `file.Find` lists a name outside ASCII, but `file.Open`, `file.Exists` and `file.Size` do not reach it, while
  `sound.PlayFile` plays it (`テスト曲.ogg`, `Sóng Ünï.wav`; measured on this PC, whose Windows has its UTF-8 option on:
  other PCs hand out other names, see the review);
- a channel that plays a file keeps it open.

So: the player puts MP3, OGG or WAV files in `garrysmod/data/mmd_vmd_npc/music_import`; Choose Your Music… in the
Motion Manager opens a window that names the folder (Copy Folder Path; how Steam opens the game's folder), lists its
audio files and takes one with Use for This Dance. A file Lua can read is copied a chunk a frame into ADR 0434's store
(`own_music/<motion>.<ext>`, `settings/own_music.json`); a name outside ASCII is played where it is after a test play,
where the game can.
The choice plays for that player only, is remembered, and a dance already playing switches to it at once; Use the
Dance's Music switches back. The design was clear within GMod's limits, so it was built without putting options to
the user (the brief allowed that); the alternatives are in the ADR.

The package's `cl_music.lua` is the same file: Choose Your Music… opens the same window there, which also has Choose a
File… (ADR 0434's Windows dialog) where the importer's file access answers, off with its reason where it does not.

## How it was tested in the game

The PoC (public build) with the standalone add-on planted as a folder and started with `-nonativeloader` (no RTX, none
of the RTX package), single player, gm_construct, on the hidden desktop through `tools\poc_session.py --reference
--addons`, each launch under `out\r10\poc.lock`; the coordinating session's PoC driver, which takes no lock, was
waited out. A probe add-on adapted from the round of 2026-12-20's (samples the song against the dance every 50 ms,
makes hitches, runs scripted steps; pictures by the game's own `jpeg`, Derma windows included). The driver backs up and
puts back `cfg/client.vdf`, `cfg/server.vdf` and `data/mmd_vmd_npc`, and removes everything it planted. Evidence and
the scratch driver: the main checkout's `out\mvsync2\` (`runs\<run>\`: session records, console logs, probe data,
pictures, the add-on's data after each run).

| Run | What | Result |
|---|---|---|
| `sa-lag` | The round's lag test: the dance on the player with its music, client hitches of 1.5 s and 0.5 s, a 1.0 s server hitch, a `jpeg` | Drift (median, s) -0.033 at the start; after the 1.5 s hitch -0.008 (one seek), the 0.5 s -0.006 (none), the server hitch -0.010 (one), the `jpeg` -0.010 (none); -0.010 at the end |
| `sa-own1` | Seven files planted in the folder; the window; `tone-b.ogg` chosen with Use for This Dance; the other files taken for probe motions; then the dance | The window listed the seven files with an audio type's name (a text file named `notes.mp3` among them, refused when taken); the choice: "Plays your music: tone-b.ogg", Music column `yours`; the dance played `own_music/<motion>.ogg` (75 s) 0.036 s behind the dance; the 31.7 MB WAV copied in 22 frames (0.12 s, longest frame 17.7 ms); `notes.mp3` refused as no audio; the two names outside ASCII refused ("Could not open") — the finding that led to playing them in place |
| `sa-own2` | A new start: the choice kept; the dance; Use the Dance's Music while it played | Kept and played after the restart (-0.033 s); Use the Dance's Music ended the choice but left the copy on disk: the playing channel held it — fixed (below) |
| `sa-replay` | Alyx assigned; the debug window at frame 1500; Play From Frame; Stop Dance | The song 55.94 s against the dance's 56.01 s; the window on frame 1920 after Stop Dance; the tags' hook in `HUDPaint`, none in the world |
| `sa-own3` | After the fixes: `テスト曲.ogg` chosen (in place), the dance; `tone-b.ogg` chosen while it played; Use the Dance's Music while it played; `テスト曲.ogg` again | In place: "…It plays from the music folder, so keep it there", 30 s, -0.036 s; the choice while playing switched to the copy at once (-0.047 s); Use the Dance's Music switched back to the dance's music (-0.054 s) and the copy was deleted at once; in place again (-0.057 s) |
| `sa-own4` | A new start | Nothing left in `own_music`; the in-place choice kept ("Plays your music: テスト曲.ogg") and played (-0.029 s) |
| `sa-tags` | Alyx assigned, the camera held 150 units in front of her | The tag "#1 motion_… / missing" drawn on the screen over her head |

Every run: the map loaded, a console `quit`, exit 0, no Lua error. The add-on's probe confirmed each start ran the
standalone add-on's `cl_music.lua` (its music folder functions present) without the RTX package (`NativeLoaderRTXStart`
absent).

## Before the upload, and the upload

- **The dev branch's copy** (build 27327625, `VERSIONSTR` 2026.12.11, the same driver with `--root`, run `dev-sa`): the
  add-on loaded, `テスト曲.ogg` chosen in the window and played in place (-0.030 s), a 1.5 s hitch at 8 s corrected by
  one seek (-0.014 s at 14 s); exit 0, no Lua error. Nothing breaks there.
- **Windows Defender** (`tools\av_check.py --copy --wait 300 --remove-copies`, `origin/main`'s): the `.gma` and its 30
  unpacked files clean.
- **The `.gma`**: stock `gmad` from `git archive` of the add-on's code commit, 29 files, 19,711,267 bytes, SHA-256
  `3e9965ece3e526660e58572e7dc1fc5ca6e7370c13358d26c681a44c712a60df`; its `addon.json` type and tags (tool; build,
  fun) are the item's own (read from Steam first, so the update leaves the item's tags as they were).
- **Uploaded** to 3718373357 on 2026-12-21 with `gmpublish update` (content and change note only; the page, title and
  description untouched), as the brief asked once tested. Steam's record afterwards: 19,711,267 bytes, updated
  09:56:28 UTC, title and tags (Addon, tool, Build, Fun) unchanged, public as before. The add-on repository's branch
  is not pushed: that waits for the user's word.

## Tests

- `tools/tests/motion_tab_harness.lua`, scenario `music_folder` (new, `test_a_players_music_from_the_music_folder`):
  the folder's list, a chunked copy, every refusal with the earlier choice whole, a name outside ASCII in place, the
  live switch and a paused dance, a dance without music, the window and the Motion Manager's button, the phrases.
  `own_music` updated: Choose Your Music… opens the window, whose Choose a File… opens the dialog or is off with its
  reason. The scenario's new checks fail on the earlier `cl_music.lua` ("a name outside ASCII was not taken"). The
  review's five scenarios are below; the harness runs on the standalone add-on's folder as it is.
- `tools\inputs.py verify --part character-motion-importer`: 0 problems; `test_render_guard_addons`,
  `test_client_lua_size`: pass.
- `tools\test.ps1 -Config Release` on this branch (b377fedb, in `out\worktrees\mmf`): all checks passed, the C++
  build with its 64 CTest tests and 3,058 Python tests (15 skipped). Not repeated after the review's fixes.

## The review before the merge

Three reviewers read the branch at 75fa0759 on 2026-12-21 and a fourth tried to refute their 27 findings (16 real, 11
the same as another; none refuted). All 16 are fixed, in both copies (the importer's part in the package, which alone
has it). What changed for the player:

- **File names.** The measurement above holds for this PC only. On a Western PC the game gets `????.ogg` for a Japanese
  title, and the window answered "Could not open ????.ogg." A listed file the game does not find by its name now gets
  the answer that helps: give it a short name with the letters A-Z and digits. The window's help says so too, in all nine
  languages. The test is what the game does, not the name's letters: on some PCs a listed name is a plain one that is
  still not the file's (`Song Uni.wav` for `Sóng Ünï.wav`). Names are shown as valid text, and one that is no UTF-8 is
  stored as its bytes.
- **Two dots in a row** ("Wait... What.ogg") get the same answer. The reviewers proposed to play such a file where it is,
  but `gmod_audio.dll` refuses two dots itself (read in the file); the code still tries first.
- **What is deleted.** The start's sweep deleted every audio file in `own_music` the list did not name: all copies when
  `own_music.json` could not be read, and any song the player had put there. Now only copies written down as unused go.
  The reviewers' simpler rule, the names of motions the list knows, would have left a copy for good whose choice ended
  while something held it open.
- **One dance's copy never takes another's name.** With `dance` playing its copy, a new choice for it deleted
  `dance-2`'s copy; a choice for `dance` deleted `dance_new`'s.
- **The window**: closing Windows' file dialog left every button off until it was reopened; a refusal's reason was cut
  off beside the buttons and now has its own lines above them; the Size column sorts by size; the copied path is told
  in the window, not in a notice behind it. The Motion Manager's line says that a file played from the folder has to
  stay there.
- **A choice after the song has ended** (or after a file that did not open) plays: the dance keeps its record until it
  ends.
- **A file that left the folder** no longer shows as "yours", and Save Offset is the dance's again.
- **Refused before the choice**: an `.ogg` the game cannot play (Opus), a file still being written.
- A song that came due while its dance was paused never started after the resume (older than this branch, ADR 0433's);
  it does now.
- The music folder is made when the add-on loads; Korean names Steam's menu entry as Steam does (로컬 파일 탐색).

Tests: five new scenarios (`music_window`, `music_copies`, `music_over`, `music_left`, `music_names`) on a mock whose
channels hold the file they play, whose file functions take the names the game's do and whose JSON is text. Each of 59
single changes to the new code, every fix undone on its own among them, fails at least one scenario; eight small cases,
one a finding, fail on the code before the review and pass now. `test_motion_tab`: 26 tests; the standalone's own 29
tests; the 15 scenarios that need no importer, on the standalone's folder.

Limits left: names in the PC's own code page show with marks; a copy an unreadable list named, or a piece the uploaded
version left in `own_music`, is not cleaned up; a file chosen in Windows' dialog is not checked for still being written.

## Not tested

- **The review's changes in the game.** To see there: a Japanese title on a PC without Windows' UTF-8 option (the list,
  the answer, and whether a title in the PC's own code page plays); "Wait... What.ogg"; an Ogg Opus file refused; a
  second song chosen while the dance plays the first, with one copy left on disk; a choice after a short song has ended;
  the window's status lines at 1080p and 4K, with a long name; Choose a File… closed without a choice in the RTX
  package.
- **Multiplayer**: a player's own music on a server with the add-on (the rule is the same as ADR 0434's; only single
  player ran).
- **The package's copy in the game**: the PoC runs were the standalone item's. The package's `cl_music.lua` is the same
  file; its Choose a File… route (ADR 0434) is covered by the harness only, whose mocks answered no dialog from the
  window until the review.
- A 4K screen and GUI Scaler for the window (it uses the Motion Manager's scale and opts out of GUI Scaler as the
  manager does).

## For the user to decide

- **The folder's name and place**, `garrysmod/data/mmd_vmd_npc/music_import`, and that the window cannot open it in
  Explorer (Lua starts no program; it copies the path).
- **Names outside ASCII play from the folder where the game can**, and need the file to stay there; else the player is
  asked to rename the file. Other files are copied, and the folder's file may go.
- The standalone item 3718373357 still has the code before the review: a new upload.
- The 20 new phrases in eight languages are Claude's and await a person's review.

## Seen elsewhere

- The coordinating session's PoC driver (`out\oldmat\omrun.py`, ADR 0445's runtime work) runs PoC and dev-copy games
  without taking `out\r10\poc.lock`; this round's driver waited for it instead.
- The main checkout's `tools\av_check.py` is older than `origin/main`'s (no `--remove-copies`).
