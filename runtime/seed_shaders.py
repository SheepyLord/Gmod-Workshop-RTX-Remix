"""Takes over the compiled shaders of another built tree of the runtime fork that would come out the same in this one,
so that the first build of a new tree compiles only the shaders that differ. The 744 shaders are most of such a build.
runtime/build_runtime.ps1 -ShadersFrom runs it; see seed_shaders.py.md.

  python runtime/seed_shaders.py <tree> --from <other built tree> [--build _CompRelease_x64] [--sample 8] [--jobs 8]
  python runtime/seed_shaders.py <tree> --undo      delete what was taken over, so that the tree compiles it itself
  python runtime/seed_shaders.py <tree> --status

A shader is taken only when every file it was made from has the same bytes in both trees and the compilers, the
scripts and their arguments are the same. A few of them are compiled here first and compared byte for byte; one
difference, and nothing is taken. Whatever is not taken is compiled by the build as always.

Exit: 0 done; 3 nothing was taken over, with the reason: the build compiles its shaders itself; 2 wrong arguments.
"""
from __future__ import annotations

import argparse
import ast
import collections
import hashlib
import json
import os
import pickle
import random
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SHADERS = 'src/dxvk/rtx_shaders'                 # in the build folder: name.spv, name.h and name.d of every shader
STAMP = 'src/dxvk/_built_shaders.txt'            # the Ninja step that compiles them
HOST_HEADERS = 'src/dxvk/_numos_host_headers.txt'  # the step that writes headers most shaders include
SCRIPT = 'compile_shaders.py'
MARK = 'seeded_shaders.json'                     # in the build folder: which shaders came from another tree
PROGRAMS = ('-glslang', '-slangc', '-spirvval')
PACKER = '-packer'                               # packs the shaders for their C++ headers (ADR 0750). Each tree builds its own
WITH_VALUE = (*PROGRAMS, PACKER, '-input', '-I', '-include', '-output')
EXIT_NOTHING = 3
SETTLE = 5                                       # seconds an output of the other tree has to have been left alone
CLOCK_LAG = 0.02                                 # seconds that the times of files can be behind the clock (Windows)


class NothingTaken(Exception):
    """Why no shader is taken over. It is no error: the build compiles all of them, as without this script."""


# ---- dependency files ----
def names_in(text):
    """(target, names) of a compiler's dependency file, 'target: name name'. As in make, a backslash stands before each
    backslash, space and colon of a name; a drive's colon is also understood without one (H:/x)."""
    words = re.findall(r'(?:\\.|[^\\\s])+', re.sub(r'\\\r?\n', ' ', text))
    at = next((i for i, word in enumerate(words) if re.search(r'(?<!\\):$', word)), None)
    if at is None:
        return None, []

    def plain(word):
        return re.sub(r'\\(.)|\$\$', lambda m: m[1] or '$', word)
    return plain(words[at][:-1]), [plain(word) for word in words[at + 1:]]


def spelled(name):
    """A name as the compilers write it in a dependency file."""
    return re.sub(r'([\\: ])', r'\\\1', name.replace('$', '$$'))


def moved(name, old, new):
    """`name`, which lies below the folder `old`, in the folder `new`: the slashes stay as the compiler wrote them.
    None when it lies elsewhere. Both folders are given with forward slashes."""
    if os.path.normcase(name[:len(old) + 1]).replace('\\', '/') != os.path.normcase(old + '/').replace('\\', '/'):
        return None
    return (new.replace('/', '\\') if '\\' in name[:len(old)] else new) + name[len(old):]


