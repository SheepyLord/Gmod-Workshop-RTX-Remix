# 0434. A player's own music for a dance

- **Status** Accepted 2026-12-20, from the user's request of 2026-12-20 to the coordinating session: "Allow user to
  import custom music to override the pre-set music for a dance."
- **Scope** The Character Motion Importer's Lua only (`packages/character-motion-importer`): `cl_music.lua` (the store
  and playback), `cl_importer.lua` (two helpers on the importer's file route), `cl_menu.lua` (the Motion Manager's
  line), `sv_commands.lua` (the music start for every dance), the nine catalogs; tests. No loader, runtime or native
  module changes.
- **Number** 0434, given to this branch with 0433 and 0435.

## Context

- A dance's music is the motion's: the importer (desktop or in game) copies a music file with the motion, and the
  motion's JSON names it (`music.sound`, a path under `sound/` or `data/mmd_vmd_npc/music/`). The server sends that
  path to the players near the dancer, and each plays it from its own game files.
- **Lua reads no file outside the game.** The in-game importer reads the files a player chooses through the Model
  Hotloader's native file access (`mmdhl.FileAccess`: a Windows dialog in its worker process, then chunked reads),
  which answers only in single player and for the host of a game (`file_access.lua`: on another server every client
  script comes from that server). It writes the music to `data/mmd_vmd_npc/music/<id>.<mp3|ogg|wav>`, the file types
  `sound.PlayFile` plays and `file.Write` may write.
- Other players do not have a file one player chose; a server could take it from the player only by a transfer the
  add-on does not have and should not grow for this.

## Decision

1. **The choice is the player's, on their computer.** The chosen file is copied to
   `data/mmd_vmd_npc/own_music/<motion id>.<mp3|ogg|wav>` (the type from its first bytes, as the importer does) and
   listed with its own offset in `data/mmd_vmd_npc/settings/own_music.json`. It plays instead of the dance's music for
   that player, in every game with this version of the add-on, also on other servers (the copy is on their computer;
   a client runs the server's copy of the add-on's Lua); other players hear the dance's own music. The Motion Manager
   says so on its line. A new choice is copied beside the earlier one and renamed over it only once it is whole.
2. **It also gives a dance without music one.** The server now sends the music start for every dance whose music is
   on (with an empty sound path when the motion has none) and names the motion in it; a client with its own music for
   that motion plays it, the others have nothing to play. Music turned off for a dance still means none.
3. **Its offset is its own**: the Motion Manager's offset field and Save Offset edit the player's music's offset
   (kept on their computer, at most 60 s either way) while they have one, and the dance's offset (kept by the server,
   at most 5 s) otherwise. Preview Music Only plays what the player hears.
4. **Chosen through the importer's route**: `MMDVMDNPC.Importer.PickAudio` and `MMDVMDNPC.Importer.CopyAudio` use the
   same file access and checks as the importer's music. Without it (no Model Hotloader, file access turned off, a
   game the player does not host) the line says why and Choose Your Music opens the importer's Resolve window; music
   chosen earlier still plays and Use the Dance's Music still works.
5. **Use the Dance's Music** deletes the copy and the entry; deleting a motion from the Motion Manager leaves the
   player's music for it (a motion imported again under the same id finds it).

## Consequences

- The list's Music column shows `yours` for motions with the player's music.
- The server sends one music start per dance more often than before (for dances without music); it is a few bytes
  to the players near the dancer.
- The music follows the dance as any dance's does (ADR 0433); a song shorter than the place the dance starts at
  (Play from frame, ADR 0435) plays nothing, as with the dance's own music.
- The tool's own panel keeps its offset slider for the dance's offset.

## Alternatives considered

- **Override for everyone, on the server**: other players do not have the file, and sending it needs a transfer
  through the server the add-on does not have; the server would also keep music of one player's choosing.
- **A path to a file outside the game instead of a copy**: `sound.PlayFile` plays only files in the game's search
  paths; the copy is what lets it play at all.
- **A new message for the motion of the music**: the start message carries it after its old fields.
