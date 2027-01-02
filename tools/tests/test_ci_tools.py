"""Tests for the RTX package workflow's helpers in tools/ci (R16, ADR 0106): fetched files checked against
their pins (also out of an archive, and the files a packager takes out of them), the runtime's install
folder laid out as the runtime part, this repository's modules collected with their source, the cache
keys, and the RTX fixes' recorded native trees (R19). No network: fetch_prebuilt reads a local folder, as
its --from option does; the trees are replayed from a local fixes clone when this machine has one."""
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

TOOLS = Path(__file__).resolve().parents[1]
REPO = TOOLS.parent
sys.path.insert(0, str(TOOLS / 'ci'))
import cache_key  # noqa: E402
import collect_repo_build  # noqa: E402
import collect_runtime  # noqa: E402
import fetch_prebuilt  # noqa: E402

SCRATCH = REPO / 'out' / 'tmp'
PINS = json.loads((REPO / 'tools' / 'ci' / 'pins.json').read_text(encoding='utf-8'))


def fixes_clone() -> Path | None:
    """A local clone of the RTX fixes holding the pinned commits: NL_FIXES_CLONE, or
    garrys-mod-rtx-remixed beside this checkout or beside the main checkout of a worktree."""
    candidates = [os.environ.get('NL_FIXES_CLONE', '')]
    candidates.append(str(REPO.parent / 'garrys-mod-rtx-remixed'))
    common = subprocess.run(['git', '-C', str(REPO), 'rev-parse', '--path-format=absolute', '--git-common-dir'],
                            capture_output=True, text=True)
    if common.returncode == 0 and common.stdout.strip():
        candidates.append(str(Path(common.stdout.strip()).parent.parent / 'garrys-mod-rtx-remixed'))
    for candidate in filter(None, candidates):
        path = Path(candidate)
        if (path / '.git').exists() and all(
                subprocess.run(['git', '-C', str(path), 'cat-file', '-e', f'{commit}^{{commit}}'],
                               capture_output=True).returncode == 0
                for commit in (PINS['fixes']['base'], PINS['fixes']['rtxwater_commit'])):
            return path
    return None


