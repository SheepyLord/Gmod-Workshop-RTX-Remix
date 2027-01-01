# test_character_impact.py

Run from the repository root on a hidden desktop.

```powershell
python tools/lib/hidden_desktop.py -- python -m unittest discover -s tools/tests -p test_character_impact.py
```

The tests run [generated landing scenes](character_impact.lua.md) under LuaJIT.
They verify relative point motion, rotation, a slope, material and mass effects,
the damage curve, host settings, multiple simultaneous contacts, genuine
bounces, throws, changes of ownership, vetoes, concurrent weapon damage,
handling and cleanup. The cases cover a retained NPC after disabling active
control and a single head decision after repeated contacts. Twenty characters
land in the same simulated step.
The server cases also check a pending impact, expiry of a trunk follow-through,
release followed by a fresh grip, and a same-life carrier transfer. These
cases require the matching Life server entry points.

The acceptance tests cover a direct fall verdict and several joint crush
reports just before copying, a grip, a state change, a controller takeover
or disabling a layer. They also cover refusals, an unconfirmed contact,
the ordinary delayed decision, recursive fatal saves and moving supports
removed before delivery of a collision callback. A retired physics slot
must not hide a real contact on another body.
The head case compares normal delay, early copies, activation, shutdown
and vetoes for fall and crush reports.
The rebound cases check the health of both owners after a measured
four-contact landing. They also verify a genuine later fall and an
unrelated actor's simultaneous contact.

The landing window tests compare unchanged motion with early copies
and an immediate transfer. They check the saved injury, health scale,
permissions, vetoes, one head response per landing and the original
deadline. They also reproduce a repeated foot after takeover, separate
approaches at 100 Hz and a first verdict during recoil or just before
a late timer. A delayed verdict for a stronger contact inside the
window must still apply, including a veto. The timing cases check
the original deadlines and exclude weaker and late contacts.
The late-limb cases include copies before, between and
after callbacks, a veto in either order, and a head contact that shares
the preceding foot's simulation time. See
[ADR 0779](../../docs/decisions/0779-keep-the-landing-window-open.md).

The permission tests include a nested copy, a throwing permission
provider and a repaired retry, a blocked nested release, and queued
removals before and during approval. They distinguish a retired
carrier from the current NPC health owner. Additional cases check
release-time head decisions, witness and landing feedback on a
stronger approved report, and angular contacts at low linear speed
on loose and controlled bodies.

Three- and five-report cases preserve the strongest approved fall and
its attacker. The response checks cover two flights inside one contact
window, a verdict arriving before the return collision, an independent
later report and a limited limb swing on the original support.
The [state fixtures](test_character_state.py.md) also count the
group's witness and landing responses through copies and recoil.

The runner sends the fixture to LuaJIT in memory. It uses no game data and
changes no game configuration. The test process exits zero on success and
nonzero on failure. Without LuaJIT the cases are skipped.
