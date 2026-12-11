# view_model_pass_harness.lua

Runs the companion's [nativeloader_view_model_pass.lua](../../companion/nativeloader/lua/autorun/client/nativeloader_view_model_pass.lua.md)
(client realm) in a mocked Garry's Mod ([ADR 0385](../../docs/decisions/0385-path-tracing-through-the-view-models.md)).
`render`'s reads and screen draws, `surface`'s draws and `cam.Start2D`/`End2D` are recorders that note each call and
the Lua source two frames up (what the render guard would name as the caller); a fake add-on chunk
(`@lua/autorun/client/fake_addon.lua`) makes the calls as statements; hooks are fired by hand.

```powershell
luajit tools\tests\view_model_pass_harness.lua <repo> <scenario>
```

| Scenario | Checks |
|---|---|
| `world-read` | A read before the view models is made at `PreDrawEffects` with its argument, and the add-on's file and line are named |
| `view-reads-in-order` | Three reads inside the view model pass are made after it in their order |
| `target-bound` | With a 256 x 256 target bound (`ScrW`/`ScrH` then answer 256, as in Garry's Mod) a read and a 2D draw are made at once: a gun screen charm's text stays |
| `view-2d-dropped` | Inside the pass a 2D rectangle and a screen quad into the screen, and a quad into a target of the screen's size, are left out (not the 2D camera) and named |
| `world-2d-named` | Before the view models a 2D draw is drawn and named |
| `perspective-text` | `surface.DrawText` outside `cam.Start2D` inside the pass is drawn |
| `after-view-models` | After `PreDrawEffects` nothing changes |
| `guard-refuses` | When the guard refuses, the read and the draw reach it at once, the guard is asked about the add-on and sees the add-on as the caller |
| `switch-off` | `nativeloader_guard_view_models 0` changes nothing |
| `target-views` | `PreDrawViewModels`/`PreDrawEffects` with a target bound (a view into a target) neither open nor close the window |
| `power-of-two` | A moved `UpdatePowerOfTwoTexture` answers the power-of-two texture |
| `dispatcher-first` | The render guard's `BeforeEvent` steps are filled in; with them run first, a read is made when the view models end, and an add-on's 2D draw and read in `PreDrawEffects` are made as they are |
| `same-frame-begin` | The frame's own `PreRender` hook after the dispatcher's step keeps the reads already queued |
| `hud-closes` | Without `PreDrawEffects`, `PreDrawHUD` ends the window: the read is made and the HUD's 2D drawn; the dispatcher's steps for `RenderScreenspaceEffects` and `PreDrawHUD` are set |
| `post-render` | `PostRender` makes a read left over |
| `bounded` | Past 64 reads a frame the rest are made at once; all 70 are made |
| `no-rtx` | Nothing is installed in a start without RTX |

Prints `PASS <scenario>` and exits 0, or `FAIL <scenario>: <why>` and exits 1. Run by
[test_view_model_pass.py](test_view_model_pass.py.md). No files, game or network.