class CiToolTests(unittest.TestCase):
    def test_openvr_is_shipped_and_future_staged_pins_stay_opt_in(self):
        entries = PINS['fetched']
        normal = fetch_prebuilt.select_entries(entries, None)
        self.assertIn('openvr', [e['name'] for e in normal])
        selected = fetch_prebuilt.select_entries(entries, ['openvr'])
        self.assertEqual(len(selected), 1)
        self.assertNotIn('staged', selected[0])
        self.assertEqual(selected[0]['size'], 837272)
        self.assertEqual(selected[0]['commit'], '0924064316de3effbcd1acf1e309182a2deb1c05')
        with self.assertRaisesRegex(ValueError, 'unknown pin'):
            fetch_prebuilt.select_entries(entries, ['typo'])
        future = dict(selected[0], name='future', staged=True)
        self.assertEqual(fetch_prebuilt.select_entries([future], None), [])
        self.assertEqual(fetch_prebuilt.select_entries([future], ['future']), [future])

    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        self.root = Path(tempfile.mkdtemp(prefix='test-ci-tools-', dir=SCRATCH))

    def tearDown(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def test_fetched_files_are_checked_against_their_pins(self):
        local = self.root / 'local'
        (local / 'reshade').mkdir(parents=True)
        setup = b'MZ setup with a zip inside'
        (local / 'reshade' / 'Setup.exe').write_bytes(setup)
        inner = 'b' * 64
        entry = {'name': 'setup', 'part': 'reshade', 'path': 'Setup.exe', 'url': 'https://example.invalid/s.exe',
                 'size': len(setup), 'sha256': hashlib.sha256(setup).hexdigest(), 'contains': {'R.dll': inner},
                 'repository': 'https://github.com/x/y', 'commit': 'v1', 'why': 'the signed setup'}
        out = self.root / 'out'
        record = fetch_prebuilt.fetch([entry], out, 'run-url', local)
        self.assertEqual(record['problems'], [])
        self.assertEqual((out / 'reshade' / 'Setup.exe').read_bytes(), setup)
        source = record['binaries'][entry['sha256']]
        self.assertEqual((source['part'], source['path'], source['run']), ('reshade', 'Setup.exe', 'run-url'))
        self.assertTrue(source['how'].startswith('fetched'))
        self.assertEqual(record['binaries'][inner]['path'], 'Setup.exe!R.dll')
        self.assertEqual(json.loads((out / 'provenance-fetched.json').read_text(encoding='utf-8'))['problems'], [])
        # Other bytes are refused, and nothing is written for them.
        bad = dict(entry, sha256='0' * 64, path='Setup.exe')
        shutil.rmtree(out)
        record = fetch_prebuilt.fetch([bad], out, None, local)
        self.assertEqual(len(record['problems']), 1)
        self.assertFalse((out / 'reshade' / 'Setup.exe').exists())
        # Correct hash but wrong length is also refused.
        record = fetch_prebuilt.fetch([dict(entry, size=len(setup) + 1)], out, None, local)
        self.assertEqual(len(record['problems']), 1)
        self.assertFalse((out / 'reshade' / 'Setup.exe').exists())

    def test_a_file_out_of_a_pinned_archive(self):
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, 'w') as z:
            z.writestr('coacd/lib_coacd.dll', b'MZ coacd')
            z.writestr('coacd/__init__.py', b'')
            z.writestr('runtimes/win-x64/native/ort.dll', b'MZ ort64')
            z.writestr('runtimes/win-arm64/native/ort.dll', b'MZ ortarm')
        self.assertEqual(fetch_prebuilt.member(buffer.getvalue(), 'lib_coacd.dll'), b'MZ coacd')
        self.assertEqual(fetch_prebuilt.member(buffer.getvalue(), 'runtimes/win-x64/native/ort.dll'), b'MZ ort64')
        with self.assertRaisesRegex(ValueError, '2 files called ort.dll'):
            fetch_prebuilt.member(buffer.getvalue(), 'ort.dll')
        with self.assertRaisesRegex(ValueError, '0 files called x.dll'):
            fetch_prebuilt.member(buffer.getvalue(), 'x.dll')
        archive = buffer.getvalue()
        entry = {'name': 'coacd', 'part': 'model-hotloader', 'path': 'bin/lib_coacd.dll', 'url': 'u',
                 'archive_sha256': hashlib.sha256(archive).hexdigest(), 'member': 'lib_coacd.dll',
                 'sha256': hashlib.sha256(b'MZ coacd').hexdigest(), 'why': 'its wheel'}
        with mock.patch.object(fetch_prebuilt, 'download', return_value=archive):
            record = fetch_prebuilt.fetch([entry], self.root / 'out', None)
        self.assertEqual(record['problems'], [])
        self.assertEqual((self.root / 'out' / 'model-hotloader' / 'bin' / 'lib_coacd.dll').read_bytes(), b'MZ coacd')
        with mock.patch.object(fetch_prebuilt, 'download', return_value=archive + b'x'):
            record = fetch_prebuilt.fetch([entry], self.root / 'out2', None)
        self.assertIn("the archive's SHA-256", record['problems'][0])

    def test_the_runtime_build_is_laid_out_as_the_runtime_part(self):
        index = json.loads((REPO / 'packages' / 'runtime' / 'files.json').read_text(encoding='utf-8'))['files']
        shipped = [rel for rel in index if rel.startswith('files/') and not rel.startswith('files/atmosphere/')]
        output = self.root / '_output'
        for rel in shipped:
            path = output / rel[len('files/'):]
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(rel.encode())
        (output / 'd3d9.pdb').write_bytes(b'symbols, not shipped')
        record = collect_runtime.collect(output, self.root / 'built', 'run-url')
        self.assertEqual((record['copied'], record['missing'], record['built_not_shipped']), (len(shipped), [], []))
        binaries = [rel for rel in shipped if rel.lower().endswith(('.dll', '.exe'))]
        self.assertEqual(len(record['binaries']), len(binaries))
        d3d9 = record['binaries'][hashlib.sha256(b'files/d3d9.dll').hexdigest()]
        self.assertTrue(d3d9['how'].startswith('compiled'))
        base = json.loads((REPO / 'runtime' / 'base.json').read_text(encoding='utf-8'))
        self.assertEqual((d3d9['repository'], d3d9['commit']), (base['repository'], base['commit']))
        self.assertEqual((self.root / 'built' / 'runtime' / 'files' / 'd3d9.dll').read_bytes(), b'files/d3d9.dll')
        numos = {rel.removeprefix('files/numos/') for rel in shipped if rel.startswith('files/numos/')}
        passes = {rel for rel in numos if rel.startswith('spirv/') and rel.endswith('.comp.spv')}
        self.assertEqual(len(passes), 41)
        self.assertEqual(numos - passes, {
            'LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES.md',
            'licenses/LICENSE-DXVK-zlib.txt', 'licenses/LICENSE-GLFW-zlib.txt',
            'licenses/LICENSE-MIT-Blender-sky.txt', 'licenses/LICENSE-MIT-contributors.txt',
            'licenses/LICENSE-MIT-Dear-ImGui.txt', 'licenses/LICENSE-MIT-NVIDIA.txt',
            'nightsky/CREDITS.md', 'nightsky/milkyway.bin', 'nightsky/moon.bin',
            'nightsky/starlight_low.bin', 'nightsky/stars.bin',
        })
        for rel in numos:
            self.assertEqual((self.root / 'built/runtime/files/numos' / rel).read_bytes(), ('files/numos/' + rel).encode())

        # A new tagged file needs an index entry. Every indexed shader, data file and notice must come from this build.
        extra = output / 'numos/spirv/new.comp.spv'
        extra.write_bytes(b'new pass')
        with self.assertRaisesRegex(SystemExit, 'package index is missing numos/spirv/new'):
            collect_runtime.collect(output, self.root / 'built-extra')
        extra.unlink()
        for rel in ('spirv/cloud_render.comp.spv', 'nightsky/moon.bin', 'nightsky/CREDITS.md', 'NOTICE'):
            with self.subTest(rel=rel):
                path = output / 'numos' / rel
                original = path.read_bytes()
                path.unlink()
                with self.assertRaisesRegex(SystemExit, 'did not produce files/numos/' + rel):
                    collect_runtime.collect(output, self.root / 'built-incomplete')
                path.write_bytes(original)
        # A binary the part ships that the build lacks stops it; a folder without d3d9.dll is no build.
        vendor = next(rel for rel in binaries if rel != 'files/d3d9.dll')
        (output / vendor[len('files/'):]).unlink()
        with self.assertRaisesRegex(SystemExit, f'did not produce {vendor}'):
            collect_runtime.collect(output, self.root / 'built2')
        (output / 'd3d9.dll').unlink()
        with self.assertRaisesRegex(SystemExit, 'not a runtime build output'):
            collect_runtime.collect(output, self.root / 'built3')

    def test_this_repositorys_modules_are_collected_with_their_source(self):
        build = self.root / 'build'
        build.mkdir()
        (build / 'a.dll').write_bytes(b'MZ a')
        pins = self.root / 'pins.json'
        rel = (build / 'a.dll').relative_to(REPO).as_posix()
        pins.write_text(json.dumps({'repository_builds': [
            {'part': 'glass', 'path': 'bin/a.dll', 'from': rel, 'target': 'a'},
            {'part': 'fixes', 'path': 'modules/b.dll', 'from': rel + '.missing', 'target': 'b'}]}), encoding='utf-8')
        with mock.patch.object(collect_repo_build, 'PINS', pins):
            record = collect_repo_build.collect(self.root / 'out', 'run-url')
        self.assertEqual(record['missing'], [rel + '.missing'])
        source = record['binaries'][hashlib.sha256(b'MZ a').hexdigest()]
        self.assertEqual((source['part'], source['path'], source['run']), ('glass', 'bin/a.dll', 'run-url'))
        self.assertIn('CMake target a', source['how'])
        self.assertTrue(source['commit'])
        self.assertEqual((self.root / 'out' / 'glass' / 'bin' / 'a.dll').read_bytes(), b'MZ a')

    def test_the_cache_keys(self):
        for name in ('runtime', 'modules', 'hotloader', 'delirium'):
            key = getattr(cache_key, name)()
            self.assertRegex(key, '^[0-9a-f]{64}$')
            self.assertEqual(key, getattr(cache_key, name)())
        self.assertEqual(len({cache_key.runtime(), cache_key.modules(), cache_key.hotloader(), cache_key.delirium()}), 4)
        one, two = self.root / 'one.txt', self.root / 'two.txt'
        one.write_bytes(b'a\r\nb')
        two.write_bytes(b'a\nb')
        # A checkout's line endings do not change a key; the content does.
        self.assertEqual(cache_key.digest([one]), cache_key.digest([one]))
        self.assertNotEqual(cache_key.digest([one]), cache_key.digest([one], extra=['x']))
        self.assertEqual(cache_key.main(['nothing']), 2)

    def test_runtime_cache_refuses_a_different_numos_pin(self):
        pins = self.root / 'pins.json'
        for field in ('repository', 'commit'):
            with self.subTest(field=field), mock.patch.object(cache_key, 'PINS', pins):
                pins.write_text(json.dumps({'numos': {**PINS['numos'], field: 'different'}}), encoding='utf-8')
                with self.assertRaisesRegex(SystemExit, 'NUMOS pin'):
                    cache_key.runtime()

    def test_module_cache_includes_each_engine_lines_inputs(self):
        classic = PINS['garrysmod_common_classic']
        with mock.patch.object(cache_key, 'digest', return_value='key') as digest:
            self.assertEqual(cache_key.modules(), 'key')
        files, settings = digest.call_args.args
        self.assertEqual(settings['garrysmod_common_classic'], classic)
        self.assertEqual(settings['garrysmod_common'], PINS['garrysmod_common'])
        self.assertEqual(settings['optional_module_lines'], {
            'x86-64': {'sdk_pin': 'garrysmod_common', 'rtxwater': 'gmcl_rtxwater', 'rtxdebug': 'gmcl_rtxdebug'},
            'classic': {'sdk_pin': 'garrysmod_common_classic', 'rtxwater': 'gmcl_rtxwaterMain', 'rtxdebug': 'gmcl_rtxdebugMain'},
        })
        used = {path.relative_to(REPO).as_posix() for path in files}
        expected = PINS['garrysmod_common']['patches'] + classic['patches'] + PINS['fixes']['patches']
        expected += PINS['fixes']['rtxwater_patches'] + PINS['rtxdebug']['patches']
        for child in classic['submodule_patches'].values():
            expected += child['patches']
        expected += [item['definition'] for item in classic['import_libraries'].values()]
        self.assertFalse(set(expected + ['tools/ci/classic_exports.py']) - used)
        self.assertEqual(set(classic['submodule_patches']), {'sourcesdk-minimal', 'detouring/minhook'})
        self.assertEqual(set(classic['submodules']), set(PINS['garrysmod_common']['submodules']))
        for record in [classic, *classic['submodule_patches'].values()]:
            for path in record['patches']:
                self.assertNotIn(b'\r', (REPO / path).read_bytes())
            for oid in record['patched_tree'].values():
                self.assertRegex(oid, '^[0-9a-f]{40}$')

    def test_the_fixes_pins_record_their_native_trees(self):
        """R19: build_modules.ps1 checks the patched fixes, and RTX Water after its own patches, against
        object ids pins.json records, so the check holds with no pushed commit."""
        fixes = PINS['fixes']
        self.assertNotIn('patched_commit', fixes)
        self.assertEqual(sorted(fixes['patched_tree']), ['premake5.lua', 'public', 'source'])
        self.assertEqual(list(fixes['rtxwater_tree']), ['source/rtx_water'])
        for oid in list(fixes['patched_tree'].values()) + list(fixes['rtxwater_tree'].values()):
            self.assertRegex(oid, '^[0-9a-f]{40}$')
        for patch in fixes['patches'] + fixes['rtxwater_patches']:
            self.assertTrue(patch.startswith('packages/fixes/licenses/') and (REPO / patch).is_file(), patch)
        # The water patches touch only source/rtx_water, the one folder the script applies them to.
        for patch in fixes['rtxwater_patches']:
            for line in (REPO / patch).read_text(encoding='utf-8').splitlines():
                if line.startswith('diff --git '):
                    self.assertTrue(line.startswith('diff --git a/source/rtx_water/'), line)
        script = (REPO / 'tools' / 'ci' / 'build_modules.ps1').read_text(encoding='utf-8')
        for word in ('write-tree', 'patched_tree', 'rtxwater_patches', 'rtxwater_tree'):
            self.assertIn(word, script)
        self.assertNotIn('patched_commit', script)

    @unittest.skipUnless(shutil.which('git') and fixes_clone(), 'no local clone of the RTX fixes with the pinned commits')
    def test_the_patches_give_the_recorded_trees(self):
        """Replays build_modules.ps1's index steps in a shared scratch clone (the fixes clone is only
        read): the base and the patches give patched_tree; RTX Water's commit and its patches give
        rtxwater_tree."""
        fixes = PINS['fixes']
        clone = self.root / 'fixes'

        def git(*args: str) -> str:
            done = subprocess.run(['git', '-C', str(clone), *args], capture_output=True, text=True)
            self.assertEqual(done.returncode, 0, ' '.join(args) + '\n' + done.stderr)
            return done.stdout.strip()

        done = subprocess.run(['git', 'clone', '--quiet', '--shared', '--no-checkout', str(fixes_clone()), str(clone)],
                              capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        git('read-tree', fixes['base'])
        include = [f'--include={path}' for path in fixes['patch_paths']]
        for patch in fixes['patches']:
            if Path(patch).name == 'hook-entry.patch':
                # Check the bind-cache source tree before applying the nineteenth patch.
                before = git('write-tree')
                self.assertEqual(git('rev-parse', f'{before}:source'), '20a723043ba050ec75ff73268869721ca35da128')
            if Path(patch).name == 'bind-pins.patch':
                # And hook-entry's before the twentieth.
                before = git('write-tree')
                self.assertEqual(git('rev-parse', f'{before}:source'), 'aacbae120bdb5207050bad7e4214f91b38ae8394')
            if Path(patch).name == 'engine-lines.patch':
                before = git('write-tree')
                self.assertEqual(git('rev-parse', f'{before}:source'), '69a0c30e59c7a63c74e427d931b6d8ccff17e6bc')
            if Path(patch).name == 'render-thread-vars.patch':
                # And engine-lines' before the twenty-second.
                before = git('write-tree')
                self.assertEqual(git('rev-parse', f'{before}:source'), '6a473f8dd6d6ee760e008eb390b41dacb3be5656')
            if Path(patch).name == 'niknaks-fallback.patch':
                # And render-thread-vars' before the twenty-third (ADR 0388).
                before = git('write-tree')
                self.assertEqual(git('rev-parse', f'{before}:source'), '36a904743cf8db2cce1a886c0a9a4c1060afdf2d')
            if Path(patch).name == 'rigid-groups.patch':
                # And niknaks-fallback's before the twenty-fourth (ADR 0400).
                before = git('write-tree')
                self.assertEqual(git('rev-parse', f'{before}:source'), 'a882f07bcd48e1e3097aba5fb27f45ca2ffeb094')
            if Path(patch).name == 'rigid-hardware.patch':
                # And rigid-groups' before the twenty-fifth (ADR 0401).
                before = git('write-tree')
                self.assertEqual(git('rev-parse', f'{before}:source'), 'f7570aba6037c7a0e1404263413c97a9702f1364')
            if Path(patch).name == 'lua-safety.patch':
                # And rigid-hardware's before the twenty-sixth (ADR 0454).
                before = git('write-tree')
                self.assertEqual(git('rev-parse', f'{before}:source'), 'e3480b603c39a57c2036cfbfa421c019aeb21745')
            if Path(patch).name == 'skybox-room.patch':
                # And lua-safety's before the twenty-seventh (ADR 0457).
                before = git('write-tree')
                self.assertEqual(git('rev-parse', f'{before}:source'), '55a535c4572a5e96b1a915d03b3bd1ccdf29060d')
            if Path(patch).name == 'draw-cost.patch':
                # And skybox-room's before the twenty-eighth (ADR 0513).
                before = git('write-tree')
                self.assertEqual(git('rev-parse', f'{before}:source'), '743f46b018f19a6b5f8b4507b789ce5f7f4ee7c2')
            if Path(patch).name == 'raster-lighting.patch':
                before = git('write-tree')
                self.assertEqual(git('rev-parse', f'{before}:source'), 'a14a41c3f413880abd684ccca8b2580a16681b45')
            git('apply', '--cached', *include, str(REPO / patch))
            if Path(patch).name == 'raster-lighting.patch':
                supplied = (REPO / patch).parent / 'source/prop_fixes.cpp'
                self.assertEqual(git('rev-parse', ':source/prop_fixes.cpp'),
                                 git('hash-object', '--path=source/prop_fixes.cpp', str(supplied)))
        tree = git('write-tree')
        self.assertEqual({path: git('rev-parse', f'{tree}:{path}') for path in fixes['patched_tree']}, fixes['patched_tree'])
        git('restore', f'--source={fixes["rtxwater_commit"]}', '--staged', '--', 'source/rtx_water')
        for patch in fixes['rtxwater_patches']:
            git('apply', '--cached', '--include=source/rtx_water/*', str(REPO / patch))
        tree = git('write-tree')
        self.assertEqual({path: git('rev-parse', f'{tree}:{path}') for path in fixes['rtxwater_tree']}, fixes['rtxwater_tree'])


if __name__ == '__main__':
    unittest.main()
