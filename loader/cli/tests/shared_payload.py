"""Exercise schema-1 journals, private payload sharing and nlctl status --verify on synthetic archives."""

import argparse
import ctypes
from contextlib import contextmanager
from ctypes import wintypes
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from e2e_deploy import hold_lock, pack, run, runtime_manifest, write_package


@contextmanager
def shared_writer(path):
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    kernel.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, wintypes.LPVOID,
                                   wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE]
    kernel.CreateFileW.restype = wintypes.HANDLE
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    handle = kernel.CreateFileW(str(path), 0x40000000, 7, None, 3, 0, None)  # write; share read/write/delete
    if handle == wintypes.HANDLE(-1).value:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        yield
    finally:
        kernel.CloseHandle(handle)


class PayloadTests(unittest.TestCase):
    def setUp(self):
        self.base = args.scratch / self._testMethodName
        self.game = self.base / 'game'
        self.archive = self.game / 'garrysmod/addons/runtime.gma'
        self.state = self.game / 'native-loader/state.json'
        self.state.parent.mkdir(parents=True)
        (self.state.parent / 'config.json').write_text(json.dumps({
            'schema': 1, 'allow': {'local': ['garrysmod/addons/runtime.gma'], 'subscribed_content': False},
        }), encoding='utf-8')
        self.package(1)
        self.command('apply', exe=args.released_nlctl)
        self.old = self.folder()

    def command(self, op, *, exe=None, expect=0):
        switches = ['--steam-dir', str(self.base / 'no-steam')] if op == 'apply' else ['--verify'] if op == 'status' else []
        proc = run([str(exe or args.nlctl), op, str(self.game), '--json', *switches])
        self.assertEqual(proc.returncode, expect, proc.stdout + proc.stderr)
        return json.loads(proc.stdout)

    def test_released_journal_and_private_layout(self):
        fixtures = Path(__file__).parent / 'fixtures/v0.16.0'
        # Restore the released writer's exact bytes apart from the archive's machine-local address.
        archive = json.dumps(str(self.archive.resolve()), ensure_ascii=False)[1:-1].encode()
        frozen = (fixtures / 'state.json').read_bytes().replace(b'@ARCHIVE@', archive)
        shutil.rmtree(self.state.parent / 'packages')
        self.state.write_bytes(frozen)
        original = json.loads(frozen)
        for name, content in json.loads((fixtures / 'private-files.json').read_text(encoding='utf-8')).items():
            path = self.game / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(content.encode('ascii'))
        for side in ('current', 'previous'):
            for f in original[side]['files']:
                ns = (f['mtime'] - 116444736000000000) * 100
                os.utime(self.game / f['path'], ns=(ns, ns))
        self.assertEqual(self.command('status')['journal'], original)
        self.assertEqual(self.command('rollback')['outcome'], 'rolled-back')
        self.verify()
        if args.released_nlctl:
            self.verify(args.released_nlctl)

    def test_private_reinstall_preserves_edited_version_directory(self):
        edit = self.old / 'config/rtx.conf'
        edit.write_bytes(b'hand edited')
        self.command('uninstall')
        self.assertFalse(self.state.exists())
        self.assertEqual(self.command('apply')['outcome'], 'deployed')
        self.assertNotEqual(self.folder(), self.old)
        self.assertEqual(edit.read_bytes(), b'hand edited')
        self.assertEqual(self.command('apply')['outcome'], 'unchanged')

    def test_mixed_directory_case(self):
        files = {'native/payload/runtime/d3d9.dll': b'one', 'native/payload/Runtime/keep.dll': b'keep',
                 'native/payload/config/rtx.conf': b'layer'}
        pack(args.gmapack, write_package(self.base/'source', runtime_manifest('2.0.0'), files), self.archive)
        self.assertEqual(self.command('apply')['outcome'], 'deployed')
        self.verify()
        self.assertEqual(self.command('apply')['outcome'], 'unchanged')

    def test_unknown_link_is_not_promoted_or_linked(self):
        for partial in (False, True):
            old = self.folder() / 'runtime/keep.dll'
            external = self.game / f'editor-{partial}'
            os.link(old, external)
            self.package(4 if partial else 3, changed=partial)
            self.command('apply')
            self.assertFalse((self.folder() / 'runtime/keep.dll').samefile(external))
            external.write_bytes(b'edit')
            self.verify()

    def test_busy_private_file_does_not_disable_sibling_links(self):
        with shared_writer(self.old / 'config/rtx.conf'):
            files = {'native/payload/config/rtx.conf': b'rtx.a = 1\n', 'native/payload/runtime/d3d9.dll': b'MZ-DLL2',
                     'native/payload/runtime/keep.dll': b'keep'}
            pack(args.gmapack, write_package(self.base/'source', runtime_manifest('1.0.2'), files), self.archive)
            self.command('apply')
        self.assertFalse((self.old/'config/rtx.conf').samefile(self.folder()/'config/rtx.conf'))
        self.assertTrue((self.old/'runtime/keep.dll').samefile(self.folder()/'runtime/keep.dll'))

    def test_readonly_private_source_is_extracted(self):
        conf = self.old / 'config/rtx.conf'
        os.chmod(conf, 0o444)
        try:
            self.package(2, changed=True)
            self.command('apply')
            self.assertFalse(conf.samefile(self.folder()/'config/rtx.conf'))
            self.assertTrue(conf.stat().st_file_attributes & 1)
        finally:
            os.chmod(conf, 0o666)

    def test_busy_root_defers_entire_update(self):
        prefix = 'rtx-remix/mods/locked'
        files = {f'native/root/{prefix}/{name}.dds': name.encode() for name in ('one','two')}
        pack(args.gmapack, write_package(self.base/'source', dict(id='locked',version='1.0.0',kinds=['root-files'],
             root_files=[dict(path=prefix)]), files), self.archive)
        self.command('apply')
        one = self.game / prefix / 'one.dds'
        one.write_bytes(b'edited')
        before = self.state.read_bytes()
        with shared_writer(one):
            r = self.command('apply', expect=1)
        self.assertIn('one.dds', r['error'])
        self.assertIn('next start', r['error'])
        self.assertEqual(r['generation'], json.loads(before)['current']['generation'])
        self.assertTrue(r['packages'])
        self.assertFalse(r['changes'])
        self.assertEqual(before, self.state.read_bytes())
        self.assertTrue((one.parent/'two.dds').is_file())
        self.assertEqual(self.command('apply')['outcome'], 'deployed')

    def test_rollback_refuses_orphan_private_record(self):
        self.package(2, changed=True)
        self.command('apply')
        j = json.loads(self.state.read_bytes())
        rogue = dict(j['previous']['files'][0], path='native-loader/packages/orphan/v/lost.dll')
        j['previous']['files'].append(rogue)
        self.state.write_text(json.dumps(j), encoding='utf-8')
        self.assertIn(rogue['path'], self.command('rollback', expect=1)['error'])
        self.assertEqual(json.loads(self.state.read_bytes()), j)

    def package(self, version, changed=False):
        files = {'native/payload/runtime/d3d9.dll': b'MZ-DLL2' if changed else b'MZ-DLL1',
                 'native/payload/runtime/keep.dll': b'keep', 'native/payload/config/rtx.conf': b'rtx.a = 1\n'}
        pack(args.gmapack, write_package(self.base / 'source', runtime_manifest(f'1.0.{version}'), files), self.archive)

    def folder(self):
        journal = json.loads(self.state.read_text(encoding='utf-8'))
        self.assertEqual(journal['schema'], 1)
        return self.game / journal['current']['packages'][0]['payload']

    def verify(self, exe=None):
        self.assertEqual(self.command('status', exe=exe)['drift'], [])

    def test_readers_in_both_directions(self):
        self.verify()
        self.package(2)
        self.assertEqual(self.command('apply')['outcome'], 'deployed')
        self.assertEqual(self.folder(), self.old)
        self.verify(args.released_nlctl)
        self.assertEqual(self.command('rollback', exe=args.released_nlctl)['outcome'], 'rolled-back')
        self.verify()
        self.assertEqual(self.command('apply')['outcome'], 'held')
        self.command('rollback')
        self.verify(args.released_nlctl)
        self.package(3, changed=True)
        self.command('apply')
        self.assertTrue((self.folder() / 'runtime/keep.dll').samefile(self.old / 'runtime/keep.dll'))
        self.command('rollback', exe=args.released_nlctl)
        self.verify()

    def test_extra_on_disk_prevents_reuse_and_rollback(self):
        extra = self.old / 'runtime/unlisted.dll'
        extra.write_bytes(b'mine')
        self.assertIn({'path': extra.relative_to(self.game).as_posix(), 'problem': 'unexpected'},
                      self.command('status', expect=1)['drift'])
        self.package(2)
        self.command('apply')
        self.assertNotEqual(self.folder(), self.old)
        self.assertFalse((self.folder() / 'runtime/unlisted.dll').exists())
        self.assertEqual(extra.read_bytes(), b'mine')
        self.assertIn('extra', self.command('rollback', expect=1)['error'])
        self.verify()

    def test_changed_time_extracts_and_passes_activation_attributes(self):
        file = self.old / 'config/rtx.conf'
        changed_time = file.stat().st_mtime_ns - 3_000_000_000
        os.utime(file, ns=(changed_time, changed_time))
        self.package(2)
        self.command('apply')
        self.assertNotEqual(self.folder(), self.old)
        self.assertFalse(file.samefile(self.folder() / 'config/rtx.conf'))
        self.assertEqual(file.stat().st_mtime_ns, changed_time)
        j = json.loads(self.state.read_text(encoding='utf-8'))
        for f in j['current']['files']:
            stat = (self.game / f['path']).stat()
            self.assertEqual((stat.st_size, stat.st_mtime_ns // 100 + 116444736000000000), (f['size'], f['mtime']))
        self.verify()
        self.assertIn('rtx.conf', self.command('rollback', expect=1)['error'])

    def test_hash_verification_of_shared_damage_and_repair(self):
        self.package(2, changed=True)
        self.command('apply')
        shared = self.old / 'runtime/keep.dll'
        config = self.folder() / 'config/rtx.conf'
        self.assertTrue(shared.samefile(self.folder() / 'runtime/keep.dll'))
        for file in (shared, config):
            original = file.stat()
            file.write_bytes(b'x' * original.st_size)
            os.utime(file, ns=(original.st_atime_ns, original.st_mtime_ns))
        bad = self.command('status', expect=1)
        self.assertEqual({Path(row['path']).name for row in bad['drift']}, {'keep.dll', 'rtx.conf'})
        before = self.state.read_bytes()
        refused = self.command('rollback', expect=1)
        self.assertEqual(refused['outcome'], 'refused')
        self.assertIn('previous generation', refused['error'])
        self.assertEqual(before, self.state.read_bytes())
        self.package(3, changed=True)
        self.command('apply')
        self.verify()
        self.assertEqual((self.folder() / 'runtime/keep.dll').read_bytes(), b'keep')
        self.assertFalse(shared.samefile(self.folder() / 'runtime/keep.dll'))
        self.assertIn('previous generation', self.command('rollback', expect=1)['error'])

    def test_verify_reports_all_files_when_one_cannot_be_read(self):
        missing = self.old / 'config/rtx.conf'
        missing.unlink()
        changed = self.old / 'runtime/d3d9.dll'
        changed.write_bytes(b'changed')
        unreadable = self.old / 'runtime/keep.dll'
        kernel, handle = hold_lock(unreadable)
        try:
            drift = self.command('status', expect=1)['drift']
        finally:
            kernel.CloseHandle(handle)
        self.assertEqual({Path(row['path']).name: row['problem'] for row in drift},
                         {'rtx.conf': 'missing', 'd3d9.dll': 'changed', 'keep.dll': 'unreadable'})


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--nlctl', required=True, type=Path)
    ap.add_argument('--released-nlctl', type=Path, help='CLI built from tag v0.16.0 for cross-reader checks')
    ap.add_argument('--gmapack', required=True, type=Path)
    ap.add_argument('--scratch', required=True, type=Path)
    args = ap.parse_args()
    print('Frozen v0.16.0 fixture and ' + ('actual v0.16.0 reader' if args.released_nlctl else 'candidate-only live CLI'), flush=True)
    args.scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='shared-payload-', dir=args.scratch) as work:
        args.scratch = Path(work)
        unittest.main(argv=[sys.argv[0]], verbosity=2)
