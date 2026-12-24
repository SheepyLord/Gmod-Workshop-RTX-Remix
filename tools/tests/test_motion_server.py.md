# test_motion_server.py

Runs [motion_server_harness.lua](motion_server_harness.lua.md) under LuaJIT, once per scenario, without
starting Garry's Mod. It loads the shipped Character Motion Importer's server file
`packages/character-motion-importer/mmd_vmd_npc/lua/mmd_vmd_npc/sv_commands.lua` with the game's API
stubbed (R19, the pre-release review).

```powershell
python -I -m unittest discover -s tools/tests -p test_motion_server.py    # from the repository root
```

| Test | Checks |
|---|---|
| `test_only_yourself_or_an_admin_selects_and_poses_a_player` | H4/L-01: a player cannot select another player, yourself and (as an admin) another player can, NPCs still can; the menu's "select myself" message names only the sender; the debug window does not open on another player |
| `test_a_dance_or_build_on_another_player_is_refused_where_it_starts` | A stale or forged selection: the dance does not hide or lock the other player, the debug pose and the build are refused |
| `test_force_reset_and_death_leave_another_freeze_alone` | Force Reset and a death do not unfreeze or show a player an admin tool froze and hid; what the add-on hid it shows again |
| `test_stop_all_stops_your_own_dances` | L-03: "stop all" stops the requester's dances; an admin's stops everyone's |
| `test_a_leavers_dances_stop` | L-05: a disconnect stops the leaver's NPC dances, not another player's |
| `test_debug_frames_are_paced` | L-06: one debug frame now, the latest one when the 0.1 s interval ends |
| `test_cvars_come_back_after_a_map_change` | M9: the original of a suppressed cvar is recorded in data/, ShutDown restores it, the next start removes the record |
| `test_cvars_come_back_after_a_crash` | M9: without ShutDown, a dance before InitPostEntity takes the recorded original (not the 0 left behind), InitPostEntity restores what an earlier session left off, and a record naming anything else runs nothing |
| `test_a_lua_cvar_comes_back_at_shutdown` | A cvar made by Lua is set at once in ShutDown |
| `test_an_admins_cvar_change_is_kept` | L-04: a value an admin set during the dance stays; a dance ending in its first frame still restores |
| `test_a_playback_reads_no_tracks_and_whole_motions_go` | ADR 0516: on the bundled motion (13 MB, unpacked into `out/tmp` and passed as the third argument, scenario `playback_motion`) a playback decodes under 200 KB and gets a motion equal to the whole one but for its tracks, also beside a whole one in memory, for a file written again and for one laid out differently; two whole motions stay in memory at most, none half a minute after the last build or debug window that needed it, and none goes while a build runs or waits or a debug window shows it. A build's motion comes in slices of at most 90 KB of text and is equal to the one read whole, on the bundled motion and on one with a few of its tracks and odd layouts (names that look like the layout, a brace in a role, a space, another order of keys, a wrong count); a refused track gives the same words. After two such loads the heap is back where it was: LuaJIT keeps functions it compiled a call of, with all they can reach, so a load's state is in a table |
| `test_a_dance_reads_its_built_file_while_it_counts_down` | ADR 0516: the first dance of a session starts with the first 16 KB of its built file and reads the rest while it counts down (a share of the time), with the same frames as read in one piece; a countdown that ends first and whoever asks for the pelvis track get them all; a file broken further in ends its dance with the message it always had, a cut one is refused at once, one laid out otherwise is read in one piece. On a simulated computer that reads forty times more slowly, where each long frame is followed by all the ticks it missed, no frame of the countdown passes 110 ms (one of a second before the work was measured in real time) |
| `test_a_build_waits_for_its_motion_in_slices` | ADR 0516: a build whose motion is not in memory loads its tracks while it counts down, a few milliseconds a tick, sends its plan once they are there, and ends with the reason when they cannot be read |
| `test_built_animations_stay_within_a_byte_budget` | M8: the oldest idle built animation goes past the byte budget; a playing one is never dropped |
| `test_build_limits_per_player` | M8/L-09: the per-player built-file and queue limits, the per-build JSON budget, admins unlimited |
| `test_the_main_chunk_stays_below_luas_local_limit` | `sv_commands.lua` still loads (its main chunk is near Lua's 200-local limit) |
| `test_keep_expressions_leaves_the_flexes_a_dance_does_not_drive` | The user's request of 2026-11-14: with `mmd_vmd_npc_keep_flexes` off a selection, a dance's start and its stop zero every flex, as before; on, a selection leaves the face, a dance drives only its own flex and gives it its earlier weight at the stop, and the debug window's preview goes back when it closes |
| `test_a_dancing_npc_collides_through_its_ragdolls_bodies` | `mmd_vmd_npc_ragdoll_collision` (on by default): a dance gives the NPC one shadow collider per ragdoll body (18), left out of the hair and clothing physics and deleted with the NPC, moved to its bone every tick, the box out of physical contact (debris, hull collisions off); the stop gives the box back; off, a model without a ragdoll or a removed dancer: nothing left; a model with hair bodies keeps only its main ones |
| `test_a_selection_gets_the_built_flags_alone` | The built flags of the selected actor's model from one listing of the built folder, paced to one answer per quarter second with the latest options; none without a selected actor |
| `test_a_removed_dancers_music_stops` | The user's report of 2026-11-16: a dancer that dies or is removed mid-dance ends its music (`mmdvmd_audio_stop`) with its state; the song had played on muted and come back with an NPC spawned later at the same index |
| `test_the_details_walk_tests_no_files_per_motion` | The user's report of 2026-11-14: the details walk takes each motion's metadata from the index once (`CachedMotionMetadata`, no `HasMotionMetadataCached`) and lists the built folder once, with no file test per motion |
| `test_a_dance_starts_at_the_frame_the_debug_window_asks_for` | ADR 0435 (the user's request of 2026-12-20): a play request ending with a frame starts the dance's countdown as usual and moves its epoch back by the frames skipped (frame 150 at 30 fps: 5 s), a frame past the end is the last frame, a request without one starts at the first frame |
| `test_a_dances_music_messages_carry_its_motion_and_epoch` | ADRs 0433 and 0434: a dance without music of its own still sends its music start (with an empty sound path), which names the motion and carries the epoch at full precision; the pause carries the epoch and the resume the epoch moved on by the pause; a dance with its music off sends none |
| `test_a_preview_frame_does_not_reset_a_dancer` | ADR 0435: a debug frame (`mmdvmd_debug_apply`) for an actor that dances leaves its pose alone; once the dance stops it poses the actor again |
| `test_an_imported_characters_carriers_share_their_builds` | ADR 0259 (the user's report of 2026-11-22: an imported character's motions had to be built again each session), with three carriers of one skeleton stubbed as sharing a build model: a build solved on one is written under the build model's name, names it (`model`) and the carrier it was made on (`built_on`), and keeps the build model (`NoteBuildModel`); another carrier dances it, a model outside the group does not; an expression mapping changed through any carrier removes the shared build and sends one replica message per carrier; Clear for one carrier removes it. The matching itself: [test_motion_skeletons.py](test_motion_skeletons.py.md) |

LuaJIT is optional: without it (CI) the tests are skipped. Writes nothing. Exit code 0 on success.
