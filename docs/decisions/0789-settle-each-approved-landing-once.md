# 0789. Settle each approved landing once

1 January 2027 UTC · Proposed · Life and Active

## A copy inside a callback

A prop protection callback can take another snapshot while deciding whether
the first copy may include an injury. The callback runs before the ordinary
[45 ms decision](0779-keep-the-landing-window-open.md) marks the sample as
settled. Re-entering that decision can recurse until Lua runs out of stack.

Guard early settlement on the actor's current flight record. A nested copy
can read the state already committed. It leaves the pending decision, its
contact cue and its head response with the outer call. Other actors can
still complete their own decisions. Clear the guard on a normal return and
on an error. Propagate the error so the caller cannot treat a failed
protection check as approval. A repaired provider can retry a pending
decision before its original timer.

After a callback, check the current body, controller, owner, binding and
contact again. On a loose pickup or release, finish any eligible head
decision before replacing the old grip. Preserve a physical hold through
a faint, provided the same actor and grip still own it. A new grip or a
change of owner supersedes the original operation.

## A stronger contact

An explicit game verdict can increase a landing after an early copy.
For example, Source accepted 12 points on a foot and 23 on the chest
15 ms later. The second verdict raised the total to 23 but reused a
settled report, so the character missed the landing response.

Give the higher verdict its own report. The old one remains settled for
any pending observer. Keep the original timer and its accounting for the
part already paid. An equal, lower or refused verdict cannot generate a
second response. The [landing tests](../../tools/tests/character_impact.lua.md)
cover both orders of the verdict and the stronger contact.

## The last cue before a change

An accepted injury can change who is allowed to act
([ADR 0781](0781-recheck-permissions-after-damage.md)). Deliver that
actor's pending physical hit or landing in its original episode before
checking the requested choice again. Leave other actors' events and
cancellable gestures in the ordinary queue. A refused request keeps the
injury. A successful change can still cancel obsolete plans.

This uses the existing event limits, episode field and contact timer.
No additional saved state or client protocol is required.
