"""RTX Water's native core, module Version 6 (ADR 0543, rtxwater-alive.patch). See test_rtx_water_alive.py.md."""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

from test_engine_lines import blob_id
from test_fixes_native_inputs import REPO, VS

RTXWATER = REPO / 'packages/fixes/licenses/oversized-skinning/rtxwater'
PINS = json.loads((REPO / 'tools/ci/pins.json').read_text(encoding='utf-8'))
PATCH = 'packages/fixes/licenses/oversized-skinning/rtxwater/rtxwater-alive.patch'
SOURCE = RTXWATER / 'alive/source/rtx_water'
# What each offline test is made of.
PROGRAMS = {
    'coretest': ('test/coretest.cpp', 'wavesim.cpp', 'fineband.cpp', 'wavemesh.cpp', 'spray.cpp', 'swirl.cpp'),
    'cardtest': ('test/cardtest.cpp', 'cards.cpp', 'runoff.cpp'),
}
SCRIPT = '''param([string]$Repo, [string]$Source, [string]$Scratch, [string]$Name, [string]$Files)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Repo 'tools/lib/VsDevEnv.psm1') -Force
Enter-VsDevEnv | Out-Null
$env:TEMP = $env:TMP = $Scratch
Set-Location -LiteralPath $Scratch
$paths = $Files -split ' ' | ForEach-Object { Join-Path $Source $_ }
& cl.exe /nologo /std:c++17 /O2 /fp:fast /EHsc /MT /W3 /wd4244 /wd4305 /DNDEBUG /utf-8 $paths "/Fe$Name.exe"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& (Join-Path $Scratch "$Name.exe")
exit $LASTEXITCODE
'''


def patched_files() -> dict[str, str]:
    """The files of the patch, by their path under source/rtx_water, and the blob each becomes."""
    text = (REPO / PATCH).read_bytes()
    return {name.decode(): after.decode() for name, after in re.findall(
        rb'^diff --git a/source/rtx_water/(\S+) b/source/rtx_water/\1\n(?:new file mode \d+\n)?index [0-9a-f]{40}\.\.([0-9a-f]{40})', text, re.M)}


def in_the_renderer(name: str) -> list[str] | None:
    """The header `name` as the runtime patches make it: the one that adds it, then what later ones change. None: no patch has it."""
    lines = None
    for patch in sorted((REPO / 'runtime/patches').glob('*.patch')):
        for part in re.split(r'^(?=diff --git )', patch.read_text(encoding='utf-8', errors='replace').replace('\r\n', '\n'), flags=re.M):
            if not re.match(r'diff --git a/\S*' + re.escape(name) + ' b/', part):
                continue
            old, new, at, rows = lines or [], [], 0, iter(part.split('\n'))
            for row in rows:
                hunk = re.match(r'@@ -(\d+)(?:,(\d+))? \+\d+(?:,(\d+))? @@', row)
                if not hunk:
                    continue
                start, left, right = max(int(hunk[1]) - 1, 0), int(hunk[2] or 1), int(hunk[3] or 1)
                new += old[at:start]
                at = start
                while left or right:
                    row = next(rows)
                    if row[:1] in (' ', '-', ''):
                        assert old[at] == row[1:], (patch.name, name, at + 1)
                        at, left = at + 1, left - 1
                    if row[:1] in (' ', '+', ''):
                        new.append(row[1:])
                        right -= 1
            lines = new + old[at:]
    return lines


class AliveWaterRecordTests(unittest.TestCase):
    def test_the_patch_is_the_last_and_built_into_both_modules(self):
        patches = PINS['fixes']['rtxwater_patches']
        self.assertEqual(patches[-1], PATCH)
        self.assertNotIn(b'\r', (REPO / PATCH).read_bytes())
        builds = json.loads((RTXWATER / 'engine-lines/builds.json').read_text(encoding='utf-8'))
        for line in ('x86-64', 'classic'):
            with self.subTest(line=line):
                self.assertEqual(builds['delivery'][line]['patches'], patches)
                self.assertEqual(builds['delivery'][line]['patched_tree'], PINS['fixes']['rtxwater_tree'])

    def test_the_copies_are_the_files_the_patch_makes(self):
        files = patched_files()
        copies = {p.relative_to(SOURCE).as_posix(): p for p in SOURCE.rglob('*') if p.is_file() and p.suffix != '.md'}
        self.assertTrue(copies)
        for name, path in copies.items():
            with self.subTest(file=name):
                # (surface_limits.h, which the solver reads, is the large-water patch's)
                if name in files:
                    self.assertEqual(blob_id(path.read_bytes()), files[name])
                else:
                    self.assertEqual(name, 'surface_limits.h')
        self.assertLessEqual({name for files in PROGRAMS.values() for name in files}, copies.keys())

    def test_the_renderers_headers_are_the_ones_the_renderer_has(self):
        for name, version in (('rtx_water_api.h', '#define RTXWATER_API_VERSION 1u'), ('rtx_wet_api.h', '#define RTXWET_API_VERSION 2u')):
            header = (SOURCE / name).read_text(encoding='utf-8')
            self.assertIn('SPDX-License-Identifier: MIT', header)
            self.assertIn(version, header)
            theirs = in_the_renderer(name)
            if theirs:
                with self.subTest(header=name):
                    self.assertEqual(header.strip().splitlines(), '\n'.join(theirs).strip().splitlines())

    def test_a_renderer_of_the_first_wet_version_is_still_told(self):
        # Only the zones need version 2: with an older renderer a thing is wet by its line and by the wettest of its zones.
        feed = (SOURCE / 'water_feed.h').read_text(encoding='utf-8')
        self.assertIn('if (known >= 2) setWetZones =', feed)
        self.assertNotIn('RTXWET_API_VERSION', feed)
        self.assertIn('state.above = g_feed.setWetZones ? v[15] : std::max(v[15], wettest);', (SOURCE / 'rtxwater.cpp').read_text(encoding='utf-8'))

    def test_an_older_add_on_gets_no_flying_water(self):
        # Lua older than Version 6 throws its own drops: the core's stay away until SetSpray, Drops or Burst is called.
        text = (REPO / PATCH).read_text(encoding='utf-8')
        for needle in ('+wave::SpraySettings g_spraySettings = quietSpray();', '+\ts.bodies = false;',
                       '+\tif (!g_airWanted || !g_material) return;', '+\tLUA->PushNumber(6); LUA->SetField(-2, "Version");'):
            self.assertIn(needle, text, needle)


@unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
class AliveWaterCoreTests(unittest.TestCase):
    def run_program(self, name):
        scratch = REPO / 'out/tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=name + '-', dir=scratch) as directory:
            script = Path(directory) / 'run.ps1'
            script.write_text(SCRIPT, encoding='utf-8')
            result = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(script), '-Repo', str(REPO), '-Source', str(SOURCE),
                                     '-Scratch', directory, '-Name', name, '-Files', ' '.join(PROGRAMS[name])], capture_output=True, text=True, timeout=900)
        self.assertEqual(result.returncode, 0, result.stdout[-6000:] + result.stderr[-2000:])
        self.assertIn('PASS: 0 failure(s)', result.stdout)

    def test_waves_and_clear_water(self):
        self.run_program('coretest')

    def test_white_water_and_runoff(self):
        self.run_program('cardtest')


if __name__ == '__main__':
    unittest.main()
