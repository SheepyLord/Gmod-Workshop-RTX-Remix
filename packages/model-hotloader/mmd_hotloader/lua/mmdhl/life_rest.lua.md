# life_rest.lua

The counter in the upper bits of the accepted choice runs from 1 through
8,388,607 before wrapping. Zero indicates a missing binding.

[Life](life.lua.md) includes this server-only module before the actor registry.
It operates on the current person's mind and physical ownership. It registers
no timer or additional network receiver. Calls return success or failure.

`Snapshot(p,now)` finishes the current owner's accepted damage before making
a copy. The internal modifier writer passes a third argument of `true` because
it can run during that same damage decision. A snapshot contains scalar state
only. Taking a copy neither repeats the original impact nor schedules another
injury on the copy.

This includes [accepted landing injuries](life_landing.lua.md) still
waiting for other limb contacts. A direct rest change also preserves
that injury. `SettleChoice` finishes the accepted hits before interrupting
a plan. A faint, death or changed binding can invalidate the requested
change. Once a head roll has caused a faint, another accepted landing
can still contribute its injury without a second roll.

`Selectable` rejects an entity marked for deletion even while the game
reports it as valid. For a linked body the registered NPC must agree
with the controller, the carrier's recorded source and its generation.
The server checks both entities again after permission callbacks. This
guard applies to new actions. An existing damage owner can still finish
an accepted injury during a controller handoff.

`Life.HeadFaint(p,now,amount)` takes the actual damage of one accepted hit
or landing. A standing NPC's takeover minimum applies to that amount alone.
A missing, nonpositive or nonfinite amount cannot consume a draw.

Menu actions use `Life.Ask(ent,verb,value,token)` on the client.
`Life.Asked(ply,ent,verb,value,token)` checks the current server binding,
permissions and both ends of a proxy before changing it. Verbs 1 to 11
keep their numbering. Faint, Passive and Fully kill use 12, 13 and 14.
Preview, physics test and non-targetable entities cannot receive a selection.
A request with marker 15 includes the actual four-bit verb and the accepted
31-bit token after the original fields. An older server receives its ordinary
requests. An unbound request can only preview a greeting, startle or photo.

The token's low byte describes the state, deliberate sleep, reversible
passivity, terminal selection, NPC link and decline. A 23-bit sequence
changes on a new binding or choice, including a change of the original
NPC on the same carrier. The terminal command requires a live
independent ragdoll. A linked body can sleep, faint or go passive. Wake
preserves injury, fatigue and air. Bring to life starts a new episode for
an independent lifeless, dying or dead ragdoll and clears old reactions.
Wake withdraws any pending pose sample or remaining handoff before the
new rest choice takes effect. With joint simulation off no release is queued.

`Snapshot` writes checked scalar choices and reserves through the existing
entity modifier. `Restore` accepts only known fields for the same asset.
Durations are relative to the copy instant. The recipient owns a fresh
binding and queue, with no copied entity reference or pending speech.
Entering Passive cancels a water rescue clock without replenishing air or
swim reserves. A later Wake permits a new exposure to use those reserves.
On somebody with a fatal injury Passive ends the voluntary acts and keeps
that injury's clock (`LetGo`, shared with the damage threshold). Wake stays
refused. A restored drowned character is unconscious and asks for its
carrier, as a faint does.
[ADR 0751](../../../../../docs/decisions/0751-character-state-and-recovery.md)
describes the wire and physical handoff.
