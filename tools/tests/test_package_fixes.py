import calendar
import contextlib
import hashlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import package_fixes

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools' / 'gmapack'))
import gmapack  # noqa: E402

COMPANION = REPO / 'companion' / 'nativeloader'
RULE = '// ' + '=' * 60
AUTOEXEC = '\r\n'.join([
    '// header outside any banner',               # 1
    RULE,                                         # 2
    '// RTX stack required settings (test)',      # 3
    '// r_shadows 0 is critical',                 # 4
    RULE,                                         # 5
    'sv_cheats 1',                                # 6
    'r_3dsky "0"',                                # 7
    'mat_softwareskin 1 // trailing comment',     # 8
    '  r_WaterDrawReflection\t0',                 # 9
    'exec rtx_extra',                             # 10
    'bind "x" "+attack"',                         # 11
    'alias foo "bar"',                            # 12
    'echo hello',                                 # 13
    'r_shadows 0; r_novis 1',                     # 14
    'r_lod',                                      # 15
    'r_x 1 2',                                    # 16
    'r_bad! 1',                                   # 17
    'r_long ' + '1' * 33,                         # 18
    'r_space "a b"',                              # 19
    'r_lod 2',                                    # 20
    'R_3DSKY 0',                                  # 21
    'map gm_construct',                           # 22
    '',                                           # 23
    RULE,                                         # 24
    '// Personal settings',                       # 25
    RULE,                                         # 26
    'r_forcehwlight 1',                           # 27
    'jpeg_quality 100',                           # 28
    '',                                           # 29
    'exec astra_importer_compat',                 # 30
]).encode('ascii') + b'\r\n'
EXPECTED_CVARS = {'sv_cheats': '1', 'mat_softwareskin': '1', 'r_WaterDrawReflection': '0', 'r_lod': '2', 'R_3DSKY': '0'}
EXPECTED_SKIPPED = [  # (line, text, part of the reason)
    (7, 'r_3dsky "0"', 'set again on line 21'),
    (10, 'exec rtx_extra', 'a command (exec)'),
    (11, 'bind "x" "+attack"', 'a command (bind)'),
    (12, 'alias foo "bar"', 'a command (alias)'),
    (13, 'echo hello', 'a command (echo)'),
    (14, 'r_shadows 0; r_novis 1', "';'"),
    (15, 'r_lod', 'no value'),
    (16, 'r_x 1 2', 'more than one value'),
    (17, 'r_bad! 1', 'the name'),
    (18, 'r_long ' + '1' * 33, 'the value'),
    (19, 'r_space "a b"', 'the value'),
    (22, 'map gm_construct', 'a command (map)'),
    (27, 'r_forcehwlight 1', 'outside the RTX section'),
    (28, 'jpeg_quality 100', 'outside the RTX section'),
    (30, 'exec astra_importer_compat', 'outside the RTX section'),
]
FAKE = {
    'garrysmod/rtx.conf': b'rtx.a = 1\n',
    'garrysmod/dxvk.conf': b'd3d9.a = 1\n',
    'garrysmod/bin/win64/stdshader_dx6.dll': b'MZ shader',
    'garrysmod/bin/win64/stdshader_dx6.pdb': b'pdb',
    'garrysmod/bin/win64/stdshader_dx6_readme.txt': b'readme',
    'garrysmod/garrysmod/addons/remixbinary/lua/autorun/client/cl_rtx.lua': b'require("RTXFixesBinary")\n',
    'garrysmod/garrysmod/addons/remixbinary/materials/rtx/ignore.vtf': b'VTF',
    'garrysmod/garrysmod/addons/remixbinary/materials/rtx/replace_me/glassmat.vmt': b'"UnlitGeneric" {}\n',
    'garrysmod/garrysmod/addons/remixbinary/lua/old.lua.bak': b'old',
    'garrysmod/garrysmod/addons/Glass-Rewrite-Remix/.git': b'gitdir: ../../.git/modules/glass\n',
    'garrysmod/garrysmod/addons/Glass-Rewrite-Remix/.gitattributes': b'* text=auto\n',
    'garrysmod/garrysmod/addons/Glass-Rewrite-Remix/README.md': b'# Glass\n',
    'garrysmod/garrysmod/addons/Glass-Rewrite-Remix/lua/autorun/glass.lua': b'-- glass\n',
    'garrysmod/garrysmod/addons/Glass-Rewrite-Remix/lua/Thumbs.db': b'junk',
    'garrysmod/garrysmod/addons/maplib/.git/config': b'[core]\n',
    'garrysmod/garrysmod/addons/maplib/lua/includes/modules/maplib.lua': b'-- maplib\n',
    'garrysmod/garrysmod/addons/maplib/desktop.ini': b'junk',
    # ADR 0389: NikNaks may not be redistributed in the Steam Workshop, so its add-on is never packaged.
    'garrysmod/garrysmod/addons/NikNaks/lua/includes/modules/niknaks.lua': b'-- niknaks\n',
    'garrysmod/garrysmod/addons/rtx_agent/lua/autorun/client/rtx_agent.lua': b'-- agent\n',
    'garrysmod/garrysmod/addons/loose.txt': b'not an add-on',
    'garrysmod/garrysmod/cfg/autoexec.cfg': AUTOEXEC,
    'garrysmod/garrysmod/cfg/client.vdf': b'"vdf"',
    'garrysmod/garrysmod/lua/menu/problems/problems.lua': b'-- menu',
    'garrysmod/garrysmod/gamemodes/sandbox/entities/weapons/gmod_camera.lua': b'-- camera',
    'garrysmod/garrysmod/html/loading.png': b'PNG',
    'garrysmod/garrysmod/data/remix_map_configs/default.txt': b'map config',
    'garrysmod/rtx-remix/mods/base_mod/mod.usda': b'#usda 1.0\n',
    'garrysmod/rtx-remix/mods/base_mod/textures/a.dds': b'DDS a',
    'garrysmod/rtx-remix/mods/base_mod/breakable_glass/glass.usda': b'#usda 1.0\n',
    'garrysmod/rtx-remix/mods/~gmod_topbr/textures/b.dds': b'DDS b',
    'x86_64/Release/gmcl_RTXFixesBinary_win64.dll': b'MZ fixes',
    'x86_64/Release/gmcl_RTXFixesBinaryMain_win64.dll': b'MZ classic fixes',
    'x86_64/Release/gmcl_RTXFixesBinary_win64.lib': b'lib',
    'x86_64/Release/gmcl_rtxwater_win64.dll': b'MZ water',
    'x86_64/Release/gmcl_rtxwaterMain_win64.dll': b'MZ classic water',
    'x86_64/Release/gmcl_rtxdebug_win64.dll': b'MZ debug',
    'x86_64/Release/gmcl_rtxdebugMain_win64.dll': b'MZ classic debug',
    'source/debug/addon/lua/autorun/client/rtx_debug.lua': b'require("rtxdebug")\n',
}
DEBUG_ADDON_FILE = 'source/debug/addon/lua/autorun/client/rtx_debug.lua'
FAKE_MOD = 'garrysmod/rtx-remix/mods/base_mod/textures/a.dds'
EXPECTED_ROOTS = [
    'garrysmod/addons/maplib', 'garrysmod/addons/nativeloader',
    'garrysmod/addons/remixbinary', 'garrysmod/addons/rtx_agent', 'garrysmod/data/remix_map_configs',
    'garrysmod/lua/bin/gmcl_RTXFixesBinary_win64.dll',
    'garrysmod/lua/bin/gmcl_RTXFixesBinaryMain_win64.dll',
    'garrysmod/lua/bin/gmcl_rtxwater_win64.dll', 'garrysmod/lua/bin/gmcl_rtxwaterMain_win64.dll', 'rtx-remix/mods/base_mod', 'rtx-remix/mods/nativeloader_ui',
    'rtx-remix/mods/~gmod_topbr',
]
EXPECTED_LEFT_OUT = [
    'bin/win64/stdshader_dx6.pdb', 'bin/win64/stdshader_dx6_readme.txt', 'dxvk.conf', 'garrysmod/addons/loose.txt',
    'garrysmod/cfg/autoexec.cfg', 'garrysmod/cfg/client.vdf',
    'garrysmod/gamemodes/sandbox/entities/weapons/gmod_camera.lua', 'garrysmod/html/loading.png',
    'garrysmod/lua/menu/problems/problems.lua', 'rtx.conf',
]
EXPECTED_JUNK = [
    'garrysmod/addons/maplib/.git',
    'garrysmod/addons/maplib/desktop.ini', 'garrysmod/addons/remixbinary/lua/old.lua.bak',
]


