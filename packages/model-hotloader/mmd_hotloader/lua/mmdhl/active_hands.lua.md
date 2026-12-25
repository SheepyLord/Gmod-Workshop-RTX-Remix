# active_hands.lua

The client checks every controlled finger joint before posing a hand. If another tool has posed even a fingertip, the client releases its own angles for that hand. The opposite hand can keep reacting.

The fingers of the Dynamic Active Ragdoll's characters
([ADR 0307](../../../../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)):
on by default since ADR 0578. Each client's own: the add-on's autorun sends it (`AddCSLuaFile`),
[active.lua](active.lua.md) includes it in its client part, and it does nothing until the server's switch is on.

A Model Hotloader carrier's animations do not move its fingers: a living NPC's hands stay in the bind pose, flat,
also round the weapon it holds, and so did the hands of a body the engine moved. The server names what each hand of
a character is doing in the networked integer `MMDHLActiveHands`
([active_weapon.lua](active_weapon.lua.md), [active_model.lua](active_model.lua.md)'s `M.HandCode`: relaxed, a grip,
a clench, spread, limp, a claw, and from the fifth round tense, a loose fist: a relaxed hand is the resting curl
itself, and a hand is open only where it meets the ground), and this file moves the fingers there.

- **While on** (`H.SetActive`, called by the client's `M.SetActive`): one `Think` hook, `MMDHL.ActiveHands`. Every
  quarter second the Hotloader's entities are looked through for ones whose number names states, within 2500 units
  of the eye and drawn; each gets its hands set up once: the finger chains of its rig from
  [anatomy_model.lua](anatomy_model.lua.md)'s `A.SetupHand` (each joint's bone, its flexion axis, how far it is bent
  in the bind pose, its angle in a relaxed hand and its limits), kept per rig. Which way a joint bends is said there alone (ADR 0585).
- **Each frame** every joint eases toward its state's angle (`M.HandTarget`) at that state's speed (`M.HAND_RATE`:
  a hand that breaks a fall opens fast, one that goes limp sinks), and the angle is put on the bone with
  `ManipulateBoneAngles` when it changed by more than 0.2 degrees. A relaxed hand within 700 units of the eye is
  never quite still (2.5 degrees, a third of a turn a second, each finger in its own time).
- **A character that changes faces keeps its fingers:** the body that stands in for an NPC starts from the NPC's
  angles, and the NPC, seen again, from the body's (`MMDHLFormerActor`). One first seen is in its state at once.
- **Whose fingers they are:** a hand something else posed (the Finger Poser, a dance) is left alone, and one taken
  over afterwards is theirs from then on. The Dynamic Ragdoll Collision Joint's own fingers
  ([anatomy.lua](anatomy.lua.md)) let go of an entity before this file takes it (`A.LetFingers`) and leave it alone
  while this file has it (`H.Holds`).
- **Off, or the server takes its word back:** the bones are put back as they were (where nothing else changed
  them), the hook goes.

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md)
(scenario `hands`).

On a driven ragdoll, a relaxed, limp or tense hand can follow a
[Life finger reaction](life_client.lua.md#finger-reactions). The extra bend is part of the target
before joint limits and easing. Weapon grips, planted hands, poses from other tools and hands owned
by another solver retain control.
