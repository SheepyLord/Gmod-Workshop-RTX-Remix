# test_runtime_fsr_frame_generation.py

Checks runtime patch 0149 ([ADR 0452](../../docs/decisions/0452-fsr-frame-generation-by-fidelityfxs-rules.md)), made for
GitHub issue 49 and for the hangs at a change of the resolution: FSR 3 frame generation by the rules of FidelityFX and
Vulkan. It reads the patches' text only.

- `test_a_frame_is_prepared_under_the_submission_lock`: the prepare pass runs between `lockSubmission` and
  `unlockSubmission`, and the copy of the picture is recorded before the lock is taken.
- `test_an_idle_device_has_idle_presenter_threads`: `DxvkDevice::waitForIdle` ends FidelityFX's own threads first.
- `test_recorded_work_is_submitted_before_the_contexts_go`: a new size and a new presenter flush and drain first; the
  contexts go under the lock, and the handle that named FidelityFX's swap chain is cleared before the base class runs.
- `test_a_failed_present_never_keeps_the_swap_chain`: a present that failed marks the swap chain, and
  `recreateSwapChain` skips a new one only for a usable one.
- `test_the_sdks_missing_present_signal`: `submitToGameQueue` recognizes the submission SDK 1.1.4 gets wrong and gives it
  the present semaphore with the right value.
- `test_the_inputs_are_described_as_they_are`: the depth is no depth target for the upscaler or for frame generation, and
  layouts are taken from the images.
- `test_the_picture_has_the_contexts_size_and_format`: FidelityFX gets the copy, not the final output.
- `test_no_later_patch_drops_them` reads the whole series, so an upstream merge that takes these lines out fails here.
- `test_nothing_switches_it_off_under_wine`: the feature works with Proton 11, so no check for Wine may come back.
- `test_the_advice_waits_for_a_players_confirmation`: the companion's start-up hint does not recommend FSR 3 frame
  generation. Change this test with `FSR_ADVICE` when a player on such a card confirms the fix.

What the game does is in the [report](../../docs/handover/issue49-fsr-frame-generation-report.md). From `tools`, run
`python -m unittest tests.test_runtime_fsr_frame_generation`. Exit 0 means all checks passed.
[Patch reader](runtime_patch_text.py.md)
