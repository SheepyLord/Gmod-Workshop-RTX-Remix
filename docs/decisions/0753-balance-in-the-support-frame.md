# 0753. Balance in the support frame

31 December 2026 UTC · Proposed · RTX package

A stationary stance, a moving floor and a held joint need different feedback.
In a hosted test, adding a common correction after each motor command made a stationary
stance slide farther. The next sync treated that correction as a new impulse.
A stationary agent could also keep standing on old terrain contacts after its platform disappeared.

## Decision

Keep the native balance task, prescribed step and leg contact choices. A hosted body still takes one
bounded simulation tick. The independent body retains its existing four-step catch-up limit and
interpolation between adjacent normalized poses. Rendering never drives the simulation clock.

The server reads the feet's [contact data](https://wiki.facepunch.com/gmod/PhysObj:GetFrictionSnapshot)
and the receiver's [point velocity](https://wiki.facepunch.com/gmod/PhysObj:GetVelocityAtPoint).
It checks heel and toe height if contact data is insufficient. Estimate the projected centre of mass
from the 18 measured masses, their motion relative to the support and the height above the loaded feet.
Allow the existing gait to catch a disturbance. A sustained departure with no reachable foothold
or brace can end in a guarded fall.

Only an established stance on one moving support can change the reference frame. The host limits
horizontal acceleration by friction and gravity. The solver enters the previous frame, performs its
usual balance step and returns to the new frame before handing out world velocities.
A stop has a final zero sample. A disappearing support has no sample and leaves the body's momentum intact.
A new terrain sample after both soles have lost the floor clears their old terrain contacts once.
The change leaves collisions with other bodies and the map enabled.

The Source leg contact response combines linear and rotational effective mass in one unit system.
The contact arm and linear impulse use inches while [the local inertia](https://wiki.facepunch.com/gmod/PhysObj:GetInertia)
uses square metres. Converting both length factors restores the moment of the equal and opposite impulses.

The gun owns one local point and its orientation. Weight already borne by the floor reduces the lift
needed at that point. A released body seeds its next motor correction from its measured velocity and
angular velocities. Hands retain individual targets in the receiver's frame only while reachable and
unobstructed. The gun, a frozen joint, a weapon, a pinned limb or another hand task takes precedence.
A return to animation checks physical clearance before the first attempt and during the clip.
An interruption of the staged return retains the motion between the last two valid samples.
Ground manoeuvres require current support, with acceleration limited by available friction.
In the unsupported wall fixture this removed 27.21 in/s of lateral speed and 6.22 in/s of
upward speed that were previously added in a single 15 ms step.

## Verification and limits

The [motion scenes](../../tools/tests/character_motion.lua.md) cover the host decisions and handoffs.
The [native trials](../../delirium/native/README.md) exercise the solver and a separate simulated host
with joint constraints. In a 15 ms test using a 1 m/s translating deck, the sum of the two loaded feet's
travel relative to the deck over three seconds fell from 5.58 m to 0.10 m. In the off-axis calf release
the peak change of spin fell from 42.50 to 6.28 rad/s. These are fixture measurements.

The frame correction covers horizontal motion. A rotating receiver supplies the velocity at each foot.
The host does not rigidly rotate the actor or carry it on an unrestrained prop.
The closed-loop tests do not measure network presentation, view-dependent pose fitting or live perception.
