# edit_bones_harness.lua

Runs the companion's [nativeloader_edit_bones.lua](../../companion/nativeloader/lua/autorun/server/nativeloader_edit_bones.lua.md)
(server realm) in a mocked Garry's Mod and checks the reason it gives when Edit Bones cannot start
([ADR 0383](../../docs/decisions/0383-edit-bones-says-why-it-could-not-start.md)). The mock has a ragdoll of six bones
(Edit Bones needs four entities for it), a few networked entities of three classes and one server-only entity, and an
Edit Bones whose `Receive` makes a `widget_bones` and says Garry's Mod's own line when its `Setup` returns false.

```powershell
luajit tools\tests\edit_bones_harness.lua <repo> <scenario>
```

| Scenario | Checks |
|---|---|
| `success` | Nothing is said when `Setup` succeeds; a second `Install` wraps nothing again |
| `full` | With 8,170 entities in use: Garry's Mod's line first, then the reason in the chat with the count, the four needed and the three largest classes; the server-only entity is not counted |
| `unknown-class` | Without a registered `widget_bone`: the line saying the class is unknown |
| `other` | With 412 entities in use: the line with the count |
| `nobody-asked` | `Setup` failing outside a request tells nobody and returns its own answer |
| `receive-error` | An error of Edit Bones' own `Receive` is raised again and the asking player is forgotten |
| `late` | Edit Bones not loaded when the file runs: `InitPostEntity` installs it, then `full`'s checks |
| `translated` | `nativeloader_language` `fr` and an `i18n_data.lua` with the French line: the line in French |
| `long` | Three 90-character classes: the line is cut to 250 characters |
| `no-rtx` | Nothing is loaded or wrapped in a start without RTX |

Prints `PASS <scenario>` and exits 0, or `FAIL <scenario>: <why>` and exits 1. Run by
[test_edit_bones.py](test_edit_bones.py.md). No files, game or network.
