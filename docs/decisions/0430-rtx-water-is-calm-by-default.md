# 0430. RTX Water is calm by default

- **Status** Accepted 2026-12-19 (package only), the user's request during the work on
  [ADR 0429](0429-rtx-water-keeps-the-maps-water-faces-undrawn.md): "Please change the default water look to calm
  without waves."
- **Scope** RTX Water's `cl_core.lua` (the wave pattern Auto resolves to, gm_construct's built-in profile) and a test.

## Context

RTX Water's **Waves** setting (`rtx_water_waves`) offers Auto (map default), Calm (mirror flat), Ripples and Waves; its
default is Auto. Auto took the waves of the map's profile (a map add-on answers the hook `RTXWater_MapProfile`) and,
without one, Ripples. RTX Water's own built-in profile for gm_construct asked for Ripples too. So every map without a
profile of its own, and gm_construct, had animated ripples unless the player chose otherwise. The Poolrooms remaster's
profile already asks for calm water on gm_poolrooms.

## Decision

1. **Auto resolves to Calm** when the map's profile names no waves (`W.DEFAULT_WAVES`).
2. **gm_construct's built-in profile names only its water type** (lake), so it is calm too.
3. **What stays:** the setting's default is still Auto, so a player who chose Ripples or Waves keeps them, and a game
   that saved Auto is calm from the next map; a map add-on's profile that asks for waves still has them; waves from
   players, NPCs, objects and bullets, and splashes, are unchanged (they are the water reacting, not its look at rest).

## Consequences

- Water at rest is a flat, mirror-like surface on every map that does not ask for waves. Calm water sets no animated
  normal motion in Remix, and with the native core it sits in persistent instances with no work per frame until
  something disturbs it.
- `tools/tests/test_rtx_water_health.py`'s `calm` scenario: Auto without a profile, gm_construct's profile, a map's
  profile with waves and the player's choice; it fails on the RTX Water published before this decision (Ripples).
