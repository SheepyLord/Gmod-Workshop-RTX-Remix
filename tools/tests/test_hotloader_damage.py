"""Bullet holes in Model Hotloader characters (GitHub issue 41; ADRs 0444, 0448, 0450, 0451, 0452, 0464 and 0530): the
natives' bindings, the renderer's split draw, the hits in the game (hotloader_damage_harness.lua under LuaJIT), the settings
and their phrases, the standalone add-on leaving carriers alone, that nothing of it runs while its switch is off, and that
it is on by default and nobody is told otherwise."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
PART = REPO / 'packages' / 'model-hotloader'
SOURCE = PART / 'source' / 'mmdhl'
NATIVE = SOURCE / 'native'
LUA = PART / 'mmd_hotloader' / 'lua'
CATALOGS = PART / 'mmd_hotloader' / 'resource' / 'localization'
BBS = REPO / 'packages' / 'procedural-bodygroup-destruction' / '!gmod_bullet_break_simulator' / 'lua' / 'bullet_break_simulator'
BINDINGS = ('DamageAvailable', 'DamageHit', 'DamageProbe', 'DamageClear', 'DamageRebuild', 'DamageCollect', 'DamagePrepare',
            'DamageBeneath', 'DamageParts', 'DamageInfo', 'DamageStats')
LANGUAGES = ('en', 'fr', 'ja', 'ko', 'ru', 'zh-cn', 'zh-tw')
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


def read(path: Path) -> str:
    return path.read_bytes().decode('utf-8')


class HotloaderDamageTests(unittest.TestCase):
    def test_bindings_are_registered_on_the_client_only(self):
        module = read(NATIVE / 'module.cpp')
        for name in BINDINGS:
            self.assertIn(f'FUNCTION({name})', module)
            self.assertEqual(module.count(f'REGISTER({name});'), 1, name)
        at = module.index('REGISTER(DamageAvailable);')
        opened = module.rindex('#ifndef MMDHL_SERVER', 0, at)
        self.assertNotIn('#endif', module[opened:at])

    def test_the_mask_is_set_only_around_a_damaged_parts_damaged_triangles(self):
        renderer = read(NATIVE / 'renderer.cpp')
        # A part with holes draws twice: its other triangles as they are, then its damaged ones with the mask.
        split = renderer[renderer.index('if(damagedPart&&damagePass<0){'):]
        split = split[:split.index('if(!damagedPart)damagePass=-1;')]
        self.assertIn('executeItem(job,draw,parts,0);executeItem(job,draw,parts,1);', split)
        # The live buffers' draws and the stream path's: a pass has the mask of its own kind and it is cleared after: the
        # hole's for pass 1 only, the one that darkens for a layer beneath that is not the character's skin.
        self.assertIn('const uint64_t passMask=damagePass==1?damagedPart->mask:beneath&&!skinned?job.damage->dark:0;', renderer)
        self.assertEqual(renderer.count('DamageMaskScope mask(passMask);'), 3)
        # The streamed draws of ADR 0536 are the third: a torn part's own passes, behind its intact triangles.
        self.assertIn('const uint64_t passMask=group.pass==1?job.damage->find(key.part)->mask:beneath&&!skinned?job.damage->dark:0;', renderer)
        self.assertIn('if(mask.set||wet.set)context->Flush();', renderer)
        self.assertIn('{Measure time{drawMs};DamageMaskScope mask(passMask);', renderer)
        self.assertIn('~DamageMaskScope(){if(set)set(0);}', renderer)
        # The cached meshes of a frozen character hold whole parts: a damage pass never uses them.
        self.assertIn('if(job.frozen&&!job.renderView&&!dynamicCut&&damagePass<0){', renderer)
        # The index lists of a pass are per instance and damage revision.
        self.assertIn('ti->second.damage!=damageRevision', renderer)
        self.assertIn('item.damage!=ti->second.damage', renderer)

    def test_a_layer_is_drawn_beneath_holes_that_open_onto_nothing(self):
        """ADR 0464: the triangles of a hole with nothing beneath them once more, a little further in: in the character's
        skin where the clothing is the body, dark in anything else that is closed."""
        renderer = read(NATIVE / 'renderer.cpp')
        split = renderer[renderer.index('if(damagedPart&&damagePass<0){'):]
        split = split[:split.index('if(!damagedPart)damagePass=-1;')]
        # Never in a shadow or an edge pass, nor under cloth one sees through as it is, nor twice for a part's soft copy.
        condition = split[split.index('if(damagedPart->beneath'):split.index('executeItem(job,draw,parts,2)')]
        for needed in ('job.lining!=damage::Lining::None', '!job.edges', '!job.shadow', 'draw.subset!=TriangleSubset::Soft',
                       '!draw.material->GetMaterialVarFlag(MATERIAL_VAR_TRANSLUCENT)'):
            self.assertIn(needed, condition)
        self.assertIn('executeItem(job,draw,parts,2);executeItem(job,draw,parts,3);', split)
        # Moved in, never out, with the skin's own texture coordinates, and never streamed as the plain vertices are.
        self.assertIn('float offset=beneath?-layerDepth:', renderer)
        # RTX Remix keeps the texture coordinates of geometry whose positions it knows: the skin's look and the dark one
        # must not lie in one place, or the one it saw first stays on a character that stands still.
        depth = re.search(r'layerDepth=beneath\?job\.damage->inset\*\(skinned\?([\d.]+)f?:([\d.]+)f?\)', renderer)
        self.assertIsNotNone(depth)
        self.assertNotEqual(float(depth[1].rstrip('.')), float(depth[2].rstrip('.')))
        # A part with a colour of its own: all three of the skin's, none of the clothing's.
        self.assertIn('tone.diffuse.x()*originalColor[0]*tint.r,tone.diffuse.y()*originalColor[1]*tint.g,tone.diffuse.z()*originalColor[2]*tint.b', renderer)
        self.assertIn('if(skinned){const auto uv=job.skin->at(model.vertices[index].position);builder.TexCoord2f(0,uv[0],uv[1]);}', renderer)
        describe = renderer[renderer.index('auto describe=[&](CMeshBuilder& builder){'):]
        self.assertLess(describe.index('if(beneath)return 0;'), describe.index('return 1;'))
        # The passes keep buffers of their own, and so do the two looks of a layer: on a character that stands still a buffer
        # is not written again when the player chooses the other look, and it held the clothing's texture coordinates.
        passes = re.search(r'constexpr unsigned Passes\[\]=\{([^}]*)\};cachePart\|=Passes\[skinned\?4:damagePass\];', renderer).group(1).split(',')
        self.assertEqual(len({int(p.rstrip('u'), 16) for p in passes}), 5)
        # The skin is looked for on a worker thread and never waited for by a frame; the module waits for it when it closes.
        prepare = renderer[renderer.index('static bool prepareDraw('):renderer.index('static bool generatedMaterial(')]
        self.assertIn('damage::skinOf(instance.model)', prepare)
        skin = read(NATIVE / 'damage_skin.cpp')
        self.assertIn('found.skin.wait_for(std::chrono::seconds(0)) == std::future_status::ready', skin)
        module = read(NATIVE / 'module.cpp')
        closing = module[module.index('GMOD_MODULE_CLOSE(){'):]
        self.assertIn('damage::settle();', closing[:closing.index('if(context){')])

    def test_the_header_the_test_target_and_retired_masks(self):
        damage = read(NATIVE / 'damage.hpp')
        self.assertIn('#include "rtx_damage_mask_api.h"', damage)
        self.assertIn('constexpr double RetireSeconds = .5;', damage)
        cmake = read(SOURCE / 'CMakeLists.txt')
        self.assertIn('native/damage.cpp native/damage_body.cpp native/damage_skin.cpp)', cmake)
        self.assertIn('add_executable(mmdhl_damage_tests tests/damage_tests.cpp)', cmake)
        self.assertIn('add_test(NAME damage COMMAND mmdhl_damage_tests ${CMAKE_SOURCE_DIR}/tests/fixtures/native-chain.pmx)', cmake)
        code = read(NATIVE / 'damage.cpp')
        # A rebuild swaps the new masks in first and only retires the old ones.
        self.assertLess(code.index('    publish();\n    // The old masks may still be named'), code.index('retired.push_back({p.mask, now});'))

    def test_the_add_on_loads_it_in_both_realms(self):
        autorun = read(LUA / 'autorun' / 'mmdhl.lua')
        self.assertIn("AddCSLuaFile('mmdhl/damage.lua')", autorun)
        self.assertIn("AddCSLuaFile('mmdhl/damage_ui.lua')", autorun)
        self.assertIn("\ninclude('mmdhl/damage.lua')", autorun.replace('\r\n', '\n'))
        self.assertIn("if CLIENT then include('mmdhl/damage_ui.lua') end", autorun)
        ui = read(LUA / 'mmdhl' / 'ui.lua')
        self.assertIn("if mmdhl.BuildDamageSettings then subs[#subs+1]={'damage',L'physics.subtab.damage'} end", ui)
        self.assertIn('mmdhl.BuildDamageSettingsForm(damage)', ui)
        guard = read(REPO / 'companion' / 'nativeloader' / 'lua' / 'autorun' / '_nativeloader_guard.lua')
        self.assertIn('lua/mmdhl/damage.lua\nlua/mmdhl/damage_ui.lua\n', guard)

    def test_the_switch_is_on_and_the_test_commands_wait_for_theirs(self):
        """The user's request of 2026-12-24 (ADR 0530)."""
        lua = read(LUA / 'mmdhl' / 'damage.lua')
        self.assertIn("{'mmdhl_damage','1',0,1,", lua)
        self.assertIn("CreateClientConVar('mmdhl_damage_test','0',false,false,", lua)
        for command in ('mmdhl_damage_shoot', 'mmdhl_damage_stats'):
            self.assertRegex(lua, r"concommand\.Add\('" + command + r"',function\([^)]*\)\n  if not allowed\('" + command + r"'\)")

    def run_lua(self, scenario):
        if not LUAJIT:
            self.skipTest('LuaJIT is not installed')
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('hotloader_damage_harness.lua')), scenario,
                                 str(LUA / 'mmdhl')], cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_the_settings_defaults_and_what_is_kept_of_them(self):
        self.run_lua('settings')

    def test_nothing_runs_while_the_switch_is_off(self):
        self.run_lua('off')

    def test_off_and_on_again_brings_the_holes_back(self):
        self.run_lua('offon')

    def test_a_corpse_keeps_its_holes_when_the_player_lives_again_at_once(self):
        self.run_lua('respawn')

    def test_no_setting_is_archived(self):
        """The game would keep every archived value, changed or not, and a later default would reach nobody (ADR 0453)."""
        for path in sorted((LUA / 'mmdhl').glob('*.lua')):
            for line in read(path).splitlines():
                if 'mmdhl_damage' in line and re.search(r'Create(?:Client)?ConVar\(', line):
                    self.assertNotIn('FCVAR_ARCHIVE', line, path.name)
                    self.assertNotIn(',true,', line, path.name)
        lua = read(LUA / 'mmdhl' / 'damage.lua')
        self.assertNotIn('FCVAR_ARCHIVE', lua)
        self.assertEqual(len(re.findall(r'CreateConVar\(', lua)), 1)
        self.assertEqual(re.findall(r'CreateClientConVar\(.*?,(true|false),(?:true|false),', lua), ['false', 'false'])

    def test_the_server_sends_carriers_hits_on_their_bones(self):
        self.run_lua('server')

    def test_the_client_paints_limits_and_clears(self):
        self.run_lua('client')

    def test_how_fine_holes_are_goes_by_the_players_graphics(self):
        self.run_lua('resolution')

    def test_the_server_keeps_logs_for_later_corpses_and_copies(self):
        self.run_lua('log')

    def test_the_client_replays_logs_and_keeps_corpses_holes(self):
        self.run_lua('replay')

    def test_every_phrase_is_in_the_catalogs(self):
        keys = set()
        for name in ('damage.lua', 'damage_ui.lua'):
            source = read(LUA / 'mmdhl' / name)
            keys |= set(re.findall(r"L'((?:damage|physics)\.[a-z0-9_.]+)'", source))
            keys |= set(re.findall(r"L\('((?:damage|physics)\.[a-z0-9_.]+)'", source))
            keys |= set(re.findall(r"'#mmdhl\.(damage\.[a-z0-9_.]+)'", source))
        keys.discard('physics_editor.anatomy.host_only')
        self.assertGreaterEqual(len(keys), 41)
        # The game shows a menu entry's phrase in its own language unless the add-on names it in the player's choice.
        named = read(LUA / 'mmdhl' / 'i18n.lua')
        named = named[named.index('local function addGamePhrases()'):]
        for key in ('damage.clear_menu', 'damage.parts_menu'):
            self.assertIn(key, keys)
            self.assertIn(f"'{key}'", named[:named.index('\nend')], key)
        for language in LANGUAGES:
            catalog = read(CATALOGS / language / 'mmdhl.properties').replace('\r\n', '\n')
            for key in sorted(keys):
                self.assertIn('\nmmdhl.' + key + '=', catalog, language + ': ' + key)

    def test_the_standalone_add_on_leaves_carriers_alone(self):
        config = read(BBS / 'sh_00_config.lua').replace('\r\n', '\n')
        kind = config[config.index('function BBS.GetDamageTargetKind( entity )'):]
        kind = kind[:kind.index('\nend\n')]
        self.assertIn('if mmdhl and mmdhl.IsMMD and mmdhl.IsMMD( entity ) then return nil end', kind)
        self.assertLess(kind.index('mmdhl.IsMMD( entity )'), kind.index('prop_ragdoll'))

    def test_nobody_is_told_that_it_is_off_or_experimental(self):
        """Off and not announced until the user had tried it (2026-12-20); on by default and announced since their request
        of 2026-12-24 (ADR 0530). What a player reads of it: the settings page in seven languages, the console's help and
        the README's line. (The changelog's entry is written when the round is merged.)"""
        said = {'en': ('experimental', 'off by default'), 'fr': ('expérimental', 'désactivée par défaut'), 'ja': ('実験', '初期設定はオフ'), 'ko': ('실험', '기본값은 꺼짐'),
                'ru': ('эксперимент', 'по умолчанию она выключена'), 'zh-cn': ('实验', '默认关闭'), 'zh-tw': ('實驗', '預設關閉')}
        self.assertEqual(set(said), set(LANGUAGES))
        for language, words in said.items():
            catalog = read(CATALOGS / language / 'mmdhl.properties').replace('\r\n', '\n')
            lines = re.findall(r'^mmdhl\.damage\.[a-z0-9_.]+=.*$', catalog, re.M) + re.findall(r"^# en: .*bullet hole.*$|^# en: Shots tear holes.*$", catalog, re.M)
            self.assertGreaterEqual(len(lines), 41, language)
            for line in lines:
                for word in (*words, 'experimental', 'off by default'):
                    self.assertNotIn(word, line.lower(), f'{language}: {line}')
        for help_text in re.findall(r"\{'mmdhl_damage[a-z_]*','[^']*',\d+,\d+,'((?:\\'|[^'])*)'\}", read(LUA / 'mmdhl' / 'damage.lua')):
            self.assertNotRegex(help_text.lower(), 'experimental|off by default')
        self.assertRegex(read(REPO / 'README.md'), r'(?im)^.*\bcharacters?\b.*\bholes?\b', 'the README does not name the holes in characters')


if __name__ == '__main__':
    unittest.main()
