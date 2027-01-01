# 0793. Keep an accepted injury through a pain listener

1 January 2027 UTC · Proposed · Character state

An add-on can ask a character to sleep or stand up from inside the
feeling callback that tells it about a hit. At that instant the server
may already have taken the hit out of its work queue. The ordinary
[second permission check](0781-recheck-permissions-after-damage.md)
alone cannot recover the pending decision.

## Decision

Count the accepted injury on its original body before notifying the
listener. While a fatal outcome or a head decision is pending, refuse
a nested change that could replace its owner or clear its state.
Use the same check before an active controller takes over. Preserve
ordinary control and deliberate revival once the decision finishes.

A listener can still make an eligible change on a nonfatal hit. Deliver
the physical cue in the original episode. Recheck the selection when
the older request resumes, so it cannot overwrite a newly accepted
choice. A physical grip is separate from a request to stand. Verify its
holder and the NPC behind a temporary body before installing a grip or
attributing the next release.

This work runs during the existing callback or tool action. It adds no
new periodic work, saved setting or network field.

## Check

With the mortality threshold at five, a 20-point hit on an independent
body must keep its fatal outcome even when the listener requests a
change of control. With the normal threshold, an eligible inner Sleep
can supersede an earlier Passive request without losing the injury.
The [state tests](../../tools/tests/character_state_life.lua.md) and
[controller tests](../../tools/tests/character_control.lua.md) exercise
these paths and the next valid action.
