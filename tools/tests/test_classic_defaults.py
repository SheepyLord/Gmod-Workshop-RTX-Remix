"""Tests for tools/classic_defaults.py: which saved variables become first-run defaults, and the
generated Lua table."""
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools'))
import classic_defaults as cd  # noqa: E402

CLIENT = '"cfg"\n{\n\t"rtx_pseudoplayer"\t\t"0"\n\t"rtx_debug_hud"\t\t"1"\n\t"cl_drawhud"\t\t"1"\n' \
         '\t"mmd_vmd_npc_flashlight_rtx_radius"\t\t"30"\n\t"mmd_vmd_npc_flashlight_key"\t\t"0"\n' \
         '\t"r_forcehwskin"\t\t"0"\n\t"rtx_water_color"\t\t"0.62 0.89 0.97"\n\t"rtx_glass_player_mass"\t\t"80"\n}\n'
SERVER = '"cfg"\n{\n\t"rtx_pseudoplayer_unique_hashes"\t\t"0"\n\t"sv_gravity"\t\t"600"\n' \
         '\t"rtx_pseudoplayer"\t\t"1"\n}\n'


class ClassicDefaultsTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(dir=REPO / 'out' / 'tmp' if (REPO / 'out' / 'tmp').is_dir() else None))
        cfg = self.root / 'ref' / 'garrysmod' / 'cfg'
        cfg.mkdir(parents=True)
        (cfg / 'client.vdf').write_text(CLIENT, encoding='utf-8')
        (cfg / 'server.vdf').write_text(SERVER, encoding='utf-8')

    def tearDown(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def test_only_rtx_settings_without_debug_switches_or_keys(self):
        text, counts = cd.generate(self.root / 'ref', version=7)
        self.assertEqual(counts, {'client': 3, 'server': 1, 'shadowed': 1})
        self.assertIn('version = 7,', text)
        for kept in ('rtx_pseudoplayer = "0"', 'mmd_vmd_npc_flashlight_rtx_radius = "30"', 'r_forcehwskin = "0"',
                     'rtx_pseudoplayer_unique_hashes = "0"'):
            self.assertIn(kept, text)
        for dropped in ('rtx_debug_hud', 'cl_drawhud', 'mmd_vmd_npc_flashlight_key', 'sv_gravity', 'rtx_water_', 'rtx_glass_player_mass'):
            self.assertNotIn(dropped, text)

    def test_the_table_players_get_leaves_water_to_rtx_water(self):
        # Every new player had started with splashes off and triple waves, the classic install's (ADR 0540).
        table, name, date = cd.read_table(cd.OUT)
        self.assertEqual([k for realm in table.values() for k in realm if k.startswith('rtx_water')], [])
        self.assertGreater(len(table['client']), 100)
        self.assertEqual((name, date), ('GarrysMod_RTX_c', '2026-10-28'))

    def test_the_table_is_written_again_from_itself(self):
        out = self.root / 'classic_defaults.lua'
        text, _ = cd.generate(self.root / 'ref', version=cd.VERSION)
        # a name left out since, and a value with a quote and a backslash
        out.write_text(text.replace('    rtx_pseudoplayer = "0",\n', '    rtx_pseudoplayer = "0",\n    rtx_quoted = "a \\"b\\" \\\\c",\n'
                                    '    rtx_water_splashes = "0",\n'), encoding='utf-8', newline='\n')
        self.assertEqual(cd.main(['--refilter', '--out', str(out), '--check']), 1)
        self.assertEqual(cd.main(['--refilter', '--out', str(out)]), 0)
        again = out.read_text(encoding='utf-8')
        self.assertNotIn('rtx_water', again)
        self.assertIn('rtx_quoted = "a \\"b\\" \\\\c",', again)
        self.assertEqual(again.splitlines()[1], text.splitlines()[1])
        self.assertEqual(cd.main(['--refilter', '--out', str(out), '--check']), 0)
        self.assertEqual(cd.main(['--refilter', '--out', str(self.root / 'none.lua')]), 1)

    def test_the_shipped_table_leaves_the_glass_add_on_alone(self):
        # The classic install saved Glass-Rewrite-Remix's numbers under the names this package's glass uses.
        self.assertNotIn('rtx_glass_', cd.OUT.read_text(encoding='utf-8'))

    def test_a_name_saved_for_both_realms_keeps_the_client_value(self):
        # The classic install's server.vdf has a stale rtx_pseudoplayer "1"; in single-player both realms
        # share the variable and the client's "0" is what the game uses.
        text, _ = cd.generate(self.root / 'ref', version=7)
        server = text.split('server = {', 1)[1]
        self.assertIn('rtx_pseudoplayer = "0"', text.split('server = {', 1)[0])
        self.assertNotIn('rtx_pseudoplayer = ', server)
        self.assertIn('rtx_pseudoplayer_unique_hashes = "0"', server)

    def test_check_mode_and_missing_reference(self):
        out = self.root / 'classic_defaults.lua'
        self.assertEqual(cd.main(['--reference', str(self.root / 'ref'), '--out', str(out)]), 0)
        self.assertEqual(cd.main(['--reference', str(self.root / 'ref'), '--out', str(out), '--check']), 0)
        out.write_text(out.read_text(encoding='utf-8').replace('"0"', '"1"', 1), encoding='utf-8')
        self.assertEqual(cd.main(['--reference', str(self.root / 'ref'), '--out', str(out), '--check']), 1)
        self.assertEqual(cd.main(['--reference', str(self.root / 'nowhere'), '--out', str(out)]), 1)

    def test_there_is_no_default_reference(self):
        # GarrysMod_RTX_c holds this project's implementation since 2026-10-30 (AGENTS.md rule 1):
        # read from it, the table would take this project's own settings for the classic ones.
        out = self.root / 'classic_defaults.lua'
        self.assertEqual(cd.main(['--out', str(out)]), 1)
        self.assertEqual(cd.main(['--out', str(out), '--check']), 1)
        self.assertFalse(out.exists())
        self.assertFalse(hasattr(cd, 'REFERENCE'))


if __name__ == '__main__':
    unittest.main()
