"""ADR 0512: an edge or a surfedge that no face uses does not cost the map. The RTX fixes' native patch leftover-edges: its
complete files, that only the checked place of the map reader reads the unchecked lists, and the reader's regression compiled
with MSVC on the sources as the patches leave them."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

from test_fixes_native_inputs import LICENSES, REPO, VS, run_regression
from test_lua_guards import folders, newest

FOLDER = LICENSES / 'leftover-edges'
PATCH = FOLDER / 'leftover-edges.patch'
PATCHES = json.loads((REPO / 'tools/ci/pins.json').read_bytes())['fixes']['patches']
SCRATCH = REPO / 'out/tmp'


def blob_id(data):
    return hashlib.sha1(b'blob %d\0' % len(data) + data).hexdigest()


def text(path):
    return path.read_bytes().decode('utf-8').replace('\r\n', '\n')


def scratch(what):
    SCRATCH.mkdir(parents=True, exist_ok=True)
    return tempfile.TemporaryDirectory(prefix=f'leftover-edges-{what}-', dir=SCRATCH)


def added_by_the_series():
    """What the native patches add to each file, all of them together: not every patch folder holds its complete files."""
    found = {}
    for patch in PATCHES:
        name = None
        for line in text(REPO / patch).split('\n'):
            if line.startswith('+++ '):
                name = line[4:].removeprefix('b/')
            elif line.startswith('+') and name:
                found.setdefault(name, []).append(line[1:])
    return {name: '\n'.join(lines) for name, lines in found.items()}


class PatchFiles(unittest.TestCase):
    def test_the_patch_and_its_complete_files(self):
        # After every other patch that changes the reader or its tests, so its copies are the files the module is built from.
        names = [Path(patch).stem for patch in PATCHES]
        self.assertEqual(PATCHES.count(PATCH.relative_to(REPO).as_posix()), 1)
        for earlier in ('niknaks-fallback', 'lua-safety', 'skybox-room', 'surface-pbr'):
            self.assertLess(names.index(earlier), names.index('leftover-edges'))
        patch = PATCH.read_text(encoding='utf-8')
        self.assertNotIn(b'\r', PATCH.read_bytes())
        blocks = re.findall(r'^diff --git a/(\S+) b/\1\nindex ([0-9a-f]{40})\.\.([0-9a-f]{40})', patch, re.M)
        self.assertEqual(len(blocks), patch.count('diff --git '))
        copies = {p.relative_to(FOLDER).as_posix() for part in ('source', 'tests')
                  for p in (FOLDER / part).rglob('*') if p.is_file()}
        self.assertEqual({name for name, _, _ in blocks}, copies)
        with scratch('patch') as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '--quiet', root], check=True)
            for part in ('source', 'tests'):
                shutil.copytree(FOLDER / part, root / part)
            for name, _, after in blocks:
                self.assertEqual(blob_id((root / name).read_bytes()), after, name)
            subprocess.run(['git', '-C', root, '-c', 'core.autocrlf=false', 'apply', '--reverse', '--whitespace=nowarn', PATCH],
                           check=True)
            for name, before, _ in blocks:
                self.assertEqual(blob_id((root / name).read_bytes()), before, name)

    def test_only_the_checked_place_reads_the_unchecked_lists(self):
        """Edges and surfedges are kept as the file has them, so whoever takes an index from them must check it. That is
        faceVertices; a second reader of the lists belongs there too, or needs the same checks and a line here."""
        reader = text(newest('source/map_reader.cpp'))
        start = reader.index('std::vector<Vec3> Map::faceVertices(')
        end = reader.index('\n}\n', start)
        body = reader[start:end]
        check = body.index('if (edge >= edges.size() || edges[edge][0] >= vertexes.size() || edges[edge][1] >= vertexes.size()) return {};')
        self.assertLess(check, body.index('vertexes[edges[edge]['))
        use = re.compile(r'\b(?:surf)?edges\s*(?:\[|\.(?:at|data|begin|front|back)\b)')
        rest = reader[:start] + reader[end:]
        self.assertEqual([rest[m.start() - 4:rest.index('\n', m.start())] for m in use.finditer(rest)],
                         ['map.edges[n] = {u16(b, n * 4), u16(b, n * 4 + 2)};', 'map.surfedges[n] = i32(b, n * 4);'])
        self.assertEqual([name for name, lines in added_by_the_series().items() if name.startswith('source/')
                          and name != 'source/map_reader.cpp' and 'rtxmap::' in lines and use.search(lines)], [])


@unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
class Regression(unittest.TestCase):
    def test_the_readers_regression(self):
        with scratch('tree') as directory:
            tree = Path(directory)
            for folder in folders():
                for part in ('source', 'tests'):
                    if (folder / part).is_dir():
                        shutil.copytree(folder / part, tree / part, dirs_exist_ok=True)
            result = run_regression(tree / 'tests/map_reader_test.cpp')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS map reader', result.stdout)


if __name__ == '__main__':
    unittest.main()
