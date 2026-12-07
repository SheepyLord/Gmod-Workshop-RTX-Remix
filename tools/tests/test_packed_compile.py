"""The packed-Lua compiler bridge (loader/client/packed_compile.lua; ADR 0358, ADR 0363) without a game."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
LUAJIT = shutil.which('luajit') or next((str(path) for path in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if path.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class PackedCompileTests(unittest.TestCase):
    def run_case(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('packed_compile_harness.lua')),
                                 str(REPO / 'loader/client/packed_compile.lua'), scenario], cwd=REPO,
                                capture_output=True, encoding='utf-8', errors='replace', timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_pinned_stock_bytes_keep_the_real_realm(self):
        self.run_case('stock')

    def test_server_chunks_enter_the_view(self):
        self.run_case('view')

    def test_a_chunk_before_the_view_compiles_as_without_it_and_the_view_stands_aside(self):
        self.run_case('no_view')

    def test_syntax_errors_and_other_call_shapes_get_compile_strings_own_answer(self):
        for scenario in ('syntax_error', 'odd_arguments'):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)


if __name__ == '__main__':
    unittest.main()
