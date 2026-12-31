"""Shaders of the runtime taken over from another built tree (runtime/seed_shaders.py, ADR 0721): only those that would
come out the same, never into a stored d3d9.dll. The trees are made up: the outline of the fork's shader script, two
compilers of a few lines and five shaders."""
import contextlib
import io
import os
import pickle
import random
import re
import shutil
import subprocess
import sys
import tempfile
import time
import types
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'runtime'))
import seed_shaders as seed  # noqa: E402

SCRATCH = REPO / 'out' / 'tmp'  # AGENTS.md rule 9, whatever TEMP says
BUILD = '_CompRelease_x64'
SHADERS = f'{BUILD}/{seed.SHADERS}'

# The fork's script in outline: everything up to its list of tasks, then the part that seed_shaders.py leaves out.
SCRIPT = r'''
import argparse
import os
import sys
import depfile
def text(path):
    with open(path) as handle:
        return handle.read()
parser = argparse.ArgumentParser()
for name in ('glslang', 'slangc', 'spirvval', 'input', 'output', 'packer'):
    parser.add_argument('-' + name)
parser.add_argument('-I', '-include', action='append', dest='includes', default=[])
for name in ('force', 'parallel', 'binary', 'debug'):
    parser.add_argument('-' + name, action='store_true')
args = parser.parse_args()
XXD = os.path.join(os.path.dirname(__file__), 'shader_xxd.py')
slang = os.path.join(os.path.dirname(args.slangc), 'slang.dll')
newest = max(os.path.getmtime(p) for p in (args.glslang, args.slangc, slang, __file__, XXD, *([args.packer] if args.packer else [])))
os.makedirs(args.output, exist_ok=True)
def run(program, *what):
    space = {'__file__': program, '__name__': 'program'}
    exec(compile(text(program), program, 'exec'), space)
    space['main'](*what)
class Task:
    def __init__(self, source, name, defines, glsl):
        base = os.path.join(args.output, name)
        self.source, self.name, self.defines, self.glsl = source, name, defines, glsl
        self.outputs = [base + '.h', base + '.d'] if glsl else [base + '.spv', base + '.d', base + '.h']
        try:
            self.inputs = depfile.parse(text(base + '.d'))
        except OSError:
            self.inputs = []
    def needsBuild(self):
        if args.force or not self.inputs or not all(map(os.path.exists, self.inputs + self.outputs)):
            return True
        return max(newest, *map(os.path.getmtime, self.inputs)) > min(map(os.path.getmtime, self.outputs))
    def build(self):
        try:
            compiler = args.glslang if self.glsl else args.slangc
            run(compiler, self.source, *self.outputs[:2], args.includes, self.defines)
            if not self.glsl:
                run(XXD, self.outputs[0], self.outputs[2])
            return 0, '', 'compiler'
        except Exception as error:
            return 1, repr(error), 'compiler'
tasks = []
for root, dirs, files in os.walk(args.input):
    for name in files:
        path = os.path.join(root, name)
        if name.endswith('.comp') or name.endswith('.slang'):
            base = name.split('.')[0]
            lines = text(path).splitlines()
            for variant in [line.split()[1:] for line in lines if line.startswith('//!variant ')] or [[base]]:
                task = Task(path, variant[0], variant[1:], name.endswith('.comp'))
                if task.needsBuild():
                    tasks.append(task)
if len(tasks):
    for task in tasks:
        code, words, _ = task.build()
        if code:
            sys.exit(words)
with open(os.path.join(os.path.dirname(args.output), '_built_shaders.txt'), 'w') as handle:
    handle.write('built')
'''
DEPFILE = r'''
import re
def parse(text):
    return [re.sub(r'\\(.)', r'\1', word) for word in re.findall(r'(?:\\.|[^\\\s])+', text)[1:]]
'''
XXD = '''
def main(source, target):
    with open(source, 'rb') as code, open(target, 'w') as header:
        header.write(code.read().hex())
'''
# Both write names as the real ones do: slangc with backslashes, glslang as it was given them and with its own line end.
COMPILER = r'''
import hashlib, os, re
def main(source, output, listing, includes, defines):
    seen = []
    def read(path):
        seen.append(path)
        text = ''
        with open(path) as handle:
            lines = handle.read().splitlines()
        for line in lines:
            found = re.match('#include "(.+)"', line)
            if found:
                places = [os.path.join(folder, found[1]) for folder in [os.path.dirname(path), *includes]]
                text += read(next(p for p in places if os.path.isfile(p)))
            else:
                text += line + '\n'
        return text
    code = hashlib.sha256((read(source) + ' '.join(defines)).encode()).digest()
    if os.path.exists(os.path.join(os.path.dirname(__file__), 'writes_its_place.dll')):
        code += output.encode()
    with open(output, 'wb') as handle:
        handle.write(code)
    if SLANG:
        seen = [os.path.abspath(p) for p in seen]
    spell = lambda p: re.sub(r'([\\: ])', r'\\\1', p)
    with open(listing, 'w', newline='') as handle:
        handle.write(spell(output) + ': ' + ' '.join(map(spell, seen)) + ('\n' if SLANG else '\r\n'))
'''
HOST = r'''
import os, sys
def read(path):
    with open(path) as handle:
        return handle.read()
def write(path, text):
    with open(path, 'w') as handle:
        handle.write(text)
target = os.path.join(sys.argv[2], 'numos', 'host.slangh')
text = 'enhanced ' + read(os.path.join(sys.argv[1], 'host.slangh'))
if not os.path.exists(target) or read(target) != text:
    os.makedirs(os.path.dirname(target), exist_ok=True)
    write(target, text)
write(sys.argv[3], 'done')
'''
FILES = {
    'scripts-common/compile_shaders.py': SCRIPT, 'scripts-common/depfile.py': DEPFILE,
    'scripts-common/shader_xxd.py': XXD, 'scripts-common/numos_host_headers.py': HOST,
    'external/slang/slangc.py': 'SLANG = True\n' + COMPILER, 'external/slang/slang.dll': 'a library',
    'external/glslang/glslang.py': 'SLANG = False\n' + COMPILER, 'external/spirv/spirv-val.py': 'checks',
    'submodules/numos/shaders/host.slangh': 'sky\n',     # no include folder: only the header made from it is found
    'src/dxvk/shaders/rtx/common.slangh': 'common\n',
    'src/dxvk/shaders/numos_shim/shim.h': 'shim\n',
    'src/dxvk/shaders/rtx/pass/light/light.comp.slang':
        '//!variant light_near NEAR=1\n//!variant light_far\n#include "rtx/common.slangh"\n#include "light.h"\nlight\n',
    'src/dxvk/shaders/rtx/pass/light/light.h': 'light arguments\n',
    'src/dxvk/shaders/rtx/pass/sky/sky.comp.slang': '#include "numos/host.slangh"\nsky\n',
    'src/dxvk/shaders/rtx/pass/water/water.comp.slang': '#include "shim.h"\nwater\n',
    'src/dxvk/shaders/rtx/external/NIS/scaler.comp': '#include "rtx/common.slangh"\nscaler\n',
}
SCRIPTS = [f'scripts-common/{name}.py' for name in ('compile_shaders', 'shader_xxd', 'depfile')]
EVERY = {'light_near', 'light_far', 'sky', 'water', 'scaler'}


