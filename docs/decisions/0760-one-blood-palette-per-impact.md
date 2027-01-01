# 0760. One blood palette per impact

Proposed 2026-12-31. Extends [0119](0119-client-blood-impacts-with-bounded-spatter.md)
and [0703](0703-blood-is-a-liquid-beside-the-games-thread.md).

## Evidence

On the public build a pistol hit on a citizen took 12 health. A single `BloodImpact` arrived
with scale 60, followed by `Impact` on the citizen at the same position. Rainbow submitted
four liquid hits for it and used six more material choices for the six mist particles.
Three coincident pellets made twelve liquid submissions. A bloodless citizen received the
ordinary impact alone. The ordinary impact also handles surface sound and ragdoll impulses.

## Decision

Choose the family, palette index, thin colour and amount once. Give the same byte RGB to
the water hook and the same variation to the mist, liquid, fallback droplets and their
stains. A palette with one colour can still vary stain shapes. The droplet recolour switch
can independently keep flying blood at the species colour. The engine materials use
normalized RGB modulation on neutral textures, or white on the photographic red texture.
Sprite alpha stays separate from tint. The liquid receives sRGB decoded to linear light.

Live materials keep their family and index when the player changes colours. Each change
repaints those references. A colour slot remains reserved for every pending hit and
every live reference the worker reports. With a four-result module, release all slots
only when nothing remains. If all 32 slots are in use, keep the requested hue with the
existing sprite fallback. Never evict a wet patch by age alone.

Forward the original `Impact`, `Impact_GMOD` or `RagdollImpact` for sound, physics and
other add-ons. A bounded ring matches distinct observations of the same ragdoll hit once
per dispatch name. Keep separate pellets, entities and generations. An existing Lua blood
provider or a hook that accepts the event owns it. A cull cannot spawn another stock burst.
If no enhanced provider can draw, forward the original `BloodImpact` once. The off settings
preserve the old stock route. Switching to Source retires active particles and callbacks
and leaves new impacts to the game.

The worker continues to ask the game thread about geometry. Count retries and projected
stains within the existing trace ceiling. A stretched mark can move along its own surface
only. A new prop at the old index must release the previous prop's pools.

## Checks

[`test_r20_blood.py`](../../tools/tests/test_r20_blood.py.md) covers dispatch, control and
material lifetime. [`test_fluid_blood.py`](../../tools/tests/test_fluid_blood.py.md) exercises
palette pressure with both module contracts, the colour transfer and the receiver traces.
The client command `nativeloader_blood_status` reports providers, culls, claims, stock
forwards and the last palette. Compare frames with the counters for in-game review.

## The model mark

The game chooses one of several flesh materials on `Impact`. Its shared tint can disagree
with a rainbow hit. Even a citizen with explicit no-blood kept that mark in the original
client. A rehearsal on three fresh citizens kept one `flesh.bulletimpact` sound in each case.
With the original mode the blue mark appeared. Temporarily using `RENDERMODE_TRANSALPHA`
for that one synchronous native call removed it. Projecting the owned pattern then restored
the requested colour. All three were back in normal mode immediately and the next frame.
The [Source decal decision](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/shared/baseentity_shared.cpp#L658-L670)
and [impact callback](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/client/hl2/fx_hl2_impacts.cpp#L77-L102)
explain why the surface sound still plays.

Apply that exception only to ordinary flesh bullet impacts on a model in normal mode.
An entity-less burst can match its model once in the same frame by point, direction and
family. If an identity was present it must match too. Require a successful projection
from the stain budget or an explicit no-blood choice. Restore the mode on return or error.
Other handlers, render modes, surfaces, palettes that already match and Source keep the
original impact call unchanged.
