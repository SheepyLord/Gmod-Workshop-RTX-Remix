"""tools/steam/overlay.py on a made-up test copy, with the built nlctl.exe as the loader: changed and new files stay over a
start, --undo and a newer package put everything back, and other folders are refused."""
import contextlib
import hashlib
import io
import json
import lzma
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
SCRATCH = REPO / 'out' / 'tmp'
sys.path.insert(0, str(REPO / 'tools' / 'steam'))
import overlay  # noqa: E402

NLCTL = overlay.find_nlctl([REPO])
LUA, DLL = 'garrysmod/addons/nativeloader/lua/nativeloader/', 'runtime/d3d9.dll'
FILES = {'native/root/' + LUA + 'a.lua': b'-- a\r\n', 'native/root/' + LUA + 'b.lua': b'-- b\r\n',
         'native/root/' + LUA + 'sub/c.lua': b'-- c\n', 'native/payload/' + DLL: b'MZ packaged', 'native/payload/config/rtx.conf': b'x = 1\n'}


def package(folder, version, files):
    for name, data in files.items():
        (folder / name).parent.mkdir(parents=True, exist_ok=True)
        (folder / name).write_bytes(data)
    listed = {n: {'size': len(d), 'sha256': hashlib.sha256(d).hexdigest()} for n, d in files.items()}
    (folder / 'native/manifest.json').write_text(json.dumps({
        'schema': 1, 'id': 'test-package', 'version': version, 'kinds': ['remix-runtime', 'lua-addon'],
        'remix': {'entry': DLL, 'rtx_conf_layers': ['config/rtx.conf']},
        'root_files': [{'path': 'garrysmod/addons/nativeloader'}], 'files': listed}), encoding='utf-8')
    (folder / 'addon.json').write_text(json.dumps({'title': 'test', 'type': 'servercontent', 'tags': []}), encoding='utf-8')