def rules(root):
    """What Meson writes for the two steps, with absolute paths in Ninja's spelling."""
    at = root.as_posix()
    includes = ['src/dxvk/shaders', 'submodules', 'src/dxvk/shaders/numos_shim', f'{BUILD}/src/dxvk/numos_host']
    shaders = [f'{at}/scripts-common/compile_shaders.py', '-glslang', f'{at}/external/glslang/glslang.py',
               '-slangc', f'{at}/external/slang/slangc.py', '-spirvval', f'{at}/external/spirv/spirv-val.py',
               '-input', f'{at}/src/dxvk/shaders/rtx', *(w for i in includes for w in ('-include', f'{at}/{i}')),
               '-output', f'{at}/{SHADERS}', '-parallel']
    headers = [f'{at}/scripts-common/numos_host_headers.py', f'{at}/submodules/numos/shaders',
               f'{at}/{BUILD}/src/dxvk/numos_host', 'src/dxvk/_numos_host_headers.txt']

    def step(output, words):
        line = ' '.join(f'"{word}"' for word in (sys.executable, *words)).replace('$', '$$')
        return f'build {output}: CUSTOM_COMMAND  | a b\n COMMAND = {line}\n description = Generating$ it\n\n'
    return 'rule x\n command = y\n\n' + step(seed.HOST_HEADERS, headers) + step(seed.STAMP, shaders) + 'build z: x\n'


