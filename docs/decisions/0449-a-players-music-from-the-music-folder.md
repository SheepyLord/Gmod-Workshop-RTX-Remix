# 0449. A player's music from the music folder

- **Status** Accepted 2026-12-21, from the user's request of 2026-12-21 (item 4 of the four they picked from their
  "Unshipped work" list): "Today's MMD player fixes in the standalone item, the music import and replacer." Reviewed the
  same day, before its merge, and changed by what the review found (points 1 to 6 and 8).
- **Scope** The Advanced MMD Animation Player's music (`cl_music.lua`), one file shared by the RTX package's copy
  (`packages/character-motion-importer`) and the standalone Workshop item 3718373357 (the repository
  Gmod-Mmd-Motion-Importer); one answer of the package's `cl_importer.lua`; the nine catalogs; tests. No loader, runtime
  or native module change. Amends [ADR 0434](0434-a-players-own-music-for-a-dance.md)'s points 1, 4 and 5.
- **Number** 0449, given by the coordinating session.

## Context

- ADR 0434 lets a player choose their own music for a dance: a copy of the file plays instead of the dance's music,
  on their computer only. The file is chosen in Windows' dialog of the Model Hotloader's native file access, through
  the package's in-game motion importer. The standalone item has neither (the user dropped its in-game import on
  2026-12-19), so its Choose Your Music could not work at all; in the package it works only where that file access
  answers (single player or a game the player hosts, the Hotloader installed, file access on).
- **What Garry's Mod lets Lua do with files** (its wiki, then measured in the PoC's public build, 2026-12-21):
  - No file dialog. Lua reads files only in the game's search paths (`garrysmod/` and what is mounted under it,
    `garrysmod/data/` and a few more); a player can put any file in `garrysmod/data/`.
  - Lua writes only in `data/`, and only files whose names end in one of a short list of types, `.mp3`, `.ogg` and
    `.wav` among them; names are made lower case and limited to plain Latin letters, digits and a few signs.
  - `sound.PlayFile` plays a path relative to `garrysmod/`, so `data/...` files play.
  - A playing channel keeps its file open: in the PoC, Use the Dance's Music during a dance that played the player's
    copy left the copy on disk (`file.Delete` refused it).
- **File names.** The game lists a folder through Windows' ANSI functions, so Lua gets each name in the PC's own code
  page. MMD songs are often named in Japanese, and most PCs are not set up as the one this was measured on.
  - Measured in the game, on one PC, whose Windows has the option "Use Unicode UTF-8 for worldwide language support"
    on (off by default): `file.Find` lists `テスト曲.ogg` and `Sóng Ünï.wav`, `file.Open`, `file.Exists` and
    `file.Size` do not reach them, and `sound.PlayFile` plays them.
  - Measured outside the game, in test processes with other code pages: a letter the code page does not have comes as
    `?`, or as a plain letter like it (`Āzz.mp3` as `Azz.mp3` on Western Windows), and no such name opens the file: a
    Japanese title cannot be reached there. A name the code page has comes in its bytes, which do open the file, but
    are no UTF-8, so the game cannot show them.
  - Read in the game's files, not run: its file functions take only plain characters and refuse two dots in a row;
    `sound.PlayFile` refuses two dots as well, and turns a backslash into a slash, whose byte ends some Shift-JIS
    letters. Whether it plays a name in another code page than UTF-8 has not been tried in the game.

## Decision

1. **The music folder.** The player puts MP3, OGG or WAV files in `garrysmod/data/mmd_vmd_npc/music_import`, which the
   add-on makes when it loads. Choose Your Music… in the Motion Manager opens a window that names the folder (with a
   button that copies its path, how Steam opens the game's folder, and which letters to use in the files' names), lists
   its audio files by name (again every two seconds while it is open, so files the player adds show up) and takes the
   one chosen with Use for This Dance or a double click. What it has to say, a refusal's reason above all, stands on
   lines of its own above the buttons.
2. **A copy where Lua can read the file**, as in ADR 0434: copied a chunk a frame (4 MiB) to
   `data/mmd_vmd_npc/own_music/<motion id>.<mp3|ogg|wav>` (the type from its first bytes) or, when a file, an entry or
   a running copy has that name in any type, to `<motion id>-<n>.<...>`: no copy takes the place of another. Checked
   whole, opened once by the game without a sound (an Ogg Opus file starts as an OGG one, and the game cannot play it),
   then listed in `settings/own_music.json` with the file's name, its size and offset 0. The folder's file stays where it
   is and may be removed.