@unittest.skipUnless(NLCTL and os.name == 'nt', 'nlctl.exe is not built (tools\\build.ps1)')
class OverlayTests(unittest.TestCase):
    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        folder = tempfile.TemporaryDirectory(prefix='ov-', dir=SCRATCH, ignore_cleanup_errors=True)
        self.addCleanup(folder.cleanup)
        self.top = Path(folder.name)
        self.root = self.top / 'Copy'
        for name in ('garrysmod/steam.txt', 'bin/win64/gmod.exe'):
            (self.root / name).parent.mkdir(parents=True, exist_ok=True)
            (self.root / name).write_bytes(b'steam')
        (self.root / 'native-loader').mkdir()
        package(self.top / 'package', '1.0.0', FILES)
        (self.root / 'native-loader/config.json').write_text(json.dumps(
            {'schema': 1, 'workshop': {'account': 'off'}, 'allow': {'dev_folders': [str(self.top / 'package')]}}), encoding='utf-8')
        first = self.loader()
        self.assertEqual(first['outcome'], 'deployed', first)
        self.dll = next(f['path'] for f in self.journal()['current']['files'] if f['path'].endswith(DLL))

    def loader(self, *args):
        done = subprocess.run([str(NLCTL), 'apply', str(self.root), '--json', *args], capture_output=True, text=True, encoding='utf-8')
        return json.loads(done.stdout)

    def verified(self):
        return subprocess.run([str(NLCTL), 'status', str(self.root), '--verify'], capture_output=True).returncode

    def journal(self):
        return json.loads((self.root / 'native-loader/state.json').read_text(encoding='utf-8'))

    def tool(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = overlay.main([str(self.root), *args, *([] if {'--undo', '--status'} & set(args) else ['--nlctl', str(NLCTL)])])
        return code, out.getvalue() + err.getvalue()

    def source(self, name, data):
        path = self.top / 'new' / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return str(path)

    def everything(self):
        return {p.relative_to(self.root).as_posix(): p.read_bytes() for p in sorted(self.root.rglob('*')) if p.is_file()
                and p.name not in ('state.json', 'lock') and 'logs' not in p.parts}

    def test_files_stay_over_a_start_and_undo_puts_them_back(self):
        before, journal = self.everything(), self.journal()
        code, said = self.tool(self.source('a.lua', b'-- changed'), self.source('d3d9.dll', b'MZ built here'),
                               self.source('new.lua', b'-- new') + '=' + LUA + 'new.lua')
        self.assertEqual(code, 0, said)
        self.assertIn('3 files placed', said)
        self.assertIn('The next start keeps these files', said)
        for _ in range(2):                             # two starts
            self.assertEqual(self.loader()['outcome'], 'held')
            self.assertEqual(self.verified(), 0)
            self.assertEqual([(self.root / p).read_bytes() for p in (LUA + 'a.lua', self.dll, LUA + 'new.lua', LUA + 'b.lua')],
                             [b'-- changed', b'MZ built here', b'-- new', b'-- b\r\n'])
        self.assertEqual(self.tool(self.source('a.lua', b'-- again'))[0], 0)   # a second try over the first
        self.assertEqual((self.root / LUA / 'a.lua').read_bytes(), b'-- again')
        self.assertIn('new      ' + LUA + 'new.lua', self.tool('--status')[1])
        code, said = self.tool('--undo')
        self.assertEqual((code, said), (0, '3 files put back\n'))
        self.assertEqual(self.everything(), before)
        self.assertEqual(self.journal(), journal)
        self.assertEqual(self.loader()['outcome'], 'unchanged')
        self.assertEqual(self.tool('--undo'), (0, '0 files put back\n'))

    def test_an_edit_made_after_the_overlay_is_kept(self):
        self.tool(self.source('a.lua', b'-- changed'), self.source('new.lua', b'-- new') + '=' + LUA + 'new.lua')
        (self.root / LUA / 'a.lua').write_bytes(b'-- my edit')
        (self.root / LUA / 'new.lua').write_bytes(b'-- my other edit')
        code, said = self.tool('--undo')
        self.assertEqual((code, said.count('changed since it was placed, kept:')), (0, 2), said)
        self.assertFalse((self.root / LUA / 'new.lua').exists())
        edits = self.root / 'native-loader/backup/edits'
        self.assertEqual({p.read_bytes() for p in edits.rglob('*.lua')}, {b'-- my edit', b'-- my other edit'})
        self.assertNotEqual((self.root / LUA / 'a.lua').read_bytes(), b'-- my edit')
        self.tool(self.source('a.lua', b'-- changed'))
        (self.root / LUA / 'a.lua').write_bytes(b'-- a third edit')
        self.assertEqual(self.tool(self.source('a.lua', b'-- again'))[0], 0)       # placed anew over an edit
        self.assertIn(b'-- a third edit', {p.read_bytes() for p in edits.rglob('*a.lua*')})

    def test_a_newer_package_puts_its_files_everywhere(self):
        self.assertEqual(self.tool(self.source('a.lua', b'-- changed'), self.source('d3d9.dll', b'MZ built here'))[0], 0)
        package(self.top / 'package', '1.0.1', {**FILES, 'native/root/' + LUA + 'b.lua': b'-- b of the next package'})
        self.assertEqual(self.loader()['outcome'], 'deployed')
        self.assertEqual([(self.root / LUA / n).read_bytes() for n in ('a.lua', 'b.lua')], [b'-- a\r\n', b'-- b of the next package'])
        dll = next(f['path'] for f in self.journal()['current']['files'] if f['path'].endswith(DLL))
        self.assertEqual((self.root / dll).read_bytes(), b'MZ packaged')
        self.assertFalse((self.root / 'native-loader/backup/edits').exists())   # nobody's edit was "saved"
        self.assertIsNone(self.journal()['hold'])
        now = self.everything()
        self.assertEqual(self.tool('--undo'), (0, '0 files put back\n'))
        self.assertEqual({k: v for k, v in now.items() if '/overlay/' not in k}, self.everything())
        self.assertEqual(self.verified(), 0)

    def test_a_plan_that_would_deploy_again_is_refused_and_undone(self):
        before = self.everything()
        package(self.top / 'package', '1.0.1', FILES)  # a package this copy has not started with yet
        code, said = self.tool(self.source('a.lua', b'-- changed'))
        self.assertEqual(code, 1, said)
        self.assertIn('would deploy again', said)
        self.assertEqual(self.everything(), before)

    def test_what_it_refuses(self):
        for argument, why in ((self.source('steam.txt', b'x') + '=garrysmod/steam.txt', "not one of the loader's files"),
                              (self.source('x.lua', b'x') + '=../x.lua', 'relative to the game folder'),
                              (self.source('unknown.lua', b'x'), 'is deployed 0 times'),
                              (self.source('x.txt', b'x') + '=elsewhere/x.txt', 'no file near it')):
            code, said = self.tool(argument)
            self.assertEqual(code, 1)
            self.assertIn(why, said)
        self.assertIn('test copy', overlay.refusal(self.top / 'GarrysMod_RTX_c') or '')
        (self.top / 'steamapps' / 'common').mkdir(parents=True)
        (self.top / 'steamapps' / 'appmanifest_4000.acf').write_text('"installdir" "Copy"')
        os.replace(self.root, self.top / 'steamapps' / 'common' / 'Copy')
        self.assertIn('Steam manages', overlay.refusal(self.top / 'steamapps' / 'common' / 'Copy') or '')

    def test_a_branchs_files_find_their_places(self):
        tree = self.top / 'tree'

        def git(*args):
            subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false',
                            '-c', 'core.autocrlf=false', *args], cwd=tree, check=True, capture_output=True)

        def write(files):
            for name, data in files.items():
                (tree / name).parent.mkdir(parents=True, exist_ok=True)
                (tree / name).write_bytes(data)
        lua = 'companion/nativeloader/lua/nativeloader/'
        fluid = 'fluid/addon/lua/nativeloader/'
        index = {'files': {'addon/lua/nativeloader/b.lua': {'sha256': hashlib.sha256(FILES['native/root/' + LUA + 'b.lua']).hexdigest()}}}
        write({lua + 'a.lua': b'-- a\n', lua + 'b.lua': b'-- b\n', lua + 'sub/c.lua': b'-- c\n', 'packages/p/files/x.lua': b'x\n',
               'packages/q/files.json': json.dumps(index).encode(), 'packages/q/addon/lua/nativeloader/b.lua': FILES['native/root/' + LUA + 'b.lua']})
        write({fluid + 'b.lua': b'-- b\n'})
        git('init', '-q', '-b', 'main')
        git('add', '-A')
        git('commit', '-q', '-m', 'c')
        git('checkout', '-q', '-b', 'topic')
        write({lua + 'a.lua': b'-- a changed\r\n', lua + 'a.lua.md': b'page', 'packages/p/files/x.lua': b'y\n', 'tools/z.py': b''})
        git('add', '-A')
        git('commit', '-q', '-m', 'c')
        write({lua + 'sub/new.lua': b'-- new\n',       # not committed yet
               fluid + 'b.lua': b'-- fluid update\n',
               'packages/model-hotloader/source/test.patch': b'build input only',
               'packages/q/addon/materials/deep/er/t.vtf.xz': lzma.compress(b'VTF')})
        self.addCleanup(setattr, overlay.Copy, 'translations', overlay.Copy.translations)
        overlay.Copy.translations = lambda self, root: []
        code, said = self.tool('--branch', '--root', str(tree), '--base', 'main')
        self.assertEqual(code, 0, said)
        self.assertIn('<deployed path>): packages/p/files/x.lua\n', said)
        self.assertNotIn('test.patch', said)
        self.assertIn('4 files placed', said)
        self.assertEqual((self.root / LUA / 'b.lua').read_bytes(), b'-- fluid update\n')
        self.assertEqual((self.root / LUA / 'a.lua').read_bytes(), b'-- a changed\r\n')
        self.assertEqual((self.root / LUA / 'sub/new.lua').read_bytes(), b'-- new\n')
        self.assertEqual((self.root / 'garrysmod/addons/nativeloader/materials/deep/er/t.vtf').read_bytes(), b'VTF')
        code, said = self.tool(str(tree / 'packages/q/addon') + '=garrysmod/addons/another')   # an add-on of its own
        self.assertEqual((code, '2 files placed' in said), (0, True), said)
        self.assertEqual((self.root / 'garrysmod/addons/another/materials/deep/er/t.vtf').read_bytes(), b'VTF')
        self.assertEqual(self.loader()['outcome'], 'held')


