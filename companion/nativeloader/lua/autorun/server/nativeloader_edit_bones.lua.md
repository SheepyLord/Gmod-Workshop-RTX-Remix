# nativeloader_edit_bones.lua

Says why Garry's Mod's **Edit Bones** could not start ([ADR 0383](../../../../../docs/decisions/0383-edit-bones-says-why-it-could-not-start.md),
the QoL round of 2026-12-10). Server realm of an RTX start (a single-player game or a listen server's host); nothing
in a start without RTX.

Edit Bones (`lua/autorun/properties/bone_manipulate.lua`, Garry's Mod's own) makes a `widget_bones` entity and, in its
`Setup`, a `widget_bone` entity for each bone with a parent that the model draws at its first level of detail. When the
engine refuses one of them, Edit Bones removes what it made and tells the player only "Failed to initialize bone
manipulation widget." The engine refuses an entity when the game has about 8,180 of its 8,192 networked entities in
use (`server.dll`'s check, read in the public build 27128702), or when the class is unknown. After that line this
script puts the reason in the same player's chat and on the server console:

| Case | Line |
|---|---|
| The networked entities in use and the ones Edit Bones needed reach 8,064 | Edit Bones could not start: the game has *used* of its 8192 networked entities in use and this needed *needed* more. The most: *three classes with their counts*. |
| `widget_bone` is not a registered class | Edit Bones could not start: the game does not know the entity class widget_bone, which an add-on has replaced. |
| Neither | Edit Bones could not start, with *used* of the game's 8192 networked entities in use. The console says why. |

A line is at most 250 characters. The text is translated through `nativeloader/i18n_data.lua` in the host's language
(`nativeloader_language`, else `gmod_language`), as `nativeloader_leftovers.lua` does; the English text is in the
file, its translations in `companion/i18n/<language>.po`.

## How

At `InitPostEntity` (and once at load), `NativeLoaderEditBones.Install()` wraps two functions, once:

- Edit Bones' `Receive` (`properties.List.bone_manipulate`): notes the player whose request runs, calls the original,
  forgets the player; an error of the original is raised again as it was.
- `widget_bones`' `Setup` (`scripted_ents.GetStored("widget_bones").t`, which every new `widget_bones` copies): calls the
  original; when it returns false while a player's request runs, the reason goes to that player.

Edit Bones itself, its widgets and every other path that makes them are unchanged.

## Interface

`NativeLoaderEditBones` (global): `TEXT`, `NEAR_LIMIT` (8064), `Needed(ent)` (the entities Edit Bones makes for
`ent`), `Busiest(limit)` ("class count, ..." of the networked entities), `Reason(ent)` (the line), `Install()`.

## Tests

[test_edit_bones.py](../../../../../tools/tests/test_edit_bones.py.md) runs it in a mocked Garry's Mod
([edit_bones_harness.lua](../../../../../tools/tests/edit_bones_harness.lua.md)).
