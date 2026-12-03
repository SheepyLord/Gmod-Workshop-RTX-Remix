"""Tests for package_loader.py: the end-user bundle, and the shipped default config.json."""
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]
REPO = TOOLS.parent
sys.path.insert(0, str(TOOLS))
import package_loader as pl  # noqa: E402

SCRATCH = REPO / 'out' / 'tmp'
NLCTL = next((p for p in (REPO / 'out/build/win64-release/loader/cli/nlctl.exe', REPO / 'out/build/win64-debug/loader/cli/nlctl.exe')
              if p.is_file()), None)


class BundleTests(unittest.TestCase):
    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        self.root = Path(tempfile.mkdtemp(prefix='test-package-loader-', dir=SCRATCH))
        self.build = self.root / 'build'
        self.build.mkdir()
        # The loader's two files (ADR 0308): winmm.dll for the x86-64 branch, wsock32.dll for the others.
        (self.build / 'winmm.dll').write_bytes(b'MZ' + b'\0' * 62 + b'fake loader')
        (self.build / 'winmm.pdb').write_bytes(b'Microsoft C/C++ MSF 7.00 fake')
        (self.build / 'wsock32.dll').write_bytes(b'MZ' + b'\0' * 62 + b'fake loader, the other file')
        (self.build / 'wsock32.pdb').write_bytes(b'Microsoft C/C++ MSF 7.00 fake, the other file')

    def tearDown(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def test_the_bundle_holds_the_loader_the_default_config_and_the_readme(self):
        summary = pl.bundle(self.build, self.root / 'out', '1.2.3', 'abcdef12')
        self.assertEqual(summary["build"], "development")
        self.assertTrue(summary['bundle'].endswith('gmod-native-loader-1.2.3+abcdef12.zip'))
        with zipfile.ZipFile(summary['bundle']) as archive:
            self.assertEqual(sorted(archive.namelist()),
                             ['README-native-loader.txt', 'bin/win64/winmm.dll', 'bin/win64/wsock32.dll', 'native-loader/config.json'])
            self.assertEqual(archive.read('bin/win64/winmm.dll'), (self.build / 'winmm.dll').read_bytes())
            self.assertEqual(archive.read('bin/win64/wsock32.dll'), (self.build / 'wsock32.dll').read_bytes())
            config = json.loads(archive.read('native-loader/config.json'))
        self.assertEqual(config, json.loads((REPO / 'dist/native-loader/config.json').read_text(encoding='utf-8')))
        self.assertEqual(config['allow']['workshop'], ['3829070317'])
        with zipfile.ZipFile(summary['symbols']) as archive:
            self.assertEqual(archive.namelist(), ['winmm.pdb', 'wsock32.pdb'])
        # The summary names each file's hash and size: the release notes and the handover report quote them.
        for name in ('winmm', 'wsock32'):
            self.assertEqual(summary[name + '_sha256'], pl.sha256((self.build / (name + '.dll')).read_bytes()))
            self.assertEqual(summary[name + '_bytes'], (self.build / (name + '.dll')).stat().st_size)

    def test_build_tier_and_test_hooks_come_from_each_image(self):
        for name in pl.BOOTSTRAPS:
            with (self.build / (name + '.dll')).open('ab') as image:
                image.write('NATIVE_LOADER_RELEASE_BUILD'.encode('utf-16-le'))
        self.assertEqual(pl.bundle(self.build, self.root / 'out', '1.2.3', 'abcdef12')['build'], 'release')
        (self.build / 'wsock32.dll').write_bytes(b'MZ development')
        with self.assertRaisesRegex(pl.BundleError, 'different signing trust tiers'):
            pl.bundle(self.build, self.root / 'mixed', '1.2.3', 'abcdef12')
        for name in pl.BOOTSTRAPS:
            target = self.build / (name + '.dll')
            original = target.read_bytes()
            target.write_bytes(original + 'NATIVE_LOADER_TEST_HOOKS'.encode('utf-16-le'))
            with self.assertRaisesRegex(pl.BundleError, 'NL_TEST_HOOKS'):
                pl.bundle(self.build, self.root / 'test-only', '1.2.3', 'abcdef12')
            self.assertFalse((self.root / 'test-only').exists())
            target.write_bytes(original)

    def test_the_compiled_test_proxies_cannot_be_bundled(self):
        path = REPO / 'out/build/win64-release/loader/proxy/test-hooks'
        if not (path / 'wsock32.dll').is_file():
            self.skipTest('signed synthetic proxies are not built')
        for name in pl.BOOTSTRAPS:
            self.assertIn('NATIVE_LOADER_TEST_HOOKS'.encode('utf-16-le'), (path / (name + '.dll')).read_bytes())
        with self.assertRaisesRegex(pl.BundleError, 'NL_TEST_HOOKS'):
            pl.bundle(path, self.root / 'bad', '1.2.3', 'abcdef12')

    def test_two_bundles_of_the_same_files_are_the_same_bytes(self):
        first = pl.bundle(self.build, self.root / 'a', '1.2.3', 'abcdef12')
        second = pl.bundle(self.build, self.root / 'b', '1.2.3', 'abcdef12')
        self.assertEqual(first['bundle_sha256'], second['bundle_sha256'])

    def test_no_loader_or_no_image_is_refused(self):
        (self.build / 'winmm.dll').write_bytes(b'not a dll')
        with self.assertRaisesRegex(pl.BundleError, 'not a Windows image'):
            pl.bundle(self.build, self.root / 'out', '1.2.3', 'abcdef12')
        (self.build / 'winmm.dll').unlink()
        with self.assertRaisesRegex(pl.BundleError, 'build first'):
            pl.bundle(self.build, self.root / 'out', '1.2.3', 'abcdef12')

    def test_a_bundle_without_the_second_file_is_refused(self):
        (self.build / 'wsock32.dll').unlink()
        with self.assertRaisesRegex(pl.BundleError, r'wsock32\.dll does not exist'):
            pl.bundle(self.build, self.root / 'out', '1.2.3', 'abcdef12')

    def test_symbols_hold_what_the_build_wrote(self):
        (self.build / 'wsock32.pdb').unlink()
        with zipfile.ZipFile(pl.bundle(self.build, self.root / 'one', '1.2.3', 'abcdef12')['symbols']) as archive:
            self.assertEqual(archive.namelist(), ['winmm.pdb'])
        (self.build / 'winmm.pdb').unlink()
        self.assertIsNone(pl.bundle(self.build, self.root / 'none', '1.2.3', 'abcdef12')['symbols'])

    def test_a_config_the_loader_would_refuse_is_refused(self):
        for text, message in (('{"schema": 2, "allow": {}}', 'schema 1'), ('{"schema": 1, "allow": {}, "extra": 1}', 'extra'),
                              ('{oops', 'not JSON')):
            with self.assertRaisesRegex(pl.BundleError, message):
                pl.check_config(text)

    def test_the_version_comes_from_cmake(self):
        self.assertRegex(pl.project_version(), r'^\d+\.\d+\.\d+$')

    @unittest.skipUnless(NLCTL, 'nlctl.exe is not built')
    def test_the_shipped_config_is_accepted_by_the_loader(self):
        game = self.root / 'game'
        (game / 'bin/win64').mkdir(parents=True)
        (game / 'native-loader').mkdir()
        shutil.copy2(REPO / 'dist/native-loader/config.json', game / 'native-loader/config.json')
        (self.root / 'no-steam').mkdir()
        done = subprocess.run([str(NLCTL), 'plan', str(game), '--steam-dir', str(self.root / 'no-steam'), '--json'],
                              capture_output=True, text=True, encoding='utf-8')
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('3829070317', done.stdout)


if __name__ == '__main__':
    unittest.main()
