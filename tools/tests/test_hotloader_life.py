"""Life and feelings of Model Hotloader characters (ADR 0531, ADR 0532): hotloader_life_harness.lua's scenarios under LuaJIT,
that the add-on loads the files in the right realms, the settings page and its phrases, what is archived (nothing), what a
client may ask for, and that the lists on the wire agree with the natives' names."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
PART = REPO / 'packages' / 'model-hotloader'
LUA = PART / 'mmd_hotloader' / 'lua'
FILES = LUA / 'mmdhl'
CATALOGS = PART / 'mmd_hotloader' / 'resource' / 'localization'
HARNESS = REPO / 'tools' / 'tests' / 'hotloader_life_harness.lua'
STUB = REPO / 'tools' / 'tests' / 'hotloader_life_stub.lua'
LANGUAGES = ('en', 'fr', 'ja', 'ko', 'ru', 'zh-cn', 'zh-tw')
SHARED = ('life.lua', 'life_model.lua', 'life_body.lua', 'life_last.lua', 'life_drown.lua', 'life_landing.lua')
CLIENT = ('life_client.lua', 'life_voice.lua', 'life_ui.lua')
SERVER = ('life_burden.lua', 'life_pairs.lua', 'life_rest.lua', 'life_strain.lua', 'life_water.lua',
          'life_server.lua', 'life_eeer.lua')
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


def read(path: Path) -> str:
    return path.read_bytes().decode('utf-8')


class HotloaderLifeTests(unittest.TestCase):
    def run_harness(self, scenario):
        if not LUAJIT:
            self.skipTest('LuaJIT is not installed')
        done = subprocess.run([LUAJIT, str(HARNESS), scenario, str(FILES).replace('\\', '/'), str(STUB).replace('\\', '/')],
                              capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=120)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn(f'PASS {scenario}', done.stdout)

    def test_a_mind_feels_forgets_and_never_repeats_itself(self):
        self.run_harness('mind')

    def test_she_gets_used_to_hands_that_pose_her(self):
        self.run_harness('hands')

    def test_what_goes_over_the_net_fits_and_comes_back(self):
        self.run_harness('wire')

    def test_downed_moods_and_breath_reach_the_client_and_give_way_smoothly(self):
        self.run_harness('hurt_face')

    def test_muscles_pull_joints_and_push_nobody_about(self):
        self.run_harness('body')

    def test_use_can_help_a_temporary_faint_but_never_revives_a_dead_character(self):
        self.run_harness('check_on')

    def test_active_and_frozen_posture_reaches_the_server_without_damage(self):
        self.run_harness('posture_server')

    def test_a_physical_pose_reserves_every_channel_except_the_free_face(self):
        self.run_harness('posture_client')

    def test_the_server_finds_the_facts_and_says_little(self):
        self.run_harness('server')

    def test_two_who_stand_together_glance_at_each_other(self):
        self.run_harness('pair')

    def test_a_mind_moves_with_its_character_through_bodies_and_death(self):
        self.run_harness('cast')

    def test_a_crash_beside_her_a_face_for_the_water_and_a_wound_she_remembers(self):
        self.run_harness('crash')
        self.run_harness('toils')
        self.run_harness('glance')

    def test_faints_release_the_current_pose_and_pulses_settle(self):
        self.run_harness('faint')

    def test_automatic_pulses_decay_and_skip_held_or_frozen_bodies(self):
        self.run_harness('cadence')

    def test_four_stages_and_what_strikes_those_who_do_not_feel_it(self):
        self.run_harness('stages')
        self.run_harness('strikes')
        self.run_harness('third')

    def test_what_the_second_review_found(self):
        self.run_harness('second')
        self.run_harness('many')

    def test_whoever_burns_does_not_cry_without_end(self):
        self.run_harness('burns')

    def test_the_last_moments_go_by_stages_and_no_two_alike(self):
        self.run_harness('last')

    def test_a_ragdoll_can_be_killed_touched_and_brought_back(self):
        self.run_harness('killed')

    def test_she_holds_her_breath_fights_and_can_be_brought_back(self):
        self.run_harness('drown')
        self.run_harness('shore')

    def test_the_mouth_counts_and_a_hand_on_her_chest_helps(self):
        self.run_harness('water')

    def test_who_stands_on_her_is_known_to_all_who_ask(self):
        self.run_harness('burden')

    def test_a_breath_is_heard_close_by_and_for_a_moment_after_an_effort(self):
        self.run_harness('breath')
        self.run_harness('hurt_breath')
        self.run_harness('cut_voice')

    def test_the_client_tells_the_natives_only_what_changed(self):
        self.run_harness('client')

    def test_older_natives_still_get_the_feelings_they_know(self):
        self.run_harness('older')

    def test_the_page_and_the_menu_do_what_they_say(self):
        self.run_harness('page')

    def test_the_workshops_eeer_leaves_our_characters_alone(self):
        self.run_harness('eeer')

    def test_local_diagnostics_do_no_work_when_idle(self):
        self.run_harness('trace_server')
        self.run_harness('trace_client')

    def test_capture_and_resume_refresh_the_host_immediately(self):
        self.run_harness('snapshot_refresh')

    def test_live_group_switch_reconciles_hooks(self):
        self.run_harness('live_switch')

    def test_reappearing_actor_republishes_current_identity(self):
        self.run_harness('resume_hidden')

    def test_client_only_corpse_remembers_deadlines_during_opt_out(self):
        self.run_harness('local_deadline')

    def test_temporary_presentation_release_keeps_the_solo_clock(self):
        self.run_harness('clock_matrix')

    def test_player_cues_reach_other_listeners_and_respect_their_mix(self):
        self.run_harness('player_cues')
        self.run_harness('player_mix')

    def test_legacy_eeer_cannot_accumulate_guards(self):
        self.run_harness('legacy_switch')

    def test_nothing_runs_while_it_is_off(self):
        self.run_harness('off')

    def test_late_contacts_retain_a_continuous_air_reserve(self):
        self.run_harness('reserve')

    def test_enemy_expression_strength_reaches_the_listener(self):
        self.run_harness('composure')

    def test_strength_comes_back_with_health(self):
        self.run_harness('strength')

    def test_the_add_on_loads_it_in_the_right_realms(self):
        autorun = read(LUA / 'autorun' / 'mmdhl.lua')
        for name in SHARED + CLIENT:
            self.assertEqual(autorun.count(f"AddCSLuaFile('mmdhl/{name}')"), 1, name)
        for name in SERVER:
            self.assertNotIn(name, autorun)
        self.assertEqual(autorun.count("include('mmdhl/life.lua')"), 1)
        # After the joints and the active ragdoll, whose tables it asks.
        self.assertGreater(autorun.index("include('mmdhl/life.lua')"), autorun.index("include('mmdhl/active.lua')"))
        life = read(FILES / 'life.lua')
        server, client = life.split('if SERVER then\n util.AddNetworkString', 1)[1].split('\nelse\n', 1)
        for name in SERVER:
            self.assertIn(f"include('mmdhl/{name}')", server)
            self.assertNotIn(name, client)
        guard = read(REPO / 'companion' / 'nativeloader' / 'lua' / 'autorun' / '_nativeloader_guard.lua')
        for name in SHARED + CLIENT + SERVER:
            self.assertIn(f'lua/mmdhl/{name}', guard)

    def test_no_setting_is_archived_and_each_has_a_row(self):
        life, page = read(FILES / 'life.lua'), read(FILES / 'life_ui.lua')
        names = re.findall(r"^ \{'(mmdhl_life\w*)','(-?\d+)',", life, re.M)
        self.assertGreater(len(names), 18)
        self.assertNotIn('FCVAR_ARCHIVE', life)
        self.assertIn('CreateClientConVar(d[1],d[2],false,false,', life)
        for name, default in names:
            self.assertIn(name, page, 'a setting nobody can find')
        self.assertIn(('mmdhl_life', '1'), names)
        # This local build ships nonverbal reactions only. Stock NPC lines
        # have a separate setting and must remain available to every listener.
        self.assertNotIn('mmdhl_life_dialogue', dict(names))
        self.assertNotIn('mmdhl_life_pain_words', dict(names))
        self.assertIn(('mmdhl_life_stock_speech', '0'), names)
        self.assertIn(('mmdhl_life_composure', '50'), names)

    def test_the_page_and_the_menu_are_reached(self):
        ui = read(FILES / 'ui.lua')
        self.assertIn("if mmdhl.BuildLifeSettings then subs[#subs+1]={'life',L'physics.subtab.life'} end", ui)
        self.assertIn('mmdhl.BuildLifeSettingsForm(life)', ui)
        self.assertIn("page.Life:SetVisible(id=='life')", ui)
        self.assertIn("'life.menu'", read(FILES / 'i18n.lua'))

    def test_every_phrase_is_in_the_catalogs(self):
        text = read(FILES / 'life_ui.lua')
        keys = {k for k in re.findall(r"L\(?'([a-z0-9_.]+)'", text) if not k.endswith('.')}
        keys |= {'life.temper.' + t for t in re.findall(r"\{id='(\w+)',timid", read(FILES / 'life_model.lua'))}
        keys |= {'physics.subtab.life', 'life.menu'}
        self.assertGreater(len(keys), 70)
        for language in LANGUAGES:
            catalog = read(CATALOGS / language / 'mmdhl.properties')
            for key in keys:
                self.assertRegex(catalog, rf'(?m)^mmdhl\.{re.escape(key)}=\S', f'{language}: {key}')

    def test_a_client_can_only_ask_and_is_checked(self):
        server = read(FILES / 'life_server.lua')
        ask = server[server.index('net.Receive(Life.NET_ASK'):]
        for needed in ('a.n<1', '#value>32', 'Life.MayAsk(ply,ent)', 'Life.ASKS[net.ReadUInt(4)]'):
            self.assertIn(needed, ask)
        self.assertEqual(server.count('net.Receive('), 1, 'one way in')
        client = read(FILES / 'life_client.lua')
        dispatch = client[client.index('local function receive(tagged)'):client.index('local function all()')]
        self.assertIn('min(net.ReadUInt(5),Life.MOST_EVENTS)', dispatch)
        self.assertIn('net.Receive(Life.NET,function() receive(false)', dispatch)
        self.assertIn('net.Receive(Life.NET_EPISODE,function() receive(true)', dispatch)
        self.assertIn('if bits==8 then', ask)
        self.assertIn('net.ReadUInt(4)==0 and net.ReadUInt(4)==1', ask)

    def test_the_words_are_the_natives_own(self):
        native = PART / 'source' / 'mmdhl' / 'native' / 'life.cpp'
        if not native.is_file():
            self.skipTest('the natives\' layer is not in this tree yet')
        text = read(native) + read(native.with_suffix('.hpp'))
        life, model = read(FILES / 'life.lua'), read(FILES / 'life_model.lua')
        def words(name, source):
            body = re.search(rf'{name}=\{{(.*?)\}}', source, re.S).group(1)
            return re.findall(r"'(\w+)'", body)
        # ('reach' and 'hold' are a call of their own, LifeReach; 'bubbles', 'spit' and 'hint' are the client's Lua.)
        events = [w for w in words('Life.EVENTS', life) if w not in ('reach', 'hold', 'bubbles', 'spit', 'hint')]
        for word in events + words('Life.HANDS', life) + words('K.MOODS', model) + words('K.KINDS', model):
            self.assertRegex(text, rf'"{word}"', f'the natives know no {word}')


if __name__ == '__main__':
    unittest.main()
