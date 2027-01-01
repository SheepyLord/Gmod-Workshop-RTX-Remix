# 0769. Match the world blood decal

Proposed 2026-12-31. Extends [0760](0760-one-blood-palette-per-impact.md).

## Evidence

A purple hit left a mint mark on the wall. The liquid, mist and all 51 owned projections
had the correct colour. The wall matched the fourth stock blood texture. With the client's
temporary entity listener in observation mode, six single shots on a citizen produced
twelve `CTEWorldDecal` events after `BloodImpact` and `Impact`, two per shot in the same
frame. They named six different subrects. A brush trace from the wound missed the reported
point by less than 0.001 game units in all twelve cases.

[The NPC damage path](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/server/ai_basenpc.cpp#L1101-L1109)
also asks for [marks on nearby brushes](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/shared/baseentity_shared.cpp#L2141-L2171).
[The world](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/server/world.cpp#L459-L473)
sends the position and a material number separately. Retinting that shared material for one
hit would change unrelated earlier marks.

## Decision

Use the fluid module's existing listener machinery only when the player's palette can disagree
with the stock decal. Accept exact red 1–8 or yellow 1–6 blood subrect names from the client's
string table. Never take a static prop or entity decal. The caller must have already paired
an owned burst and its actor's bullet impact in this frame. Require one matching shot in a
forward cone (cosine at least 0.96), within 172 units, with the original binding and compatible
blood family. Confirm a world face within a quarter unit of the reported point. Ambiguous
events, foreign materials, matching colours, Source, disabled controls and missing resources
keep the ordinary engine route.

Return true to the relay only after an immediate owned projection succeeds. Use the incoming
pattern's world size and the selected palette variation. Allow up to four replacements per shot,
at most 48 confirmation traces a second and the existing shared stain budget. A failed or
declined callback keeps the native mark. Shots, damage, sound and observer traffic stay unchanged.

## Class validation

The first observation attempt failed the existing class-list check while the explosion listener
was running. A relay already installed by this module is outside the client's code image.
On the game thread, preflight the requested group before publishing any pointer. Temporarily
return only our known relays to their original functions for discovery. Reinstall them even
on failure, using compare and exchange throughout. Preserve the independent subscriptions and
queued events. Never accept a foreign pointer as client code.

The native `nl_fluid_tests` exercises both listener orders, a third party taking a class,
failure recovery and selective forwarding. [The Lua scenarios](../../tools/tests/fluid_blood_harness.lua.md)
cover the shot match, material and receiver checks, ambiguous events, disabled settings and budgets.
