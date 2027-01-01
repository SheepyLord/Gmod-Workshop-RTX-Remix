# test_model_layers.py

Runs [model_layers_harness.lua](model_layers_harness.lua.md) under LuaJIT against the shipped module.
Use `python -m unittest tools.tests.test_model_layers`. The test script also discovers it. Twenty-eight
scenarios, each in two modes (the default revisit period and `legacy`, the rule before performance
round 2), cover suffix normalization, late hashes, collisions, ordinary black materials, skin,
submaterials, proxies, two entities of one skin with independent overrides, clientside entities, the separate opt-in shell rule
(`nativeloader_ignore_outline_shells`), map textures named `*_outline` (never hidden), bounded work
per frame with 2001 entities, how often followed entities are looked at again and how soon a change
or a new entity is seen (`revisit`), a missing or changed hash revision, removed entities, toggles,
absent APIs and the backoff after a refused write. LuaJIT lookup follows the toolgun harness and skips when
unavailable. No side effects; exit zero when tests pass.
