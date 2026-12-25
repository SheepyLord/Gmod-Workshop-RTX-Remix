# 0535. Active ragdolls tell the life layer what happens; the face is the layer's

- **Status** Accepted 2026-12-24, in the round "alive". The feature was off by default and not announced then; it is on by default since [0578](0578-the-dynamic-active-ragdoll-is-on-by-default.md).
- **Scope** The Model Hotloader's `mmdhl/active_acts.lua`, `active.lua` and `active_face.lua`. Package only. Changes
  who writes a taken character's face
  ([0330](0330-active-ragdolls-bent-elbows-a-level-head-a-look-and-a-face-of-its-own.md)).

## Context

Two writers on one face is what no face survives.

## Decision

1. **Where the life layer ([0531](0531-life-and-feelings-of-imported-characters.md)) has a character,
   `active_face.lua` is not called for it.**
2. **The feature reports what the body goes through**: events (`lift`, `drop`, `release`, `land`, `effort`, `rise`,
   `startle`, `sigh`, `death`), what lasts (strain, tiredness, cold, fear; four times a second, only changes), what
   moves the body, whose hands are whose, and whom the head turns to. The neck follows the layer's own look.
3. **Other add-ons hear the same** from the hook `MMDHLActiveFeeling(body, npc or NULL, what, strength)`; a fault of
   theirs does not end a takeover.

## Consequences

- Mood, pain and voice have one owner. Without the layer everything is as before.
- The layer's own events (a start, a near miss, a bump, a light in the eyes, bystanders) are not reported here.
