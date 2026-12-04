# 0333. The Weather setting and the editor's Preset weather are one choice

- **Status** Accepted 2026-12-03: the user's request of 2026-12-03, "The weather setting in Sky and weather does not do
  anything, make it link to the "start from" dropdown in the Enhanced sky editor setting. Rename the "Start from" to
  "Preset weather"".
- **Scope** The companion's Lua (`nativeloader_sky.lua`, `enhanced_editor.lua`, `enhanced_editor_panel.lua`,
  `enhanced_sky.lua`) and its translations. No native module, loader or runtime change.

## Context

The Sky and weather page's **Weather** sets `nativeloader_weather`. In the Enhanced sky (the default since ADR 0267)
the clouds and air come either from that weather or, with **My own look** on, from the Enhanced sky editor's controls.
Editing any cloud or air control turned My own look on, and the editor's **Start from** box loaded a weather or a look
into the controls with My own look on too. A weather chosen on the Sky page then changed only the rain, snow and sand
("The weather always controls rain, snow and sand"): after any edit, the Weather box seemed to do nothing. With My own
look off, the controls kept whatever look they last held, so the first edit made the clouds jump to it.

## Decision

- The editor's box is **Preset weather**. Its twelve weathers are the Sky page's Weather: choosing one on either page
  sets `nativeloader_weather`, the weather's look fills the editor's controls (written as the editor's own, so no edit
  is counted), **My own look** turns off, and the sky changes to the weather. The weather the sky already has, chosen
  again (or **Reset to current weather**), does the same, so it ends an own look; "(leave to Remix)" turns the own
  look off too.
- A weather chosen in the editor changes the sky in the editor's two seconds, as its looks do; one chosen on the Sky
  page or by its setting takes **Weather change (s)**, as before.
- The built-in looks and the saved looks stay in Preset weather below the weathers and fill the controls as the
  player's own look, as Start from did.
- The box shows what the sky shows: the weather's name, "(leave to Remix)", **My own look**, or "My look (name)".
- Editing a control still turns My own look on, now from the weather the sky shows; the weather still controls rain,
  snow and sand under an own look.

## Consequences

- Choosing a weather replaces an unsaved own look in the controls; the page says to save a look first.
- The help texts of both pages say the two are one setting (three new texts in the six languages).
- `test_companion_sky.py` and `enhanced_editor_harness.lua` drive both boxes through the real panel code; five
  deliberate breaks of the change each fail a test.

## Alternatives

- **Show the weather's look in the controls without turning the own look off**: the Weather box would still do
  nothing visible after an edit, which is what the user reported.
- **Keep two separate boxes and only copy the name across**: two controls for one thing, and the editor's would still
  start from a stale look.
