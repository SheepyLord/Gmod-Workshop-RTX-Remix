# hotloader_hands_harness.lua

A LuaJIT harness for the Model Hotloader's physical fingers (`hands.lua`,
[docs/handover/physical-fingers-plan.md](../../docs/handover/physical-fingers-plan.md)), run by
[test_hotloader_hands.py](test_hotloader_hands.py.md).

```powershell
luajit tools\tests\hotloader_hands_harness.lua <scenario> packages\model-hotloader\mmd_hotloader\lua\mmdhl
```

It stands in for the parts of the game `hands.lua` uses (hooks, console variables, `util.GetModelMeshes`,
`ents.FindInSphere`, `file.Open` of the map) and for the natives (`SetHands`, `SetHandsProps`, `HandsSetMesh`,
`HandsLoadMap` and the rest), recording every native call; a ragdoll is a table with a position, an instance and the
Dynamic Active Ragdoll's hand code. `mmdhl.anatomy` is a stub whose `active` flag stands for the Dynamic Ragdoll
Collision Joint and whose `LetFingers` records the ragdolls taken from the relaxed fingers.

One scenario per run; it prints `PASS <scenario>` or fails with `FAIL <scenario>: <why>`:

| Scenario | Checks |
|---|---|
| `off` | nothing hooked and no native call with the switch off, the joints off or the player's quality at relaxed only; on: the frame, the view capture and the view hooked, the map read once through its callback, the ragdoll taken; off again: everything let go and no native call |
| `nearest` | of six ragdolls the nearest four taken and their relaxed fingers let go; one gone out of range let go and the next taken; the player's count and range; a suppressed presentation let go |
| `modes` | no Dynamic Active Ragdoll: mode 0; relaxed and limp hands passive (1), a grip, a clench and a tense hand held (2); a changed state sent at the next choice |
| `refused` | a ragdoll whose hands the natives refuse asked once; an instance that changes lets the old one go and takes the new |
| `meshes` | one model read a frame and the next after its gap; triangles turned from Source's clockwise order; a rigid model without bones, a skinned one with each triangle's dominant bone and every bind; the body-group mask in the key; never asked twice |
| `report` | of the entities near a hand: the ragdoll itself, hidden, fully transparent, brush and Model Hotloader entities left out, each entity once, a model with bones sent with its bones; off: the list emptied |
| `spawn` | the server simulates nothing; `palmHands` only with the joints and the switch on, for a ragdoll or no role, not an NPC |
