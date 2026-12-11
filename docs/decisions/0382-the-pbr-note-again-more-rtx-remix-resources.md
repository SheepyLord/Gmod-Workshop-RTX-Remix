# 0382. The main menu's PBR note again: more RTX Remix resources, shown once more

- Status: Accepted 2026-12-10, the user's QoL request of the same day (item 10 of the round). Supersedes
  [ADR 0219](0219-the-pbr-note-one-line-three-buttons-ten-seconds.md)'s text and its cookie; its buttons, its ten
  seconds and the rest stand. Package only (`companion/nativeloader/lua/nativeloader/menu/pbr_note.lua`).

## Context

The user: "Add a small note (can be hidden forever) in the main menu, telling user that they can get more Remix PBR
resources at https://steamcommunity.com/workshop/filedetails/?id=3834474695". ADR 0219's note says that (for maps: "Demo
PBR packs for maps are in SheepyLord's RTX Remix collection on the Workshop.") and has a button to hide it for good.
In the user's own game its menu cookie `nativeloader.pbr-note` was `dismissed` (read on 2026-12-10, read only, from the
field install's `garrysmod/mn.db`): they had closed it for good and no longer saw it. Since ADR 0219 the collection
also holds character packs, so "for maps" no longer says what it offers.

## Decision

1. **The note's text is broader:** "More RTX Remix PBR resources", then "More Remix PBR resources are in SheepyLord's
   RTX Remix collection on the Steam Workshop."; it opens the user's address
   `https://steamcommunity.com/workshop/filedetails/?id=3834474695` (`gui.OpenURL` first, Steam's file view as the
   fallback, as before).
2. **A new cookie, `nativeloader.pbr-resources`.** The note is shown once more to everyone, also to players who closed
   ADR 0219's note for good; Don't show again writes the new key, and `nativeloader_pbr_note_reset` clears it. The old
   key is left as it is.
3. Everything else stays: RTX starts only, the top right of the main menu, mouse only, Hide until the next start,
   hidden by itself after ten seconds on screen (the time stops while the pointer is over it).

## Consequences

- Two new companion messages replace two old ones, translated into the six languages by Claude (not reviewed by a
  person).
- A player who had dismissed the old note sees the new one at the next start, once, until they hide it again.
- Tests: `tools/tests/test_pbr_note.py` (the real script in a mocked menu realm, an `old-dismissed` scenario).
