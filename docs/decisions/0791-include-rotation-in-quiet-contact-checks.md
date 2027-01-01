# 0791. Include rotation in quiet contact checks

1 January 2027 UTC · Proposed · Contact and damage

The centre of a limb can move slowly while its end strikes the ground
at speed. The body sound path recognized that impact, but the landing
path could skip it before calculating velocity at the contact point.

Use one [quiet-contact check](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_landing.lua.md)
for the landing calculation and the Life collision path. On a stationary
surface the shortcut requires slow linear motion and angular rates below
the point calculation's existing 0.1 degree/s cutoff. Ignore malformed
vectors in the speed calculation. Test for NaN explicitly before comparing
the magnitude, including on a hot LuaJIT trace.

The [fall model](0757-one-injury-per-landing.md) still requires a matching
approach by the torso. A free swing or a part moving away cannot stand
in for a whole-body landing. Muting contact sound leaves the decision
unchanged.

In a controlled collision on a real physics object, a 12-unit lever
arm rotating at 50 radians/s contributed 600 units/s to the closing
speed. The centre moved at 60 units/s. With the same incoming torso
motion, the resulting 660 units/s should match a direct linear impact
at 660 units/s. The regression uses both inputs and repeats the spin
with a stationary torso.
