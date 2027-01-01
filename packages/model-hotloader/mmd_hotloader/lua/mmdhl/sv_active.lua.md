# sv_active.lua

A stock physics gun pickup clears the [sole calibration](active_support.lua.md)
immediately, including when the player releases the body before the next tick.

At takeover the NPC owns the temporary ragdoll before it spawns.
This keeps Source from separating the two bodies while they overlap.
The normal creator and prop protection hooks still apply. If a hook
clears or replaces the engine owner, the controller restores the link
to the NPC, preserving the creator and the separate CPPI player record.
If a protection hook fails, refuses the player or removes the carrier,
takeover stops before registration. The same applies if the active
controller stops or the NPC changes generation during setup.
The final check also respects a scene, dance, parent, death or loss
of Life's NPC control mode that started during the callbacks. It does
not call the public takeover hook twice.
The same identity and eligibility check runs immediately after the
permission callback, before a caller can use a retired NPC record.
[Removal](https://wiki.facepunch.com/gmod/Entity:Remove) is deferred until
the next tick. The controller checks for [pending deletion](https://wiki.facepunch.com/gmod/Entity:IsMarkedForDeletion)
on both entities after creation, spawn, activation, creator and protection
callbacks and appearance transfer. It rechecks the pair before registration
and before the NPC hands over control. A failed attempt frees any provisional
agent and removes the new body only if removal is not already pending.
The NPC keeps its movement and collision settings.
A lethal hit clears its owner when it becomes a corpse.
See [ADR 0777](../../../../../docs/decisions/0777-set-the-npc-owner-before-spawning-its-body.md).

The body cache distinguishes three [standing fits](../../../../../docs/decisions/0773-leave-room-for-the-forearms-in-the-generated-standing-pose.md)
per rig. A placed body needs no contact clearance. Both leg solvers share the fit with thigh
clearance. Explicit Leg Off leaves those pairs out. An invalid pair list or missing carrier
key is rejected before allocating an agent or a temporary NPC body. A new agent takes the current fit,
including when a retained body resumes after sleep. A change of setting leaves live agents
and their grips intact. Switching Active off releases every cached variant.

Independent ragdolls retain their remaining controller health through Put
down and Stand. On the next takeover the current host maximum scales that
fraction. A zero maximum suspends controller mortality without spending or
refilling the previous reserve. The server stores no active agent in a copy.
The `MMDHLActiveHealth` entity modifier carries validated numeric health and
asset identity. A restored copy gets its own binding and health record.
The modifier can run before the carrier has its character or before that
character is bound again. The record waits for its first controller. Later
bindings start with the full amount.

With Life or its ragdoll category disabled, a fatal injury records ordinary
death. Only a successful authorized Bring to life may replace a saved
terminal choice. An old controller still held by the beam cannot do so.
See [ADR 0767](../../../../../docs/decisions/0767-controller-health-between-activations.md).

Before Stand up acquires a ragdoll, pending damage can invoke another
add-on. Check the same entity generation, person and mind after those
callbacks. For a player request, also verify the original selection and
the current property permissions. [ADR 0781](../../../../../docs/decisions/0781-recheck-permissions-after-damage.md)
describes the handoff and trusted server calls.
If an add-on calls `Wake` while Life is still deciding a fatal injury,
head faint or landing, the request fails before a controller is created.
A later explicit revival can still stand the actor up.
`Wake` also refuses a body queued for removal, a passive, dying or dead
mind, a spent health record and somebody a listener made lifeless in that
same call. One that was lifeless before, as library ragdolls are by default,
can be woken. An authorized revival with Life off also ends the old swim reserve.

Put down releases an independent resting carrier directly. It keeps a
physically frozen joint frozen and avoids leaving a dormant controller
registered when the gun had retained a terminal body.

Starting a floor task alone no longer sends a landing. A stationary turn or
assisted recovery does not consume air, reduce energy or start a contact sound.

The active host measures the selected pivot in the held part's local frame.
It consults both feet before taking a step, keeps momentum when a support
disappears and checks clearance again before a blocked rise can resume.
See [support](active_support.lua.md) for the moving frame and release rules.

`HoldLife` can keep the existing downed carrier of a resting character.
Before changing an existing hold or resuming recovery, the controller checks
the body and its original NPC are still linked and neither is queued for
removal. This applies whichever entity receives the request. It rechecks
the pair after callbacks such as a weapon drop or a load check. The normal
removal hook still owns cleanup.
A hook that removes the NPC or its body while a takeover hands over the
weapon, the shapes or the taken marker ends that takeover. The NPC's own
state is recorded before the pair is linked. Whoever is left gets it back,
and `MMDHLActiveTaken` is not called.
`AtRest`, `LooseLife` and `LinkedNPC` identify restrictions, physical ownership
and the NPC whose game health still applies. `ResumeLife` restores ordinary
recovery eligibility after the condition clears. Switching Active off frees
native agents. A retained NPC has only Source physics and lifecycle callbacks
until recovery, genuine death or removal. The last removal releases those hooks.
A hit during that recovery drops the body, which waits again until Life asks
for it. The hooks stay while any body waits, and leave the work to the engine's
own hooks while it is awake.
`RestHeld` checks the retained gun pivot or stock hold before automatic recovery.
An Active face cannot begin tracking a player while the character is at rest.

A new Active session leaves existing NPCs and ragdolls outside its scope. The activation pass
publishes their creation ID on imported characters for the menu. A retained NPC and its stand-in
clear that marker together when the controller resumes. The server always consults the original
entity set. A rejected attempt to take a standing NPC does not start the engine.

The pre-damage callback records the contact, including whether it was a
physical trace. For nonlethal offers the final damage callback decides
whether to take the NPC, apply dummy health loss or forward a proxy hit.
The NPC still has the original death and corpse hooks.
An automatic head faint that needs a new NPC body uses the normal hit
permission. A manual state request uses the existing general takeover hook.
Before starting a dummy agent, `Wake` resolves the loose body's pending
damage. An injury that has already ended voluntary control prevents takeover.

[active.lua](active.lua.md) includes the server controller after its shared settings and properties are ready.
It hooks character creation, hits, the physics gun and cleanup, drives the native simulation and hands the
body back to Source. The server loads the controller locally. It never sends this file to joining clients.
Its settings, inputs, state transitions and shutdown are described in the shared file's guide.

A retained NPC rechecks physical load before resuming, with active control on or off.
Removing an unregistered carrier also releases its cached physical contacts.
A loaded loose carrier stays with Source. It releases arm targets and settles before another rise can be considered.

The removal timer and crowd cleanup check both the actual held limb and the selected Face Poser target. A stored snapshot on its own cannot keep a corpse forever.

The living NPC and the driven body release eye targets when Life takes over or tracking is switched off. The NPC ownership check retains its normal cadence between transitions.

The shot request follows the Life wound setting on a managed body, including cancelling an existing native target. Hit force and the hand-target safety check remain in force.

While awake the server filters steps from hidden NPCs. CanStep checks the current
balance, support and controller state at foot contact, including while carrying a body.

After a completed get-up the server checks the live torso, soles, speed, restraints and
NPC hull. A supported NPC blends directly from the physical pose. An agent still required
for balance counts the time since the original hit. A limb reaching its joint limit alone
does not end a free body's get-up while its torso follows the clip.

An upright, supported actor whose limb is still far from its target uses the staged
handoff in active_ways.lua. The clearance, speed and injury checks still apply.

[Landing decisions](life_landing.lua.md) share the current character’s contact measurements. The damage hook identifies a matching Source verdict and preserves independent prop hits.

The controller releases its per-part water settings around a mass handoff.
Releasing a controller or imposing a manual rest ends any swim or wade demand
at that simulation time. Time spent without the motor cannot count as strokes.
An exhausted carrier remains down until the shared reserve permits movement.
See [active_world.lua](active_world.lua.md) and [life_water.lua](life_water.lua.md).