3. **In place, or a plain answer, where it cannot.** A file the folder lists and `file.Open` does not open is tried where
   it is, with the same silent test. If the game plays it, the choice names `data/mmd_vmd_npc/music_import/<name>`, and
   the window's notice and the Motion Manager's line say to keep the file there; Use the Dance's Music never deletes it,
   and while it is gone from the folder nothing counts as chosen (the list, the button, and Save Offset, which is the
   dance's again). If the game does not find a listed file by its name, the player is asked to give it a short name
   with the letters A-Z and digits. Which names play where they are depends on the PC, so the texts promise nothing.
4. **A choice takes effect at once**: a dance of that motion already playing switches to the new music (or, after Use
   the Dance's Music, back to its own) where the dance is, paused if the dance is. A dance keeps its record until it
   ends, also when it has no music, when its song has ended or when the file did not open, so a choice made meanwhile
   still plays. The Motion Manager's preview stops.
5. **Refusals keep the earlier choice whole**: a file that is no MP3, OGG or WAV (by its first bytes, or the silent
   test), one over 256 MiB, one still being written (changed less than 3 s ago, or while it was copied), a name outside
   the folder, a read cut short, a full disk, a second choice for the same dance while one runs; the window shows why
   and stays open.
6. **Windows' dialog where it is there.** In the RTX package's copy, with the importer's file access, the window also
   has Choose a File…, ADR 0434's route; without file access that button is off and its tip says why. The importer
   always answers, also when the player closes the dialog, and the window's buttons are off only while a copy runs. The
   standalone copy has no such button. The Motion Manager's line no longer says when file access is missing: the
   folder works everywhere.
7. **One file for both copies.** `cl_music.lua` is the same in the package and the standalone item: it uses the
   importer's file access only when the package's importer is loaded.
8. **Only copies this code made are ever deleted.** A copy is written down in `own_music.json` as unused when it is
   begun and when its choice ends, by name and size, and taken off the list once it is chosen. It goes as soon as nothing
   plays it, or at the next start. The folder is never searched for files to delete: a file the player put in
   `own_music` stays, also under a copy's name (its size differs) or in place of one. An `own_music.json` that cannot be
   read is not an empty one: nothing is deleted, it is read again every few seconds, and before anything is written over
   it its text is kept in `settings/own_music_unreadable.json`. A path that is no UTF-8 is written there as its bytes.

## Consequences

- Own music works in the standalone item, and in the package also on servers the player does not host and without
  the Model Hotloader.
- The player copies a file into the folder by hand once; the window cannot open the folder for them (Lua starts no
  program), so it names the folder and copies its path.
- On a Western PC a file with a Japanese title has to be renamed first. A name in the PC's own code page shows with
  marks in place of its letters.
- A copy uses disk space once more; Use the Dance's Music deletes it. A 31.7 MB WAV copied in 22 frames (0.12 s),
  with no frame over 18 ms, in the PoC.
- What an unreadable list named stays in `own_music` without an entry, as does a piece an earlier version of this code
  left there: a player may delete those by hand.
- A file played in place is locked by Windows while it plays. An earlier copy of the player's add-on (before this
  decision) does not read an in-place entry and plays the dance's own music for it.

## Alternatives considered

- **Always in place**, no copies: simpler, but the choice would end whenever the player tidies the folder, and the
  copy is what ADR 0434's store and the Windows dialog's route already are.
- **Only copies, and always ask for another name**: the game does play some files whose names Lua cannot open, so it is
  asked first.
- **Show names in the PC's own code page properly**: Lua is not told the code page, and the tables would be large.
- **Delete every file in `own_music` no entry names** (the first version did, at each start): it also deletes what the
  player put there, and everything when the list cannot be read. Only the names of motions the list knows would leave
  a copy whose choice had ended.
- **A link to download** (`http.Fetch` into `data/`): needs a direct link to an audio file, which most music does not
  have; it could be added to the window later.
- **The desktop importer sets the music**: it already converts any audio with ffmpeg, but it runs outside the game,
  and the user asked for this in the item.
- **An HTML panel's file input** (Chromium's dialog): untested in GMod, and the file's bytes would cross from
  JavaScript to Lua as text.
