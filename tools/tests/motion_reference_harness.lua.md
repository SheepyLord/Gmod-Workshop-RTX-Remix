# motion_reference_harness.lua

The LuaJIT side of [test_motion_reference.py](test_motion_reference.py.md): loads the Character Motion Importer's
`sh_core.lua` with the parts of Garry's Mod its top level uses stubbed, makes up entities with sequences, sequence
flags and arm poses, and runs one scenario of the reference pose lookup
([ADR 0427](../../docs/decisions/0427-stock-half-life-2-models-dance.md): stock Half-Life 2 models dance).

```powershell
luajit tools\tests\motion_reference_harness.lua <scenario> packages\character-motion-importer\mmd_vmd_npc\lua\mmd_vmd_npc
```

Scenarios: `mmd_port`, `citizen`, `referencef`, `hl2_npc`, `combine`, `idlenoise_basis`, `no_pose` (what each checks:
the table in [test_motion_reference.py.md](test_motion_reference.py.md)).

The stubs: vectors with the arithmetic the lookup's arm probe uses, an entity whose sequences are found by name
without regard to case (as Source's `LookupSequence`), listed by `GetSequenceCount` and `GetSequenceName`, give their
flags through `GetSequenceInfo`, and pose the upper arms and forearms of the sequence last set (`GetBoneMatrix`). An
arm hangs a given number of degrees from straight down, out to its side; an Idlenoise basis's pose is the same turned a
quarter, the left arm at +X. The flags are the game's: 13588 for Half-Life 2's idlenoise (it includes
`STUDIO_DELTA`), 12288 for their ragdoll sequence (measured in the public build, 2026-12-19).

Prints `PASS <scenario>`; a failed check raises `FAIL <scenario>: <why>` (exit 1).
