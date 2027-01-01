# 0776. Keep valid contacts when one physics part changes

31 December 2026 UTC · Package only

## Problem

Source can retire a physics object between a contact report and the next
update. Comparing a retired handle with a live one can raise a Lua error.
An earlier empty slot could hide a valid contact on a later part. Two
opposing contacts could also leave a body apparently pinned to a prop
that no longer existed.

The sound handler is one source of Life's contact measurements. A small
linear speed does not imply a small speed at the contact point. A turn of
the body can close the gap quickly even with a stationary floor.

## Decision

Check both physics handles before comparing them. Prefer the callback's
valid body index and keep the bounded compatibility search. Drop retired
candidate points from the short pair list before merging a new sample.
Require live counterparts when deciding whether two contacts oppose
one another. The remaining contacts keep their usual weight and expiry.

Allow a turn of either body through the quiet-contact shortcut. Calculate
point velocity with the [landing routine](0757-one-injury-per-landing.md)
before deciding whether to notify Life. Muting the scrape or thud affects
playback alone. Stationary reports still skip the physics reads.

## Checks

The [load harness](../../tools/tests/character_loads.lua.md) retires the
first candidate before refreshing a pair and removes one side of a pin.
The [sound harness](../../tools/tests/hotloader_body_sound_harness.lua.md)
reports the same closing speed and a single contact at either setting.
