# The review before the upload (2026-12-07)

The user's request: "Perform a round of code review for all changes, fix potential issue you found, then push to
GitHub and Workshop." The Workshop item still held the build of `75752c1b` (2026-12-06); `main` had gone on to
`93be0203` under a hold ([ADR 0362](../decisions/0362-a-hold-keeps-the-workshop-item-as-it-is.md)) while the user
tested the server view in their own game.

## What was reviewed

- `75752c1b..93be0203` on `main`: Codex's `codex/rtx-server-si` as merged and reworked (ADRs 0343-0368): the RTX
  client module's origin hook, server view, owned paths, stock Lua pins and server keys (`loader/client`), the
  companion's debug commands and defaults, the Model Hotloader's, material editor's and portals' settings, the
  fixes' physgun colour and model material reader, the publisher's hold and the runtime packager's rename.
- The hip swing end of the Dynamic Ragdoll Collision Joint, built by its own session and handed over uncommitted
  (worktree `out/worktrees/hip`, branch `hip-swing-end`).

Not reviewed here: the loader (`loader/core`, `loader/proxy`; no change in the range), the runtime (none), and the
two local loader branches that wait for a loader release (`loader-manifest-4mib`, `loader-diagnostics-main`).

## Findings

| # | Where | What | Outcome |
|---|---|---|---|
| 1 | `loader/client/owned_paths.cpp` | On a server you join, every file in a search path the view did not know (`WORKSHOP`, `DOWNLOAD`, `THIRDPARTY`, `BSP`, a mounted game's folder, an add-on's title) was hidden from the server's Lua: Sandbox's Games and Addons lists empty, content checks always false | Fixed: such a path is judged as the game's ([ADR 0370](../decisions/0370-the-server-view-answers-files-and-runstring-as-the-game-does.md)) |
| 2 | `loader/client/server_view.lua` | The view's `RunString` raised a chunk's error into its caller; GMod's reports it and returns | Fixed (ADR 0370) |
| 3 | Model Hotloader, `mmdhl_prop.lua`, `settings.lua` | Since ADR 0345 another player's Static Prop tool placed with the default collision, gravity and surface on a server that runs the Hotloader, and the saved NPC health was lost outside the library's request | Fixed: the four choices go to a server that pooled their channel, and to no other ([ADR 0371](../decisions/0371-a-hotloader-server-is-told-the-choices-it-reads-without-a-request.md)) |
| 4 | `server_view.lua` | `hook.GetTable()` answers a copy of every event's table; an add-on's edit of it changes nothing | Left, after building the fix: handing over the game's own table where the package has no hook lets a script that kept it from before the package's late start see the package's hook later (ADR 0370, "Considered and left") |
| 5 | `server_view.lua` | A server's own name that contains one of the package's words (`rtx` inside `StartXP`) is missing from what its own Lua lists | Left: the package's C callbacks are known only by name; a narrower rule needs its own round |
| 6 | `owned_paths.cpp`, `server_view.lua` | Every package's `native/` folder and the package's add-on files under their mounted names are visible in `GAME`; found in the second pass: `package.loaded._G` was the game's own global table | `native/` hidden and `package.loaded` answered with the view's tables (ADR 0370); the mounted names left, since some replace stock files a server may rightly look for |
| 7 | `packages/fixes/files.json` | The rebuilt client module's record named an absolute local path (AGENTS.md rule 10) | Fixed: `<repo>` |

Checked and found right: the origin hook's labels and their use of the checked `lua_shared.dll` builds; the stack
handling of the interceptor (GMod's `RunStringEx` pushes a message only for a compile error, which the module leaves
to GMod's own call); every default bind of `config_default.cfg` against ADR 0368's list of controls (none is
refused); the bounds of the fixes' `.mdl` reader; the publisher's hold; the hip change's use of a degree of freedom
without a lower end in `A.Moment`, `A.JointGradients` and `A.Step`.

## The hip swing end

Merged as its session built it, with its decision renumbered from 0367 to
[0369](../decisions/0369-a-hip-folded-past-its-swing-end-is-pushed-back.md) (0367 and 0368 were taken while it
waited) and `anatomy_model.lua` indexed again. Its own tests pass (`test_hotloader_anatomy.py`, 35 tests).

## Checks

- `test_owned_paths.cpp`, `server_view_harness.lua` (`compile`, `hooks`, `facades`, `globals`), `hotloader_server_harness.lua`
  (`userinfo`, `settings_sync`, `prop_tool_settings`): each new check fails on the code before its fix.
- The RTX client module rebuilt and recorded (`repo_builds.py refresh`).
- The full Release gate (`tools\test.ps1 -Config Release`) from the integration worktree.

Not tested: none of the fixes in a running game (the view's fixes need another player's server on one of the two
checked builds; the Hotloader's message needs two players). The user's field game ran the test package of
2026-12-06, which has none of this review's fixes; it gets them with the Workshop item.

## The upload

The hold was released on the user's word in this request, and item 3829070317 was updated from `main` after the
gate. The first build with the server view for every subscriber.