# ---- contents ----
class Contents:
    """The SHA-256 of files, each read once."""

    def __init__(self):
        self.known, self.lock = {}, threading.Lock()

    def of(self, path):
        """The file's digest, or None when it is not there."""
        key = os.path.normcase(os.path.abspath(path))
        if key not in self.known:
            digest = hashlib.sha256()
            try:
                with open(path, 'rb') as handle:
                    for block in iter(lambda: handle.read(1 << 20), b''):
                        digest.update(block)
                found = digest.hexdigest()
            except OSError:
                found = None
            with self.lock:
                self.known[key] = found
        return self.known[key]

    def program(self, path):
        """A compiler with every library and module beside it: slangc.exe itself is a small front of slang.dll."""
        folder = os.path.dirname(os.path.abspath(path))
        files = sorted(os.path.relpath(os.path.join(top, name), folder) for top, _, names in os.walk(folder)
                       for name in names if not name.startswith('.') and not name.lower().endswith('.txt'))
        with ThreadPoolExecutor(8) as pool:
            digests = list(pool.map(lambda name: self.of(os.path.join(folder, name)), files))
        if os.path.basename(path) not in files or None in digests:
            return None
        return hashlib.sha256(repr([os.path.basename(path).lower(), *zip(files, digests)]).encode()).hexdigest()


