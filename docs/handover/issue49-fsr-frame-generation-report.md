# FSR 3 frame generation: a lost GPU and a frozen game (GitHub issue 49)

2026-12-21 · Claude · in the review round of that day · runtime patch 0149 (the runtime fork's local branch
`claude/main-0149`, not pushed) · [ADR 0452](../decisions/0452-fsr-frame-generation-by-fidelityfxs-rules.md)

**In short.** The reported crash was not reproduced, and nobody has confirmed a fix yet. A second fault was found on the
way and is fixed: with FSR 3 frame generation on, a change of the resolution froze or crashed the game every time, with
the published runtime too.

## The report

An RTX 3060 (driver 621.47) with the package `0.0.0-dev.20261221093513`: "the game crashes at once when FSR is switched
on, in a map or before one". The log attached to the issue says more:

- the setting was **FSR 3 frame generation**, chosen in the main menu; DLSS super resolution stayed on;
- a map loaded 97 s later, and the device was lost 3.1 s and 46 frames after path tracing had begun;
- the first error came from the **Neural Radiance Cache** (NRC), the package's indirect light on every tier, on the low one,
  which that card gets, with its smallest preset; 8.5 of its 11.8 GB of video memory were free.

It is also what the package told that player to do: its start-up hint recommended FSR 3 frame generation to owners of
RTX 20 and 30 cards, which have no DLSS frame generation.

## What was tried here

Copy of the public build, gm_construct, 1920x1080 unless noted, under the shared lock.

| Run | Runtime | What | Result |
|---|---|---|---|
| 4K | published (0147) | 3840x2160, native resolution, twelve bounces: GPU 97 % busy, 22-28 frames a second | 90 s of FSR 3 with NRC and 22 s without, no error |
| Order | the same with counters | NRC on; then NRC and Reflex off | 900 frames, none prepared before the last one was presented |
| Resolution | published (0147) | one change to another video mode | endless loop in AMD's clean-up; Windows logged a GPU fault (nvlddmkm 13 and 153) |
| Resolution | a first version of 0149 | the same, twice | once a hang in AMD's wait for its presents, once a crash through a freed swap chain |
| Every change | 0149 | seven video modes, four window sizes, minimized and back, the feature off and on three times, in two runs; the run with the minimized window was on a state before the last corrections | no hang, no error |
| Stress | 0149 | eight video modes and nine times off and on again within 0.4 s, in 45 s | no hang, no error, a clean quit |
| Pictures | 0149 | the FSR upscaler and FSR 3 frame generation, still and turning, ten screenshots | clean |
| The report's order | 0149 | DLSS, NRC and FSR 3 frame generation set once, then five maps by `map`, `changelevel`, `disconnect` and `map` | 54-115 frames a second drawn, no hang, no error |

After the last three runs Windows' log held no fault of the graphics driver.

`mat_setvideomode` cannot be run from Lua: the render guard refuses it in RTX sessions, and Garry's Mod blocks it on the
server too. The runs typed it into the game's console. The Vulkan checking layer was tried and given up: the game ended
at its start twice under it. No card older than an RTX 50 was at hand.

## What reading found

Two readers went through the runtime's code against the full source of FidelityFX SDK 1.1.4. The five faults are in
[ADR 0452](../decisions/0452-fsr-frame-generation-by-fidelityfxs-rules.md). A third reader checked them. All are real, and
**none is shown to be the reported crash**. The two that a slower card makes likelier do not fit the log well:

1. **Two threads in one context.** On a slow card the CS thread could prepare a frame before the last one is presented,
   and the library would destroy image views of a frame the GPU still works on. It takes a stall of about 10 ms in the
   presenting thread, and the reporter's game crashes every time.
2. **Queues waited for without a lock**, each time interpolation goes on or off. That would fail in the second of the
   switch, and the reporter's GPU was lost 46 frames later.

**What the review corrected in the first version of this patch:**

- It named another cause: the interpolation reading the final output on the async compute queue while the next frame
  wrote NRC data into the same memory. That cannot happen. The runtime gives FidelityFX a present queue without graphics,
  so the library composes on the game's queue and forces the interpolation there, in order
  (`FrameInterpolationSwapchainVK.cpp`, `init` and `setFrameGenerationConfig`). The option and the second copy made for it
  are gone.
- It reported the feature as unsupported under Wine. This project had measured it working with Proton 11.
- It took a finished wait for presents as proof that FidelityFX's presenter threads were done. They are not: the SDK
  signals a present as done before it calls `vkQueuePresentKHR`.

## Tests

- [`test_runtime_fsr_frame_generation.py`](../../tools/tests/test_runtime_fsr_frame_generation.py.md) reads the patch: the
  lock, the order of a new swap chain, the missing signal, the inputs, no check for Wine, the hint.
- `test_companion_qol.py`: the hint for an RTX 20 or 30 card names DLSS only.

## What is left

- **The reporter.** Issue 49 stays open until its author, or another owner of an RTX 20 or 30 card, has tried a package
  with patch 0149. No reply was posted: that needs the user's word. If it is fixed, set `FSR_ADVICE` back to true.
- If it is not fixed, ask for one start with the GPU crash dump on (`"diagnostics": {"gpu_crash_dumps": "next_start"}` in
  `native-loader\config.json`) and the dump from `native-loader\logs\gpu`.
- Not tried: a card slowed down to a 3060's speed (`nvidia-smi -lgc`, needs an elevated prompt), exclusive fullscreen,
  and Radeon or Arc cards.
- At the next FidelityFX update, read `submitToGameQueue` again: it knows how SDK 1.1.4 submits.
