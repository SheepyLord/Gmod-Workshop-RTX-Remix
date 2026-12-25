# 0437. Relaxed fingers survive another add-on's server-side bone changes

- **Status** Accepted 2026-12-20 (package only), the user's report of 2026-12-20: "the relaxed finger function does
  not work on ragdoll. The fingers are not moved or in a relaxed state at all. Ragdoll still just have flat palm and
  fingers."
- **Amended by** [0529](0529-who-is-here-and-nothing-runs-without-somebody.md): the fingers of a hand at rest are all
  read every 0.1 to 0.19 s, one of them in every frame (2026-12-24).
- **Scope** The Model Hotloader's `anatomy.lua` (the client's relaxed fingers), a test.
- **Related** [ADR 0295](0295-realistic-ragdoll-joints.md), [ADR 0298](0298-dynamic-ragdoll-collision-joints.md)
  (the relaxed fingers), [ADR 0436](0436-experimental-finger-settings-on-a-hidden-tab.md) (the same request).

## Context

Each client poses the fingers of the Model Hotloader ragdolls near it with bone manipulation
(`Entity:ManipulateBoneAngles` on the client, drawn only). A hand whose fingers another tool posed (the Finger Poser)
is left to that tool: when a finger's manipulation reads back as something other than what `anatomy.lua` set, the
hand was marked posed and never touched again.

Reproduced in the PoC on 2026-12-20 with the user's settings (joints on, limits, weights, limpness 50, sleep, relaxed
fingers at curl 100, finger contact and physical fingers off): Linlong hung from the chest and lying on the floor curled
its fingers as ADR 0298 measured (the carrier's bones and the drawn PMX bones agreed to the degree: index MCP 46, PIP
27 at curl 100; 19 and 0 at curl 0). One server-side `SetEyeTarget` on the ragdoll, what EEER's eye tracking and the
Eye Poser do, or one server-side `ManipulateBoneAngles` of its head, left all 30 finger bones at zero manipulation and
both hands flat for good (5 s later still flat). The server's first change to any bone of a ragdoll reaches each
client as the entity's whole table and puts every bone the client turned back to the server's value, zero for a
finger nobody posed there; later changes reach the client bone by bone (run C: 266 changes of the head and one of a
finger left the client's other fingers as they were). `anatomy.lua` read that zero as another tool's pose.
The user's game runs EEER (their own add-on), whose server code manipulates the eye, jaw and other bones of ragdolls;
in the PoC, without such an add-on, nothing changed a ragdoll's bones on the server, which is why the earlier rounds'
runs showed curled fingers.

## Decision

1. **A finger read back at zero where this set it was put back by the server**, not posed: every finger of that hand
   is set again (`handState` says `wiped`). A finger read back at another angle is another tool's (`posed`), and the
   whole hand is left to it, as before (the Finger Poser sets a whole hand). Every bone is read, not only each
   finger's first: a joint set near zero (a straight finger, curl 0) would not show a wipe.
2. **A hand another tool takes shows that tool's pose alone.** What `anatomy.lua` set on the hand's other bones goes
   back to zero when the hand becomes the tool's: the server sends only the bones it changes, so a finger the tool
   leaves straight (zero, no change on the server) kept the relaxed curl, and after the switch was turned off the hand
   kept it for good (run C, before this rule).
3. **Checked every frame, also for a resting hand**, which is otherwise not stepped: a server update arrives at any
   time, and the client's frame runs its `Think` after the network update and before drawing, so the drawn fingers
   never show the server's zero (run C: 575 frames during 266 server changes, none drawn flat).
4. **A posed hand comes back** when the other tool puts every one of its fingers back to zero (checked every
   `A.POSED_CHECK`, 0.5 s): the Finger Poser's reset, or an add-on that lets go.
5. **A failure is not a pose.** A hand whose step fails, or whose model lacks a finger bone, is left alone for good
   (`h.failed`), as before; only the posed state can end.

The client-side bone matrices (a `BuildBonePositions` callback) would not be reached by the network at all, but they
change how every other tool sees these fingers (`GetManipulateBoneAngles`), the Dynamic Active Ragdoll's hands and the
physical fingers' hand-off, for the same result; the manipulation stays.

## Consequences

- Relaxed fingers stay curled next to add-ons that change a ragdoll's bones on the server (EEER, the Eye Poser, Edit
  Bones, the Finger Poser on another bone). The cost: fifteen reads a hand a frame within 1,500 units; after a server
  update fifteen writes for the hand.
- A finger the Finger Poser set to exactly zero is read as unposed and the relaxed curl comes back, which is what a
  reset means.
- The Dynamic Active Ragdoll's own finger file (`active_hands.lua`) still takes any change for another tool's; it is
  experimental and not changed here.
- Tests: `tools/tests/test_hotloader_anatomy.py`'s `fingers_wiped` (a server update while moving and at rest, the
  Finger Poser's finger, its reset); it fails on the code before this decision.