# ---- a tree and its shader step ----
class Tree:
    """A source tree of the fork with a configured build folder, and the shader step as its build.ninja states it."""

    def __init__(self, root, build):
        self.root, self.build = Path(os.path.abspath(root)), Path(os.path.abspath(root)) / build
        rules = self.build / 'build.ninja'
        if not rules.is_file():
            raise NothingTaken(f'{self.build} is no configured Ninja build folder')
        self.rules = rules.read_text(encoding='utf-8')
        command = self.command(STAMP)
        if not command or len(command) < 3 or os.path.basename(command[1]) != SCRIPT:
            raise NothingTaken(f'{rules} has no shader step of the known form ({STAMP}, {SCRIPT})')
        self.python, self.script, self.arguments = command[0], command[1], command[2:]
        # Where the tree lay when it was configured, as the compilers were told: every name they wrote starts with it.
        self.place = os.path.dirname(os.path.dirname(self.script)).replace('\\', '/')
        try:
            if not os.path.samefile(self.place, self.root):
                raise NothingTaken(f'{self.root} was configured as another folder ({self.place})')
        except OSError:
            raise NothingTaken(f'{self.root} was configured as another folder, which is gone ({self.place})') from None
        values = collections.defaultdict(list)
        for option, value in zip(self.arguments, self.arguments[1:]):
            if option in WITH_VALUE:
                values[option].append(value)
        if any(len(values[option]) != 1 for option in ('-output', *PROGRAMS)):
            raise NothingTaken(f'{rules}: the shader step does not name its compilers and its output folder once')
        self.output, self.programs = values['-output'][0], {option: values[option][0] for option in PROGRAMS}
        self.packer = values[PACKER][0] if values[PACKER] else None
        self.includes = [*values['-I'], *values['-include'], *values['-input']]
        if self.inside(self.output) != f'{build}/{SHADERS}':
            raise NothingTaken(f'{rules}: the shaders go to {self.output}, not to {SHADERS}')
        if '-debug' in self.arguments:
            raise NothingTaken(f'{self.build} is no Release build')

    def command(self, output):
        """The words of the command that makes `output`, or None."""
        found = re.search(r'^build ' + re.escape(output) + r':[^\n]*\n((?:[ \t]+[^\n]*\n?)*)', self.rules, re.M)
        line = found and re.search(r'^\s+COMMAND = (.*)$', found[1], re.M)
        if not line:
            return None
        text = re.sub(r'\$([$: ])', r'\1', line[1])     # Ninja's own escapes
        words = [quoted or bare for quoted, bare in re.findall(r'"([^"]*)"|(\S+)', text)]
        if '--unpickle' not in words:
            return words
        # A step that needs a program of the build runs through Meson, which has the command in a file of its own.
        try:
            with open(words[words.index('--unpickle') + 1], 'rb') as handle:
                return list(pickle.load(handle).cmd_args)
        except (ImportError, AttributeError, IndexError, OSError, pickle.UnpicklingError) as error:
            raise NothingTaken(f"Meson's file with the command for {output} cannot be read ({error!r})") from None

    def inside(self, name):
        """A name's place in the tree, with forward slashes, or None when it lies elsewhere."""
        found = moved(os.path.normpath(name).replace('\\', '/'), self.place, '')
        return found[1:] if found else None

    def step(self, contents):
        """Everything besides the shader sources that decides what a shader compiles to: the arguments, with the
        tree as '<tree>', the compilers and the scripts by their contents, and the Python that runs them."""
        words, before = [os.path.normcase(os.path.normpath(self.python))], ''
        for word in self.arguments:
            if before in PROGRAMS:
                words.append(contents.program(word) or f'no program at {word}')
            else:
                words.append(moved(word.replace('\\', '/'), self.place, '<tree>') or word)
            before = word
        folder = os.path.dirname(self.script)
        with open(self.script, encoding='utf-8') as handle:
            source = ast.parse(handle.read())
        beside = {SCRIPT}
        for node in ast.walk(source):                   # the scripts beside it that it imports or names
            if isinstance(node, ast.Import):
                beside |= {alias.name + '.py' for alias in node.names}
            elif isinstance(node, ast.ImportFrom) and node.module:
                beside.add(node.module + '.py')
            elif isinstance(node, ast.Constant) and isinstance(node.value, str) and node.value.endswith('.py'):
                beside.add(os.path.basename(node.value))
        scripts = [(name, contents.of(os.path.join(folder, name))) for name in sorted(beside)]
        return {'the arguments': words, 'the scripts': [pair for pair in scripts if pair[1]]}

    def newest_tool(self):
        """The time the fork's script compares outputs with: a newer compiler or script makes it compile everything."""
        folder = os.path.dirname(self.script)
        slangc = self.programs['-slangc']
        tools = [self.programs['-glslang'], slangc, os.path.join(os.path.dirname(slangc), 'slang.dll'), self.script,
                 os.path.join(folder, 'shader_xxd.py'), *([self.packer] if self.packer else [])]
        return max(os.stat(path).st_mtime_ns for path in tools if os.path.exists(path))

    def write_host_headers(self):
        """The headers most shaders include are written by a step of their own, only where their text changes."""
        command = self.command(HOST_HEADERS)
        if command:
            done = subprocess.run(command, cwd=self.build, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                  errors='replace')
            if done.returncode:
                raise NothingTaken(f'the step before the shaders failed here ({HOST_HEADERS}): {done.stdout[-500:]}')

    def build_packer(self):
        """The fork's script asks for the packer's age, and the sample is packed with it. It is this tree's own program, so
        its bytes say nothing: the headers of the sample do."""
        if not self.packer:
            return
        target = self.inside(self.packer)[len(self.build.name) + 1:]
        try:
            done = subprocess.run(['ninja', '-C', str(self.build), target], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  text=True, errors='replace')
            problem = done.stdout.strip()[-500:] if done.returncode else ''
        except OSError as error:
            problem = str(error)
        if not os.path.isfile(self.packer):
            raise NothingTaken(f'the program that packs the shaders is not built here ({target}): {problem}')

    def files_named(self, wanted, folders):
        """Every file below the include folders, and in the other `folders`, whose name is in `wanted`."""
        found, beside = set(), [(os.path.join(self.root, folder), False) for folder in folders]
        for path, deep in [(path, True) for path in self.includes] + beside:
            for top, below, names in os.walk(path):
                if not deep:
                    below.clear()
                below[:] = [name for name in below if name != '.git']
                for name in names:
                    if name.lower() in wanted:
                        place = self.inside(os.path.join(os.path.abspath(top), name))
                        if place:
                            found.add(place.lower())
        return found


