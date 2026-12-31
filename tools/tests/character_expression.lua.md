# Life release fixtures

[The Python runner](test_character_expression.py.md) loads these scenarios in
the existing Life harness. The release cases rotate a generated rig into a prone
position, bend one knee, support an arm and supply simulated angular speed,
pressure and freezing. They check actual solver angles, remaining motor moments,
separate release times, an interrupted plan and the absence of stored torque.
The gravity fixture runs a generated one-axis hinge at 30, 66 and 120 Hz.
Its fixed thigh, inelastic stop, inertia and load are test inputs. The production
muscle code supplies the joint moments and stiffness. An elevated support and
increased load should both shorten the time to first contact.
Other cases exercise hand availability, the seven temperaments, visual and
voice sequences, and expiry of missed movements.

The grip case compares the moments and slopes of every affected joint before
and after the muscle pass. It repeats this for all 18 grip locations, renews
a mixed request just before the drop, then applies a new request. The timeout
case covers disabled joints, a missing tracker, Wake and late acquisition.

The fixtures exercise motor requests. A game run is still needed to see where
a foot lands or how a hand slides over a surface. They read the production Lua
modules and print observations to the harness. A failed assertion makes the
process exit with a nonzero status. No files or settings are changed.
