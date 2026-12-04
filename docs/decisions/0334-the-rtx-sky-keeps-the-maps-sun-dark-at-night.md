# 0334. The RTX sky keeps the map's sun dark at night

- **Status** Accepted 2026-12-03: GitHub issue 22 ("Night light is broken in gm_construct": at night the light comes
  from nowhere, with only the RTX Remix item enabled) and the user's report of 2026-12-03, "In field game, with RTX for
  gm construct, the map is lit at night by the map's default sun". A fix of a reported fault, so no choice of the
  user's was needed.
- **Scope** The companion's sky (`nativeloader_sky.lua`). No native module, loader, runtime or map add-on change.

## Context

Two lights stood in for the map's sun at night.

- **The RTX fixes' map lights.** With Remix API lights (the light updater off, the 64-bit game's default, and since
  ADR 0329 again on the public branch) the fixes set `rtx_api_map_lights_autospawn 1` at every map start, and
  Light2RTX turns the map's `light_environment` into a distant light of the map's direction and brightness. Nothing
  tells it the time: it lit the map at night, and by day it was a second sun beside the RTX sky's own (Standard's
  atmosphere sun light, `RtxAtmosphere::syncDistantLights`, or the Enhanced sky's). Light2RTX already had a session
  mute for its environment lights, per asker (`Light2RTX.SetEnvMuted`), which the RT light tool's distant light uses.
- **A remaster's haze sun.** The gm_construct and gm_flatgrass remasters (the user's items, built before the Enhanced
  sky) follow the companion's clock by watching `RemixConfig.SetConfigVariable` for `rtx.atmosphere.sunElevation` and
  `sunRotation`. Under the Enhanced sky (the default since 2026-11-26) the companion sends its sun only as
  `rtx.atmosphere.numos.*`, so the remaster kept its own 40-degree afternoon sun: its haze sun, a distant light along
  the mapper's sun, stayed lit all night and its night lights never came on.

## Decision

- While the companion shows the RTX sky (Standard or Enhanced), it mutes the map lights' environment light for the
  session under its own name (`Light2RTX.SetEnvMuted("nativeloader_sky", true)`); under the map's own sky, or where a
  map's add-on keeps its sky, it lifts its mute. Other askers' mutes are theirs. A reloaded Light2RTX is asked again.
  The player's saved Brightness for those lights is never written.
- Under the Enhanced sky the companion also sends its sun as `rtx.atmosphere.sunElevation` and `sunRotation`, the same
  values as the NUMOS options. The runtime draws the Enhanced sky without them (the Standard sky's sun light exists in
  the Standard sky mode alone), and add-ons that follow the sun through them see the clock again.
- `nativeloader_sky_status` says whether the map lights' sun is muted.

## Consequences

- At night the RTX sky lights the map with its moon and stars alone; by day with its own sun, not two.
- The remasters' night lights and haze sun follow the Enhanced sky's clock without an update of their items.
- A map add-on that wants the map lights' sun under the RTX sky asks Light2RTX itself; none is known to.
- Covered by `test_companion_sky.py` with a stand-in Light2RTX, and measured in a test copy of the game (see
  [the report](../handover/sky-qol-report.md)).

## Alternatives

- **Dim the map lights' sun with the RTX sky's clock**: the RTX sky already has a sun; two suns by day double the light.
- **Leave Light2RTX's autospawn off**: the map's other lights would be lost with it.
- **Update the remasters to read the NUMOS options**: needs the user's items republished, and every older add-on that
  follows the Standard options would still need its own update.
