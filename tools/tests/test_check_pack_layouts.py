"""check_pack.py's archive check finds a content pack's manifest in either package layout (ADR 0391): native/manifest.json
(layout 1), or data_static/native-loader-package/<id>/manifest.json (layout 2, which vanilla Garry's Mod mounts), and
refuses what the loader refuses: both layouts, two packages, a folder that is not the manifest's id."""
import contextlib
import io
import json
import struct
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'skills' / 'workshop-content-pack' / 'scripts'))
import check_pack  # noqa: E402

PREFIX = 'data_static/native-loader-package/'
MANIFEST = {'schema': 1, 'id': 'pool-rtx', 'name': 'Pool', 'version': '1.0.0', 'kinds': ['root-files'],
            'files': {'native/root/rtx-remix/mods/pool_rtx/mod.usda': {'size': 10, 'sha256': '0' * 64}},
            'root_files': [{'path': 'rtx-remix/mods/pool_rtx', 'policy': 'replace-owned'}]}


def gma(files: dict) -> bytes:
    """A GMAD v3 archive with these files (name -> bytes) and an addon.json-shaped description."""
    out = bytearray(b'GMAD' + bytes([3]) + struct.pack('<QQ', 0, 0) + b'\0')
    out += b'Pool\0' + json.dumps({'description': 'x', 'type': 'map', 'tags': []}).encode() + b'\0'
    out += b'author\0' + struct.pack('<i', 1)
    for i, (name, data) in enumerate(files.items(), 1):
        out += struct.pack('<I', i) + name.encode() + b'\0' + struct.pack('<q', len(data)) + struct.pack('<I', 0)
    out += struct.pack('<I', 0)
    for data in files.values():
        out += data
    return bytes(out + struct.pack('<I', 0))


class ArchiveLayouts(unittest.TestCase):
    def setUp(self):
        scratch = REPO / 'out' / 'tmp'  # AGENTS.md rule 9
        scratch.mkdir(parents=True, exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(dir=scratch, prefix='check_pack_layouts_')
        self.root = Path(self.temp.name)
        self.saved = check_pack.find_nlctl
        check_pack.find_nlctl = lambda start: None  # the archive check alone, whatever is built here

    def tearDown(self):
        check_pack.find_nlctl = self.saved
        self.temp.cleanup()

    def check(self, files: dict):
        path = self.root / 'pack.gma'
        path.write_bytes(gma(files))
        report, out = check_pack.Report(), io.StringIO()
        with contextlib.redirect_stdout(out):
            package = check_pack.check_gma(report, str(path), None, None, None)
        return package, report, out.getvalue()

    def layout2(self, folder='pool-rtx', manifest=MANIFEST):
        return {'lua/autorun/client/notice.lua': b'print(1)', f'{PREFIX}{folder}/manifest.json': json.dumps(manifest).encode(),
                f'{PREFIX}{folder}/root/rtx-remix/mods/pool_rtx/mod.usda.dat': b'#usda 1.0\n'}

    def test_layout_1_as_before(self):
        package, report, out = self.check({'native/manifest.json': json.dumps(MANIFEST).encode(),
                                           'native/root/rtx-remix/mods/pool_rtx/mod.usda': b'#usda 1.0\n'})
        self.assertEqual(package, 'pool-rtx')
        self.assertEqual(report.errors, 0, out)
        self.assertIn('content only: pool-rtx 1.0.0', out)
        self.assertNotIn('layout 2', out)

    def test_layout_2_is_read_and_named(self):
        package, report, out = self.check(self.layout2())
        self.assertEqual(package, 'pool-rtx')
        self.assertEqual(report.errors, 0, out)
        self.assertIn('content only: pool-rtx 1.0.0', out)
        self.assertIn('layout 2: the package under data_static/native-loader-package/pool-rtx/', out)

    def test_what_the_loader_refuses_is_an_error(self):
        native = {'native/manifest.json': json.dumps(MANIFEST).encode()}
        two = {**self.layout2(), f'{PREFIX}other/manifest.json': b'{}'}
        for files, words in ((self.layout2('elsewhere'), "is not its manifest's id"), ({**native, **self.layout2()}, 'both package layouts'),
                             ({**native, f'{PREFIX}pool-rtx/x.dat': b'x'}, 'both package layouts'), (two, '2 package manifests'),
                             ({'lua/autorun/a.lua': b'-- a'}, 'the loader would not see it')):
            _, report, out = self.check(files)
            self.assertGreaterEqual(report.errors, 1, out)
            self.assertIn(words, out)

    def test_a_native_payload_in_layout_2_still_needs_the_allowlist(self):
        manifest = dict(MANIFEST, kinds=['remix-runtime'], remix={'entry': 'runtime/d3d9.dll'})
        _, report, out = self.check(self.layout2(manifest=manifest))
        self.assertIn('only lua-addon and root-files deploy from a subscription', out)
        self.assertIn('native settings or payload files', out)


if __name__ == '__main__':
    unittest.main()