def make(root, files=FILES):
    for name, text in {**files, f'{BUILD}/build.ninja': rules(root)}.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding='utf-8', newline='\n')
    age(root, 3600)
    return root


def age(root, seconds, below=''):
    """Gives every file below a folder a time some seconds ago: nothing in a made-up tree is older than a moment."""
    then = time.time() - seconds
    for top, _, names in os.walk(root / below):
        for name in names:
            os.utime(os.path.join(top, name), (then, then))


def build(root):
    """The two steps as Ninja runs them."""
    tree = seed.Tree(root, BUILD)
    tree.write_host_headers()
    done = subprocess.run([sys.executable, '-B', tree.script, *tree.arguments], cwd=tree.build,
                          capture_output=True, text=True)
    if done.returncode:
        raise AssertionError(done.stderr)


def ask_here(tree, scratch, arguments, **more):
    """seed.ask without a process of its own, which is most of a test's time. The first and the last test use the real
    one."""
    saved = sys.argv, sys.path[:]
    try:
        sys.modules.pop('depfile', None)
        with contextlib.redirect_stdout(io.StringIO()):
            found = seed.answer({'script': tree.script, 'arguments': arguments, **more})
    finally:
        sys.argv, sys.path[:] = saved
        sys.modules.pop('depfile', None)
    if 'error' in found:
        raise seed.NothingTaken(found['error'])
    return found


def state(root):
    return {path.relative_to(root).as_posix(): (path.read_bytes(), path.stat().st_mtime_ns)
            for path in sorted(root.rglob('*')) if path.is_file()}


class SeedShadersTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        cls.folder = tempfile.TemporaryDirectory(prefix='seed-', dir=SCRATCH)
        cls.addClassCleanup(cls.folder.cleanup)
        cls.model = make(Path(cls.folder.name) / 'model')   # built once; every test has its own copy, built "there"
        build(cls.model)

    def setUp(self):
        self.root = Path(tempfile.mkdtemp(prefix='t', dir=self.folder.name))
        self.there, self.here = self.root / 'there', self.root / 'new tree'[:3]
        # The other tree as if it had been built in its own place: the lists name it, in the compilers' spelling.
        shutil.copytree(self.model, self.there)
        for path in (*(self.there / SHADERS).glob('*.d'), self.there / BUILD / 'build.ninja'):
            data = path.read_bytes().decode('utf-8')
            for spell in (lambda p: p.as_posix(), lambda p: p.as_posix().replace(':', '\\:'),
                          lambda p: seed.spelled(str(p))):
                data = data.replace(spell(self.model), spell(self.there))
            path.write_bytes(data.encode('utf-8'))
        age(self.there, 3600)
        age(self.there, 1800, SHADERS)
        make(self.here)
        self.log = []
        self.quick = mock.patch.object(seed, 'ask', ask_here)
        self.quick.start()
        self.addCleanup(mock.patch.stopall)

    def take(self, sample=2):
        return seed.take(self.here, self.there, BUILD, sample, 2, random.Random(1), self.root / 'scratch',
                         self.log.append)

    def refused(self, words, **more):
        """Nothing is taken over, for a reason with these words, and nothing is left behind."""
        with self.assertRaisesRegex(seed.NothingTaken, words):
            self.take(**more)
        self.assertEqual(self.taken(), set())
        self.assertFalse((self.here / BUILD / seed.MARK).exists())
        self.assertFalse((self.here / (SHADERS + '.taking')).exists())
        self.assertEqual(list((self.root / 'scratch').glob('*')) if (self.root / 'scratch').exists() else [], [])

    def taken(self):
        return {path.stem for path in (self.here / SHADERS).glob('*.d')}

    def left(self):
        """What the fork's script would compile here now."""
        (self.root / 'ask').mkdir(exist_ok=True)
        return set(seed.to_compile(seed.Tree(self.here, BUILD), str(self.root / 'ask')))

    def change(self, root, name, text='changed\n', keep_time=True):
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding='utf-8', newline='\n')
        if keep_time:
            os.utime(path, (time.time() - 3600,) * 2)

    def test_an_equal_tree_gives_all_its_shaders(self):
        self.quick.stop()
        before = state(self.there)
        started = time.time_ns()
        self.assertEqual(self.take(sample=5), 5)
        self.assertEqual(self.taken(), EVERY)
        self.assertEqual(self.left(), set())
        self.assertEqual(state(self.there), before)
        for path in (self.there / SHADERS).iterdir():
            mine = self.here / SHADERS / path.name
            if path.suffix != '.d':
                self.assertEqual(mine.read_bytes(), path.read_bytes(), path.name)
        # The time is that of the start: newer than every input, older than an edit made meanwhile.
        times = {path.stat().st_mtime_ns for path in (self.here / SHADERS).iterdir()}
        self.assertEqual(len(times), 1)
        self.assertTrue(started - 100 <= times.pop() <= time.time_ns())
        self.assertIn('0 left for the build to compile', self.log[-1])

    def test_the_lists_are_what_the_compilers_write_here(self):
        self.take()
        taken = {path.name: path.read_bytes() for path in (self.here / SHADERS).glob('*.d')}
        shutil.rmtree(self.here / SHADERS)
        build(self.here)
        self.assertEqual({path.name: path.read_bytes() for path in (self.here / SHADERS).glob('*.d')}, taken)
        self.assertTrue(taken['scaler.d'].endswith(b'\r\n'))
        self.assertNotIn(self.there.name.encode(), b''.join(taken.values()))

    def test_a_changed_input_leaves_only_its_shaders_to_the_compiler(self):
        for name, shaders in (('src/dxvk/shaders/rtx/common.slangh', {'light_near', 'light_far', 'scaler'}),
                              ('src/dxvk/shaders/rtx/pass/light/light.h', {'light_near', 'light_far'}),
                              ('submodules/numos/shaders/host.slangh', {'sky'})):
            with self.subTest(name):
                shutil.rmtree(self.here)
                make(self.here)
                self.change(self.here, name)
                self.log.clear()
                self.assertEqual(self.take(), 5 - len(shaders))
                self.assertEqual(self.taken(), EVERY - shaders)
                self.assertEqual(self.left(), shaders)
                self.assertRegex(self.log[0], f'left to the compiler, {len(shaders)} shaders?: an input differs')

    def test_an_edit_afterwards_is_compiled(self):
        self.take()
        self.change(self.here, 'src/dxvk/shaders/numos_shim/shim.h', keep_time=False)
        self.assertEqual(self.left(), {'water'})

    def test_other_arguments_compilers_or_scripts_take_nothing(self):
        ninja = self.here / BUILD / 'build.ninja'
        plain = ninja.read_text(encoding='utf-8')

        def rule(*pair):
            ninja.write_text(plain.replace(*pair, 1), encoding='utf-8')
        for words, change in (
                ('the arguments', lambda: rule('"-parallel"', '"-parallel" "-binary"')),
                ('the arguments', lambda: rule('"-include"', '"-I"')),
                ('no Release build', lambda: rule('"-parallel"', '"-debug"')),
                ('the arguments', lambda: self.change(self.here, 'external/slang/slang.dll')),
                ('the arguments', lambda: self.change(self.here, 'external/slang/another.dll')),
                ('the arguments', lambda: self.change(self.here, 'external/glslang/glslang.py')),
                ('the scripts', lambda: self.change(self.here, SCRIPTS[0], SCRIPT + '# more\n')),
                ('the scripts', lambda: self.change(self.here, SCRIPTS[1], XXD + '# more\n')),
                ('the scripts', lambda: self.change(self.here, SCRIPTS[2], DEPFILE + '# more\n'))):
            with self.subTest(words):
                shutil.rmtree(self.here)
                make(self.here)
                change()
                self.refused(words)

    def pack(self, root):
        """The shader step as Meson writes it when it needs a program of the build: wrapped, with the packer's path."""
        rules, packer = root / BUILD / 'build.ninja', root / BUILD / 'tools' / 'spirv-pack.exe'
        text = rules.read_text(encoding='utf-8')
        plain = re.search(r'^build ' + re.escape(seed.STAMP) + r':.*\n COMMAND = (.*)$', text, re.M)
        words = [word for word in re.findall(r'"([^"]*)"', plain[1])] + ['-packer', packer.as_posix()]
        wrapped = root / BUILD / 'step.dat'
        wrapped.write_bytes(pickle.dumps(types.SimpleNamespace(cmd_args=words)))
        line = f'"{words[0]}" "-m" "mesonbuild.mesonmain" "--internal" "exe" "--unpickle" "{wrapped}"'
        rules.write_text(text.replace(plain[1], line), encoding='utf-8', newline='\n')
        return packer

    def test_a_step_that_packs_the_shaders(self):
        """Meson wraps it, and each tree has a packer of its own: the one here is built first, the one there may be any."""
        for root in (self.here, self.there):
            packer = self.pack(root)
        packer.parent.mkdir()
        packer.write_bytes(b'theirs')
        os.utime(packer, (time.time() - 3600,) * 2)
        asked, run = [], subprocess.run

        def ninja(command, **options):
            if command[0] != 'ninja':
                return run(command, **options)
            asked.append(command)
            if len(asked) > 1:
                (self.here / BUILD / 'tools').mkdir()
                (self.here / BUILD / 'tools' / 'spirv-pack.exe').write_bytes(b'ours')
            return subprocess.CompletedProcess(command, 0 if len(asked) > 1 else 1, 'no compiler here')
        with mock.patch.object(seed.subprocess, 'run', ninja):
            self.refused('packs the shaders is not built here .*no compiler here')
            self.assertEqual(self.take(), len(EVERY))
        self.assertEqual(asked[0], ['ninja', '-C', str(self.here / BUILD), 'tools/spirv-pack.exe'])
        # A packer that is newer than the other tree's headers: they were made by another one.
        os.utime(packer)
        for path in (self.here / SHADERS).glob('*'):
            path.unlink()
        (self.here / BUILD / seed.MARK).unlink()
        with mock.patch.object(seed.subprocess, 'run', ninja):
            self.refused('no shader has the same inputs')
        (self.here / BUILD / 'step.dat').write_bytes(b'something else')
        self.refused("Meson's file with the command")

    def test_what_is_missing_is_compiled(self):
        (self.there / SHADERS / 'water.spv').unlink()
        (self.there / SHADERS / 'sky.d').unlink()
        (self.there / SHADERS / 'scaler.d').write_bytes(b'')
        (self.there / 'src/dxvk/shaders/rtx/pass/light/light.h').unlink()
        self.refused('no shader has the same inputs')
        self.assertEqual(self.left(), EVERY)
        shutil.copyfile(self.model / SHADERS / 'water.spv', self.there / SHADERS / 'water.spv')
        os.utime(self.there / SHADERS / 'water.spv', (time.time() - 1800,) * 2)
        self.assertEqual(self.take(), 1)
        self.assertEqual(self.taken(), {'water'})

    def test_an_input_that_is_missing_here(self):
        self.change(self.here, 'src/dxvk/shaders/rtx/pass/water/water.comp.slang', 'water\n')
        (self.here / 'src/dxvk/shaders/numos_shim/shim.h').unlink()
        self.assertEqual(self.take(), 4)
        self.assertEqual(self.left(), {'water'})
        self.assertEqual(self.log[0], 'left to the compiler, 1 shader: an input differs, such as '
                                      'src/dxvk/shaders/rtx/pass/water/water.comp.slang')
        self.change(self.here, 'src/dxvk/shaders/rtx/pass/water/water.comp.slang',
                    FILES['src/dxvk/shaders/rtx/pass/water/water.comp.slang'])
        with self.assertRaisesRegex(seed.NothingTaken, 'no shader has the same inputs'):
            self.take()
        self.assertIn('an input is missing here, such as src/dxvk/shaders/numos_shim/shim.h', self.log[-1])

    def test_names_in_both_spellings_of_a_drive(self):
        text = 'H\\:/a\\ b/out\\\\x.spv: H\\:\\\\a\\ b\\\\src\\\\x.slang H:/a\\ b/src/$$y.h \\\n K\\:/other/z.h\r\n'
        made, names = seed.names_in(text)
        self.assertEqual(made, 'H:/a b/out\\x.spv')
        self.assertEqual(names, ['H:\\a b\\src\\x.slang', 'H:/a b/src/$y.h', 'K:/other/z.h'])
        self.assertEqual([seed.moved(name, 'H:/a b', 'K:/new/tree') for name in names],
                         ['K:\\new\\tree\\src\\x.slang', 'K:/new/tree/src/$y.h', None])
        self.assertIsNone(seed.moved('H:/a bc/x.h', 'H:/a b', 'K:/new'))
        self.assertEqual(seed.spelled('K:\\new tree\\$y.h'), 'K\\:\\\\new\\ tree\\\\$$y.h')
        self.assertEqual(seed.names_in(''), (None, []))

    @unittest.skipUnless(os.name == 'nt', 'a drive in a name')
    def test_a_list_with_plain_drives_is_read_and_written_as_the_fork_reads_it(self):
        path = self.there / SHADERS / 'water.d'
        path.write_text(path.read_text(encoding='utf-8').replace('\\:', ':'), encoding='utf-8', newline='')
        os.utime(path, (time.time() - 1800,) * 2)
        self.assertEqual(self.take(), 5)
        self.assertEqual(self.left(), set())

    def test_a_list_that_follows_another_tree_is_not_trusted(self):
        # The copied shaders of 2026-12-30: their lists still named the first tree, so no edit in their own was noticed.
        for name in ('sky.d', 'water.d'):
            path = self.there / SHADERS / name
            path.write_text(path.read_text(encoding='utf-8').replace('there', 'third'), encoding='utf-8', newline='')
        age(self.there, 1800, SHADERS)
        self.assertEqual(self.take(), 3)
        self.assertEqual(self.left(), {'sky', 'water'})
        self.assertIn('its list names files of another folder', ' '.join(self.log))

    def test_an_output_older_than_its_input_there_is_not_trusted(self):
        shim = 'src/dxvk/shaders/numos_shim/shim.h'
        self.change(self.there, shim, FILES[shim], keep_time=False)
        self.assertEqual(self.take(), 4)
        self.assertEqual(self.left(), {'water'})
        self.assertIn('an input or a compiler is newer than it there', ' '.join(self.log))

    def test_outputs_of_a_build_that_still_runs_are_left(self):
        with mock.patch.object(seed, 'SETTLE', 3600):       # half an hour old, and not old enough
            self.refused('no shader has the same inputs')
        self.assertIn('just written there', ' '.join(self.log))

    def test_a_new_file_that_the_compiler_would_find_first(self):
        self.change(self.here, 'src/dxvk/shaders/rtx/pass/sky/numos/host.slangh', 'another sky\n')
        self.assertEqual(self.take(), 4)
        self.assertEqual(self.left(), {'sky'})
        self.assertIn('only this tree has a file with the name of an input', ' '.join(self.log))

    def test_one_different_byte_in_the_sample_and_nothing_is_taken(self):
        # A compiler that writes its place into the code: equal inputs, and still not what this tree would make.
        for root in (self.there, self.here):
            self.change(root, 'external/slang/writes_its_place.dll')
        shutil.rmtree(self.there / SHADERS)
        build(self.there)
        age(self.there, 1800, SHADERS)
        self.refused('came out different here', sample=5)
        self.assertEqual(self.left(), EVERY)

    def test_a_sample_that_does_not_compile_takes_nothing(self):
        for root in (self.there, self.here):
            self.change(root, SCRIPTS[1], 'def main(*what):\n    raise OSError("no")\n')
        self.refused('does not compile here', sample=5)

    def test_trees_it_does_not_know(self):
        def without(name):
            (self.there / name).unlink()

        def configured(text):
            (self.there / BUILD / 'build.ninja').write_text(text, encoding='utf-8')

        def another_script():
            for root in (self.there, self.here):
                self.change(root, SCRIPTS[0], SCRIPT.replace('if len(tasks):', 'for _ in [1]:'))
        for words, change in (
                ('is no configured Ninja build', lambda: without(f'{BUILD}/build.ninja')),
                ('no shader step of the known form', lambda: configured('rule x\n')),
                ('are not completely built', lambda: without(f'{BUILD}/{seed.STAMP}')),
                ('was configured as another folder', lambda: configured(rules(self.model))),
                ('was configured as another folder, which is gone', lambda: configured(rules(self.root / 'gone'))),
                ('another form', another_script)):
            with self.subTest(words):
                shutil.rmtree(self.there)
                shutil.rmtree(self.here)
                shutil.copytree(self.model, self.there)
                make(self.here)
                (self.there / BUILD / 'build.ninja').write_text(rules(self.there), encoding='utf-8')
                change()
                self.refused(words)
        shutil.rmtree(self.there)
        with self.assertRaisesRegex(seed.NothingTaken, 'the same tree'):
            seed.take(self.here, self.here, BUILD)

    @unittest.skipUnless(os.name == 'nt', 'directory junctions need Windows')
    def test_trees_given_by_another_path(self):
        # Old work trees are moved to another drive and stay reachable where they were.
        import _winapi
        for name in ('there', 'here'):
            _winapi.CreateJunction(str(getattr(self, name)), str(self.root / ('by ' + name)))
        count = seed.take(self.root / 'by here', self.root / 'by there', BUILD, 1, 1, None, self.root / 'scratch',
                          self.log.append)
        self.assertEqual(count, 5)
        self.assertEqual(self.left(), set())
        self.assertNotIn(b'by ', b''.join(path.read_bytes() for path in (self.here / SHADERS).glob('*.d')))

    def test_an_existing_tree_keeps_what_is_current(self):
        build(self.here)
        self.assertEqual(self.take(), 0)
        self.assertEqual(self.log, ['every shader is up to date here'])
        # Back to a source the other tree has compiled: taken over beside the shaders built here.
        light = 'src/dxvk/shaders/rtx/pass/light/light.h'
        self.change(self.here, light, FILES[light], keep_time=False)
        time.sleep(0.02)
        self.assertEqual(self.take(), 2)
        self.assertEqual(self.left(), set())
        self.assertEqual(set(seed.read_mark(self.here / BUILD)), {'light_near', 'light_far'})

    def test_undo_deletes_what_is_still_the_other_trees(self):
        self.take()
        self.assertEqual(set(seed.read_mark(self.here / BUILD)), EVERY)
        self.change(self.here, 'src/dxvk/shaders/rtx/pass/water/water.comp.slang', 'another water\n', keep_time=False)
        build(self.here)      # compiles the water here
        self.assertEqual(seed.undo(self.here, BUILD, self.log.append), 4)
        self.assertEqual(self.taken(), {'water'})
        self.assertEqual({path.stem for path in (self.here / SHADERS).iterdir()}, {'water'})
        self.assertEqual(self.left(), EVERY - {'water'})
        self.assertFalse((self.here / BUILD / seed.MARK).exists())
        self.assertEqual(seed.undo(self.here, BUILD, self.log.append), 0)

    def test_the_command_says_what_it_did(self):
        self.quick.stop()

        def run(*words):
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = seed.main([str(self.here), *words])
            return code, out.getvalue()
        self.assertRegex(run('--status')[1], 'no shader of .* came from another tree')
        code, text = run('--from', str(self.there), '--sample', '1')
        self.assertEqual(code, 0, text)
        self.assertIn('5 shaders taken over', text)
        self.assertIn('5 shaders of', run('--status')[1])
        self.assertIn('deleted 5 shaders', run('--undo')[1])
        code, text = run('--from', str(self.root / 'nowhere'))
        self.assertEqual(code, seed.EXIT_NOTHING)
        self.assertIn('nothing taken over', text)
        with self.assertRaises(SystemExit), contextlib.redirect_stderr(io.StringIO()):
            run('--from', str(self.there), '--sample', '0')     # never without a comparison

    @unittest.skipUnless(os.environ.get('NL_RUNTIME_TREE'), 'set NL_RUNTIME_TREE to a built tree of the runtime fork')
    def test_the_forks_own_script_answers(self):
        self.quick.stop()
        tree = seed.Tree(Path(os.environ['NL_RUNTIME_TREE']), BUILD)
        arguments = list(tree.arguments)
        arguments[arguments.index('-output') + 1] = str(self.root)
        shaders = seed.ask(tree, str(self.root), [*arguments, '-force'])['shaders']
        self.assertEqual(set(shaders), {path.stem for path in Path(tree.output).glob('*.d')})


