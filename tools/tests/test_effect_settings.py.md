# test_effect_settings.py

The user's rule of 2026-12-24: "make sure the effects are adjustable". Every setting of water, glass, fire and smoke, lit smoke, life and feelings,
ragdoll joints, bullet holes and the active ragdoll has a control on a page, a text in all seven languages, a default inside its
range and a way back with the button of every page that shows it (of Hair and Clothing, an older page, only what it shows is checked); no slider goes beyond its setting; and the large switches stand together on
the RTX Remix tab's page **New effects**.

[`effect_settings_harness.lua`](effect_settings_harness.lua.md) builds the shipped pages and touches every control, so the test
needs no list that somebody would have to keep: **a new setting without a control fails it.** One that is not for players goes into
`NO_CONTROL` with its reason, a switch that is off for a new player into `OFF` with its own (the large ones may not be). Needs LuaJIT, else it is skipped.

`python -m unittest tools.tests.test_effect_settings`, or as part of `tools\test.ps1`.

The effects inventory expects resting reflexes, ordinary fall tension and upright
stumbling to start on in Life. The standalone EEER migration table still uses its
own source defaults to identify saved choices.
