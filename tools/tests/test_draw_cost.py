"""ADR 0513: what the RTX fixes' texture tracker costs a repeated draw. The fixes' native patch draw-cost: its complete
files, its regressions compiled with MSVC, and the released tracker beside the new one, both run from their own source
over the same made-up engine: what they do has to be the same."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

from test_fixes_native_inputs import LICENSES, REPO, VS
from test_lua_guards import folders

FOLDER = LICENSES / 'draw-cost'
PATCH = FOLDER / 'draw-cost.patch'
SCRATCH = REPO / 'out/tmp'
BEFORE = '743f46b018f19a6b5f8b4507b789ce5f7f4ee7c2'
# The source tree with this patch the last one, by the patch before it.
TREES = {'skybox-room': 'a14a41c3f413880abd684ccca8b2580a16681b45',
         'leftover-edges': 'd1d2ba3121c346b748f262566926273dfea4f112'}
TRACKER = 'source/d3d9_texture_tracker.cpp'
# What the tracker is built from here; the rest of the module, the SDK and the engine are tests/tracker_world's.
SOURCES = [TRACKER, 'source/d3d9_texture_tracker.h', 'source/bind_decision_cache.h', 'source/bind_console_controls.h',
           'source/render_thread_vars.h', 'source/cache_walks.h']
SHARED = 'material_pipeline/auto_categorisation/player_categories.h'
UNITS = ['bind_decision_cache_test', 'render_thread_vars_test', 'bind_pins_test', 'cache_walks_test']
SCRIPT = '''param([string]$Repo, [string]$Root, [string]$Units)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Repo 'tools/lib/VsDevEnv.psm1') -Force
Enter-VsDevEnv | Out-Null
$env:TEMP = $Root
$env:TMP = $Root
$failed = 0
Set-Location -LiteralPath $Root
foreach ($name in $Units.Split(',')) {
    & cl.exe /nologo /EHsc /std:c++17 /W4 /WX /UNDEBUG /utf-8 "new\\tests\\$name.cpp" "/Fe$name.exe" "/Fo$name.obj"
    if ($LASTEXITCODE -ne 0) { "FAIL compile $name"; $failed++; continue }
    & (Join-Path $Root "$name.exe")
    if ($LASTEXITCODE -ne 0) { "FAIL run $name"; $failed++ }
}
foreach ($side in 'old', 'new') {
    Set-Location -LiteralPath (Join-Path $Root "$side\\world")
    & cl.exe /nologo /EHsc /std:c++17 /O2 /W3 /utf-8 /DWIN32_LEAN_AND_MEAN /Isource /Imore /I..\\..\\new\\tests `
        /I..\\..\\new\\tests\\tracker_world\\module /I..\\..\\new\\tests\\tracker_world\\sdk `
        ..\\..\\new\\tests\\tracker_world_test.cpp source\\d3d9_texture_tracker.cpp "/Feworld.exe" /link /INCREMENTAL:NO
    if ($LASTEXITCODE -ne 0) { "FAIL compile the $side tracker"; $failed++ }
}
exit $failed
'''


def blob_id(data):
    return hashlib.sha1(b'blob %d\0' % len(data) + data).hexdigest()


def text(path):
    return path.read_bytes().decode('utf-8').replace('\r\n', '\n')


class PatchFiles(unittest.TestCase):
    def test_the_patch_and_its_complete_files(self):
        pins = json.loads((REPO / 'tools/ci/pins.json').read_bytes())['fixes']
        patches = pins['patches']
        at = patches.index(PATCH.relative_to(REPO).as_posix())
        before = Path(patches[at - 1]).stem
        self.assertIn(before, TREES)
        if at == len(patches) - 1:
            self.assertEqual(pins['patched_tree']['source'], TREES[before])
        readme = text(FOLDER / 'README.md')
        for tree in (BEFORE, *TREES.values()):
            self.assertIn(tree, readme)
        self.assertNotIn(b'\r', PATCH.read_bytes())
        patch = PATCH.read_text(encoding='utf-8')
        blocks = re.findall(r'^diff --git a/(\S+) b/\1\n(?:new file mode \d+\n)?index ([0-9a-f]{40})\.\.([0-9a-f]{40})', patch, re.M)
        self.assertEqual(len(blocks), patch.count('diff --git '))
        copies = {p.relative_to(FOLDER).as_posix() for part in ('source', 'tests')
                  for p in (FOLDER / part).rglob('*') if p.is_file()}
        self.assertEqual({name for name, _, _ in blocks}, copies)
        SCRATCH.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='draw-cost-patch-', dir=SCRATCH) as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '--quiet', root], check=True)
            for part in ('source', 'tests'):
                shutil.copytree(FOLDER / part, root / part)
            for name, _, after in blocks:
                self.assertEqual(blob_id((root / name).read_bytes()), after, name)
            subprocess.run(['git', '-C', root, '-c', 'core.autocrlf=false', 'apply', '--reverse', '--whitespace=nowarn', PATCH],
                           check=True)
            for name, old, _ in blocks:
                left = root / name
                self.assertEqual(blob_id(left.read_bytes()) if left.exists() else '0' * 40, old, name)

    def test_nothing_of_the_measuring_is_left(self):
        for path in (FOLDER / 'source').rglob('*'):
            if path.is_file():
                self.assertNotRegex(text(path), r'DRAW_COST|DIAG\(|g_asShipped', path.name)

    def test_the_symbol_search_stays_on_the_main_thread(self):
        """Render-thread-vars (ADR 0331): FindVar's search must not run beside the main thread's."""
        source = text(FOLDER / TRACKER)
        self.assertEqual(source.count('->FindVar('), 1)
        self.assertNotIn('FindVarFast', source)
        at = source.index('static IMaterialVar* SamplerVar(')
        body = source[at:source.index('\n}\n', at)]
        self.assertLess(body.index('if (RenderThreadVars::OnMainThread() && ('), body.index('->FindVar('))
        self.assertLess(body.index('->FindVar('), body.index('return RenderThreadVars::Walk('))


@unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
class Regressions(unittest.TestCase):
    """The sources as the patches leave them, with this one (new) and without it (old)."""

    @classmethod
    def setUpClass(cls):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        cls.directory = tempfile.TemporaryDirectory(prefix='draw-cost-', dir=SCRATCH)
        cls.root = Path(cls.directory.name)
        others = [folder for folder in folders() if folder != FOLDER]
        for side, order in (('old', others), ('new', [*others, FOLDER])):
            tree = cls.root / side
            for folder in order:
                for part in ('source', 'tests'):
                    if (folder / part).is_dir():
                        shutil.copytree(folder / part, tree / part, dirs_exist_ok=True)
            for name in SOURCES:
                (tree / 'world/source').mkdir(parents=True, exist_ok=True)
                shutil.copyfile(tree / name, tree / 'world' / name)
            (tree / 'world/more' / SHARED).parent.mkdir(parents=True)
            shutil.copyfile(tree / 'source' / SHARED, tree / 'world/more' / SHARED)
        script = cls.root / 'run.ps1'
        script.write_text(SCRIPT, encoding='utf-8')
        cls.result = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(script), '-Repo',
                                     str(REPO), '-Root', str(cls.root), '-Units', ','.join(UNITS)],
                                    capture_output=True, text=True, timeout=900)

    @classmethod
    def tearDownClass(cls):
        cls.directory.cleanup()

    def world(self, side, *options):
        run = subprocess.run([str(self.root / side / 'world/world.exe'), *map(str, options)], capture_output=True, text=True, timeout=300)
        return run.returncode, run.stdout.strip()

    def test_everything_compiles_and_the_units_pass(self):
        self.assertEqual(self.result.returncode, 0, self.result.stdout + self.result.stderr)
        for line in ('PASS bind decision cache', 'PASS render-thread vars:', 'PASS bind pins:', 'PASS cache walks:'):
            self.assertIn(line, self.result.stdout)

    def test_the_new_tracker_does_what_the_released_one_does(self):
        self.assertEqual(self.result.returncode, 0, self.result.stdout + self.result.stderr)
        for seed in range(1, 9):
            for thread in ([], ['--render']):
                with self.subTest(seed=seed, thread=thread or ['--main']):
                    old, new = (self.world(side, '--seed', seed, '--draws', 20000, *thread) for side in ('old', 'new'))
                    self.assertEqual(old[0], 0, old)
                    self.assertEqual(old, new)
                    self.assertRegex(new[1], r'^trace [0-9a-f]{16} [1-9]\d{3,} end [0-9a-f]{16} [1-9]\d+ ')

    def test_the_trackers_self_check_agrees(self):
        self.assertEqual(self.result.returncode, 0, self.result.stdout + self.result.stderr)
        named = 0
        for seed in range(1, 5):
            for thread in ([], ['--render']):
                for late in ([], ['--late']):
                    with self.subTest(seed=seed, options=[*thread, *late]):
                        code, line = self.world('new', '--seed', seed, '--draws', 20000, '--check', *thread, *late)
                        self.assertEqual(code, 0, line)
                        if late:
                            named += int(line.split()[-1])
        # The one difference in time is named by the self-check, so it was there to be found.
        self.assertGreater(named, 0)

    def test_single_draws(self):
        self.assertEqual(self.result.returncode, 0, self.result.stdout + self.result.stderr)
        given, fresh = 'a second base given during the bind', 'a material set up by its bind'
        for name, thread, missed in (('main', [], [given]), ('render', ['--render'], [given, fresh])):
            with self.subTest(thread=name):
                self.assertEqual(self.world('new', '--scenes', *thread), (0, f'PASS scenes on the {name} thread'))
                # Where the released tracker differs, and nowhere else: it sees these textures one draw later.
                code, said = self.world('old', '--scenes', *thread)
                self.assertEqual(code, 3, said)
                self.assertEqual(re.findall(r"^scene '(.*?)' on the", said, re.M), missed)


if __name__ == '__main__':
    unittest.main()