class BuildScriptTests(unittest.TestCase):
    SCRIPT = REPO / 'runtime' / 'build_runtime.ps1'

    def test_the_order_of_the_steps(self):
        text = self.SCRIPT.read_text(encoding='utf-8')
        take, undo = text.index('--from $ShadersFrom'), text.index('python -I @seed --undo')
        for before in ("$problems) { throw", 'Expected a Release/Ninja build', 'setup --reconfigure'):
            self.assertLess(text.index(before), take, before)
        for after in ("'src\\dxvk\\_built_shaders.txt') -ErrorAction", 'mesonmain compile'):
            self.assertGreater(text.index(after), undo, after)
        # Without -NoImport nothing is taken over, and what an earlier build took over is deleted.
        self.assertRegex(text[take:undo], r'\} elseif \(-not \$NoImport\) \{')

    def test_the_packages_workflow_compiles_every_shader(self):
        text = (REPO / '.github' / 'workflows' / 'package.yml').read_text(encoding='utf-8')
        self.assertIn('build_runtime.ps1', text)
        self.assertNotRegex(text, re.compile('shadersfrom|seed_shaders', re.I))

    @unittest.skipUnless(os.name == 'nt' and shutil.which('powershell'), 'Windows PowerShell is not installed')
    def test_it_refuses_the_option_before_it_does_anything(self):
        calls = '; '.join(f"try {{ & '{self.SCRIPT}' -Fork nowhere {words} }} catch {{ \"$_\" }}" for words in (
            "-ShadersFrom '.'", "-ShadersFrom '.' -NoImport -Verify", "-ShadersFrom nowhere -NoImport"))
        done = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', calls], cwd=REPO,
                              capture_output=True, text=True, timeout=120)
        lines = done.stdout.strip().splitlines()
        self.assertEqual(len(lines), 3, done.stdout + done.stderr)
        self.assertIn('-NoImport only', lines[0])
        self.assertIn('-Verify builds nothing', lines[1])
        self.assertIn('there is no folder nowhere', lines[2])


if __name__ == '__main__':
    unittest.main()
