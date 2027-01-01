# 0754. Shared load estimates and brief support between characters

31 December 2026. Supersedes the forced escape in item 4 of
[0563](0563-hostile-means-hostile-and-whoever-is-stood-on-gets-free.md).
The other combat and relationship rules stay in effect.

## Decision

A player standing on a character keeps control of movement and view throughout the encounter.
A stack can pin a character for as long as it stays there. A downed body may try to reposition
a free limb, then rest. Only physical contact can move an obstacle. Recovery rechecks available
room after release, including for a body waiting for a solver slot.

Use one [server sample](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_burden.lua.md)
for both types of controller. Split each counterpart's weight across the bones it actually
presses. The representative object remains available to existing consumers. `mass` now
reports total carried kilograms. Use projected normal forces for weight transmitted through
a stack. Limit the estimate to one extra layer when forces are unavailable. Fixed obstacles,
vehicles and a standing player restrict movement independently of estimated weight.

Contact can also give one alert, supported actor an opportunity to steady an adjacent body
with an idle hand. Use the two current actor records and their binding generations. At most
one short episode occupies either actor. The hand needs physical contact, reach and a clear
path. A changed grip, support or binding releases the target. The partner receives no scripted
motion. The existing attention system can still choose to look at a nearby actor.

## Consequences

Neither controller needs a temporary collision group, a change of prop owner, a release timer
or an extra external impulse. No event reports an artificial throw. Nearby hostile attacks
retain their separate push preference. Unavailable anatomy, a lost motion slot or an occupied
hand can leave only a glance or a pause. A bounded contact sample may underestimate complex
overhangs. An overfull contact set inhibits recovery while a clear sample is unavailable.

[Generated contact cases](../../tools/tests/character_loads.lua.md),
[ordinary Life](../../tools/tests/hotloader_life_harness.lua.md) and
[the active controller](../../tools/tests/hotloader_active_harness.lua.md)
exercise these decisions without starting the game.
