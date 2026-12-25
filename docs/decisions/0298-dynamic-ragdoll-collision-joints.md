# 0298: Dynamic Ragdoll Collision Joint: out of experimental, real body weights, high heels, later rest

- Status: Accepted 2026-12-01. The user's request of 2026-12-01 (round three of the realistic ragdoll joints, relayed by
  the main session). It builds on [ADR 0295](0295-realistic-ragdoll-joints.md) and
  [ADR 0296](0296-realistic-ragdoll-settings-and-rest.md) and replaces their experimental status, 0296's limpness
  default (50 %) and rest count (two windows), and 0295's relaxed finger angles. The switch stays off by default; the
  changelog now names the feature.
- Amended by: [ADR 0530](0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md): on by default, with
  limpness 50 and real body weights; what the ragdoll editor set outlives the weights (2026-12-24).
- Package only: the Model Hotloader's Lua (`anatomy_model.lua`, `anatomy.lua`, `anatomy_ui.lua`, `ui.lua`,
  `physics_editor_ui.lua`, the autorun) and its seven catalogs.
- Report: [realistic-ragdoll-report.md](../handover/realistic-ragdoll-report.md), "Round three".

## Context

The user, after trying round two: "A few QoL and feature update. We can move this out of experimental feature. 1.
Merge the menu to physics and performance tab. This should be a subtab. Rename it to "Dynamic Ragdoll Collision
Joint" 2. Give the Character models and Prop models tab some color. 3. Refine the writing of explanation, the current
text is hard to read." They pointed to Clark, Martin & Mahowald 2026 (arXiv 2610.29162) for the writing. Then: "The
ragdoll collision joint (inertia, rotation limit, friction etc...) with the dynamic ragdoll collision joint on should
to be updated to better ensemble anatomy. The current value was old and filled in without fine reasoning by human.
For characters wearing high heel, the rotation of feet should be adaptive for realism." With limpness at 50 % a
relaxed person's calf, hanging from a flat thigh, stopped at about 70 degrees instead of hanging near 90 (their
screenshot); two-joint muscles might behave oddly for the same reason; "Server freezes the ragdoll too fast for the
joints to settle and in case of hanging"; "The relaxed finger function does not seem to function or the effect is
too weak." On the heels, later: "Heel could be inferred by the relative angle between feet and toe bone, but be aware
of some bad assignment or placements."

What the code and the PoC showed (RESEARCH.md, "Round three"):

- The calf's 70 degrees is limpness 50 %: Riener & Edrich's moments with half their pull let go hold it at 77 with a
  flat thigh (63 with the hip extended 15). The carrier's body values (SCMI: every shape's inertia times 12, the arms
  25 to 30 times a real arm's, rotational damping 3 to 9) made limbs creep towards that, and rest froze them on the way.
- A ragdoll's hard rotation limits and joint friction are compiled into its model's `.phy`; Lua reaches none of a
  ragdoll's own constraints, and an added constraint can only narrow a range. Masses, inertias and damping are the
  bodies' and can be set at any time. The carrier's ankle stops plantarflexion at 25 degrees (real: 45-50); in the PoC
  every relaxed foot rested on that stop.
- The game keeps every archived console variable's value in `cfg/server.vdf`, changed or not: a new default never
  reaches a server that ran the old one.
- The relaxed finger angles came from hands hanging at the side, whose fingers gravity already extends by 20 to 35
  degrees a joint; the finger model adds gravity again, so the curl came out nearly straight.
- The toe bone's place differs between sources: at the toe tip in some, at the ball of the foot in others. That alone
  moves the ankle-to-toe angle by 10 to 20 degrees (the field's 742 rigs fall into groups by it); the two PoC
  characters it called heeled are flat by their feet's real shape, and four rigs put the toe bone past the foot.

## Decision

1. **Out of experimental, as the Dynamic Ragdoll Collision Joint.** Its settings are the second sub-tab of the library's
   Physics & Performance tab (after Hair and Clothing) and a section of the Utilities menu's Character Models page;
   the ragdoll editor's Feel tab keeps the switch and names the sub-tab. The Character Models tab is violet and the
   Static Props tab green. The console variables keep their names. The switch stays off by default: the user did not
   ask for it on.
2. **The texts** are short sentences against the paper's list: a person or the setting as the subject of an action,
   no stacked noun phrases, no noun made into a verb, a word close to what it depends on, the effect first.
3. **Limpness 100 % by default**: all of a joint's pull inside its normal range let go, as in an unconscious body; at and
   past the range's ends the pull stays whole. A calf hanging from a flat thigh rests at about 89 degrees (computed).
   Once per server (`mmdhl_realistic_ragdoll_defaults`), a limpness still at round two's default of 50 moves to 100; a
   value set after that stays.
4. **Real body weights** (`mmdhl_realistic_ragdoll_weights`, off by default): while the joints move a ragdoll, its bodies carry de
   Leva 1996's female segment masses (the ragdoll's own total kept), the inertias of real segments times
   `A.WEIGHT_INERTIA` and damping of their own of `A.WEIGHT_LINEAR_DAMPING` and `A.WEIGHT_ANGULAR_DAMPING`, the joints
   damping the rest. Segment lengths come from the rig's joint centres for the limbs and from the stature for the trunk,
   head and feet, whose landmarks are no bones of the carrier. The clavicle bodies are the shoulder girdle, 2.5 % each
   (an estimate). What the bodies had is put back when the setting or the joints go off. The factor is 3 (at 1 the
   feet spun against the ankle's stop), the damping 0.1 and 1. It starts off: with the knees at an edge a weighed
   ragdoll's thighs swing apart within a second or two (the left one to the hip's 45 degrees of abduction, the right one
   to its 20 of adduction), where the carrier's values keep the legs together; the calves hang straight down either
   way. The joints' impulses are mirror-symmetric (checked offline) and the bodies' damping does not change it (the
   carrier's own damping put back drifted alike): it is how Source's solver plays the symmetric pose out once the
   pelvis and thighs carry real masses, with nothing in the middle of the hip's range holding the thighs at limpness
   100 %. The user can turn it on and judge.
5. **High heels** from the foot's own shape: the angle from the ankle down to the foot's front tip (the foot body's
   hull; the ground is the lowest point of both feet), less a flat-footed character's 36 degrees, over 0.75 (the foot
   turns about its ball, the toes flat), is how far the bind pose holds the feet plantarflexed. The ankle's angles are
   read from the anatomical neutral, 3 degrees and less count as flat, 35 is the most. The toe bone is a check, not the
   measure: behind the ankle, past the foot's tip, above it or beside it, and that foot is not read; nor is an ankle at
   no ankle's height, a tip too close or too far, or a hull marked for review. The smaller reading of two feet counts,
   one foot's when only one is read. `mmdhl_realistic_ragdoll_report` lists what was read for each ragdoll.
