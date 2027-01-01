"""ADR 0303, ADR 0305, ADR 0307: active ragdolls for Model Hotloader characters (experimental, off by default). Runs
hotloader_active_harness.lua under LuaJIT, and checks the pieces round it. See test_hotloader_active.py.md."""
import importlib.util
import json
import lzma
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]
SCRATCH = REPO / 'out' / 'tmp'  # AGENTS.md rule 9, whatever TEMP says
SCRATCH.mkdir(parents=True, exist_ok=True)
ADDON = REPO / 'packages/model-hotloader/mmd_hotloader'
LUA = ADDON / 'lua/mmdhl'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class ActiveTests(unittest.TestCase):
    @unittest.skipUnless(os.name == 'nt', 'tests the Windows game module')
    def test_single_actor_solver_lifetime_after_lua_closes(self):
        runtime = Path(LUAJIT).resolve().with_name('lua51.dll')
        if not runtime.is_file():
            self.skipTest('shared LuaJIT runtime is unavailable')
        packed = REPO / 'packages/delirium-physics/bin/gmsv_nldelirium_win64.dll.xz'
        data = packed.read_bytes()
        if data.startswith(b'version https://git-lfs.github.com/spec/'):
            self.skipTest('native module has not been checked out with Git LFS')
        with tempfile.TemporaryDirectory(dir=SCRATCH) as folder:
            work = Path(folder)
            shutil.copyfile(runtime, work / 'lua_shared.dll')
            (work / packed.stem).write_bytes(lzma.decompress(data))
            script = REPO / 'tools/tests/hotloader_worker_lifetime.lua'
            for mode in ('unused', 'activate'):
                with self.subTest(mode=mode):
                    subprocess.run([LUAJIT, str(script), mode], cwd=work, check=True, timeout=30)

    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('hotloader_active_harness.lua')), scenario,
                                 str(LUA)], cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)
        return result.stdout

    def test_exclusive_physics_gun_press(self):
        self.run_lua('exclusive_gun_press')

    def test_a_characters_own_muscles_reach_and_move_nothing_from_nowhere(self):
        # Where the engine has no word (carried, lying, dying) a character moves by muscles of its own: what a limb
        # gets the trunk gives, so in the air all of it together goes nowhere.
        self.run_lua('muscles')

    def test_carried_it_is_frightened_struggles_rests_and_tires(self):
        self.run_lua('carried_struggle')

    def test_the_life_layer_has_the_face_while_it_owns_her(self):
        # Two writers on one face is what no face survives: not one morph, eye or living finger is written while
        # mmdhl.life owns a character, and what was written is given back.
        self.run_lua('life_layer')

    def test_an_arm_inside_the_body_meets_it_again_once_it_is_out(self):
        self.run_lua('arms_inside')

    def test_an_npc_whose_body_the_module_refuses_is_back(self):
        self.run_lua('refused')

    def test_an_npcs_body_model_is_made_in_the_background(self):
        self.run_lua('npc_fit')

    def test_nobody_hangs_from_a_hold_that_is_gone(self):
        self.run_lua('loosed')

    def test_the_ground_under_a_body_is_taken_in_shares(self):
        self.run_lua('ground_shares')

    def test_what_one_sees_never_jumps_on_any_way_out_of_a_body(self):
        self.run_lua('ways_out')

    def test_a_hostile_character_wants_the_player_all_the_while(self):
        self.run_lua('hostile_will')

    def test_a_standing_player_stays_in_control_while_a_loaded_body_yields(self):
        self.run_lua('stood_on')

    def test_what_one_does_on_the_ground_that_wants_something(self):
        self.run_lua('on_the_ground')

    def test_the_fall_of_one_that_is_killed(self):
        self.run_lua('last_steps')

    def test_what_the_second_review_found(self):
        self.run_lua('reviewed')

    def test_a_runner_that_is_hit_goes_on_where_one_sees_it(self):
        self.run_lua('glide')

    def test_in_the_water_and_without_air(self):
        self.run_lua('under_water')

    def test_the_arm_a_body_hangs_by_does_not_whirl(self):
        self.run_lua('grip_chain')

    def test_one_that_stood_calm_is_not_turned_round_when_it_is_itself_again(self):
        self.run_lua('calm_again')

    def test_one_killed_in_the_beam_hangs_from_it_while_its_strength_goes(self):
        self.run_lua('dies_in_the_beam')

    def test_a_gun_is_pointed_at_its_mark_at_any_tick_rate(self):
        self.run_lua('aim_mended')

    def test_another_add_ons_mistake_does_not_strand_a_character(self):
        self.run_lua('strangers')

    def test_a_get_up_does_not_begin_with_a_hop(self):
        self.run_lua('rise_soft')

    def test_a_leg_that_lies_has_the_strength_for_a_drawn_up_knee(self):
        self.run_lua('lying_strength')

    def test_the_neck_of_a_body_that_hangs_bears_its_head(self):
        self.run_lua('neck_bears')

    def test_a_joint_turns_as_the_games_does_and_an_elbow_is_a_hinge(self):
        self.run_lua('joint_order')

    def test_a_library_characters_spawn_has_the_wide_shoulders(self):
        self.run_lua('spawn_shoulders')
        # server.lua asks anatomy.lua's SpawnPhysics: active_body.lua's word on it only counts when it loads after it.
        autorun = (ADDON / 'lua/autorun/mmdhl.lua').read_text(encoding='utf-8')
        self.assertLess(autorun.index("include('mmdhl/anatomy.lua')"), autorun.index("include('mmdhl/active.lua')"))
        self.assertIn('options.physicsOverrides=mmdhl.anatomy.SpawnPhysics(options)', (LUA / 'server.lua').read_text(encoding='utf-8'))

    def test_a_stagger_does_not_run_on(self):
        self.run_lua('stagger')

    def test_a_supported_get_up_finishes_without_a_second_balance_cycle(self):
        self.run_lua('rise_return')

    def test_a_get_up_begins_from_how_it_lies(self):
        self.run_lua('smooth_rise')

    def test_its_arms_do_not_turn_it(self):
        self.run_lua('arms_balance')

    def test_a_thing_on_the_head_and_legs_that_give(self):
        self.run_lua('struck_from_above')

    def test_no_arm_pose_lies_at_the_end_of_its_range(self):
        self.run_lua('arm_poses')

    def test_dying_its_legs_bear_less_and_less(self):
        self.run_lua('dying_muscles')

    def test_a_hits_jolt_gestures_the_end_of_a_reaction_and_what_it_tells(self):
        self.run_lua('acts')

    def test_its_own_pace_steps_shoulders_and_the_way_back(self):
        self.run_lua('own_pace_model')

    def test_small_ground_movements_leave_the_trunk_to_physics(self):
        self.run_lua('small_floor_writhe')

    def test_sideways_tracking_uses_the_body_frame_and_last_visible_target(self):
        self.run_lua('social_target_frame')
        self.run_lua('living_pose_ownership')

    def test_discrete_shapes_are_never_written_or_crossfaded(self):
        self.run_lua('discrete_morphs')

    def test_physgun_uses_the_view_yaw_and_keeps_the_camera_still_while_rotating(self):
        self.run_lua('physgun_view_frame')

    def test_living_idle_and_wound_recovery_across_both_carriers(self):
        self.run_lua('idle_and_recovery')
        self.run_lua('quiet_morphs')

    def test_two_hand_hits_do_not_make_the_hands_chase_each_other(self):
        self.run_lua('hand_wound_targets')

    def test_edited_self_collision_applies_and_previous_flags_are_restored(self):
        self.run_lua('active_collision_profile')

    def test_an_exhausted_release_uses_the_actual_footing(self):
        self.run_lua('exhausted_footing')

    def test_a_carriers_skeleton_as_the_engine_takes_it(self):
        self.run_lua('skeleton')

    def test_the_characters_frame_a_standing_pose_and_its_place_in_the_world(self):
        self.run_lua('bind_stand_place')

    def test_the_models_sole_and_the_ankles_that_meet_it(self):
        self.run_lua('soles')

    def test_a_body_is_fitted_until_its_soles_are_the_models(self):
        self.run_lua('soles_fitted')

    def test_damage_kinds_health_and_pushes(self):
        self.run_lua('damage')

    def test_the_patch_of_ground(self):
        self.run_lua('ground')

    def test_when_a_body_is_handed_back_lies_down_gets_up_or_is_let_go(self):
        self.run_lua('decide')

    def test_who_carries_shapes_touches_impacts_and_shoves(self):
        self.run_lua('shapes_model')

    def test_off_nothing_runs_and_the_module_is_not_loaded(self):
        self.run_lua('off_is_inert')

    def test_on_by_default_it_sleeps_until_somebody_is_there(self):
        # ADR 0578: on for everybody. Without a character nothing is loaded and two hooks wait; the module comes in the
        # frames after the first one's spawn, not at the first hit; without the module, or with one that refuses, everybody
        # falls and dies as the game has it.
        self.run_lua('on_by_default')

    def test_what_the_review_of_on_by_default_found(self):
        self.run_lua('default_review')

    def test_the_page_says_whether_the_engine_runs(self):
        self.run_lua('page_status')

    def test_no_part_of_anybody_goes_past_all_reason(self):
        # The game removes an entity one of whose parts spins or flies past its limits, and with it a character.
        self.run_lua('past_reason')

    def test_the_gun_and_the_tools_of_every_day(self):
        self.run_lua('everyday')

    def test_the_shapes_of_one_who_only_stands_about_rest(self):
        self.run_lua('shapes_rest')

    def test_the_switch_with_and_without_the_module(self):
        self.run_lua('switch')

    def test_the_body_shapes_built_moved_read_and_removed(self):
        self.run_lua('body_shapes')

    def test_a_ragdoll_brought_to_life_hit_down_up_killed_and_put_down(self):
        self.run_lua('ragdoll')

    def test_a_ragdoll_brought_to_life_where_it_lies_gets_up_at_once(self):
        self.run_lua('wake_lying')

    def test_a_living_npc_taken_blended_back_and_killed(self):
        self.run_lua('npc')

    def test_a_living_npcs_shapes_what_touches_them_and_who_runs_into_it(self):
        self.run_lua('npc_shapes')

    def test_a_living_npc_that_goes_down_and_gets_up(self):
        self.run_lua('npc_down')

    def test_the_physics_gun_pulls_a_character(self):
        self.run_lua('physgun')

    def test_a_refusal_a_fault_and_an_error_leave_the_game_as_it_was(self):
        self.run_lua('faults')

    def test_the_ground_under_a_living_character_and_the_samples_inside_things(self):
        self.run_lua('lift_model')

    def test_walls_as_tiles_and_what_a_part_brings_to_glass(self):
        self.run_lua('walls_model')

    def test_reactions_by_weapon_character_and_moment(self):
        self.run_lua('variety_model')

    def test_times_that_follow_the_poses_and_the_hit(self):
        self.run_lua('transitions_model')

    def test_which_weapon_is_kept_and_which_falls(self):
        self.run_lua('weapons_model')

    def test_what_each_hand_does(self):
        self.run_lua('hands_model')

    def test_a_living_character_stands_where_its_animation_had_it(self):
        self.run_lua('lift')

    def test_walls_round_a_body_are_the_engines_boxes(self):
        self.run_lua('walls')

    def test_a_body_breaks_what_it_is_thrown_against(self):
        self.run_lua('glass')

    def test_varied_reactions_near_misses_things_thrown_water_and_edges(self):
        self.run_lua('variety')

    def test_a_held_weapon_kept_dropped_pointed_and_fetched(self):
        self.run_lua('weapons')

    def test_the_hands_the_server_names_and_the_fingers_a_client_moves(self):
        self.run_lua('hands')

    def test_a_body_the_games_physics_moves_for_the_engine(self):
        self.run_lua('driven')

    def test_the_duplicator_copies_the_games_own_characters(self):
        self.run_lua('copies')

    def test_lingering_hurt_limbs_the_ground_the_guns_hold_and_deep_water(self):
        self.run_lua('lasting')

    def test_an_old_default_kept_by_the_game_is_moved_once(self):
        # ADR 0321: the game keeps an archived console variable's value whether or not it was changed, so the
        # flinch's first default (12) stayed in every game that ran the fourth round; once per server it is moved to
        # the new one (0), and a value set after that, or one of the player's own, stays.
        self.run_lua('defaults')

    def test_a_flinch_shapes_ahead_stairs_and_vehicles(self):
        # The fourth round's proposals: a light hit is flinched off on the character's own animation and a burst
        # staggers it; a running character's shapes are ahead of its stale bones; a body that fell rolls down ground
        # that drops; a vehicle that comes at a character has it brace, and a living one is the engine's in time.
        self.run_lua('proposals')

    def test_shots_by_the_part_they_meet_the_face_the_ground_and_eeer(self):
        # ADR 0325: a shot is scaled by the part its line meets and the model's own hitboxes (a collarbone is the
        # chest); a face that changes on a waiting NPC goes to its body; a hurt character on the ground stirs before the
        # engine's first roll and lies still between stirs; beside EEER, its support for a body waits while the engine
        # has the body, its death motion is not started for one the engine moves as it dies, and its own functions are
        # back when the switch goes off.
        self.run_lua('round5')

    def test_a_hits_look_and_the_bodys_own_face_and_eyes(self):
        # ADR 0330: a hit makes a character look at the one who hit it, away or at the wound alone, told to the engine
        # before the hit's reaction with its turns between the wound and the other drawn for it, and again as the
        # shooter moves; the body has a pained face of its own over its NPC's and its eyes on the shooter, the NPC's face
        # alone with the setting off; a dead body has a dying face for a while and is then left as it is.
        self.run_lua('round6')

    def test_getup_seats_rotated_foot_hulls_on_steps(self):
        self.run_lua('rise_support')

    def test_landings_in_all_three_physics_modes(self):
        self.run_lua('landings')

    def test_eeer_owns_its_expression_and_other_morphs_survive(self):
        self.run_lua('face_ownership')

    def test_continuous_gun_rotation_freeze_fatigue_and_overlapping_feet(self):
        self.run_lua('gun_support')

    def test_hosted_npc_with_existing_shapes_keeps_its_measured_pose(self):
        self.run_lua('parked_collider_pose')

    def test_death_yields_to_world_contacts_preserving_linear_momentum(self):
        self.run_lua('death_contact')

    def test_stock_pistol_momentum_on_the_npc_and_its_physical_carrier(self):
        self.run_lua('stock_pistol_momentum')

    def test_supported_steps_and_suspension_have_different_loads(self):
        self.run_lua('walking_under_the_beam')

    def test_eeer_isolation_applies_to_managed_living_characters(self):
        self.run_lua('exclusive_eeer')

    def test_live_leg_contact_switch_and_restoration(self):
        self.run_lua('leg_contact_switch')

    def test_native_balance_controls_the_drag_and_getup(self):
        self.run_lua('native_balance_steps')

    def test_a_cramped_idle_npc_starts_with_a_grounded_stance(self):
        self.run_lua('idle_npc_footing')

    def test_a_new_physical_arm_clears_the_thigh_without_changing_its_reach(self):
        self.run_lua('spawn_arm_clearance')

    def test_authored_leg_contacts_preserve_measured_momentum(self):
        self.run_lua('leg_contact_momentum')

    def test_gaze_hysteresis_travel_and_real_bone_moveback(self):
        self.run_lua('gaze')

    def test_hit_face_reaches_visible_pmx_during_a_flinch_and_after_takeover(self):
        self.run_lua('visible_hit')

    def test_contextual_hit_selection_and_timed_morph_sequences(self):
        self.run_lua('expression_sequences')

    def test_the_beam_supports_full_character_weight_through_rotation(self):
        self.run_lua('weighted_physgun')

    def test_prone_recovery_waits_for_stock_gun_drop_and_unfreeze(self):
        self.run_lua('prone_stock_grip')

    def test_hit_layer_leads_then_returns_to_the_current_eeer_face(self):
        self.run_lua('hit_leads_eeer')

    def test_a_grounded_corpse_does_not_turn_a_limb_impulse_into_translation(self):
        self.run_lua('death_limb_outlier')

    def test_named_gaze_shapes_are_exclusive_with_eye_bone_rotation(self):
        self.run_lua('authored_gaze')

    def test_pained_mouth_corners_during_a_drag_and_a_hit(self):
        self.run_lua('downturned_mouth')

    def test_every_scenario_of_the_harness_is_run_here(self):
        harness = Path(__file__).with_name('hotloader_active_harness.lua').read_text(encoding='utf-8')
        scenarios = set(re.findall(r'^function scenarios\.(\w+)\(', harness, re.M))
        run = set(re.findall(r"self\.run_lua\('(\w+)'\)", Path(__file__).read_text(encoding='utf-8')))
        self.assertEqual(scenarios, run)


