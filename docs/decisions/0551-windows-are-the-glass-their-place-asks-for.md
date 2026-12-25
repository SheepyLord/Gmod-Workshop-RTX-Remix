# 0551. Windows are the glass their place asks for

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** The glass add-on's `config.lua`, `server.lua` and `geometry.lua`, its settings page; the glass's names in
  the companion's first-run table. Package only. Amends [0070](0070-glass-overhaul.md) decision 4 (one kind for all
  map windows), [0071](0071-glass-impact-model.md) (how strong a window is) and
  [0020](0020-classic-rtx-settings-as-defaults.md).

## Context

- All windows were annealed glass whose strength grew with the square of the brush's depth; half of 243 real windows
  took 32 pistol rounds.
- The companion's first-run table gave every new player what the author's classic install had saved for another glass
  add-on under the same names: glass that broke at a walk (80 units a second), pieces at twice the speed.

## Decision

1. **A window brush is a pane of one unit at most**, however deep the mapper made it.
2. **`rtx_glass_windows` = `auto`**: wired by name and over people's heads, tempered when 84 units or taller and 28 or
   wider, annealed otherwise. One choice brings one kind back for all windows.
3. **Tempered glass** takes 3.5 times a body's blow, but bullets count six times and tools four times on it, and all
   of it lets go.
4. **Wired glass** keeps its net and comes down whole after six times what breaks it.
5. **Two settings have new names because their meaning changed** (`rtx_glass_windows`, `rtx_glass_shard_size`). A
   tempered somebody had chosen is taken over once, before the first map makes its windows.
6. **The glass's names leave the first-run table** (`rtx_glass_` in the exclusions of `tools/classic_defaults.py`),
   and the add-on puts back once what a first start had written there.

## Consequences

- A saved `annealed` (what everybody had) becomes `auto`.
- A touch under a twentieth of what breaks a pane costs nothing and does not add up.
- A pistol opens a wired roof light of 64 x 64 units in 40 rounds at most (offline).
