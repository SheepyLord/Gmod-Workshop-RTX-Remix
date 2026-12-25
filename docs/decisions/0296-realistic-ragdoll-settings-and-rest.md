# 0296: Realistic ragdoll joints: a settings tab, limpness, and no rest while held

- Status: Accepted 2026-12-01, experimental like [ADR 0295](0295-realistic-ragdoll-joints.md), which it builds on;
  its rest rule replaces 0295's. The user's feedback of 2026-12-01 asked for it. Off by default, shipped in the
  Workshop package and committed on `main`; still left out of `CHANGELOG.md` until the user has validated it.
- Amended by: [ADR 0530](0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md): on by default, limpness
  50 again (2026-12-24).
- Package only: the Model Hotloader's Lua (`anatomy_model.lua`, `anatomy.lua`, `anatomy_ui.lua` new, `ui.lua`,
  `physics_editor_ui.lua`, the autorun) and its seven catalogs; the render guard's bundled list.
- Report: [realistic-ragdoll-report.md](../handover/realistic-ragdoll-report.md), "Round two".

## Context

The user's feedback after trying ADR 0295 (2026-12-01), with a screenshot of a ragdoll lying on its back across a
box's edge, its thighs and calves held out straight past the edge: "please keep improving the parameters and designs
to follow real anatomy, also, make a dedicated menu tab for relevant settings for more customizations such as
limpness / muscle relaxation degree to open for adjustments. Currently ragdoll might be too tend to return, like for
calf, might need adjustment to the parameters since the ragdoll does not have her calf hanging down when laying down
edge."

That pose is not what the joints do. With ADR 0295's measured moments a calf hanging over an edge comes to rest at 65
degrees of knee flexion with the thigh flat and 52 with the hip extended 15 degrees (computed from the code under
GMod's gravity), as in the modified Thomas test, whose knee angle is 50 +- 12 (Peeler 2008). The pose came from the
rest rule: a ragdoll held still kept counting towards rest, so the tick after it was let go it was put to sleep where
it was held, legs out.

## Decision

1. **No rest while held, and a stricter limit for heavy bodies.** A ragdoll a player holds is not watched at all;
   after it is let go it needs two still half-second windows like any other. Rest now has two kinds of bodies: no
   heavy body (pelvis, spine, clavicles, upper arms, forearms, thighs, calves) may turn more than 8 degrees in a window,
   no light one (head, hands, feet, which keep flapping a little) more than 20, and the root may move less than 1.5
   units. A sagging leg or arm is thereby never put to sleep on its way down. The server's
   `mmdhl_realistic_ragdoll_sleep` 0 turns rest off.
2. **Limpness.** Inside a joint's normal range its pull can be let go; at and beyond the range's ends it stays. An
   exponential term `v` whose value at the end of the range is `ends` becomes `v (1 - r + r min(1, v / ends))`: whole
   from the end on, down to `v (1 - r)` where it is small. The central stiffness and Riener & Edrich's constants are
   scaled by `1 - r`. Each Riener term's end value is its value at the normal range's end (the hip's at 15 degrees of
   extension and at 60 of straight-leg raise, the knee's at full extension and at 130, the ankle's at 10 of
   dorsiflexion and 45 of plantarflexion; RESEARCH.md). 0% is the measured relaxed, awake body; 100% keeps only the
   ends, an unconscious body's; the default is 50%, an estimate between the two: the calf over an edge rests at 77
   degrees with the thigh flat (63 with the hip extended 15), at 89 with 100%. Joints still never pass their limits:
   hyperextension is pushed back as hard as before.
3. **More settings.** The server's, replicated and archived (`A.SETTINGS`): limpness (50%), joint stiffness (all
   moments, 100%), joint damping (100%), two-joint muscles (how much hip, knee and ankle terms follow each other,
   100%), per body part (legs, arms, spine and neck on top of the overall stiffness, 100% each) and rest (on). Each
   player's own (`A.CLIENT_SETTINGS`): relaxed fingers (on), finger curl (100%) and fingers resting on surfaces (on).
4. **A dedicated tab.** The Model Hotloader library gains a **Realistic Ragdoll** tab beside Physics & Performance,
   and the Utilities tab a page of the same name, both drawn from one set of rows through the library's own settings
   builders (`anatomy_ui.lua`). Only the game's host can change the server's settings (their rows are greyed for
   everyone else); Restore Defaults leaves the switch as it is. The ragdoll editor's Feel tab keeps the switch and
   names the tab.
5. **Still inert when off.** The settings' console variables exist and the tab is always there; while
   `mmdhl_realistic_ragdoll` is 0 nothing runs per tick or frame, as ADR 0295 decided.

## Consequences

- Measured in the PoC (Linlong, gm_construct; [the report](../handover/realistic-ragdoll-report.md#round-two)):
  laid on her back on a box with its edge under the upper thighs, legs released straight out, she rests in the
  Thomas test's pose: with the defaults the hips at 14 degrees of extension and the calves hanging at 69-71 degrees of
  knee flexion, asleep after 3 s; at limpness 0% 5-7 and 64-66; switched off, the hips at Source's hard stop (30) and
  the knees at 72. Held still for 2.5 s and let go, she is no longer put to sleep where she was held: the legs drop.
- With the box's edge only 3 units past the hip joints (the buttocks over the corner) she slides off feet first within
  3-6 s with the joints on: the hips and lower back no longer fold 90 degrees over the corner as Source's joints let
  them (switched off she stays, folded), so the hanging legs pull the pelvis off the corner. A real body's hips and
  spine do not fold that far either; it is left as it is.
- Drops rest and sleep 6.0 and 7.5 s after they fall with the stricter heavy-body limit (5.5 before it).
- The defaults are not the measured body any more: limpness 50% halves the pull inside the ranges. 0% gives
  ADR 0295's behaviour.
- Tests: [`test_hotloader_anatomy.py`](../../tools/tests/test_hotloader_anatomy.py.md), twenty-two LuaJIT scenarios:
  ADR 0295's sixteen plus limpness, coupling, the calf over an edge (the Thomas test's angle at 0%), stiffness, body
  parts and damping in the step, rest by body group and the rest setting, and the finger curl.

## Alternatives not taken

- **Lower the moments overall** (one stiffness factor): it softens the ends too, so knees would hyperextend again; it
  is there as "Joint stiffness", but limpness is the setting that answers "too tend to return".
- **A rest test by speed** (ADR 0295 before its fix): light bodies against the world never stop trembling.
