# Life state scenes

The permission case uses the real injury and feeling callbacks. A guest
tries Sleep, Fully kill and Lifeless while another add-on can reassign
the body, revoke a tool permission or move the guest out of range. The
permission and grip cases also queue removal while the actor remains
valid and registered. Each accepted injury counts once, including when
the subsequent action is refused.

A pain listener requests Sleep or Lifeless before the outer call returns.
The fixture checks both the ordinary damage timer and a simultaneous
Passive request. It reads the outgoing hit and saved injury, checks failed
permissions and verifies that a pending fatal or head decision completes
before deliberate revival or Wake. The landing case compares event and
witness counts across three increasing reports, early and late copies,
a quiet or vetoed first report and the next separate landing.
The recoil case runs the second report's ordinary timer before the next
physics sample. Only a proven return earns another cue. It checks a
stronger report, a veto, a state change and a replacement actor.

The linked NPC cases exercise Sleep, temperament and voice for a guest
and the host. They change the carrier, source generation or Active link
during a permission check and queue removal of either entity. A fresh
selection works after the same carrier receives a new NPC.
The loose carrier case checks that a queued holder, a queued body and a
missing or replaced NPC cannot take the grip. Removal during a hold still
frees the chain. Only a valid release starts the next flight.

The cue case reads event packets before and after the damage timer. An
accepted hit keeps its episode, a refused hit sends nothing, and an old
gesture disappears when the state changes. The landing cases use measured
head impacts with explicit fall and crush reports, both endpoint settings
for fainting, a veto and a fatal amount. They check direct choices, pickup,
release and a grip replaced during the faint callback. A nested copy from
the permission check leaves the original report for its owner. A world
contact with a rotating head checks the server path without body audio,
including absent, invalid and negligible angular velocities.

The controller cases switch Life and the ragdoll class independently.
They exercise the first hit before registration, a death while the layer
is unavailable, an ordinary Wake, full revival, and a late terminal save
that arrives after a new controller starts.

One case gives the group, offer and completion independent damage objects. It
changes position, attacker, time and acceptance to test the association.

The network cases replay an old hit after a terminal snapshot, switch bindings and
deliver a matching early hit once. Two listeners take different event formats.

The [Python runner](test_character_state.py.md) adds these scenes to the
[Life harness](hotloader_life_harness.lua.md) in memory. They use its fake
players, time, permissions, damage and network messages. The cases exercise
stale clicks, roles, explicit sleep, restoration, passive and terminal states,
controller changes, malformed copies, supported recovery and the accepted
head-hit stream. The discomfort case compares 50 ms and 250 ms samples.
The copy fixture models merged modifiers. Damage cases include a late
replay, a new offer reusing a damage object, and a competing menu action.
The recovery fixture checks a negative support report and a fresh pin.
The rest fixture holds an external reference to swim effort through Wake
and checks that only deliberate revival retires that reference. It also
chooses Passive for a fatally injured character: the clock stays, Wake is
refused and the death completes. The drowned copy restores an unconscious
NPC and a ragdoll from a save without a faint, sleep or passive flag.
The hit-group fixture reuses one damage object after a veto, a zero amount
and a missing post callback. It also compares two small head hits with
qualifying individual hits. The takeover fixture requests a driver between
acceptance and the zero-delay callback, then checks both damage ledgers and
the new driver's single physical response to an eligible head hit.
The loose grip case switches forearms, drops and immediately picks up again,
holds an ankle during Passive and then changes the actor binding. A separate
idle case disables the joint controller, advances the clock through Sleep
and Passive, then checks a missing tracker and an interrupted wait.
The held death case restarts Life and the ragdoll class before releasing
the Physics Gun. A fresh controller can still revive the body afterwards.
Another case replaces the asset, the generation and the engine binding in
turn between queuing a hit and handing it to two kinds of listeners.
The client snapshot test changes rescue eligibility, mouth coverage and
compression independently. It checks chest motion before and after rescue.
The injury boundary test switches the layer, switches the body class and
takes a copy before this tick's accepted hit resolves. It compares the
saved processed amount, decaying harm, mortality and late traffic.
The runner prints the seeded count and each failing assertion. No game,
setting, save or asset is changed. An assertion failure exits LuaJIT nonzero.
