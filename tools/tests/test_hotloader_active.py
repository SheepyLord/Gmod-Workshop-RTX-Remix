"""ADR 0303: active ragdolls for Model Hotloader characters (experimental, off by default). Runs
hotloader_active_harness.lua under LuaJIT, and checks the pieces round it. See test_hotloader_active.py.md."""
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
ADDON = REPO / 'packages/model-hotloader/mmd_hotloader'
LUA = ADDON / 'lua/mmdhl'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class ActiveTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('hotloader_active_harness.lua')), scenario,
                                 str(LUA)], cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)
        return result.stdout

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

    def test_when_a_body_is_handed_back_helped_up_or_let_go(self):
        self.run_lua('decide')

    def test_off_nothing_runs_and_the_module_is_not_loaded(self):
        self.run_lua('off_is_inert')

    def test_the_switch_with_and_without_the_module(self):
        self.run_lua('switch')

    def test_a_ragdoll_brought_to_life_hit_killed_and_put_down(self):
        self.run_lua('ragdoll')

    def test_a_living_npc_taken_handed_back_and_killed(self):
        self.run_lua('npc')

    def test_a_refusal_and_a_fault_leave_the_game_as_it_was(self):
        self.run_lua('faults')


class ActivePiecesTests(unittest.TestCase):
    """What the Lua, the module and the package must agree on."""

    def test_the_state_slots_are_the_modules(self):
        # active_model.lua's M.S names the slots lib.rs's State writes, in its order.
        lib = (REPO / 'delirium/native/src/lib.rs').read_text(encoding='utf-8')
        doc = lib[lib.index('/// State(id, out, get_up_after)'):lib.index('fn f_state')]
        model = (LUA / 'active_model.lua').read_text(encoding='utf-8')
        slots = dict((name, int(number)) for name, number in re.findall(r'(\w+)=(\d+)', model[model.index('M.S={'):model.index('local S=M.S')]))
        self.assertEqual(len(slots), 34)
        self.assertEqual(sorted(slots.values()), list(range(1, 35)))
        for name, words in {'balancing': '1 balancing', 'fallen': '2 fallen', 'settled': '3 settled', 'dead': '8 dead',
                            'lying': '10 seconds lying still', 'comX': '15-17 centre of mass', 'velX': '18-20 its velocity',
                            'resting': '29 a dead body at rest', 'broken': '32 stopped by a fault', 'steps': '33 steps run',
                            'getUp': '34 due to get up'}.items():
            self.assertIn(words, doc, name)
            self.assertEqual(slots[name], int(re.match(r'\d+', words).group()), name)
        bridge = (REPO / 'delirium/native/src/bridge.rs').read_text(encoding='utf-8')
        self.assertIn('pub const STATE: usize = 34;', bridge)

    def test_every_function_the_lua_calls_is_one_the_module_has(self):
        lib = (REPO / 'delirium/native/src/lib.rs').read_text(encoding='utf-8')
        exported = set(re.findall(r'c"(\w+)" => l_\w+ => f_\w+', lib))
        self.assertEqual(len(exported), 44)
        active = (LUA / 'active.lua').read_text(encoding='utf-8')
        called = set(re.findall(r'\bN\.(\w+)\(', active))
        self.assertTrue(called)
        self.assertLessEqual(called, exported, sorted(called - exported))
        # The harness's stand-in for the module answers every one of them too.
        harness = Path(__file__).with_name('hotloader_active_harness.lua').read_text(encoding='utf-8')
        simple = set(re.search(r"local simple=\{([^}]*)\}", harness).group(1).replace("'", '').split(','))
        stubbed = simple | set(re.findall(r'\bN\.(\w+)=function', harness))
        self.assertLessEqual(called, stubbed, sorted(called - stubbed))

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
                      'https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix', 'tools/ci/build_delirium.ps1', 'no\nwarranty'):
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
        active = (LUA / 'active.lua').read_text(encoding='utf-8')
        for words in ("function M.HandBack(npc,why)", "MMDVMDNPC.Playbacks[npc]", "npc:GetNW2Bool('MMDVMDNPCDancing',false)", 'e.MMDVMDNPCCollider',
                      "rag:SetNW2Entity('MMDHLFormerActor',NULL)"):
            self.assertIn(words, active)
        instances = (LUA / 'instances.lua').read_text(encoding='utf-8')
        self.assertIn('corpse.MMDHLTransferredGeneration=nil', instances)
        # The Dynamic Ragdoll Collision Joint leaves a driven body alone and lets go of one it had.
        anatomy = (LUA / 'anatomy.lua').read_text(encoding='utf-8')
        self.assertIn('MMDHLActive', anatomy)
        self.assertIn('function A.Untrack(ent)', anatomy)

    def test_the_addon_loads_the_new_files_in_order(self):
        autorun = (ADDON / 'lua/autorun/mmdhl.lua').read_text(encoding='utf-8')
        for name in ('active_model', 'active', 'active_ui'):
            self.assertIn(f"AddCSLuaFile('mmdhl/{name}.lua')", autorun)
        self.assertLess(autorun.index("include('mmdhl/anatomy.lua')"), autorun.index("include('mmdhl/active.lua')"))
        self.assertIn("if CLIENT then include('mmdhl/active_ui.lua') end", autorun)
        ui = (LUA / 'ui.lua').read_text(encoding='utf-8')
        self.assertIn("subs[#subs+1]={'active',L'physics.subtab.active'}", ui)
        self.assertIn('mmdhl.BuildActiveSettingsForm(active)', ui)
        # Every setting the page shows is one active.lua makes.
        active = (LUA / 'active.lua').read_text(encoding='utf-8')
        made = set(re.findall(r"\{'(mmdhl_active_ragdoll_\w+)'", active)) | {'mmdhl_active_ragdoll'}
        shown = set(re.findall(r"'(mmdhl_active_ragdoll\w*)'", (LUA / 'active_ui.lua').read_text(encoding='utf-8')))
        self.assertLessEqual(shown, made, sorted(shown - made))
        self.assertIn("CreateConVar('mmdhl_active_ragdoll','0'", active)


if __name__ == '__main__':
    unittest.main()
