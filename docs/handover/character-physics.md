# Character physics and rendering

Work starts on 31 December 2026 from `70e879450`. Each row names a separate branch under `codex/character-`.
The integration branch is `codex/character-physics`. Its changes are collected for review on
`codex/character-sandbox` from `fa171adea`. A change includes its script documentation and one decision
under `docs/decisions/` with the number in the table. Paths below use M for
`packages/model-hotloader/mmd_hotloader/lua/mmdhl/`, W for the water add-on in `packages/fixes/` and T for
`tools/tests/`. New tests go in T with their subject in the name. Each owner also has
`T/test_character_<branch>.py` and `T/character_<branch>*.lua` for focused fixtures.

| Branch | ADR | Write paths | Responsibility and handoff |
| --- | --- | --- | --- |
| state | 0751 | M/life.lua, life_server.lua, life_client.lua, sv_active.lua, life_model.lua, life_rest.lua, life_trace.lua, T/test_hotloader_life.py, T/hotloader_life_harness.lua | Own state, carrier, head injury, wire protocol, requests and persistence. Publish accepted state to the menu. |
| menu | 0752 | M/active.lua, life_ui.lua, active_ui.lua, i18n.lua, server_settings.lua, the hotloader resource/localization catalogs, companion/i18n main catalogs, guide_pages.lua, T/test_companion_guide_labels.py | One menu, host settings and all seven translations. |
| motion | 0753 | M/active_drive.lua, active_ground.lua, active_acts.lua, active_moves.lua, active_ways.lua, active_glide.lua, active_hands.lua, active_will.lua, active_body.lua, active_support.lua, delirium/native/ except test files assigned to control | Balance, support, grip, reach, get-up and solver timing. Supply support observations to Life. |
| loads | 0754 | M/life_burden.lua, active_burden.lua, life_pairs.lua, T/hotloader_active_harness.lua, T/test_hotloader_active.py | Load, contact and pair ownership. Report restrictions by limb. |
| strain | 0755 | M/anatomy.lua, anatomy_model.lua, life_strain.lua, anatomy_ui.lua, T/test_hotloader_anatomy.py, T/hotloader_anatomy_harness.lua | Read the resolved pose and return a localized signal without applying force. |
| expression | 0756 | M/life_body.lua, life_last.lua, active_face.lua, active_muscles.lua, life_expression.lua, faceposer.lua, T/test_hotloader_face_recovery.py and the hotloader source Life implementation, tests, guide and patch | Gesture selection, muscle release, temperament and expression continuity. |
| impact | 0757 | M/active_model.lua, life_landing.lua | Relative contact velocity and a single landing decision. |
| water | 0758 | M/life_drown.lua, active_drown.lua, active_world.lua, life_water.lua, life_air.lua | Passive float, effort, recovery and lung state. |
| audio | 0759 | M/life_sound.lua, life_voice.lua, life_slide.lua, tools/sound/, tools/package_sounds.py, T/test_hotloader_body_sound.py, T/test_voice_recovery.py, T/sounds_harness.lua, T/hotloader_body_sound_harness.lua and packages/sounds/nlsounds/lua/nlsounds/play.lua | Contact, drag and voice events. No recordings in git. |
| blood | 0760 | companion/nativeloader/lua/nativeloader/blood_impacts.lua, packages/blood-overhaul-rtx/, fluid/addon/lua/nlfluid/blood.lua, T/test_fluid_blood.py, T/test_r20_blood.py, T/fluid_blood_harness.lua, T/r20_blood_harness.lua, companion blood_core.lua, fluid/native/blood*, corresponding tests and guide | Resolve visual ownership and palette once per event. |
| shore | 0761 | W, runtime/patches/0266-*, T/test_rtx_water_*.py, T/rtx_water_contacts_harness.lua and the fixes water materials.usda | Receiver space marks, water colour and banks. Hand patch to renderer. |
| renderer | 0762 | runtime/ except 0266, engine_guard/, companion/nativeloader/lua/autorun/client/nativeloader_renderer.lua, nativeloader_menu.lua, T/test_renderer_switch.py, T/test_fixes_switch.py | Process-local absolute mode requests, acknowledgement and one runtime integration. |
| performance | 0763 | tools/qa/character_perf* | Matched measurements and cleanup checks. |
| control | 0764 | delirium/native/tests/character_control.rs and hosted.rs | Compare controllers on held-out rigs and inputs. |
| validation | — | No tracked changes | Independent review of test coverage, reader, selection and rollback. |
| review | — | No tracked changes | Independent cross-component review and reproduction of lifecycle failures. |
| physics | 0765 | Package indexes, imported binaries, registration, integration fixes, remaining tests, shared documentation and QA | Assemble, test, review and document the combined changes. |

The state owner alone edits the shared entry points until integration. Other owners supply call sites as separate
diffs for the integrator. Preserve existing state IDs and action IDs. Keep manual choices orthogonal to the
seven wire states. Physical samples use game units and simulation seconds. Decisions follow the current actor
and binding, never the entity index alone. A hand has one owner. A release hands the actual motion back to physics.
Audio and effects observe accepted events. Water and hotloader communicate through hooks and settings alone.

Only the integration owner runs game sessions, imports binaries, updates package indexes and handles delivery.
Use the hidden desktop for focused tests. Keep the primary checkout, other worktrees, Steam files, personal
settings, recording archives and publishing state unchanged. No branch in this work starts a release.
