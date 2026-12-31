# character_renderer_harness.lua

Runs the [client controller](../../companion/nativeloader/lua/autorun/client/nativeloader_renderer.lua.md)
against a simulated overlay, material reload and submitted world frame. The test has separate clocks for the
request, the new shader family and the first good picture. It rejects a second owner, a replay after drawing,
an acknowledgement before either shader notification or shadow restoration, and any write to a Remix option.

```powershell
luajit tools/tests/character_renderer_harness.lua <controller.lua> <case>
```

| Case | Observation |
| --- | --- |
| `missing`, `fixed`, `vr` | The older runtime, a start with only fixed materials and the exclusive VR view keep their existing behaviour. |
| `idle`, `mixed`, `rapid`, `race` | No work per frame in settled RTX. Both controls share a choice. Repeating a choice, reversing before a switch, or clicking during acknowledgement cannot replay a stale request. |
| `confirmrace` | A submitted frame alone cannot end the poll while the renderer still declines acknowledgement. |
| `replayrace`, `replayraceback`, `replayraceguest`, `replayraceguestback` | After a failed replay, a click before the next Think cannot confirm that family. Either direction can recover the last good view without waiting through a guest pause. The next switch observes the pause. |
| `server`, `poster` | The 20-second guest pause is cancellable. A poster holds the request until it finishes. |
| `launch`, `map`, `startup` | Source at launch, a pending click when leaving, the choice on the next map and a long wait for the initial traced scene. |
| `frame`, `covered` | A change of renderer or shader family alone cannot confirm a switch. A covering menu can hold up scene submission. |
| `sourcefail`, `rtxfail`, `replay`, `replayback`, `refused`, `refusedback`, `unavailable`, `unavailableback`, `nosubmit`, `noreturn` | In either direction, a stalled material change, failed replay, refused renderer, missing shader answer or missing picture restores the previous choice. The next request can succeed. |

Each case prints `PASS` and the case name on success and exits 0. A failed assertion exits nonzero.
No files, settings, graphics devices, game processes or network connections are changed.
