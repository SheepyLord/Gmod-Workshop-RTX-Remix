# 0540. RTX Water starts with its own defaults

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** The companion's first-run table and its tool `tools/classic_defaults.py`, RTX Water's `cl_core.lua`.
  Package only. Amends [0020](0020-classic-rtx-settings-as-defaults.md). RTX Water stays calm by default
  ([0430](0430-rtx-water-is-calm-by-default.md)).

## Context

- The first-run table holds what the author's classic install had saved on 2026-10-28, and sets it once on every new
  player's settings that still have their add-on's default.
- For RTX Water that was a snapshot of tests: splashes off, waves and splashes at three times their strength, 1,000
  drops, and a custom look with a refraction of 1.099 that replaces the map's own kind of water. Every new player got
  it; no better splash could reach them.

## Decision

1. **Everything of RTX Water leaves the table** (`rtx_water_` in the tool's exclusions).
   `classic_defaults.py --refilter` writes the table again from itself, since the classic install is gone. RTX Water's
   own defaults count.
2. **Whoever still holds the old values is moved once.** RTX Water's settings version goes to 3 (`W.MoveOldDefaults`,
   as in [0374](0374-rtx-water-high-by-default-and-an-ultra-quality.md)): splashes off, splash and wave strength 3 and
   1,000 drops go to the defaults, each by itself; the custom look only where all four of its values are the old ones.
3. **The table's version is not raised**: nobody's other settings are touched.

## Consequences

- A player who had turned splashes off on RTX Water's page gets them on once, because the saved 0 cannot be told from
  the table's; turned off again they stay off.
- Anyone with a colour, clarity or refraction of their own keeps the whole look.
- The glass add-on's names leave the same table for the same reason
  ([0551](0551-windows-are-the-glass-their-place-asks-for.md)).
