# 0581. The flashlight does not outshine the eye

- **Status** Accepted 2026-12-25, in the round "alive", its list of known flaws (the user: "Finish up the list").
- **Scope** Runtime patch 0198 (`rtx_fork_lamp_eye.*`, `lamp_near.h`) and the RTX fixes' flashlight. Package only.
  Beside [0208](0208-the-rtx-flashlights-automatic-brightness.md), whose measuring goes on unchanged.

## Context

At night a person one to three metres away in the player's own torchlight was burnt to white on head and chest. ADR
0208 already takes the light down for what is near, by the mean of seven looks along the beam, and most of them go
past that person. Turning the light down does not help: with Brightness 1000, 500, 250, 120 and 60 they were as white
(the middle of the picture 223 to 243 of 255), and only the place around them got darker. The exposure is set by the
whole picture, and that is mostly dark, so it opens for the dark and they are too bright for it, whatever the lamp's
strength.

Beside it, bullets into a bank of sand left dark squares on it by torchlight, for a tenth of a second each. They were
gone as soon as the engine's own flashlight was off, which the server switches on beside ours.

## Decision

1. **What is too near for the exposure gets less of the lamp's light, and everything beyond keeps all of it.** The
   renderer works out at which distance a middle grey would show as `rtx.gmod.lampBrightness` (1, white before the
   tone curve) at the newest exposure it has read back. Nearer things get the light of that distance, with a soft
   bend; at twice the distance 97 % is left. The sampling weights know it too.
2. **One lamp has this limit**: of the sphere lights that have a cone and leave the view model alone, the nearest one
   within 200 units of the camera. The option's default is 0, which leaves every lamp as it is.
3. **The flashlight asks for it while Automatic Brightness is on.** No new switch, and one word to the renderer when
   it changes, not one a frame.
4. **The engine's own flashlight is off while the engine looks after it** (between `Think` and `PreRender`), for the
   player's own only. Whoever asks `Player:FlashlightIsOn()` while the picture is drawn still hears yes.

## Consequences

- A person keeps their colours from arm's length on, and the room behind them is as bright as it was, or brighter,
  since they no longer close the eye. A wall right ahead settles where it did, and by day nothing changes.
- In the game, of the picture of somebody in white 74 units away 22.6 % was pure white before and 1.3 % is now; an
  empty dark room looks the same (the median 111 and 114 of 255). On the bench, somebody 3.3 m away: 30.9 % of the
  middle burnt before, nothing now, and the wall behind them 134 before and 191 now.
- The floor at one's feet and haze close to the lamp are limited as well. Light tiles under a dark sky stay nearly
  white.
- Lower numbers than 1 (0.7, 0.55, 0.4) left people as they were, since the tone mapping lifts them again, and
  darkened the place behind them.
- Without Automatic Brightness the light is as it is set and burns whoever stands in it. Other players' flashlights,
  lamps of other add-ons and map lights have no limit.
- One comparison more for each sample of a sphere light. The limit lies in 16 bits that were padding.

## Alternatives considered

- **Take the whole lamp down by the exposure** (built first, and seen on the bench): the person keeps their colours,
  and the wall behind them goes dark. **Take it down in Lua by a person's distance**: the exposure makes up for it.
  **Weigh the middle of the picture more, or cap the exposure**: it changes every scene of the game.