class ActivePiecesTests(unittest.TestCase):
    """What the Lua, the module and the package must agree on."""

    def test_the_state_slots_are_the_modules(self):
        # active_model.lua's M.S names the slots lib.rs's State writes, in its order.
        lib = (REPO / 'delirium/native/src/lib.rs').read_text(encoding='utf-8')
        doc = lib[lib.index('/// State(id, out, get_up_after)'):lib.index('fn f_state')]
        model = (LUA / 'active_model.lua').read_text(encoding='utf-8')
        slots = dict((name, int(number)) for name, number in re.findall(r'(\w+)=(\d+)', model[model.index('M.S={'):model.index('local S=M.S')]))
        self.assertEqual(len(slots), 35)
        self.assertEqual(sorted(slots.values()), list(range(1, 36)))
        self.assertIn('out[1..35]', doc)
        for name, words in {'balancing': '1 balancing', 'fallen': '2 fallen', 'settled': '3 settled', 'dead': '8 dead',
                            'lying': '10 seconds lying still', 'comX': '15-17 centre of mass', 'velX': '18-20 its velocity',
                            'resting': '29 a dead body at rest', 'broken': '32 stopped by a fault', 'steps': '33 steps run',
                            'getUp': '34 due to get up', 'rising': '35 its get-up'}.items():
            self.assertIn(words, doc, name)
            self.assertEqual(slots[name], int(re.match(r'\d+', words).group()), name)
        bridge = (REPO / 'delirium/native/src/bridge.rs').read_text(encoding='utf-8')
        self.assertIn('pub const STATE: usize = 35;', bridge)

    def test_every_function_the_lua_calls_is_one_the_module_has(self):
        lib = (REPO / 'delirium/native/src/lib.rs').read_text(encoding='utf-8')
        exported = set(re.findall(r'c"(\w+)" => l_\w+ => f_\w+', lib))
        self.assertEqual(len(exported), 72)
        active = (LUA / 'sv_active.lua').read_text(encoding='utf-8')
        # The server's files: sv_active.lua and those it shares the module with (as K.N).
        called = set()
        for name in ('sv_active.lua', 'active_world.lua', 'active_weapon.lua', 'active_drive.lua', 'active_muscles.lua'):
            source = (LUA / name).read_text(encoding='utf-8')
            found = set(re.findall(r'\bN\.(\w+)\(', source))
            self.assertTrue(found, name)
            called |= found
        self.assertLessEqual(called, exported, sorted(called - exported))
        for name in ('Boxes', 'Near', 'Attacker', 'GunReady', 'Dive', 'FallDown', 'Thrown', 'Water', 'HighFall', 'Ease', 'Motion', 'Host', 'Sync', 'Lead',
                     'Override'):
            self.assertIn(name, called)
        # What the Lua cannot do without is what it asks for before it switches on (a game that was not started again
        # after an update still has the module of the round before loaded): the second round's shapes, the third's
        # walls, near misses and pointed gun, the fourth's driven body.
        check = re.search(r"if not \(((?:N\.\w+ and )+N\.\w+)\) then\s+return false,'the engine\\'s module is an older one", active)
        needed = set(re.findall(r'N\.(\w+)', check.group(1)))
        self.assertEqual(needed, {'Feel', 'Drive', 'Drag', 'Masses', 'Boxes', 'Near', 'Ease', 'Attacker', 'Dive', 'Host', 'Sync', 'Lead', 'Observe', 'AcceptLead', 'LegContacts'})
        self.assertLessEqual(needed, exported)
        # The client's fingers never touch the module.
        self.assertNotRegex((LUA / 'active_hands.lua').read_text(encoding='utf-8'), r'\bN\.\w+\(|nldelirium')
        # The harness's stand-in for the module answers every one of them too.
        harness = Path(__file__).with_name('hotloader_active_harness.lua').read_text(encoding='utf-8')
        simple = set(re.search(r"local simple=\{([^}]*)\}", harness).group(1).replace("'", '').split(','))
        stubbed = simple | set(re.findall(r'\bN\.(\w+)=function', harness))
        self.assertLessEqual(called, stubbed, sorted(called - stubbed))
        self.assertLessEqual(stubbed - {'Info', 'Events'}, exported, sorted(stubbed - exported))

    def test_the_bone_map_gives_every_part_one_bone(self):
        model = (LUA / 'active_model.lua').read_text(encoding='utf-8')
        bones = dict((name, (int(part), int(joint))) for name, part, joint in
                     re.findall(r'(\w+)=\{(-?\d+),(-?\d+)\}', model[model.index('M.BONES={'):model.index('M.PART_OF_BODY')]))
        self.assertEqual(len(bones), 21)
        self.assertEqual(sorted(part for part, _ in bones.values()), list(range(21)))
        joints = sorted(joint for _, joint in bones.values() if joint >= 0)
        # The spine's first three bones give no joint: the module seats the hips and the lower spine from the hip
        # joints, where a carrier's Pelvis, Spine and Spine1 bones are not.
        self.assertEqual(joints, [j for j in range(21) if j not in (7, 8, 9)])
        self.assertEqual((bones['Spine'], bones['Spine1'], bones['Spine2']), ((7, -1), (8, -1), (9, -1)))
        bridge = (REPO / 'delirium/native/src/bridge.rs').read_text(encoding='utf-8')
        self.assertIn('self.seat(&bones, &mut joints);', bridge)

    def test_the_package_ships_the_module_with_its_licence_and_notice(self):
        workshop = json.loads((REPO / 'tools/workshop.json').read_text(encoding='utf-8'))
        part = next(p for p in workshop['parts'] if p['name'] == 'delirium-physics')
        files = [part['args'][i + 1] for i, a in enumerate(part['args']) if a == '--lua-bin']
        self.assertEqual([Path(f).name for f in files],
                         ['gmsv_nldelirium_win64.dll', 'nldelirium-LICENSE.txt', 'nldelirium-NOTICE.txt'])
        self.assertIn('--requires-remix', part['args'])
        pins = json.loads((REPO / 'tools/ci/pins.json').read_text(encoding='utf-8'))['delirium']
        self.assertRegex(pins['commit'], '^[0-9a-f]{40}$')
        self.assertEqual(pins['licence'], 'GPL-3.0-only')
        self.assertEqual((pins['part'], pins['file']), ('delirium-physics', 'bin/gmsv_nldelirium_win64.dll'))
        folder = REPO / 'packages/delirium-physics'
        index = json.loads((folder / 'files.json').read_text(encoding='utf-8'))['files']
        self.assertEqual(sorted(index), ['bin/gmsv_nldelirium_win64.dll', 'bin/nldelirium-LICENSE.txt', 'bin/nldelirium-NOTICE.txt'])
        notice = (folder / 'bin/nldelirium-NOTICE.txt').read_text(encoding='utf-8')
        # The notice a player gets names the licence, that the build is modified, and where the source is, at the pin.
        self.assertEqual(notice, (REPO / 'delirium/native/notice/nldelirium-NOTICE.txt').read_text(encoding='utf-8'))
        for words in ('GNU General Public License, version 3 only', 'MODIFIED build', pins['repository'], pins['commit'],
                      'https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix', 'tools/ci/build_delirium.ps1', 'no\nwarranty',
                      # The second round's module also holds a part of the engine's playroom: its get-up motions.
                      'getup.rs'):
            self.assertIn(words, notice)
        licence = (folder / 'bin/nldelirium-LICENSE.txt').read_bytes()
        self.assertEqual(licence, (folder / 'LICENSE').read_bytes())
        self.assertIn(b'GNU GENERAL PUBLIC LICENSE', licence)
        self.assertIn(b'Version 3, 29 June 2007', licence)

    def test_the_stored_module_is_built_from_the_crate_as_it_is(self):
        # pins.json records what the module in packages/ was built from: the cache key of the crate, the build script
        # and the pin, and the module's own hash. A source changed since, or another file stored, fails here.
        spec = importlib.util.spec_from_file_location('nl_cache_key', REPO / 'tools/ci/cache_key.py')
        cache_key = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cache_key)
        packaged = json.loads((REPO / 'tools/ci/pins.json').read_text(encoding='utf-8'))['delirium']['packaged']
        self.assertEqual(cache_key.delirium(), packaged['built_from'],
                         'delirium/native, tools/ci/build_delirium.ps1 or the pin changed since the module in '
                         'packages/delirium-physics was built: build and store it again (packages/delirium-physics/README.md)')
        index = json.loads((REPO / 'packages/delirium-physics/files.json').read_text(encoding='utf-8'))['files']
        self.assertEqual(index['bin/gmsv_nldelirium_win64.dll']['sha256'], packaged['sha256'],
                         'packages/delirium-physics holds another module than the one pins.json records')
        # The record itself is no input of the key.
        self.assertRegex(packaged['built_from'], '^[0-9a-f]{64}$')

    def test_the_workflow_builds_the_module_from_its_pin(self):
        workflow = (REPO / '.github/workflows/package.yml').read_text(encoding='utf-8')
        self.assertIn('needs: [runtime, modules, hotloader, delirium]', workflow)
        self.assertIn('./tools/ci/build_delirium.ps1', workflow)
        self.assertEqual(workflow.count('out/ci/built/provenance-delirium.json'), 3)
        script = (REPO / 'tools/ci/build_delirium.ps1').read_text(encoding='utf-8')
        # The lock file is used as it is, the C runtime is linked in, and no folder of the machine stays in the module.
        for words in ("'--locked'", '+crt-static', '--remap-path-prefix', 'gmod13_open', "pins.unwind.from"):
            self.assertIn(words, script)
        lock = (REPO / 'delirium/native/Cargo.lock').read_text(encoding='utf-8')
        self.assertIn('name = "delirium-sdk"', lock)
        self.assertNotRegex(lock, r'source = "git\+')
        cargo = (REPO / 'delirium/native/Cargo.toml').read_text(encoding='utf-8')
        self.assertIn('path = "../upstream/crates/delirium-sdk"', cargo)
        self.assertFalse((REPO / 'delirium/upstream').exists(), 'the engine\'s source is fetched at build time, not kept here')

    def test_the_get_up_motions_are_the_engines_own_cut_out_at_build_time(self):
        # The engine's playroom has stand-in get-up motions (its game's own are not in the repository). The build cuts
        # them out of the pinned file into a file of their own, which the crate includes: none of it is kept here.
        pins = json.loads((REPO / 'tools/ci/pins.json').read_text(encoding='utf-8'))['delirium']
        cut = pins['getup']
        self.assertEqual(cut['file'], 'crates/delirium-room/src/getup.rs')
        self.assertEqual(cut['out'], 'getup_own.rs')
        self.assertEqual(cut['methods'], ['pose', 'place', 'start', 'end'])
        for name in ('getup.rs', 'getup-front-kimodo.txt', 'getup-back-kimodo.txt'):
            self.assertIn('crates/delirium-room/src/' + name, pins['paths'])
        script = (REPO / 'tools/ci/build_delirium.ps1').read_text(encoding='utf-8')
        for words in ('$g = $pins.getup', 'Join-Path $upstream $g.out', 'fn own_keys()', 'as they are'):
            self.assertIn(words, script)
        source = (REPO / 'delirium/native/src/getup.rs').read_text(encoding='utf-8')
        self.assertIn('include!(concat!(env!("CARGO_MANIFEST_DIR"), "/../upstream/getup_own.rs"));', source)
        cargo = (REPO / 'delirium/native/Cargo.toml').read_text(encoding='utf-8')
        for words in ('path = "../upstream/crates/delirium"', 'bevy_math = { version = "=0.20.0"', 'bevy_transform = { version = "=0.20.0"'):
            self.assertIn(words, cargo)
        self.assertFalse(list((REPO / 'delirium').rglob('getup_own.rs')), 'the cut is made at build time, not kept here')
        self.assertFalse(list((REPO / 'delirium').rglob('*kimodo*')))
        # The module's own tests get a body up from its front and from its back.
        tests = (REPO / 'delirium/native/tests/body.rs').read_text(encoding='utf-8')
        for words in ('fn it_gets_up(engine: &mut Engine)', 'fn colliders_follow_and_feel(engine: &mut Engine)', 'it_gets_up(&mut engine);',
                      'colliders_follow_and_feel(&mut engine);'):
            self.assertIn(words, tests)

    def test_the_bundled_addons_that_meet_a_driven_body(self):
        # The Advanced MMD Animation Player has a waiting NPC put back before it dances, and the Hotloader does not take
        # a dancer; an entity that gets its drawn model back is no longer one that gave it away.
        player = (REPO / 'packages/character-motion-importer/mmd_vmd_npc/lua/mmd_vmd_npc/sv_commands.lua').read_text(encoding='utf-8')
        call = 'if mmdhl and mmdhl.active and mmdhl.active.HandBack then mmdhl.active.HandBack(playbackEnt, "dance") end'
        self.assertIn(call, player)
        # In the function that starts a dance on an entity, before the entity is put into its reference pose.
        start = player.index('local function start_playback_on_entity(')
        self.assertLess(start, player.index(call))
        self.assertLess(player.index(call), player.index('force_reference_pose(playbackEnt)', start))
        active = (LUA / 'sv_active.lua').read_text(encoding='utf-8')
        for words in ("function M.HandBack(npc,why)", "MMDVMDNPC.Playbacks[npc]", "npc:GetNW2Bool('MMDVMDNPCDancing',false)",
                      "rag:SetNW2Entity('MMDHLFormerActor',NULL)",
                      # A dancer has the Animation Player's own colliders: HandBack takes the Hotloader's shapes off it.
                      "if c and c.set then dropShapes(c) end"):
            self.assertIn(words, active)
        instances = (LUA / 'instances.lua').read_text(encoding='utf-8')
        self.assertIn('corpse.MMDHLTransferredGeneration=nil', instances)
        # The Dynamic Ragdoll Collision Joint leaves a driven body alone, lets go of one it had, and may have one that
        # lies as the game's own ragdoll.
        anatomy = (LUA / 'anatomy.lua').read_text(encoding='utf-8')
        self.assertIn('MMDHLActive', anatomy)
        self.assertIn('function A.Untrack(ent)', anatomy)
        self.assertRegex(anatomy, r'function A\.Track\(')
        self.assertIn('if A and A.active and A.Track then A.Track(st.ent) end', active)
        # The shapes are left out of the Hotloader's scene capture and of every trace.
        body = (LUA / 'active_body.lua').read_text(encoding='utf-8')
        for words in ('MMDHLSceneExcluded=true', 'function ENT:TestCollision() end', 'function ENT:UpdateTransmitState() return TRANSMIT_NEVER end',
                      'DoNotDuplicate=true', 'PhysgunDisabled=true'):
            self.assertIn(words, body)

    def test_the_addon_loads_the_new_files_in_order(self):
        autorun = (ADDON / 'lua/autorun/mmdhl.lua').read_text(encoding='utf-8')
        for name in ('active_model', 'active', 'active_ui', 'active_hands', 'active_glide'):
            self.assertIn(f"AddCSLuaFile('mmdhl/{name}.lua')", autorun)
        # The body shapes, the world and the weapons are the server's alone: never sent to a client, read by active.lua
        # past its client part. The fingers are each client's: read in its client part, never by the server.
        for name in ('active_body', 'active_world', 'active_weapon', 'active_moves', 'active_muscles', 'active_acts', 'active_ways', 'active_will', 'active_burden', 'active_ground', 'active_drown'):
            self.assertNotIn(name, autorun)
        active = (LUA / 'sv_active.lua').read_text(encoding='utf-8')
        shared = (LUA / 'active.lua').read_text(encoding='utf-8')
        self.assertNotIn("AddCSLuaFile('mmdhl/sv_active.lua')", shared + autorun)
        self.assertIn("include('mmdhl/sv_active.lua')", shared)
        self.assertNotIn('N.Switches(', shared)
        self.assertIn('if not (M and SERVER) then return end', active)
        active = shared + active
        self.assertIn("AddCSLuaFile('mmdhl/active_face.lua')", active)
        server = active.index('-- The server ---')
        self.assertLess(active.index("include('mmdhl/active_hands.lua')"), server)
        self.assertLess(server, active.index("include('mmdhl/active_world.lua')"))
        self.assertLess(active.index("include('mmdhl/active_world.lua')"), active.index("include('mmdhl/active_weapon.lua')"))
        # A character's own muscles: the arithmetic first, then what moves it, then what it does over the engine's word.
        order = [active.index(f"include('mmdhl/{name}.lua')") for name in ('active_drive', 'active_moves', 'active_muscles', 'active_acts')]
        self.assertEqual(order, sorted(order))
        for name, guard in (('active_world', 'if not (M and SERVER) then return end'), ('active_weapon', 'if not (M and SERVER) then return end'),
                            ('active_muscles', 'if not (M and SERVER) then return end'), ('active_acts', 'if not (M and SERVER) then return end'),
                            ('active_ways', 'if not (M and SERVER) then return end'), ('active_will', 'if not (M and SERVER) then return end'),
                            ('active_burden', 'if not (M and SERVER) then return end'), ('active_ground', 'if not (M and SERVER) then return end'), ('active_drown', 'if not (M and SERVER) then return end'), ('active_hands', 'if not (M and CLIENT) then return end')):
            self.assertIn('local M=mmdhl.active ' + guard, (LUA / f'{name}.lua').read_text(encoding='utf-8'), name)
        # While the switch is off no finger is moved: the frame hook is the switch's.
        hands = (LUA / 'active_hands.lua').read_text(encoding='utf-8')
        self.assertEqual(hands.count("hook.Add('Think','MMDHL.ActiveHands',think)"), 1)
        self.assertLess(hands.index('function H.SetActive(on)'), hands.index("hook.Add('Think','MMDHL.ActiveHands',think)"))
        self.assertLess(active.index('if CLIENT then'), active.index("include('mmdhl/active_body.lua')"))
        self.assertLess(active.index(' return\nend\n\n-- The server'.replace('\n', '\r\n') if '\r\n' in active else ' return\nend\n\n-- The server'),
                        active.index("include('mmdhl/active_body.lua')"))
        body = (LUA / 'active_body.lua').read_text(encoding='utf-8')
        self.assertIn('local M=mmdhl.active if not (M and SERVER) then return end', body)
        # While the switch is off the game does not even know the shapes' class.
        self.assertEqual(body.count('scripted_ents.Register('), 1)
        self.assertLess(body.index('function B.Register()'), body.index('scripted_ents.Register('))
        self.assertEqual(active.count('B.Register()'), 1)
        # (Registered when it wakes: with the first character, not when the switch is on. ADR 0578.)
        self.assertLess(active.index('function K.wake()'), active.index('B.Register()'))
        self.assertLess(active.index('B.Register()'), active.index('function M.SetActive(on)', active.index('-- The switch')))
        self.assertLess(autorun.index("include('mmdhl/anatomy.lua')"), autorun.index("include('mmdhl/active.lua')"))
        self.assertIn("if CLIENT then include('mmdhl/active_ui.lua') end", autorun)
        ui = (LUA / 'ui.lua').read_text(encoding='utf-8')
        self.assertIn("subs[#subs+1]={'active',L'physics.subtab.active'}", ui)
        self.assertIn('mmdhl.BuildActiveSettingsForm(active)', ui)
        # Every setting the page shows is one active.lua makes, and every one it makes is shown.
        made = set(re.findall(r"\{'(mmdhl_active_ragdoll_\w+)'", active)) | {'mmdhl_active_ragdoll'}
        shown = set(re.findall(r"'(mmdhl_active_ragdoll\w*)'", (LUA / 'active_ui.lua').read_text(encoding='utf-8')))
        self.assertLessEqual(shown, made, sorted(shown - made))
        # (But for the one that is for trials: the engine's extra reactions.)
        self.assertEqual(made - shown, {'mmdhl_active_ragdoll_reactions'}, sorted(made - shown))
        self.assertEqual(len(made), 66)
        self.assertIn("CreateConVar('mmdhl_active_ragdoll','1'", active)
        # The companion's render guard knows every Lua file of the package (ADR 0086).
        guard = (REPO / 'companion/nativeloader/lua/autorun/_nativeloader_guard.lua').read_text(encoding='utf-8')
        for name in ('active', 'sv_active', 'active_body', 'active_drive', 'active_eeer', 'active_face', 'active_hands', 'active_model', 'active_ui', 'active_weapon', 'active_world',
                     'active_moves', 'active_muscles', 'active_acts'):
            self.assertIn(f'\nlua/mmdhl/{name}.lua\n', guard)


if __name__ == '__main__':
    unittest.main()