def companion_files():
    """{package path: source} of the real companion add-on, .md files left out."""
    files = {'native/root/garrysmod/addons/nativeloader/' + p.relative_to(COMPANION).as_posix(): p
             for p in sorted(COMPANION.rglob('*')) if p.is_file() and p.suffix.lower() != '.md'}
    files.update({name: Path(source) for name, source in package_fixes.companion_catalog_sources().items()})
    for path in (REPO / 'companion/presentation').glob('*.txt'):
        files['native/root/rtx-remix/mods/nativeloader_ui/' + path.name] = path
    return files


def built_nlctl():
    """nlctl.exe when it is built and new enough (0.2.0, M5) to read these manifests."""
    for preset in ('win64-debug', 'win64-release'):
        exe = REPO / 'out' / 'build' / preset / 'loader' / 'cli' / 'nlctl.exe'
        if exe.is_file():
            done = subprocess.run([str(exe), 'version'], capture_output=True, text=True, encoding='utf-8')
            version = tuple(int(n) for n in re.findall(r'\d+', done.stdout)[:3])
            if done.returncode == 0 and version >= (0, 2, 0):
                return exe
    return None


class PackageFixesTests(unittest.TestCase):
    def setUp(self):
        scratch = REPO / 'out' / 'tmp'  # AGENTS.md rule 9
        scratch.mkdir(parents=True, exist_ok=True)
        self.tmp = tempfile.TemporaryDirectory(dir=scratch, prefix='package-fixes-')
        self.root = Path(self.tmp.name)
        self.repo = self.root / 'fixes'
        for rel, data in FAKE.items():
            self.write(self.repo / rel, data)
        (self.repo / 'garrysmod' / 'rtx-remix' / 'mods' / 'empty_mod').mkdir()

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, path, data):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path

    def run_tool(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = package_fixes.main(['--repo', str(self.repo), *map(str, args)])
        return code, out.getvalue(), err.getvalue()

    def build(self, *args):
        code, out, err = self.run_tool('--json', *args)
        self.assertEqual(code, 0, err)
        return json.loads(out)

    def manifest(self, folder):
        return json.loads((folder / 'native' / 'manifest.json').read_text(encoding='utf-8'))

    def leftovers(self):
        return [p.name for p in self.root.iterdir() if '.partial-' in p.name or '.old-' in p.name]

    def expected_files(self, *, debug=False):
        files = {
            'native/payload/shaders/stdshader_dx6.dll': 'garrysmod/bin/win64/stdshader_dx6.dll',
            'native/root/garrysmod/lua/bin/gmcl_RTXFixesBinary_win64.dll': 'x86_64/Release/gmcl_RTXFixesBinary_win64.dll',
            'native/root/garrysmod/lua/bin/gmcl_RTXFixesBinaryMain_win64.dll': 'x86_64/Release/gmcl_RTXFixesBinaryMain_win64.dll',
            'native/root/garrysmod/lua/bin/gmcl_rtxwater_win64.dll': 'x86_64/Release/gmcl_rtxwater_win64.dll',
            'native/root/garrysmod/lua/bin/gmcl_rtxwaterMain_win64.dll': 'x86_64/Release/gmcl_rtxwaterMain_win64.dll',
        }
        if debug:
            files['native/root/garrysmod/lua/bin/gmcl_rtxdebug_win64.dll'] = 'x86_64/Release/gmcl_rtxdebug_win64.dll'
            files['native/root/garrysmod/lua/bin/gmcl_rtxdebugMain_win64.dll'] = 'x86_64/Release/gmcl_rtxdebugMain_win64.dll'
            files['native/root/garrysmod/addons/rtx_debug/lua/autorun/client/rtx_debug.lua'] = DEBUG_ADDON_FILE
        for rel in FAKE:
            for area, target in (('garrysmod/garrysmod/addons/', 'native/root/garrysmod/addons/'),
                                 ('garrysmod/garrysmod/data/', 'native/root/garrysmod/data/'),
                                 ('garrysmod/rtx-remix/mods/', 'native/root/rtx-remix/mods/')):
                if rel.startswith(area) and rel.count('/') > area.count('/') and not any(
                        j in rel for j in ('.git', 'Thumbs.db', 'desktop.ini', '.bak', '/Glass-Rewrite-Remix/', '/NikNaks/')):
                    files[target + rel[len(area):]] = rel
        out = {key: self.repo / rel for key, rel in files.items()}
        out.update(companion_files())
        # The companion's translations, built from companion/i18n/*.po (companion_i18n.py): the whole table and its
        # parts for the client realm (ADR 0418).
        tables, addons = package_fixes.fixes_translation_tables()
        built = self.root / 'expected-i18n_data.lua'
        built.write_text(package_fixes.fixes_translation_text(tables, addons), encoding='utf-8', newline='\n')
        out[package_fixes.COMPANION_I18N] = built
        for name, text in package_fixes.companion_i18n.build_parts(tables, addons).items():
            part = self.root / ('expected-i18n-part-' + name)
            part.write_text(text, encoding='utf-8', newline='\n')
            out[package_fixes.COMPANION_I18N_PARTS + name] = part
        return out

    def test_manifest_structure(self):
        out = self.root / 'pkg'
        summary = self.build('--out', out)
        m = self.manifest(out)
        self.assertEqual(list(m), ['schema', 'id', 'name', 'version', 'kinds', 'requires_loader', 'requires_remix', 'files',
                                   'root_files', 'patch_sets', 'module_overrides', 'session_cvars'])
        # The companion carries the V2 render guard, which needs the loader's early view (ADR 0056).
        self.assertEqual((m['schema'], m['id'], m['requires_loader'], m['requires_remix']), (1, 'rtx-fixes', '>=0.10.0', True))
        self.assertEqual(m['name'], 'RTX fixes ' + m['version'])
        self.assertEqual(m['kinds'], ['lua-binary-module', 'lua-addon', 'root-files', 'patch-set', 'module-override'])
        # Seed data and the ToPBR converter's mod are create-only: what the fixes write there at run time
        # stays, and never blocks a reinstall. So is the startup text, which the player may edit.
        self.assertEqual(m['root_files'], [{'path': p, 'policy': 'create-only' if p.startswith('garrysmod/data/') or
                                            p in ('rtx-remix/mods/~gmod_topbr', 'rtx-remix/mods/nativeloader_ui')
                                            else 'replace-owned'} for p in EXPECTED_ROOTS])
        self.assertEqual(m['module_overrides'], [{'module': 'stdshader_dx6.dll', 'file': 'native/payload/shaders/stdshader_dx6.dll'}])
        self.assertEqual(m['session_cvars'], EXPECTED_CVARS)
        self.assertEqual(list(m['session_cvars']), list(EXPECTED_CVARS))  # file order, last assignment wins
        expected = self.expected_files()
        self.assertEqual(list(m['files']), sorted(expected, key=str.lower))
        self.assertEqual((summary['files'], summary['id'], summary['version']), (len(expected), 'rtx-fixes', m['version']))
        self.assertEqual(summary['mods'], ['base_mod', '~gmod_topbr'])
        self.assertEqual(summary['empty_mods'], ['empty_mod'])
        self.assertEqual(summary['addons'], ['maplib', 'remixbinary', 'rtx_agent', 'nativeloader'])
        self.assertEqual(summary['excluded_addons'], ['Glass-Rewrite-Remix', 'NikNaks'])
        self.assertEqual(summary['left_out'], EXPECTED_LEFT_OUT)
        self.assertEqual(summary['junk'], EXPECTED_JUNK)
        self.assertEqual(summary['patches'], 7)
        self.assertEqual(self.leftovers(), [])

    def test_the_startup_text_goes_where_no_lua_writes(self):
        # The review of 2026-11-16 (finding 17): any server's client Lua writes .txt files under garrysmod/data, so
        # the Remix splash's editable text goes to a folder of rtx-remix/mods (where runtime patch 0103 reads it),
        # create-only so the player's edits are kept.
        out = self.root / 'pkg'
        self.build('--out', out)
        m = self.manifest(out)
        self.assertEqual(package_fixes.STARTUP_TEXT, 'rtx-remix/mods/nativeloader_ui')
        self.assertEqual(sorted(p for p in m['files'] if '/nativeloader_ui/' in p),
                         sorted('native/root/rtx-remix/mods/nativeloader_ui/' + p.name
                                for p in (REPO / 'companion/presentation').glob('*.txt')))
        self.assertIn({'path': 'rtx-remix/mods/nativeloader_ui', 'policy': 'create-only'}, m['root_files'])
        self.assertFalse([r for r in m['root_files'] if r['path'].startswith('garrysmod/data/nativeloader_ui')])
        # A Remix mod of the fixes with the folder's name would overlap it: refused.
        self.write(self.repo / 'garrysmod' / 'rtx-remix' / 'mods' / 'NativeLoader_UI' / 'mod.usda', b'#usda 1.0\n')
        code, _, err = self.run_tool('--out', self.root / 'x')
        self.assertEqual(code, 1)
        self.assertIn('NativeLoader_UI', err)
        self.assertFalse((self.root / 'x').exists())

    def test_g1_retires_only_old_glass_and_its_exclusive_translations(self):
        folder = self.root / 'pkg'
        self.build('--out', folder)
        files = self.manifest(folder)['files']
        self.assertFalse([p for p in files if '/glass-rewrite-remix/' in p.lower()])
        for path in ('garrysmod/addons/remixbinary/materials/rtx/replace_me/glassmat.vmt',
                     'rtx-remix/mods/base_mod/breakable_glass/glass.usda'):
            self.assertIn('native/root/' + path, files)
        i18n = package_fixes.companion_i18n
        removed = package_fixes.retired_glass_phrases()
        self.assertIn('Turns props into glass upon left click', removed)
        built = (folder / package_fixes.COMPANION_I18N).read_text(encoding='utf-8')
        bundled = built.split('["addons"] = ', 1)[1]
        catalogs = folder / 'native/root/garrysmod/addons/nativeloader/resource/bundled-translations'
        for language in i18n.LANGUAGES:
            original = {e['msgid']: e['msgstr'] for e in i18n.read_po(str(Path(i18n.ADDON_I18N) / (language + '.po'))) if e['msgid']}
            expected = {s: t for s, t in original.items() if s not in removed}
            packaged = catalogs / (language + '.po')
            actual = {e['msgid']: e['msgstr'] for e in i18n.read_po(str(packaged)) if e['msgid']}
            self.assertEqual(actual, expected)
            self.assertNotIn('/Glass-Rewrite-Remix/', packaged.read_text(encoding='utf-8'))
            for text, translated in expected.items():
                self.assertIn('[%s] = %s,' % (i18n.lua_quote(text), i18n.lua_quote(translated)), bundled)
        for text in removed:
            self.assertNotIn('[%s] = ' % i18n.lua_quote(text), bundled)
        parts = folder / package_fixes.COMPANION_I18N_PARTS
        addon_parts = ''.join(part.read_text(encoding='utf-8') for part in parts.glob('addons_*.lua'))
        self.assertIn('return {', addon_parts)
        for text in removed:
            self.assertNotIn('[%s] = ' % i18n.lua_quote(text), addon_parts)
        self.assertEqual((catalogs / 'COPYING').read_bytes(), (Path(i18n.ADDON_I18N) / 'COPYING').read_bytes())

    def test_every_listed_file_matches_its_hash_and_nothing_is_unlisted(self):
        out = self.root / 'pkg'
        self.build('--out', out, '--with-debug-module')
        m = self.manifest(out)
        expected = self.expected_files(debug=True)
        on_disk = sorted(p.relative_to(out).as_posix() for p in (out / 'native').rglob('*') if p.is_file())
        self.assertEqual(on_disk, sorted(list(m['files']) + ['native/manifest.json']))
        self.assertEqual(set(m['files']), set(expected))
        for rel, info in m['files'].items():
            data = (out / rel).read_bytes()
            self.assertEqual(info, {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}, rel)
            self.assertEqual(data, expected[rel].read_bytes(), rel)
        for module in ('rtxwater', 'rtxwaterMain', 'rtxdebug', 'rtxdebugMain'):
            root = next(r for r in m['root_files'] if r['path'] == f'garrysmod/lua/bin/gmcl_{module}_win64.dll')
            self.assertEqual(root, {'path': root['path'], 'policy': 'replace-owned'})
        self.assertIn('garrysmod/addons/rtx_debug', [r['path'] for r in m['root_files']])

    def delivered_release(self, folder, *, days=180, test_hooks=False, sign=True):
        """A release folder as the import leaves it: two release DLLs, the record naming them, its signature."""
        import loader_update_release as release
        from datetime import datetime, timedelta, timezone
        folder.mkdir(parents=True)
        files = {}
        for name in ('winmm', 'wsock32'):
            data = b'MZ' + name.encode() + b' 0.17.0 ' + 'NATIVE_LOADER_RELEASE_BUILD'.encode('utf-16-le')
            if test_hooks:
                data += 'NATIVE_LOADER_TEST_HOOKS'.encode('utf-16-le')
            asset = 'gmod-native-loader-0.17.0-%s.dll' % name
            self.write(folder / asset, data)
            files['bin/win64/%s.dll' % name] = {'asset': asset, 'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
        now = datetime.now(timezone.utc)
        stamp = lambda dt: dt.strftime('%Y-%m-%dT%H:%M:%SZ')
        record = {'schema': 1, 'sequence': 1, 'issued': stamp(now - timedelta(days=1)), 'expires': stamp(now + timedelta(days=days)),
                  'disabled': False, 'release': {'version': '0.17.0', 'url': release.PROJECT + '/tag/v0.17.0',
                  'zip': {'asset': 'gmod-native-loader-0.17.0+1234abcd.zip', 'size': 1, 'sha256': 'e' * 64},
                  'files': files}, 'revoked': [], 'known': []}
        self.write(folder / 'loader-update.json', json.dumps(record).encode())
        if sign:
            subprocess.run([str(self.signer), 'sign', '--purpose', 'loader-update', '--key',
                            str(REPO / 'loader/tests/keys/test-only.json'), str(folder / 'loader-update.json')],
                           check=True, capture_output=True)
        else:
            self.write(folder / 'loader-update.json.sig', b'{"schema":1,"signatures":[]}')
        return folder

    def test_a_delivered_loader_update_travels_as_ordinary_payload(self):
        # ADR 0323: a released loader's four files go to native/payload/loader/ in a schema-1 manifest with no new
        # key or kind, only when a release key for loader-update signed the record (I2); an absent or empty folder
        # carries none; anything else stops the build before it writes.
        cli = built_nlctl()
        if not cli or not cli.with_name('nlctl_test.exe').is_file():
            self.skipTest('signing the delivered release needs the built test nlctl')
        self.signer = cli.with_name('nlctl_test.exe')
        # Here the fixture key stands for a release key: a key table that lists it as one.
        table = self.write(self.root / 'keys.inc', b'NL_KEY("test-only", both, "' + b'A' * 86 + b'==", release)\n')
        trust = ['--nlctl', self.signer, '--release-key-table', table]
        folder = self.delivered_release(self.root / 'inputs/loader')
        out = self.root / 'with-loader'
        self.build('--out', out, '--loader-update', folder, *trust)
        m = self.manifest(out)
        carried = sorted(rel for rel in m['files'] if rel.startswith(package_fixes.LOADER_PAYLOAD))
        self.assertEqual(carried, sorted(package_fixes.LOADER_PAYLOAD + n for n in os.listdir(folder)))
        for rel in carried:
            self.assertEqual((out / rel).read_bytes(), (folder / rel[len(package_fixes.LOADER_PAYLOAD):]).read_bytes())
        self.assertNotIn('loader', ''.join(m['kinds']))
        subprocess.run([str(cli), 'manifest', str(out)], check=True, capture_output=True)  # the loader's own check
        empty = self.root / 'inputs/empty'
        empty.mkdir()
        for absent in (empty, self.root / 'inputs/none'):
            out = self.root / ('without-' + absent.name)
            self.build('--out', out, '--loader-update', absent, *trust)
            self.assertFalse(any(rel.startswith(package_fixes.LOADER_PAYLOAD) for rel in self.manifest(out)['files']))
        refused = {
            'unsigned': (self.delivered_release(self.root / 'unsigned', sign=False), trust),
            # The real table: the fixture key is a development key there, so the record is not a release's.
            'development-signed': (self.delivered_release(self.root / 'dev-signed'), ['--nlctl', self.signer]),
            'test-hook-dll': (self.delivered_release(self.root / 'test-hooks', test_hooks=True), trust),
            'nearly-expired': (self.delivered_release(self.root / 'expiring', days=20), trust),
            'missing-record': (self.root / 'no-record', trust),
        }
        (self.root / 'no-record').mkdir()
        (self.root / 'no-record' / 'gmod-native-loader-0.17.0-winmm.dll').write_bytes(b'MZ')
        changed = self.delivered_release(self.root / 'changed')
        (changed / 'gmod-native-loader-0.17.0-winmm.dll').write_bytes(b'MZ another file')
        refused['changed-dll'] = (changed, trust)
        for name, (source, extra) in refused.items():
            code, _, err = self.run_tool('--out', self.root / ('blocked-' + name), '--loader-update', source, *extra)
            self.assertEqual(code, 1, name)
            self.assertIn('delivered loader update', err, name)  # a PackageError, never a traceback (M10)
            self.assertFalse((self.root / ('blocked-' + name)).exists(), name)

    def test_reserved_inputs_fail_before_the_fixes_part_is_written(self):
        recipe = self.write(self.root / 'private-check/render-recipes.json', Path(package_fixes.PROJECT_RECIPES).read_bytes())
        out = self.root / 'blocked'
        private_marker = b'{"schema":1,"protection":"unprotected","secret":"DUMMY_PRIVATE_INPUT"}'
        self.write(Path(str(recipe) + '.sig'), private_marker)
        code, stdout, stderr = self.run_tool('--out', out, '--render-recipes', recipe)
        self.assertEqual(code, 1)
        self.assertNotIn('DUMMY_PRIVATE_INPUT', stdout + stderr)
        self.assertFalse(out.exists())
        Path(str(recipe) + '.sig').unlink()
        book = json.loads(recipe.read_bytes())
        book['sequence'] = 0
        recipe.write_text(json.dumps(book), encoding='utf-8')
        self.assertEqual(self.run_tool('--out', out, '--render-recipes', recipe)[0], 1)
        self.assertFalse(out.exists())

    def test_combined_package_keeps_exact_recipe_bytes_and_optional_sidecar(self):
        import package_workshop
        recipe = self.write(self.root / 'inputs/render-recipes.json', Path(package_fixes.PROJECT_RECIPES).read_bytes())
        unsigned = self.root / 'unsigned'
        self.build('--out', unsigned, '--render-recipes', recipe)
        rel = package_fixes.RECIPE_PAYLOAD
        original = self.manifest(unsigned)
        self.assertEqual((unsigned / rel).read_bytes(), recipe.read_bytes())
        self.assertNotIn(rel + '.sig', original['files'])
        self.assertEqual(original['patch_sets'], package_fixes.patch_sets())
        book = json.loads(recipe.read_bytes())
        if book['sequence'] == 1:
            self.assertEqual(sum(len(s['patches']) for s in book['sets']), 14)
        cli = built_nlctl()
        if not cli:
            self.skipTest('signing the package fixture needs a built nlctl')
        subprocess.run([str(cli), 'sign', '--purpose', 'render-recipes', '--key',
                        str(REPO / 'loader/tests/keys/test-only.json'), str(recipe)], check=True, capture_output=True)
        signed = self.root / 'signed'
        code, _, _ = self.run_tool('--out', signed, '--render-recipes', recipe)
        self.assertEqual(code, 1)  # the normal reader rejects the fixture key
        cli = cli.with_name('nlctl_test.exe')
        self.build('--out', signed, '--render-recipes', recipe, '--nlctl', cli)
        # The same combining and packing path as build_package.py, with a small second part.
        part = self.root / 'content'
        content = self.write(part / 'native/root/rtx-remix/mods/recipe_fixture/mod.usda', b'#usda 1.0')
        self.write(part / 'native/manifest.json', json.dumps({
            'schema': 1, 'id': 'content', 'version': '1.0.0', 'kinds': ['root-files'],
            'root_files': [{'path': 'rtx-remix/mods/recipe_fixture'}],
            'files': {content.relative_to(part).as_posix(): {'size': 9, 'sha256': hashlib.sha256(content.read_bytes()).hexdigest()}}
        }).encode())
        for candidate in (unsigned, signed):
            gma = self.root / (candidate.name + '.gma')
            package_workshop.combine([candidate, part], 'gmod-rtx-remix', '1.0.0', None,
                                     {'title': 'recipe fixture', 'type': 'tool', 'tags': []}, None, gma, nlctl=cli)
            packed = package_workshop.Part(gma)
            try:
                self.assertEqual(packed.manifest['patch_sets'], original['patch_sets'])
                self.assertEqual(rel + '.sig' in packed.entries, candidate == signed)
                self.assertEqual(rel + '.sig' in packed.manifest['files'], candidate == signed)
                for name in ([rel, rel + '.sig'] if candidate == signed else [rel]):
                    data = (candidate / name).read_bytes()
                    self.assertEqual(packed.manifest['files'][name], {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()})
                    self.assertEqual(packed._read(packed.entries[name]), data)
            finally:
                packed.close()

    def test_the_debug_module_comes_with_its_add_on_or_not_at_all(self):
        shutil.rmtree(self.repo / 'source' / 'debug')
        code, _, err = self.run_tool('--out', self.root / 'pkg', '--with-debug-module')
        self.assertEqual(code, 1)
        self.assertIn('source', err)
        self.assertIn('debug', err)
        self.assertFalse((self.root / 'pkg').exists())

    def test_client_bootstrap_has_a_hashed_root_and_required_notices(self):
        module = self.write(self.root / 'client' / package_fixes.CLIENT_BOOTSTRAP, b'MZ verified bootstrap')
        out = self.root / 'pkg'
        summary = self.build('--out', out, '--client-bootstrap', module)
        manifest = self.manifest(out)
        path = 'garrysmod/lua/bin/' + package_fixes.CLIENT_BOOTSTRAP
        self.assertEqual(manifest['requires_loader'], '>=0.10.0')
        digest = hashlib.sha256(module.read_bytes()).hexdigest()
        self.assertEqual(manifest['files']['native/root/' + path], {'size': module.stat().st_size, 'sha256': digest})
        self.assertIn({'path': path, 'policy': 'replace-owned'}, manifest['root_files'])
        self.assertEqual(summary['modules'][package_fixes.CLIENT_BOOTSTRAP], digest)
        notices = out / 'native/root/garrysmod/addons/nativeloader/resource/native-client'
        self.assertEqual((notices / 'LICENSE-MIT.txt').read_bytes(), (REPO / 'LICENSE').read_bytes())
        self.assertEqual((notices / 'LICENSE-GarrysModSDK.txt').read_bytes(), (REPO / 'third_party/gmod/LICENSE').read_bytes())
        code, _, err = self.run_tool('--out', self.root / 'excluded', '--client-bootstrap', module,
                                     '--exclude-addon', 'nativeloader')
        self.assertEqual(code, 1)
        self.assertIn('requires the nativeloader companion', err)
        self.assertFalse((self.root / 'excluded').exists())

    def test_lua_bin_adds_this_repositorys_modules_as_binary_modules(self):
        client = self.write(self.root / 'guard' / 'gmcl_nlengineguard_win64.dll', b'MZ client guard')
        server = self.write(self.root / 'guard' / 'gmsv_nlengineguard_win64.dll', b'MZ server guard')
        out = self.root / 'pkg'
        summary = self.build('--out', out, '--lua-bin', client, '--lua-bin', server)
        manifest = self.manifest(out)
        for module in (client, server):
            path = 'garrysmod/lua/bin/' + module.name
            digest = hashlib.sha256(module.read_bytes()).hexdigest()
            self.assertEqual(manifest['files']['native/root/' + path], {'size': module.stat().st_size, 'sha256': digest})
            self.assertEqual(summary['modules'][module.name], digest)
            self.assertIn({'path': path, 'policy': 'replace-owned'}, manifest['root_files'])
        self.assertIn('lua-binary-module', summary['kinds'])
        # Not a module name, a module packaged already, a missing file: refused, nothing written.
        bad = self.write(self.root / 'guard' / 'engineguard.dll', b'MZ')
        twice = self.write(self.root / 'guard' / package_fixes.MAIN_MODULE, b'MZ again')
        for given, words in ((bad, 'expected a gmcl_'), (twice, 'packaged already'),
                             (self.root / 'guard' / 'gmcl_missing_win64.dll', 'no such file')):
            target = self.root / ('refused-' + Path(given).stem)
            code, _, err = self.run_tool('--out', target, '--lua-bin', given)
            self.assertEqual(code, 1, given)
            self.assertIn(words, err)
            self.assertFalse(target.exists())

    def test_steam_files_configs_and_junk_stay_out(self):
        out = self.root / 'pkg'
        self.build('--out', out)
        paths = [p.relative_to(out).as_posix().lower() for p in out.rglob('*') if p.is_file()]
        for banned in ('lua/menu', 'gamemodes', 'html', '/cfg/', 'rtx.conf', 'dxvk.conf', '.pdb', '.lib', '.bak',
                       '/.git', 'thumbs.db', 'desktop.ini', 'loose.txt', 'readme.txt',
                       'nativeloader.lua.md', 'gmcl_rtxdebug'):
            self.assertFalse([p for p in paths if banned in p], banned)
        self.assertIn('native/root/garrysmod/addons/nativeloader/lua/autorun/client/nativeloader.lua', paths)
        self.assertIn('native/root/garrysmod/data/remix_map_configs/default.txt', paths)  # seed data, create-only
        self.assertFalse([p for p in paths if '/glass-rewrite-remix/' in p])

    def test_session_cvars_from_the_rtx_section(self):
        summary = self.build('--out', self.root / 'pkg')
        report = summary['session_cvars']
        self.assertEqual(report['source'], str(self.repo / 'garrysmod' / 'garrysmod' / 'cfg' / 'autoexec.cfg'))
        self.assertEqual(report['section'], 'RTX stack required settings (test)')
        self.assertEqual(report['count'], len(EXPECTED_CVARS))
        self.assertEqual([(s['line'], s['text']) for s in report['skipped']], [(n, t) for n, t, _ in EXPECTED_SKIPPED])
        for skip, (_, _, reason) in zip(report['skipped'], EXPECTED_SKIPPED):
            self.assertIn(reason, skip['reason'])

    def test_session_cvars_whole_file_without_an_rtx_section(self):
        cfg = self.write(self.root / 'mine.cfg', '\n'.join([
            RULE, '// Video settings', RULE,
            'r_3dsky 0', '"r_quoted" 1', 'r_unterminated "1', 'exec foo', 'mat_specular "0" // ok', 'mat_x ""',
        ]).encode('ascii'))
        out = self.root / 'pkg'
        report = self.build('--out', out, '--cvars-from', cfg)['session_cvars']
        self.assertEqual(self.manifest(out)['session_cvars'], {'r_3dsky': '0', 'mat_specular': '0', 'mat_x': ''})
        self.assertIsNone(report['section'])
        self.assertEqual([(s['line'], s['text']) for s in report['skipped']],
                         [(5, '"r_quoted" 1'), (6, 'r_unterminated "1'), (7, 'exec foo')])

    def test_patch_sets_match_the_research_table(self):
        out = self.root / 'pkg'
        self.build('--out', out)
        sets = self.manifest(out)['patch_sets']
        self.assertEqual([(s['module'], len(s['patches'])) for s in sets],
                         [('engine.dll', 2), ('shaderapidx9.dll', 3), ('materialsystem.dll', 1), ('datacache.dll', 1)])
        names = [p['name'] for s in sets for p in s['patches']]
        self.assertEqual(len(names), len(set(names)))
        for s in sets:
            self.assertRegex(s['module'], r'^[a-z0-9_]+\.dll$')
            for p in s['patches']:
                self.assertEqual(list(p), ['name', 'find', 'offset', 'replace'])
                self.assertRegex(p['name'], r'^[a-z0-9_]{1,64}$')
                self.assertRegex(p['find'], r'^(?:[0-9a-f]{2}|\?\?){1,256}$')
                self.assertRegex(p['replace'], r'^(?:[0-9a-f]{2}){1,256}$')
                self.assertNotEqual(set(p['find']), {'?'})
                self.assertLessEqual(p['offset'] + len(p['replace']) // 2, len(p['find']) // 2, p['name'])
        # docs/RESEARCH.md section 12 tables the seven patches64 patches; the data must be the same.
        research = (REPO / 'docs' / 'RESEARCH.md').read_text(encoding='utf-8').split('## 12. ', 1)[1]
        table = re.findall(r'^\| (\w+) \| `([0-9a-f?]+)` \((\d+)\) \| `([0-9a-f]+)` \|', research, re.M)
        self.assertEqual(len(table), 7)
        self.assertEqual([(s['module'], p['find'], p['offset'], p['replace']) for s in sets for p in s['patches']],
                         [(d + '.dll', f, int(o), r) for d, f, o, r in table])

    def test_switches_and_exclusions(self):
        out = self.root / 'pkg'
        summary = self.build('--out', out, '--no-patch-sets', '--no-session-cvars', '--exclude-addon', 'rtx_agent',
                             '--exclude-addon', 'NATIVELOADER', '--id', 'my-fixes', '--version', '1.2.3-rc.1+b.5',
                             '--name', 'Test fixes')
        m = self.manifest(out)
        self.assertNotIn('patch_sets', m)
        self.assertNotIn('session_cvars', m)
        self.assertEqual(m['kinds'], ['lua-binary-module', 'lua-addon', 'root-files', 'module-override'])
        self.assertEqual((m['id'], m['version'], m['name']), ('my-fixes', '1.2.3-rc.1+b.5', 'Test fixes'))
        self.assertEqual(m['requires_loader'], '>=0.2.0', 'without the companion the M5 minimum stays')
        roots = [r['path'] for r in m['root_files']]
        self.assertNotIn('garrysmod/addons/rtx_agent', roots)
        self.assertNotIn('garrysmod/addons/nativeloader', roots)
        self.assertFalse([f for f in m['files'] if '/rtx_agent/' in f or '/nativeloader/' in f])
        self.assertEqual(summary['excluded_addons'], ['Glass-Rewrite-Remix', 'nativeloader', 'NikNaks', 'rtx_agent'])
        self.assertIsNone(summary['session_cvars'])
        self.assertEqual(summary['patches'], 0)
        self.assertEqual(summary['left_out'], EXPECTED_LEFT_OUT)  # an excluded add-on is reported by name only

    def test_default_version_and_reproducible_output(self):
        stamp = calendar.timegm((2026, 1, 1, 0, 0, 0))
        for path in self.repo.rglob('*'):
            os.utime(path, (stamp, stamp))
        newest = calendar.timegm((2030, 1, 2, 3, 4, 5))  # newer than every other input, the companion included
        os.utime(self.repo / FAKE_MOD, (newest, newest))
        a, b = self.root / 'a', self.root / 'b'
        self.build('--out', a, '--gma', self.root / 'a.gma')
        self.build('--out', b, '--gma', self.root / 'b.gma')
        first = (a / 'native' / 'manifest.json').read_bytes()
        self.assertEqual(first, (b / 'native' / 'manifest.json').read_bytes())
        self.assertEqual((self.root / 'a.gma').read_bytes(), (self.root / 'b.gma').read_bytes())
        digest = hashlib.sha256(FAKE['x86_64/Release/gmcl_RTXFixesBinary_win64.dll']).hexdigest()
        self.assertEqual(json.loads(first)['version'], '0.0.0-dev.203001020304+' + digest[:8])
        with gmapack.read_gma(str(self.root / 'a.gma')) as g:
            self.assertEqual(g.timestamp, newest)

    def test_force_replaces_only_a_package_folder(self):
        out = self.root / 'pkg'
        self.build('--out', out)
        self.write(self.repo / FAKE_MOD, b'DDS a v2')
        code, _, _ = self.run_tool('--out', out)
        self.assertEqual(code, 1)
        self.build('--out', out, '--force')
        self.assertEqual((out / 'native' / 'root' / 'rtx-remix' / 'mods' / 'base_mod' / 'textures' / 'a.dds').read_bytes(),
                         b'DDS a v2')
        self.assertEqual(self.leftovers(), [])

    def test_archive_holds_the_same_files_in_their_case(self):
        out, gma = self.root / 'pkg', self.root / 'pkg.gma'
        self.build('--out', out, '--gma', gma)
        with gmapack.read_gma(str(gma)) as g:
            names = sorted(e['name'] for e in g.files)
        folder = sorted(p.relative_to(out).as_posix() for p in out.rglob('*') if p.is_file())
        self.assertEqual(names, folder)
        self.assertIn('native/root/garrysmod/addons/remixbinary/lua/autorun/client/cl_rtx.lua', names)
        self.assertFalse([n for n in names if '/Glass-Rewrite-Remix/' in n])
        first = gma.read_bytes()
        code, _, _ = self.run_tool('--gma', gma)
        self.assertEqual(code, 1)  # exists, no --force
        self.build('--gma', gma, '--force')
        self.assertEqual(gma.read_bytes(), first)
        self.assertEqual(self.leftovers(), [])

    def test_refusals_leave_nothing_behind(self):
        busy = self.write(self.root / 'busy' / 'file.txt', b'user data')
        cases = [
            [],                                                       # neither --out nor --gma
            ['--out', self.root / 'x', '--exclude-addon', 'nosuch'],
            ['--out', self.root / 'x', '--cvars-from', self.root / 'nowhere.cfg'],
            ['--out', self.root / 'x', '--modules-from', self.root / 'nowhere'],
            ['--out', self.root / 'x', '--id', 'Bad_Id'],
            ['--out', self.root / 'x', '--version', '1.0'],
            ['--out', busy.parent],
            ['--out', busy.parent, '--force'],
            ['--out', self.repo / 'out'],
            ['--out', self.root / 'x', '--gma', self.root / 'x' / 'in.gma'],
        ]
        for args in cases:
            code, _, err = self.run_tool(*args)
            self.assertEqual(code, 1, args)
            self.assertTrue(err.startswith('error: '), err)
        self.assertEqual(busy.read_bytes(), b'user data')
        self.assertFalse((self.root / 'x').exists())
        self.assertFalse((self.repo / 'out').exists())
        self.assertEqual(self.leftovers(), [])

    def test_inputs_the_loader_would_refuse(self):
        addons = self.repo / 'garrysmod' / 'garrysmod' / 'addons'
        for rel, needle in (('rtx_agent/café.lua', 'café.lua'), ('rtx_agent/short~1.lua', 'short~1.lua'),
                            ('My Addon/lua/x.lua', 'My Addon')):
            bad = self.write(addons / rel, b'x')
            code, _, err = self.run_tool('--out', self.root / 'x')
            self.assertEqual(code, 1, rel)
            self.assertIn(needle, err)
            bad.unlink()
            if bad.parent.parent.name == 'My Addon':
                bad.parent.rmdir()
                bad.parent.parent.rmdir()
        (addons / 'emptysub').mkdir()  # an uninitialised submodule
        code, _, err = self.run_tool('--out', self.root / 'x')
        self.assertEqual(code, 1)
        self.assertIn('git submodule', err)
        self.build('--out', self.root / 'x', '--exclude-addon', 'emptysub')
        (addons / 'emptysub').rmdir()
        for rel in ('x86_64/Release/gmcl_RTXFixesBinaryMain_win64.dll', 'x86_64/Release/gmcl_rtxwater_win64.dll',
                    'x86_64/Release/gmcl_rtxwaterMain_win64.dll', 'x86_64/Release/gmcl_rtxdebugMain_win64.dll',
                    'garrysmod/bin/win64/stdshader_dx6.dll'):
            (self.repo / rel).unlink()
            code, _, err = self.run_tool('--out', self.root / 'y', '--with-debug-module')
            self.assertEqual(code, 1, rel)
            self.assertIn(Path(rel).name, err)
            self.write(self.repo / rel, FAKE[rel])
        self.assertFalse((self.root / 'y').exists())
        self.assertEqual(self.leftovers(), [])

    def test_private_looking_files_are_refused_unless_named(self):
        tree = self.repo / 'garrysmod'
        private = {  # source: package path
            tree / 'garrysmod/addons/remixbinary/lua/debug.log': 'native/root/garrysmod/addons/remixbinary/lua/debug.log',
            tree / 'rtx-remix/mods/base_mod/logs/capture.txt': 'native/root/rtx-remix/mods/base_mod/logs/capture.txt',
            tree / 'garrysmod/data/remix_map_configs/user.conf': 'native/root/garrysmod/data/remix_map_configs/user.conf',
        }
        for source in private:
            self.write(source, b'private')
        code, _, err = self.run_tool('--out', self.root / 'x')
        self.assertEqual(code, 1)
        for rel in private.values():
            self.assertIn(rel, err)
        self.assertFalse((self.root / 'x').exists())
        self.assertEqual(self.leftovers(), [])
        allow = [arg for rel in private.values() for arg in ('--allow-private', rel)]
        summary = self.build('--out', self.root / 'pkg', *allow)
        self.assertEqual(summary['allowed_private'], sorted(private.values(), key=str.lower))
        self.assertLessEqual(set(private.values()), set(self.manifest(self.root / 'pkg')['files']))
        rows = [line.split('\t') for line in (self.root / 'pkg.inventory.txt').read_text(encoding='utf-8').splitlines()[2:]]
        notes = {row[2]: row[4] for row in rows}
        for rel in private.values():
            self.assertTrue(notes[rel].startswith('allowed with --allow-private: '), rel)

    def test_lua_sidecar_docs_stay_in_source_and_out_of_deployed_scripts(self):
        source = self.repo / 'garrysmod/garrysmod/addons/maplib'
        lua = self.write(source / 'lua/entities/fixture.lua', b'ENT.Type="anim"')
        doc = self.write(source / 'lua/entities/fixture.lua.md', b'# Source documentation')
        readme = self.write(source / 'README.md', b'# Addon license and documentation')
        folder = self.root / 'pkg'
        summary = self.build('--out', folder)
        files = self.manifest(folder)['files']
        prefix = 'native/root/garrysmod/addons/maplib/'
        self.assertIn(prefix + 'lua/entities/fixture.lua', files)
        self.assertIn(prefix + 'README.md', files)
        self.assertNotIn(prefix + 'lua/entities/fixture.lua.md', files)
        self.assertEqual(doc.read_bytes(), b'# Source documentation')
        self.assertIn('garrysmod/addons/maplib/lua/entities/fixture.lua.md', summary['junk'])
        self.assertTrue(lua.is_file() and readme.is_file())

    def test_map_compile_logs_stay_out_as_junk(self):
        # The real fixes keep vbsp/vvis/vrad logs beside their maps; they are not a reason to refuse.
        self.write(self.repo / 'garrysmod/garrysmod/addons/remixbinary/maps/gm_construct_rtx.log', b'compile log')
        summary = self.build('--out', self.root / 'pkg')
        self.assertIn('garrysmod/addons/remixbinary/maps/gm_construct_rtx.log', summary['junk'])
        self.assertNotIn('native/root/garrysmod/addons/remixbinary/maps/gm_construct_rtx.log',
                         self.manifest(self.root / 'pkg')['files'])

    def test_an_inventory_beside_each_output_lists_every_file(self):
        out, gma = self.root / 'pkg', self.root / 'pkg.gma'
        summary = self.build('--out', out, '--gma', gma)
        inventories = [str(self.root / 'pkg.inventory.txt'), str(self.root / 'pkg.gma.inventory.txt')]
        self.assertEqual(summary['inventory'], inventories)
        m, expected = self.manifest(out), self.expected_files()
        manifest = (out / 'native' / 'manifest.json').read_bytes()
        for inventory in inventories:
            lines = Path(inventory).read_text(encoding='utf-8').splitlines()
            self.assertTrue(lines[0].startswith('# rtx-fixes %s: %d files' % (m['version'], len(m['files']))), lines[0])
            rows = [line.split('\t') for line in lines[2:]]
            self.assertEqual([row[2] for row in rows], sorted(m['files'], key=str.lower) + ['native/manifest.json'])
            for size, sha256, path, source, note in rows[:-1]:
                self.assertEqual({'size': int(size), 'sha256': sha256}, m['files'][path])
                if path == package_fixes.COMPANION_I18N or path.startswith(package_fixes.COMPANION_I18N_PARTS):
                    # built at packing time (the whole table and its parts, ADR 0418): named by their sources
                    self.assertEqual((Path(source), note), (REPO / 'companion' / 'i18n', 'built from the .po files by companion_i18n.py'))
                    continue
                self.assertEqual((Path(source), note), (expected[path], ''))
            self.assertEqual(rows[-1][:3], [str(len(manifest)), hashlib.sha256(manifest).hexdigest(), 'native/manifest.json'])

    def test_text_summary(self):
        code, out, err = self.run_tool('--out', self.root / 'pkg')
        self.assertEqual(code, 0, err)
        self.assertRegex(out, r'^Package rtx-fixes 0\.0\.0-dev\.\d{12}\+[0-9a-f]{8}: \d+ files')
        self.assertIn('section "RTX stack required settings (test)"', out)
        self.assertIn('skipped line 27: r_forcehwlight 1 (outside the RTX section)', out)

    @unittest.skipUnless(built_nlctl(), 'nlctl.exe 0.2.0 or newer is not built (tools\\build.ps1)')
    def test_nlctl_accepts_the_folder_and_the_archive(self):
        out, gma = self.root / 'pkg', self.root / 'pkg.gma'
        self.build('--out', out, '--gma', gma, '--with-debug-module')
        for location in (out, gma):
            done = subprocess.run([str(built_nlctl()), 'manifest', str(location), '--json'], capture_output=True, text=True,
                                  encoding='utf-8')
            self.assertEqual(done.returncode, 0, done.stderr)
            self.assertEqual(json.loads(done.stdout)['id'], 'rtx-fixes')


if __name__ == '__main__':
    unittest.main()
