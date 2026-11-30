# 0283. Idle game textures are released below the budget too

Accepted 2026-11-30, the user's "When finished, please proceed to the publish step". Performance round 1, candidate A of
[the baseline's list](../handover/perf-round-1-baseline.md), picked by the user on 2026-11-29. Coded by Codex (task R2), reviewed and measured by Claude.
Measured in the [report](../handover/perf-round-1-report.md).

## Context

R13 (runtime patch 0025 and after) releases the GPU image of a static managed game texture that was not drawn for a
minute, but only while those textures hold more than their budget, a quarter of the VRAM. Below the budget nothing
is ever released before the map changes.

Measured in the baseline: four imported characters hold 0.65 GB of game textures, and it is all still there 410 s
after they are removed. The user's session of 2026-11-29 went from 1.2 to 8.7 GB of game textures in two hours and
stayed at the budget (8,046 MiB on a 32 GB card).

## Decision

Runtime patch `0125-Release-long-idle-managed-game-textures-below-the-bu.patch`: a second idle time,
`d3d9.managedTextureLongIdleSeconds` (300 presented seconds in Garry's Mod, 0 elsewhere; environment
`DXVK_MANAGED_TEXTURE_LONG_IDLE_SECONDS`; 0 keeps the release under pressure only).

- An image nothing has drawn, uploaded, created or locked for that long is released although the total is below the
  budget, through the path a release under pressure already uses: its data stays (read back first where the GPU held
  the only copy), and the next use creates the image again with the hash it had.
- The same textures are eligible as under pressure (static managed 2D colour textures that can be restored); render
  targets, bound or locked textures, pending uploads and textures kept for the Remix menu's texture tagging are not.
- Below the budget a pass looks at 256 textures a second and releases at most 16 images, inside the existing byte
  limits of a pass.
- Time without presented frames does not age anything.

## Measured (PoC, RTX 5090, alternate launches with the option at 0 and at its default)

| | Old | New |
|---|---|---|
| 4K, four characters removed, game textures after 320 s | 1,582 MB | 766 MB |
| the same, the driver's total | 7,653 MB | 7,521 MB |
| 4K, two characters removed, then two others: the driver's total with the second pair on screen | 7,636 MB | 7,170 MB |
| 8 GB settings, four characters removed, game textures after 320 s | 964 MB | 251 MB |
| the same, the driver's total | 4,473 MB | 4,433 MB |

- Characters that come back look as they did: the same view at their first spawn and after the reload differs by
  0.16 (0.20 between two captures in the launch that never released them).
- **The driver's total falls only when a whole block of the runtime's allocator empties** (0.13 GB of the 0.81 GB
  released at 4K). The rest stays in the allocator's pool, and the next textures take it: with the second pair of
  characters on screen the driver's total is 0.47 GB lower than before, and the allocation did not grow.
- **At the 8 GB settings it moves memory to RAM.** Those settings keep one copy of a texture, so the image is read
  back before it goes: 709 MB of host copies for the four characters.

## Consequences

- A long session no longer adds every texture it ever drew to the game textures; what is in use follows the last
  five minutes. The driver's figure stops growing by reuse; it does not shrink much on its own.
- A texture that returns after five minutes is uploaded again in the frame that draws it. Many at once can make a
  long frame, as a release under pressure already could.
- On a computer with 16 GB of RAM the host copies of released images count against RAM until the map changes.
  Whether that trade is right for the minimum profile is the user's call: setting the option to 0 in that profile
  keeps today's behaviour there.
- Giving empty parts of the allocator's blocks back to the driver would need the allocator to move allocations; it
  is not part of this change.