# ---- the fork's own script, asked ----
def answer(request):
    """In a process of its own: runs the fork's compile_shaders.py up to where its list of tasks is complete, and
    answers with the shaders it would compile, or compiles the requested ones. So the commands are the fork's own."""
    script = request['script']
    with open(script, encoding='utf-8') as handle:
        body = ast.parse(handle.read(), script).body
    end = next((i for i, node in enumerate(body) if isinstance(node, ast.If) and any(
        isinstance(part, ast.Name) and part.id == 'tasks' for part in ast.walk(node.test))), None)
    if end is None:
        return {'error': f'{SCRIPT} has another form: the end of its list of tasks was not found'}
    sys.argv = [script, *request['arguments']]
    sys.path.insert(0, os.path.dirname(script))
    space = {'__name__': 'shader_tasks', '__file__': script}
    exec(compile(ast.Module(body[:end], []), script, 'exec'), space)
    tasks = {os.path.splitext(os.path.basename(task.outputs[0]))[0]: task for task in space['tasks']}
    if request.get('compile') is None:
        return {'shaders': {name: [os.path.basename(path) for path in task.outputs] for name, task in tasks.items()}}
    missing = [name for name in request['compile'] if name not in tasks]
    if missing:
        return {'error': f'{SCRIPT} has no shader {missing[0]}'}
    with ThreadPoolExecutor(request['jobs']) as pool:
        done = list(pool.map(lambda name: tasks[name].build(), request['compile']))
    return {'compiled': {name: [result[0], result[1][-800:]] for name, result in zip(request['compile'], done)}}


