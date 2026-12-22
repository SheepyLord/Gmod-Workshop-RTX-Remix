# 0452. FSR 3 frame generation by FidelityFX's rules

- **Status** Accepted 2026-12-21, in the round the user asked for that day ("Review and merge all items, and also review
  the repo's current state"). GitHub issue 49 is not reproduced and waits for its reporter.
- **Scope** Runtime patch 0149; the companion's start-up hint. Package only, no loader change.
- **Report** [issue49-fsr-frame-generation-report.md](../handover/issue49-fsr-frame-generation-report.md).

## Context

- A player with an RTX 3060 (driver 621.47, the package of 2026-12-21) reports that the game crashes at once when FSR is
  switched on, in a map or before one. Their log: **FSR 3 frame generation** chosen in the main menu, a map loaded 97 s
  later, and the GPU device lost 3.1 s and 46 frames after path tracing began.
- It is the setting the package recommends to that card: the start-up hint tells RTX 20 and 30 owners, whose cards have
  no DLSS frame generation, to choose FSR 3.
- It does not happen here. An RTX 5090 at 3840x2160, native resolution and twelve bounces (22-28 frames a second, the
  GPU 97 % busy) ran it for 90 s with the Neural Radiance Cache and 22 s without on the unchanged runtime.
- **A change of the resolution with FSR 3 frame generation on does fail here**, with the published runtime too: once a
  GPU fault in Windows' log and an endless loop in AMD's clean-up, once a hang in AMD's wait for its presents, once a
  crash.
- The code, read against the full source of FidelityFX SDK 1.1.4 by two readers, does five things that library or
  Vulkan does not allow:
  1. **Two threads in one context.** Presenting dispatches optical flow and interpolation on the submission thread; the CS
     thread records the next frame's prepare pass in the same context. AMD's `super-resolution-interpolation.md`, "Thread
     safety", names this race. If the CS thread overtakes a present, it also destroys the image views of a frame the GPU
     still works on. In 900 counted frames here it never did; the slower the card, the longer the window.
  2. **Queues waited for without a lock.** Each time interpolation goes on or off, FidelityFX waits for all four queues and
     the device. On the CS thread that ran while the submission thread, or the application thread's uploads, could be
     submitting to the same queue.
  3. **A new swap chain.** Commands that used the contexts were submitted after the contexts were gone. The base class
     destroyed FidelityFX's proxy swap chain a second time. After a present that failed, a swap chain of the right size
     was kept, although that frame had used up its semaphores.
  4. **A fault of the SDK's own.** A frame without interpolation that gets no image, because the window has just changed,
     is counted as sent, but its present semaphore is never signalled. Every later wait for the presents then never ends.
  5. **Inputs described as something else.** The depth, an R32 colour image, was given as a depth target, so D32 views were
     made of it (the FSR upscaler did the same). Depth, motion vectors and the images to present were not in the layout
     they were declared in. A picture larger than the window is refused by FidelityFX, which then presents an image it
     never wrote.
- None of the five is shown to have caused the report. Points 1 and 2 are the ones a slower card makes likelier, but the
  log speaks against both: interpolation went on 46 frames before the loss, not in the same second, and a rare race does
  not fit a crash that happens every time.

## Decision

1. Outside a present, FidelityFX's contexts are used only with DXVK's submission lock held. Taking it waits for the last
   present, which is the order AMD asks for; holding it keeps the queues still. `DxvkDevice::waitForIdle` first ends
   FidelityFX's presenter threads by switching interpolation off until the next prepared frame: waiting for its presents
   is not enough, because the SDK signals a present as done before it makes it.
2. A new swap chain, for a new size or a new presenter: submit what was recorded, drain the CS thread, wait for the GPU,
   then destroy the contexts and clear the handle that named the proxy. After a failed present the swap chain is always
   made again. If FidelityFX cannot make its own, the session goes on with a plain one and without frame generation.
3. FidelityFX submits to the game's queue through a function of ours, which it allows. The function recognizes the
   submission of point 4 (no commands, two semaphores signalled, as no other has) and adds the missing signal.
4. The inputs are described as they are, for frame generation and for the FSR upscaler. The picture without its HUD is
   copied to the context's size and format.
5. Under Wine nothing changes: FSR 3 frame generation was measured working there with Proton 11
   ([proton-report.md](../handover/proton-report.md)). A check in the fork that switched it off ran only on a path that is
   gone now.
6. The start-up hint stops recommending FSR 3 frame generation until a player on such a card confirms the fix
   (`FSR_ADVICE` in `nativeloader_upscaling_hint.lua`). The choice stays in the RTX Remix tab and in Alt+X.

**Rejected:** interpolating on the async compute queue, or two copies of the picture that take turns. A first version of
this patch had both, on the idea that the interpolation overlapped the next frame's radiance cache data in the final
output's memory. It cannot: with the queues the runtime gives it (`dxvk_adapter.cpp` picks a present queue without
graphics), FidelityFX composes on the game's queue and forces the interpolation there, in order.

## Consequences

- The resolution, the window's size and the feature can change in any order while it runs.
- One image of the output's size for players who choose FSR 3 (16.6 MB at 1920x1080, 66 MB at 3840x2160). The wait for the
  last present was 0.001-0.004 ms a frame.
- `submitToGameQueue` knows the shape of SDK 1.1.4's submissions. Read it again when the SDK changes. It learns the
  semaphore from the first frame a new swap chain presents without interpolation; a window that changes in the
  milliseconds before that frame can still hang the game.
- **Nobody can say yet that the reported crash is fixed.** Issue 49 stays open until its reporter, or another owner of an
  RTX 20 or 30 card, has tried a package with patch 0149. Until then those players do not hear of a feature that may
  well work for them; that is the smaller harm.