class BranchTests(unittest.TestCase):
    def test_what_a_parts_binaries_are_built_from_stays_out(self):
        """Every packages/<part>/source/ there is. The fixes' debug add-on lies in one and is shipped as it is
        (package_fixes.py --with-debug-module)."""
        trees = sorted(p for p in (REPO / 'packages').glob('*/source') if p.is_dir())
        self.assertGreaterEqual(len(trees), 3)
        debug = 'source/debug/addon/lua/autorun/client/rtx_debug.lua'
        SCRATCH.mkdir(parents=True, exist_ok=True)
        folder = tempfile.TemporaryDirectory(prefix='ov-', dir=SCRATCH, ignore_cleanup_errors=True)
        self.addCleanup(folder.cleanup)
        root, deployed = Path(folder.name), []

        def git(*args):
            subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false',
                            '-c', 'core.autocrlf=false', *args], cwd=root, check=True, capture_output=True)

        def write(name, data):
            (root / name).parent.mkdir(parents=True, exist_ok=True)
            (root / name).write_bytes(data)
        for tree in trees:                             # each part with an add-on of its name in the copy
            part, index = tree.parent.name, {}
            shipped = {f'{part}/lua/a.lua': part + '/lua/a.lua', **({debug: 'rtx_debug/lua/autorun/client/rtx_debug.lua'} if part == 'fixes' else {})}
            for name, place in shipped.items():
                data = name.encode()
                write(f'packages/{part}/{name}', data)
                index[name] = {'sha256': hashlib.sha256(data).hexdigest()}
                deployed.append({'path': 'garrysmod/addons/' + place, **index[name]})
            write(f'packages/{part}/files.json', json.dumps({'files': index}).encode())
        git('init', '-q', '-b', 'main')
        git('add', '-A')
        git('commit', '-q', '-m', 'c')
        for tree in trees:
            names = sorted(p.relative_to(tree).as_posix() for p in tree.rglob('*') if p.is_file())
            for name in names[:8] + ['bridge/new.cpp']:
                write(f'packages/{tree.parent.name}/source/{name}', b'changed')
        copy, said = overlay.Copy.__new__(overlay.Copy), []      # its journal alone: no game folder and no loader
        copy.current, copy.record, copy.scratch, copy.translations = {'files': deployed}, None, None, lambda _: []
        placed = {p.relative_to(root).as_posix(): place for p, place in copy.branch(root, 'main', said.append)}
        self.assertEqual(placed, {'packages/fixes/' + debug: 'garrysmod/addons/rtx_debug/lua/autorun/client/rtx_debug.lua'})
        self.assertEqual(said, [])


if __name__ == '__main__':
    unittest.main()