def ask(tree, scratch, arguments, **more):
    question = os.path.join(scratch, 'question.json')
    with open(question, 'w', encoding='utf-8') as handle:
        json.dump({'script': tree.script, 'arguments': arguments, **more}, handle)
    done = subprocess.run([sys.executable, '-I', '-B', os.path.abspath(__file__), '--answer', question], cwd=tree.build,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace')
    try:
        with open(question + '.answer', encoding='utf-8') as handle:
            found = json.load(handle)
    except (OSError, ValueError):
        found = {'error': f'{SCRIPT} could not be asked (exit {done.returncode}): {done.stdout.strip()[-800:]}'}
    if 'error' in found:
        raise NothingTaken(found['error'])
    return found


def to_compile(tree, scratch):
    """{shader: its output files} of every shader the build would compile now."""
    return ask(tree, scratch, tree.arguments)['shaders']


# ---- which shaders would come out the same ----
def time_of(path):
    try:
        return os.stat(path).st_mtime_ns
    except OSError:
        return None


class Judge:
    """Says of each shader why it is not taken over, or notes what it was made from."""

    def __init__(self, tree, other, contents, now):
        self.tree, self.other, self.contents, self.now = tree, other, contents, now
        self.inputs, self.tools = {}, other.newest_tool()
        self.places, self.found = {}, {}     # some 500 files, each named by hundreds of shaders: looked at once

    def place_there(self, name):
        if name not in self.places:
            self.places[name] = self.other.inside(name)
        return self.places[name]

    def compared(self, place):
        """(why this input stands in the way or None, its time in the other tree)."""
        if place not in self.found:
            here, there = os.path.join(self.tree.root, place), os.path.join(self.other.root, place)
            age, reason = time_of(there), None
            if age is None:
                reason = 'an input is gone there'
            elif self.contents.of(here) is None:
                reason = 'an input is missing here'
            elif self.contents.of(here) != self.contents.of(there):
                reason = 'an input differs'
            elif time_of(here) > self.now:
                reason = 'an input here has a time to come'
            self.found[place] = (reason, age or 0)
        return self.found[place]

    def refuses(self, shader, outputs):
        """The reason, in words that group well, and an example; or None after noting the shader's inputs."""
        ages = [time_of(os.path.join(self.other.output, name)) for name in outputs]
        if None in ages:
            return 'not compiled there', shader
        if self.now - max(ages) < SETTLE * 10 ** 9:
            return 'just written there', shader
        with open(os.path.join(self.other.output, shader + '.d'), encoding='utf-8') as handle:
            _, names = names_in(handle.read())
        if not names:
            return 'its list of inputs cannot be read', shader
        places = [self.place_there(name) for name in names]
        if None in places:
            return 'its list names files of another folder', names[places.index(None)]
        # What the fork's script asks too: an output older than an input belongs to an earlier state of that tree.
        if max(self.tools, *(self.compared(place)[1] for place in places)) > min(ages):
            return 'an input or a compiler is newer than it there', shader
        for place in places:
            if self.compared(place)[0]:
                return self.compared(place)[0], place
        self.inputs[shader] = places
        return None

    def shadowed(self):
        """A file that only this tree has can take the place of an input: the compiler takes the first of that name in
        its include folders. {shader: that file} for every shader with an input of such a name."""
        wanted = {os.path.basename(place).lower() for places in self.inputs.values() for place in places}
        folders = {os.path.dirname(place) for places in self.inputs.values() for place in places}
        new = self.tree.files_named(wanted, folders) - self.other.files_named(wanted, folders)
        names = {os.path.basename(place): place for place in new}
        found = {}
        for shader, places in self.inputs.items():
            hit = next((names[n] for n in (os.path.basename(place).lower() for place in places) if n in names), None)
            if hit:
                found[shader] = hit
        return found


def choose(inputs, count, chance):
    """`count` shaders to compile here, of different source files as long as there are any."""
    by_source = collections.defaultdict(list)
    for shader, places in sorted(inputs.items()):
        by_source[places[0]].append(shader)
    for shaders in by_source.values():
        chance.shuffle(shaders)
    chosen = []
    while len(chosen) < min(count, len(inputs)):
        sources = [source for source in sorted(by_source) if by_source[source]]
        chance.shuffle(sources)
        chosen += [by_source[source].pop() for source in sources[:count - len(chosen)]]
    return chosen


def compile_sample(tree, other, sample, outputs, jobs, scratch):
    """Compiles the sample with this tree's sources and compilers and compares it with the other tree's outputs, byte
    for byte, and its list of inputs name for name."""
    arguments = list(tree.arguments)
    arguments[arguments.index('-output') + 1] = scratch.replace('\\', '/')
    done = ask(tree, scratch, [*arguments, '-force'], compile=sample, jobs=max(1, min(jobs, len(sample))))['compiled']
    for shader in sample:
        if done[shader][0]:
            raise NothingTaken(f'{shader} does not compile here (exit {done[shader][0]}): {done[shader][1]}')
        for name in outputs[shader]:
            here, there = Path(scratch, name), Path(other.output, name)
            if name.endswith('.d'):
                theirs = [moved(n, other.place, tree.place) for n in names_in(there.read_text(encoding='utf-8'))[1]]
                same = names_in(here.read_text(encoding='utf-8'))[1] == theirs
            else:
                same = here.read_bytes() == there.read_bytes()
            if not same:
                raise NothingTaken(f'{name} came out different here, though its inputs are the same')


def bring(tree, other, shader, outputs, folder, now):
    """Copies one shader's files into `folder` with the time of now, its list of inputs naming this tree. Returns
    (file, SHA-256) of its code."""
    code = min((name for name in outputs if not name.endswith('.d')), key=lambda name: not name.endswith('.spv'))
    digest = None
    for name in outputs:
        source, target = os.path.join(other.output, name), os.path.join(folder, name)
        before = os.stat(source)
        with open(source, 'rb') as handle:
            data = handle.read()
        after = os.stat(source)
        if (before.st_size, before.st_mtime_ns) != (after.st_size, after.st_mtime_ns) or len(data) != after.st_size:
            raise NothingTaken(f'{name} changed there while it was read: a build runs in {other.root}')
        if name.endswith('.d'):
            text = data.decode('utf-8')
            made, names = names_in(text)
            words = [moved(word, other.place, tree.place) for word in (made, *names)]
            if None in words:
                raise NothingTaken(f'{name} names a file outside {other.root}')
            end = text[len(text.rstrip()):]          # each compiler has its own end of a line
            text = spelled(words[0]) + ': ' + ' '.join(map(spelled, words[1:])) + end
            data = text.encode('utf-8')
            if names_in(text) != (words[0], words[1:]):
                raise NothingTaken(f'{name} could not be written for this tree')
        elif name == code:
            digest = hashlib.sha256(data).hexdigest()
        with open(target, 'wb') as handle:
            handle.write(data)
        os.utime(target, ns=(now, now))
    return code, digest


# ---- the commands ----
def counted(shaders):
    return f'{len(shaders)} shader{"" if len(shaders) == 1 else "s"}'


def read_mark(build):
    try:
        with open(Path(build) / MARK, encoding='utf-8') as handle:
            return json.load(handle)['shaders']
    except FileNotFoundError:
        return {}


def write_mark(build, shaders):
    path = Path(build) / MARK
    about = ('Shaders that runtime/seed_shaders.py took over from another tree. A d3d9.dll made of them is not stored: '
             'an importing build compiles them here first (--undo).')
    text = json.dumps({'schema': 1, 'about': about, 'shaders': shaders}, indent=1)
    path.with_name(MARK + '.tmp').write_text(text, encoding='utf-8')
    os.replace(path.with_name(MARK + '.tmp'), path)


def take(root, source, build, sample=8, jobs=8, chance=None, scratch=None, log=print):
    """Takes over what would come out the same. Returns the number of shaders; raises NothingTaken with the reason."""
    began = time.monotonic()
    tree, other = Tree(root, build), Tree(source, build)
    if os.path.samefile(tree.root, other.root):
        raise NothingTaken('both folders are the same tree')
    if not (other.build / STAMP).is_file():
        raise NothingTaken(f'the shaders of {other.root} are not completely built ({STAMP} is missing)')
    contents = Contents()
    here, there = tree.step(contents), other.step(contents)
    for what in here:
        if here[what] != there[what]:
            pairs = [(a, b) for a, b in zip(here[what], there[what]) if a != b] or [(len(here[what]), len(there[what]))]
            raise NothingTaken(f'{what} of the shader step differ: {pairs[0][0]} here, {pairs[0][1]} there')
    tree.write_host_headers()
    tree.build_packer()
    # From here on an edit in this tree is newer than what is taken over, so the build compiles that shader again. The
    # headers just written stay older.
    time.sleep(2 * CLOCK_LAG)
    now = (time.time_ns() - int(CLOCK_LAG * 10 ** 9)) // 100 * 100
    base = Path(scratch or REPO / 'out' / 'tmp')
    base.mkdir(parents=True, exist_ok=True)
    work, staging = tempfile.mkdtemp(prefix='shaders-', dir=base), tree.output + '.taking'
    try:
        needed = to_compile(tree, work)
        if not needed:
            log('every shader is up to date here')
            return 0
        judge, left = Judge(tree, other, contents, now), collections.defaultdict(list)
        for shader, outputs in sorted(needed.items()):
            reason = judge.refuses(shader, outputs)
            if reason:
                left[reason[0]].append((shader, reason[1]))
        for shader, place in judge.shadowed().items():
            left['only this tree has a file with the name of an input'].append((shader, place))
            del judge.inputs[shader]
        for reason, shaders in sorted(left.items(), key=lambda item: -len(item[1])):
            example = '' if shaders[0][0] == shaders[0][1] else f', such as {shaders[0][1]}'
            log(f'left to the compiler, {counted(shaders)}: {reason}{example}')
        taken = {shader: needed[shader] for shader in judge.inputs}
        if not taken:
            raise NothingTaken('no shader has the same inputs in both trees')
        # Copied beside the output folder while a few are compiled; moved into it only when those came out the same.
        shutil.rmtree(staging, ignore_errors=True)
        os.makedirs(staging)
        chosen = choose(judge.inputs, sample, chance or random.SystemRandom())
        with ThreadPoolExecutor(12) as pool:
            check = pool.submit(compile_sample, tree, other, chosen, needed, jobs, work)
            copies = [pool.submit(bring, tree, other, *item, staging, now) for item in taken.items()]
            try:
                check.result()
                codes = dict(zip(taken, (copy.result() for copy in copies)))
            except BaseException:
                for copy in copies:
                    copy.cancel()
                raise
        log(f'compiled {len(chosen)} of them here, the same bytes: {", ".join(chosen)}')
        write_mark(tree.build, read_mark(tree.build) | {
            shader: {'file': name, 'sha256': digest} for shader, (name, digest) in codes.items()})
        for outputs in taken.values():
            for name in sorted(outputs, key=lambda name: name.endswith('.d')):  # last: without it a shader is compiled
                os.replace(os.path.join(staging, name), os.path.join(tree.output, name))
        rest = to_compile(tree, work)       # asked again, so that the numbers are what the build will do
        kept = set(taken) - set(rest)
        log(f'{counted(kept)} taken over from {other.root} in {time.monotonic() - began:.0f} s, '
            f'{len(rest)} left for the build to compile')
        return len(kept)
    finally:
        shutil.rmtree(staging, ignore_errors=True)
        shutil.rmtree(work, ignore_errors=True)


def undo(root, build, log=print):
    """Deletes every shader that was taken over and is still the other tree's, so that the build compiles it here."""
    folder = Path(root) / build
    shaders, gone, contents = read_mark(folder), [], Contents()
    for shader, code in shaders.items():
        path = folder / SHADERS / code['file']
        if contents.of(path) == code['sha256']:
            for ending in ('.d', '.spv', '.h'):
                path.with_name(shader + ending).unlink(missing_ok=True)
            gone.append(shader)
    (folder / MARK).unlink(missing_ok=True)
    if shaders:
        log(f'deleted {counted(gone)} of another tree: this one compiles them itself')
    return len(gone)


def main(argv=None):
    if argv is None:
        argv = sys.argv[1:]
    if argv[:1] == ['--answer']:
        with open(argv[1], encoding='utf-8') as handle:
            found = answer(json.load(handle))
        with open(argv[1] + '.answer', 'w', encoding='utf-8') as handle:
            json.dump(found, handle)
        return 0
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('tree', type=Path, help='the source tree that is about to be built, already configured')
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument('--from', dest='source', type=Path, metavar='TREE', help='another tree of the fork, built')
    action.add_argument('--undo', action='store_true', help='delete the shaders that were taken over')
    action.add_argument('--status', action='store_true', help='say how many shaders came from another tree')
    parser.add_argument('--build', default='_CompRelease_x64', help='the build folder in both trees')
    parser.add_argument('--sample', type=int, default=8, help='shaders compiled here to compare (default 8)')
    parser.add_argument('--jobs', type=int, default=8, help='how many of the sample are compiled at once (default 8)')
    args = parser.parse_args(argv)
    if args.sample < 1 or args.jobs < 1:
        parser.error('--sample and --jobs start at 1')

    def log(text):
        print(f'seed_shaders: {text}', flush=True)
    if args.undo:
        undo(args.tree, args.build, log)
        return 0
    if args.status:
        shaders = read_mark(args.tree / args.build)
        log(f'{counted(shaders) if shaders else "no shader"} of {args.tree} came from another tree')
        return 0
    try:
        take(args.tree, args.source, args.build, args.sample, args.jobs, log=log)
        return 0
    except NothingTaken as reason:
        log(f'nothing taken over: {reason}. The build compiles its shaders itself.')
    except OSError as error:
        # Every file is checked before it is moved into place, so what is there already is right; the rest is compiled.
        log(f'stopped by an error ({error}). The build compiles what is missing.')
    return EXIT_NOTHING


if __name__ == '__main__':
    sys.exit(main())
