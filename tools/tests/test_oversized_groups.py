"""Tests for tools/qa/oversized_groups.py with synthetic models: one material, one strip group, version 48 files."""
import io
import json
import struct
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools' / 'qa'))
import oversized_groups  # noqa: E402

CHECKSUM = 0x1234567


def write_model(folder: Path, name: str, *, bones: int, vertices: int, vertex_bones: int, slots: tuple,
                assigned: tuple, group_flags: int = 0x02, flexes: int = 0) -> Path:
    """A studio model and its .dx90.vtx: one body part, model, mesh, strip group and strip."""
    mdl = bytearray(400)
    struct.pack_into('<4sii', mdl, 0, b'IDST', 48, CHECKSUM)
    struct.pack_into('<ii', mdl, 152, 0x10 if bones == 1 else 0, bones)
    struct.pack_into('<ii', mdl, 204, 1, 400)                  # one texture at 400
    struct.pack_into('<ii', mdl, 232, 1, 480)                  # one body part at 480
    texture = bytearray(64)
    struct.pack_into('<i', texture, 0, 64)                     # its name right after it
    mdl += texture + b'kiln\0'.ljust(16, b'\0')                # 400..480
    bodypart = bytearray(16)
    struct.pack_into('<4i', bodypart, 0, 0, 1, 0, 16)          # one model right after it
    model = bytearray(148)
    struct.pack_into('<iii', model, 72, 1, 148, vertices)      # one mesh right after it
    mesh = bytearray(116)
    struct.pack_into('<5i', mesh, 0, 0, 0, vertices, 0, flexes)
    mdl += bodypart + model + mesh
    (folder / f'{name}.mdl').write_bytes(bytes(mdl))

    header = struct.pack('<iiHHiiiiii', 7, 24, 53, 9, 3, CHECKSUM, 1, 0, 1, 36)
    bodypart = struct.pack('<ii', 1, 8)                        # model at +8
    model = struct.pack('<ii', 1, 8)                           # LOD at +8
    lod = struct.pack('<iif', 1, 12, 0.0)                      # mesh at +12
    mesh = struct.pack('<iiB', 1, 9, 0)                        # strip group at +9
    vertex_offset, strip_offset = 25, 25 + vertices * 9
    group = struct.pack('<iiiiiiB', vertices, vertex_offset, 0, 0, 1, strip_offset, group_flags)
    ids = (list(slots) + [0, 0, 0])[:3]
    vertex = struct.pack('<3BBH3b', 0, 1, 2, vertex_bones, 0, *ids)
    strip = struct.pack('<iiiihBii', 0, 0, vertices, 0, vertex_bones, 1, len(assigned), 27)
    changes = b''.join(struct.pack('<ii', slot, slot + 1) for slot in assigned)
    vtx = header + bodypart + model + lod + mesh + group + vertex * vertices + strip + changes
    (folder / f'{name}.dx90.vtx').write_bytes(vtx)
    return folder / f'{name}.mdl'


class OversizedGroupsTests(unittest.TestCase):
    def setUp(self):
        scratch = REPO / 'out' / 'tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        self.directory = tempfile.TemporaryDirectory(prefix='oversized-groups-', dir=scratch)
        self.folder = Path(self.directory.name)

    def tearDown(self):
        self.directory.cleanup()

    def verdict(self, **model):
        report = oversized_groups.read_model(write_model(self.folder, 'm', **model))
        self.assertEqual(len(report['groups']), 1)
        return report['groups'][0]['verdict']

    def test_a_rigid_group_takes_the_hardware_path_without_a_certificate(self):
        # gm_frutiger_aero's globe: one bone, 38,095 vertices that name no bone, no bone-state change.
        self.assertEqual(self.verdict(bones=1, vertices=38095, vertex_bones=0, slots=(), assigned=()),
                         'hardware, one bone')

    def test_several_bones_need_every_used_slot_assigned(self):
        self.assertEqual(self.verdict(bones=61, vertices=32810, vertex_bones=2, slots=(0, 1), assigned=(0, 1)),
                         'hardware, certified')
        self.assertEqual(self.verdict(bones=61, vertices=32810, vertex_bones=2, slots=(0, 1), assigned=(0,)),
                         'not drawn: strip 0 uses slots it does not assign [1]')
        self.assertEqual(self.verdict(bones=61, vertices=32810, vertex_bones=0, slots=(), assigned=()),
                         'not drawn: strip 0 has a vertex of 0 bones')
        self.assertEqual(self.verdict(bones=300, vertices=40000, vertex_bones=1, slots=(0,), assigned=(0,)),
                         'not drawn: 300 bones')

    def test_flexed_and_software_only_groups_stay_refused(self):
        self.assertEqual(self.verdict(bones=1, vertices=40000, vertex_bones=0, slots=(), assigned=(),
                                      group_flags=0x00), 'not drawn: no hardware skinning data')
        self.assertEqual(self.verdict(bones=1, vertices=40000, vertex_bones=0, slots=(), assigned=(),
                                      group_flags=0x03), 'not drawn: flexed')
        self.assertEqual(self.verdict(bones=1, vertices=40000, vertex_bones=0, slots=(), assigned=(), flexes=2),
                         'not drawn: flexed')

    def test_the_limit_and_the_listing(self):
        self.assertEqual(self.verdict(bones=1, vertices=32767, vertex_bones=0, slots=(), assigned=()),
                         'software path')
        path = write_model(self.folder, 'small', bones=1, vertices=32767, vertex_bones=0, slots=(), assigned=())
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(oversized_groups.main([str(path), '--json']), 0)
        self.assertEqual(json.loads(out.getvalue())[0]['groups'], [])
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(oversized_groups.main([str(path), '--all']), 0)
        self.assertIn('kiln: 32767 vertices, 1 strips, flags 0x2 - software path', out.getvalue())

    def test_a_malformed_or_mismatched_file_fails(self):
        path = write_model(self.folder, 'm', bones=1, vertices=38095, vertex_bones=0, slots=(), assigned=())
        vtx = self.folder / 'm.dx90.vtx'
        whole = vtx.read_bytes()
        vtx.write_bytes(whole[:5000])
        with redirect_stderr(io.StringIO()), redirect_stdout(io.StringIO()):
            self.assertEqual(oversized_groups.main([str(path)]), 1)
        vtx.write_bytes(whole[:16] + struct.pack('<i', CHECKSUM + 1) + whole[20:])   # FileHeader_t::checkSum
        err = io.StringIO()
        with redirect_stderr(err), redirect_stdout(io.StringIO()):
            self.assertEqual(oversized_groups.main([str(path)]), 1)
        self.assertIn('checksum', err.getvalue())


if __name__ == '__main__':
    unittest.main()
