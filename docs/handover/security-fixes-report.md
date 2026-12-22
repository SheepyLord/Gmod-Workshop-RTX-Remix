# The security review's fixes

2026-12-21 · Claude · branch `security-fixes`, in the review round of that day · the RTX fixes' twenty-sixth native patch,
the debug module 0.2.3, the Model Hotloader's natives ·
[ADR 0454](../decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)

**In short.** Six findings of that day's review are fixed. A second reader had confirmed all six. Looking for the same fault
elsewhere found it in three more places, and those are fixed too. The runtime's half is
[ADR 0455](../decisions/0455-a-mods-files-name-no-other-computer.md).

This report says what is refused now. It does not say how an older version can be misused.

## The findings

| Finding | What was wrong | Now |
|---|---|---|
| 1, options | An allowed Remix option whose value is text took any text from Lua | One plain line, in the form that option's reader knows; the three shortcuts of `RemixConfig` ask too |
| 2, the map reader | An answer held the loaded map by a pointer while it built Lua tables, which can run other Lua | Each answer has a share of the map and is built in a protected call; `Load` builds the new map apart |
| 7, loader updates | A file of choices that could not be read counted as "install by itself" | No consent. The box offers Install; an unreadable file stays as it is |
| 3, account ids | Ten lines of three documents named three Steam accounts | `<account A>`, `<account B>`, `<account C>`, and a check |
| 9, the package workflow | The workflow, `tools/ci/README.md` and the component map said that no native binary comes from `packages/` | Three files do, and the texts name them |
| 10, drive paths | Two documents had gained a drive path | A placeholder. No recorded count: the second reader found it costs more than it saves |

Every other way for Lua, a map config, a mod's layer or the companion to put text into an option was followed. The map
configs, the companion, VR, the bullet break simulator, RTX Water and the content packs' companion all go through
`RemixConfig.SetConfigVariable`, so the policy sees them. The package's own option layers hold constants and numbers. A mod's
layer may not hold text at all (patch 0101), and a content package may not carry layers. The debug module has a second way
to the runtime behind its developer gate; it checks the same rule now.

## The same fault in other natives

Read for it: `glass/native`, `engine_guard`, `fs_accel`, `loader/client`, `vr/native`, `delirium/native`, the Model
Hotloader's natives, the debug module, RTX Water and every Lua function of the fixes' module.

**Found and fixed:**

- **The fixes' texture tracker and categoriser.** Reading a material runs its proxies, and those can ask the tracker to
  clear its cache in the middle of a walk over it. Such a request now waits for the end of the walk.
- **The debug module.** Four lists were gone over in place while their entries were pushed. They hand out copies.
- **The Model Hotloader.** The pose functions read tables with metamethods after they had looked up the character; they
  read them raw. Two functions pushed text while they held a lock. A character, a map's characters or a preview could be
  freed while it was drawn; it is now freed when the draw ends.

**Not affected:** the others. They copy first, or push only numbers.

## Tests

Every fix in code has a test that fails without it. For the texture tracker and the Hotloader's pose functions that is a
check of the source (`test_lua_safety.py`). The corrected texts have none.

| Test | With the fix | Without it |
|---|---|---|
| Option policy (`remix_option_policy_test.cpp`) | 87 options of the runtime, every control character for every kind of option; all values the package's map configs and content profiles set are taken | It took 20 of 20 values with a control character or a quotation mark |
| Map reader, with a stand-in Lua that runs other Lua at every call that may (`map_reader_lua_test.cpp`) | 4,518 answers, each whole or an error, every map released | Values out of freed memory, then the process ends. With a shared pointer alone, a map stays in memory after each error |
| Map reader, with the game's own Lua library | Finalizers ran inside 57 answers: none wrong, no map left over | The process ends |
| Texture tracker (`cache_walks_test.cpp`) | Pass | New class |
| Debug module, the two built DLLs (`reenter`) | Pass on both engine lines | The released DLLs lose an entry of their list |
| Hotloader (`draw_scope`) | 15 checks | The draw uses a character that was freed |
| Choices (`test_update_consent.cpp`, the notice's `unreadable`) | Pass | Two of six cases fail, and the box installs by itself |
| Steam ids (`test_check_repo.py`) | Pass | New rule |

- **The Hotloader's C++ tests** on the merged natives: 44 of 46 pass, `windows_packed_models` included.
  `character_import_worker` needs a script this source copy does not hold. `animated_carriers_and_sharing` passes with a
  scratch folder of 58 characters and fails with one of 77, a limit it had before.

**In the game.** One session on the copy of the public build: gm_construct at 1920x1080 on a hidden desktop, the package
built from this branch, a client probe.

- The rebuilt modules load: the fixes', the debug module (0.2.3), the Model Hotloader's and the RTX client module. The game
  path traces, and an imported character stands there drawn and posed as it should.
- **Options.** Five options, each with 102 values that hold a control character or a quotation mark: 498 of the 510 were
  refused, and no refused value changed its option. The other twelve hold a zero byte. The module reads Lua's text up to
  that byte, for the check and for the runtime alike, so what follows it reaches neither. Six values out of their option's
  form and the three shortcuts were refused, and a valid value was taken every time.
- **The map reader.** 320 answers of its functions while finalizers unloaded the map, loaded another, asked for more or
  raised errors. In 183 of them a finalizer ran inside the answer. 272 answers were whole and the same as without
  finalizers, 39 ended with the finalizer's own error, 9 found no map, because it was unloaded before they had their
  share, and none was wrong. The fixes' map interface went on.
- The game quit normally, and the copy's 2,902 Steam files were intact after the uninstall.

## What was not tested

- **A character removed by its own material while it is drawn.** The probe had a mistake in that step, so the game did not
  get there. The case rests on the C++ test `draw_scope`.
- **The x86-64 branch in a game**, left out to run fewer games. Its modules come from the same sources; the built debug
  module and the built fixes module of both engine lines run in the offline tests.
- No released version was attacked in a game. The old code ran in test processes only.
- The Dynamic Active Ragdoll, VR and a real server.

## For the next agent

- The natives' rule is ADR 0454, decision 2. A new `LUA_FUNCTION` of `RTXMapReader` goes through `answer`, and
  `test_lua_safety.py` fails if it does not.
- A new Remix option of text needs a form in `TextRule` before it can be allowed; the option regression fails without one.
- The RTX client module's sources changed (`loader/client/module.cpp`, `update_consent.cpp`, `update_consent.h`). Its stored
  copy is rebuilt with the round's other change to that module; until then `check_repo.py` names it.
- If the fixes' module is built again for another reason, `SetConfigVariable` could read its text with the length, so that a
  zero byte is refused like the others. Nothing depends on it.
- The repository's history still holds the account ids.
