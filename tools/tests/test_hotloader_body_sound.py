"""Bodies that are heard (mmdhl/life_sound.lua, ADR 0539): contacts, which of them count, the game's own thud and speech kept away, sliding, steps,
and that nothing of it exists while nobody is here (hotloader_body_sound_harness.lua under LuaJIT)."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
ADDON = REPO / 'packages/model-hotloader/mmd_hotloader/lua'


class HotloaderBodySoundTests(unittest.TestCase):
    @unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
    def test_scenarios(self):
        for scenario in ('surfaces', 'contact', 'choose', 'mute', 'handoff', 'clienthandoff', 'slide', 'steps', 'splash', 'rest', 'client', 'corpse', 'voices', 'pushed', 'breath', 'small', 'off',
                         'closing', 'drag', 'fallback', 'two_listeners', 'muted_slide', 'entry', 'stop_breath'):
            with self.subTest(scenario):
                result = subprocess.run([LUA, str(REPO / 'tools/tests/hotloader_body_sound_harness.lua'), scenario, str(ADDON / 'mmdhl')],
                                        capture_output=True, text=True, encoding='utf-8', timeout=60)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn(f'PASS {scenario}', result.stdout)

    def test_the_file_is_sent_and_loaded_after_the_life_layer(self):
        text = (ADDON / 'autorun/mmdhl.lua').read_text(encoding='utf-8')
        self.assertIn("AddCSLuaFile('mmdhl/life_sound.lua')", text)
        at = text.index("include('mmdhl/life_sound.lua')")
        if "include('mmdhl/life.lua')" in text:
            self.assertLess(text.index("include('mmdhl/life.lua')"), at)
        self.assertLess(text.index("include('mmdhl/carrier.lua')"), at)

    def test_no_file_name_goes_over_the_net(self):
        text = (ADDON / 'mmdhl/life_sound.lua').read_text(encoding='utf-8')
        self.assertNotIn('net.WriteString', text)
        self.assertNotIn('net.ReadString', text)


if __name__ == '__main__':
    unittest.main()