6. **Rest later**: four still half-second windows (two before), six while any body is frozen (a ragdoll hanging from
   it); a heavy body may turn 5 degrees in a window, a light one 15, the root move 1 unit.
7. **Relaxed fingers**: the rest angles are the hand's without gravity, Lee 2008's pattern finger by finger scaled to
   Su 2005's relaxed means at a neutral wrist (MCP 45, PIP 44.5, DIP 21.5), near Neff & Seidel 2006's gravity-free hand.
8. **Not changed: hard rotation limits and joint friction.** They are each model's build. Inside them the joints' soft
   ends follow the normal ranges (ADR 0295); the default build's joint friction is 0. Wider, anatomical hard limits
   (the ankle's above all) need a physics build of their own for each character, which the user decides on separately.

## Consequences

- Measured in the PoC (Linlong on gm_construct; [the report](../handover/realistic-ragdoll-report.md#round-three)),
  run 19 on the package with this code, each case 10 s with rest on:

  | Case | Thighs (lean left / right) | Calves (from vertical) | Rest |
  |---|---|---|---|
  | On her back on a box, the edge at the knees, defaults (limpness 100 %, weights off) | 1 / 2, together | 9 / 9 | asleep at 3.5 s |
  | The same, switched off | -3 / -1 | 13 / 8 | VPhysics' own |
  | The same, body weights on | 48 / 21, drifted apart | 2 / 11 | asleep at 9.5 s |
  | The same, weights on and limpness 80 % | 3 / 2 | 24 / 21 | asleep at 3.5 s |
  | The same, weights on and the hips' moments doubled | 43 / -41, both out | 19 / 20 | not within 10 s |
  | Hanging by the chest (weights on), six windows | arms hang | | asleep at 9.0 s |

  Switched off and at limpness 100 %, every relaxed foot rested on the build's ankle stop (24-25 degrees of
  plantarflexion; 15-16 at limpness 80 %). The
  hanging hand's fingers (index, middle, ring, little; MCP/PIP/DIP): 42/30/18, 48/34/17, 37/42/16, 24/39/22, where round
  one measured MCP 19-27, PIP 15-28, DIP 7-11. A server whose `server.vdf` held round two's limpness 50 started at 100.
  The report command printed one line for the ragdoll (`flat feet; body weights on`). Switched off again, nothing
  of the feature was hooked.
- Earlier runs: run 16 (the first body weights: the pelvis's 0.001 kg m2 from two spine bones a unit apart; the ragdoll
  flew apart within two seconds) and run 17 (factors 1, 3 and 8 with two dampings: no blow-up once the trunk's lengths
  came from the stature; at factor 1 the feet spun at 1,000 degrees a second against the ankle's stop).
- Heels, offline over the field's 742 rigs: 403 flat, 339 with 3-22 degrees, six not read; the PoC's characters are all
  flat by their feet's shape, including the two the toe bone's angle took for heeled.

- Tests: [`test_hotloader_anatomy.py`](../../tools/tests/test_hotloader_anatomy.py.md), twenty-eight LuaJIT scenarios:
  round two's twenty-two and the code validation's `no_palm`, plus heels (flat with the toe bone at the tip or the
  ball, 25 degrees either way, the dead band, the cap, misplaced bones and hulls, one foot or two), body weights on and
  off (each body's share, the total kept, inertias like real segments', the damping, put back), rest while hanging, the
  report command, the limpness migration, and the fingers' means.

## Alternatives not taken

- **Heels from the toe bone's angle alone** (the user's first suggestion): its place differs by source; read alone it
  called a third of the field's characters heeled, the PoC's two flat-footed ones included.
- **Real inertias with no factor**: the feet spun against the ankle's stop at 1,000 degrees a second (PoC run 17).
- **Renaming the console variables** to get the new defaults: every player's other choices would go with them.
- **Hard limits through added constraints**: they can only narrow a range, never widen the build's.
