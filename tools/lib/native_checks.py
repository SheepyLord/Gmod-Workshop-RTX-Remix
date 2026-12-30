"""The C++ side of tools/check.py: which registered tests a source file reaches, by ninja's and CTest's own records, and
the build and run of just those. See native_checks.py.md."""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import time
import xml.etree.ElementTree
from pathlib import Path

PRESET = 'win64-release'
# A change below one of these can change what the native build makes (documents aside).
SOURCES = ('loader/', 'engine_guard/', 'fs_accel/', 'glass/native/', 'vr/native/', 'third_party/lzma/', 'third_party/doctest/',
           'third_party/gmod/', 'third_party/jolt/', 'third_party/openvr/', 'third_party/remix/', 'CMakeLists.txt', 'CMakePresets.json',
           'packages/fixes/licenses/oversized-skinning/')
BINARY = re.compile(r'^build ([^|:]*?\.(?:exe|dll))\b[^:]*:', re.M | re.I)


class Native:
    """One checkout's Release build. `env` is an environment with the compiler, CMake and Ninja on its path."""

    def __init__(self, checkout, reach, env, say, preset=PRESET):
        self.checkout, self.reach, self.env, self.say = checkout, reach, env, say
        self.build = Path(checkout.root) / 'out' / 'build' / preset
        self.cache, self.headers = {}, None

    def program(self, name):
        path = shutil.which(name, path=next((v for k, v in self.env.items() if k.upper() == 'PATH'), ''))
        if not path:
            raise RuntimeError(f'{name} was not found: install the Visual Studio 2022 Build Tools with CMake and Ninja')
        return path

    def ask(self, name, *args):
        done = subprocess.run([self.program(name), *args], cwd=self.build, env=self.env, capture_output=True, text=True,
                              encoding='utf-8', errors='replace')
        if done.returncode:
            raise RuntimeError(f'{name} {" ".join(args)[:200]}: {(done.stderr or done.stdout).strip()[-800:]}')
        return done.stdout

    def configured(self):
        """A build folder that build.ps1 made and that trusts the development keys (not a release rehearsal)."""
        return (self.build / 'build.ninja').is_file() and not (self.build / 'release-trust-rehearsal.txt').exists()

    def configure(self):
        """The CMake call of tools/build.ps1."""
        launcher = (Path(__file__).resolve().parent / 'hidden_desktop_tests.cmake').as_posix()
        done = subprocess.run([self.program('cmake'), '--preset', PRESET, '-DNL_RELEASE_BUILD=OFF',
                               f'-DCMAKE_PROJECT_native_loader_INCLUDE={launcher}'], cwd=self.checkout.root, env=self.env,
                              capture_output=True, text=True, encoding='utf-8', errors='replace')
        if done.returncode:
            raise RuntimeError('CMake configure failed:\n' + (done.stdout + done.stderr)[-3000:])
        (self.build / 'release-trust-rehearsal.txt').unlink(missing_ok=True)

    def refresh(self):
        """Configures again where a CMake file changed since (ninja knows which ones it was made from); nothing otherwise."""
        self.ask('ninja', 'build.ninja')
        self.cache, self.headers = {}, None

    def tests(self) -> dict[str, list[str]]:
        """Each registered test's command, the hidden-desktop launcher before it left out."""
        found = {}
        for test in json.loads(self.ask('ctest', '--show-only=json-v1'))['tests']:
            command = [w.replace('\\', '/') for w in test.get('command', ())]
            if '--' in command and any(w.endswith('hidden_desktop.py') for w in command[:command.index('--')]):
                command = command[command.index('--') + 1:]
            found[test['name']] = command
        return found

    def binaries(self, command) -> list[str]:
        """The programs and libraries of the build a test's command names, one by one or by their folder.

        A script that finds them by itself is given only the checkout: then it is every one whose file name the script mentions.
        """
        if 'built' not in self.cache:
            text = (self.build / 'build.ninja').read_text(encoding='utf-8', errors='replace')
            self.cache['built'] = [m[1].replace('\\', '/').replace('$ ', ' ') for m in BINARY.finditer(text)]
        top, found = self.build.as_posix().lower() + '/', set()
        for word in command:
            if word.lower().startswith(top):
                place = word[len(top):].rstrip('/').lower()
                found |= {b for b in self.cache['built'] if b.lower() == place or os.path.dirname(b).lower() == place}
        if not found:
            scripts = [Path(w) for w in command if w.lower().endswith(('.ps1', '.py')) and os.path.isabs(w)]
            text = '\n'.join(p.read_text(encoding='utf-8', errors='replace') for p in scripts if p.is_file()).lower()
            found = {b for b in self.cache['built'] if os.path.basename(b).lower() in text}
        return sorted(found)

    def sources(self, binary) -> set[str]:
        """The checkout's files a binary is made of, headers included."""
        if binary not in self.cache:
            if self.headers is None:
                self.headers, current = {}, None
                for line in self.ask('ninja', '-t', 'deps').splitlines():
                    if line.startswith('    '):
                        current.append(line.strip())
                    elif ': #deps' in line:
                        current = self.headers.setdefault(line.split(': #deps')[0].replace('\\', '/').lower(), [])
            found = set()
            for name in self.ask('ninja', '-t', 'inputs', binary).splitlines():
                for path in (name, *self.headers.get(name.replace('\\', '/').lower(), ())):
                    place = self.checkout.relative(os.path.join(self.build, path.strip('"')))
                    if place and place.lower() in self.checkout.ids:
                        found.add(self.checkout.names[place.lower()])
            self.cache[binary] = found
        return self.cache[binary]

    def inputs(self, command) -> list[tuple[str, str]]:
        """What a test's result depends on: the sources of its binaries, its scripts, and how everything is built."""
        found = {('r', p) for b in self.binaries(command) for p in self.sources(b)}
        for word in command:
            place = self.checkout.relative(word) if os.path.isabs(word) else None
            if place and place.lower() in self.checkout.ids:
                found |= self.reach.of_script(self.checkout.names[place.lower()])
        rules = [n for p, n in self.checkout.names.items() if p.startswith(SOURCES) and p.endswith(('cmakelists.txt', '.cmake'))]
        return sorted(found | {('r', p) for p in (*rules, 'CMakePresets.json', 'tools/lib/hidden_desktop_tests.cmake')
                               if p.lower() in self.checkout.ids})

    def run(self, names, commands, jobs, folder):
        """Builds what these tests need and runs them: (seconds of the build, what test() returns)."""
        began = time.monotonic()
        targets = sorted({b for n in names for b in self.binaries(commands[n])})
        if targets:
            done = subprocess.run([self.program('ninja'), '-j', str(jobs), *targets], cwd=self.build, env=self.env,
                                  capture_output=True, text=True, encoding='utf-8', errors='replace')
            if done.returncode:
                raise RuntimeError('the build failed:\n' + done.stdout[-4000:])
        return time.monotonic() - began, self.test(names, jobs, folder)

    def test(self, names, jobs, folder) -> dict[str, tuple[bool, float, str, str]]:
        """Runs registered tests with CTest: name -> (passed or skipped, seconds, output, CTest's word for it)."""
        report = Path(folder) / 'ctest.xml'
        env = dict(self.env, TEMP=str(folder), TMP=str(folder))
        subprocess.run([self.program('ctest'), '-R', '^(%s)$' % '|'.join(map(re.escape, names)), '-j', str(jobs),
                        '--output-junit', str(report), '--output-on-failure'], cwd=self.build, env=env, capture_output=True)
        found = {}
        for case in xml.etree.ElementTree.parse(report).getroot().iter('testcase'):
            word, skipped = case.get('status'), case.find('skipped')
            by_choice = word == 'notrun' and skipped is not None and skipped.get('message', '').startswith('SKIP_')
            found[case.get('name')] = (word == 'run' and case.find('failure') is None or by_choice, float(case.get('time') or 0),
                                       case.findtext('system-out') or '', word)
        return found
