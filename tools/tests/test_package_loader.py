"""Tests for package_loader.py: the end-user bundle, and the shipped default config.json."""
import json
import os
import shutil
import struct
from unittest import mock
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

# The bundle tests below replace the nlctl check with a mock; NlctlValidationTests test the real one.
VALIDATE_POINTS = pl.validate_points
RELEASE_MARK = 'NATIVE_LOADER_RELEASE_BUILD'.encode('utf-16-le')

SCRATCH = REPO / 'out' / 'tmp'
NLCTL = next((p for p in (REPO / 'out/build/win64-release/loader/cli/nlctl_test.exe', REPO / 'out/build/win64-debug/loader/cli/nlctl_test.exe')
              if p.is_file()), None)


def built_cli():
    """This checkout's built nlctl.exe, whichever trust tier the build was configured with, or None."""
    return next((p for p in (REPO / 'out/build' / preset / 'loader/cli/nlctl.exe' for preset in ('win64-release', 'win64-debug'))
                 if p.is_file()), None)


def tier_image(tier):
    """A packaging fixture of either tier: the approved table, and the release build's resource mark for release."""
    return image_with_table(pl.approved_table(tier)) + (RELEASE_MARK if tier == 'release' else b'')


def forwarder_image(tier):
    """The forwarding wsock32.dll of either tier (ADR 0324): a PE32+ image with no signing table, and the release build's
    resource mark for release."""
    return image_with_table(b'', section=b'.rdata\0\0') + (RELEASE_MARK if tier == 'release' else b'')


def image_with_table(table, section=b'.nltrust'):
    data = bytearray(512)
    data[:2] = b'MZ'
    struct.pack_into('<I', data, 60, 64)
    data[64:68] = b'PE\0\0'
    struct.pack_into('<H', data, 70, 1)
    struct.pack_into('<H', data, 84, 240)
    struct.pack_into('<H', data, 88, 0x20b)
    at = 88 + 240
    data[at:at + 8] = section
    struct.pack_into('<IIII', data, at + 8, len(table), 4096, len(table), len(data))
    return bytes(data) + table


class BundleTests(unittest.TestCase):
    """The bundle from packaging fixtures of one trust tier. Which nlctl vouches for the table is NlctlValidationTests'
    concern: here it is a mock, so these tests do not depend on the tier this checkout's own build was configured with
    (a build with release trust made the development fixtures find no matching nlctl, and the tag's gate failed)."""
    TIER = 'development'

    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        self.root = Path(tempfile.mkdtemp(prefix='test-package-loader-', dir=SCRATCH))
        self.build = self.root / 'build'
        self.build.mkdir()
        # The loader's two files (ADR 0308): winmm.dll, the loader, and wsock32.dll, from 1.0.5 a forwarder without the
        # loader's signing table (ADR 0324).
        (self.build / 'winmm.dll').write_bytes(tier_image(self.TIER))
        (self.build / 'winmm.pdb').write_bytes(b'Microsoft C/C++ MSF 7.00 fake')
        (self.build / 'wsock32.dll').write_bytes(forwarder_image(self.TIER))
        (self.build / 'wsock32.pdb').write_bytes(b'Microsoft C/C++ MSF 7.00 fake, the other file')
        patcher = mock.patch.object(pl, 'validate_points')
        self.points = patcher.start()
        self.addCleanup(patcher.stop)

    def tearDown(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def test_the_bundle_holds_the_loader_the_default_config_and_the_readme(self):
        summary = pl.bundle(self.build, self.root / 'out', '1.2.3', 'abcdef12', require_release=self.TIER == 'release')
        self.assertEqual(summary["build"], self.TIER)
        # The table has rows, so an nlctl of the same identity must vouch for it before anything is written.
        self.points.assert_called_once_with(self.build, (self.TIER, pl.sha256(pl.approved_table(self.TIER))))
        self.assertEqual(summary['key_table_sha256'], pl.sha256(pl.approved_table(self.TIER)))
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
        with self.assertRaisesRegex(pl.BundleError, 'requires release signing identity'):
            pl.bundle(self.build, self.root / 'dev', '1.2.3', 'abcdef12', require_release=True)
        # Simulate the approved release enrollment for this packaging-only PE fixture.
        row = 'NL_KEY("release-fixture", both, "' + 'A' * 86 + '==", release)'
        approved = pl.approved_table
        with mock.patch.object(pl, 'approved_table', side_effect=lambda tier: approved(tier, row)), mock.patch.object(pl, 'validate_points') as points:
            (self.build / 'winmm.dll').write_bytes(image_with_table(approved('release', row)) + RELEASE_MARK)
            (self.build / 'wsock32.dll').write_bytes(forwarder_image('release'))
            self.assertEqual(pl.bundle(self.build, self.root / 'out', '1.2.3', 'abcdef12', require_release=True)['build'], 'release')
            points.assert_called_once()
            # The forwarder of another kind of build, or one that carries a signing table, is not this loader's.
            (self.build / 'wsock32.dll').write_bytes(forwarder_image('development'))
            with self.assertRaisesRegex(pl.BundleError, 'not the same kind of build'):
                pl.bundle(self.build, self.root / 'mixed', '1.2.3', 'abcdef12')
            (self.build / 'wsock32.dll').write_bytes(image_with_table(approved('release', row)) + RELEASE_MARK)
            with self.assertRaisesRegex(pl.BundleError, 'carries a signing table'):
                pl.bundle(self.build, self.root / 'full', '1.2.3', 'abcdef12')
        for bad in (b'MZ' + bytes(512), image_with_table(b'NL-PROJECT-KEYS/1\\ntest\\nEND\\n'),
                    image_with_table(approved('development', row))):
            (self.build / 'wsock32.dll').write_bytes(bad)
            (self.build / 'winmm.dll').write_bytes(image_with_table(approved('development')))
            with self.assertRaises(pl.BundleError):
                pl.bundle(self.build, self.root / 'unknown', '1.2.3', 'abcdef12')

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
        # A C++-only test definition or a stripped resource must still be refused by the linked table.
        mark = 'NATIVE_LOADER_TEST_HOOKS'.encode('utf-16-le')
        for name in pl.BOOTSTRAPS:
            dll = name + '.dll'
            (self.build / dll).write_bytes((path / dll).read_bytes().replace(mark, bytes(len(mark))))
        with self.assertRaisesRegex(pl.BundleError, 'linked signing table'):
            pl.bundle(self.build, self.root / 'stripped', '1.2.3', 'abcdef12')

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

    @unittest.skipUnless(NLCTL, 'the fixture CLI is not built')
    def test_the_shipped_config_is_accepted_by_the_loader(self):
        game = self.root / 'game'
        (game / 'bin/win64').mkdir(parents=True)
        (game / 'native-loader').mkdir()
        shutil.copy2(REPO / 'dist/native-loader/config.json', game / 'native-loader/config.json')
        steam = self.root / 'steam'
        (steam / 'userdata/7').mkdir(parents=True)
        env = dict(os.environ, NL_TEST_STEAM_FOLDER=str(steam), NL_TEST_STEAM_ACCOUNT='7', NL_TEST_STEAM_ACCOUNT_AFTER='7')
        done = subprocess.run([str(NLCTL), 'plan', str(game), '--steam-dir', str(steam), '--json'],
                              capture_output=True, text=True, encoding='utf-8', env=env)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        plan = json.loads(done.stdout)
        self.assertEqual(plan['workshop_account']['state'], 'known')
        self.assertTrue(any(item['label'] == '3829070317' and item['account_state'] == 'not listed' for item in plan['decisions']))


class ReleaseTierBundleTests(BundleTests):
    """The same bundle tests on release-tier fixtures of the enrolled release keys: the tag's build is one."""
    TIER = 'release'
    # Tier-specific or tier-independent tests run once, in BundleTests.
    test_build_tier_and_test_hooks_come_from_each_image = None
    test_the_compiled_test_proxies_cannot_be_bundled = None
    test_the_shipped_config_is_accepted_by_the_loader = None

    def test_a_release_bundle_needs_both_files_marked_as_release_builds(self):
        (self.build / 'wsock32.dll').write_bytes(forwarder_image('development'))  # no resource mark
        with self.assertRaisesRegex(pl.BundleError, 'not the same kind of build'):
            pl.bundle(self.build, self.root / 'unmarked', '1.2.3', 'abcdef12', require_release=True)
        (self.build / 'wsock32.dll').write_bytes(forwarder_image('release'))
        (self.build / 'winmm.dll').write_bytes(image_with_table(pl.approved_table('release')))  # no resource mark
        with self.assertRaisesRegex(pl.BundleError, 'version resource and linked signing table disagree'):
            pl.bundle(self.build, self.root / 'unmarked-loader', '1.2.3', 'abcdef12', require_release=True)

    def test_a_local_rehearsal_build_is_never_bundled_by_the_command_line(self):
        (self.build.parent / pl.REHEARSAL_MARK).write_text('rehearsal', encoding='ascii')
        self.assertEqual(pl.bundle(self.build, self.root / 'programmatic', '1.2.3', 'abcdef12')['build'], 'release')
        with self.assertRaisesRegex(pl.BundleError, 'rehearsal'):
            pl.bundle(self.build, self.root / 'cli', '1.2.3', 'abcdef12', refuse_rehearsal=True)
        with mock.patch('sys.stderr'):
            self.assertEqual(pl.main(['--build-dir', str(self.build), '--out', str(self.root / 'main'), '--require-release']), 1)
        self.assertFalse((self.root / 'main').exists())


class NlctlValidationTests(unittest.TestCase):
    """validate_points: only an nlctl whose own linked table is the bundle's identity vouches for it, in both tiers."""

    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        self.root = Path(tempfile.mkdtemp(prefix='test-package-loader-points-', dir=SCRATCH))
        self.addCleanup(shutil.rmtree, self.root, True)

    def identity(self, tier):
        return tier, pl.sha256(pl.approved_table(tier))

    def fake_cli(self, name, tier):
        path = self.root / name / 'nlctl.exe'
        path.parent.mkdir()
        path.write_bytes(tier_image(tier))
        return path

    def test_only_an_nlctl_of_the_same_tier_and_table_vouches(self):
        for tier, other in (('development', 'release'), ('release', 'development')):
            mismatched, matching = self.fake_cli(tier + '-other', other), self.fake_cli(tier + '-same', tier)
            ran = mock.Mock(return_value=subprocess.CompletedProcess([], 0))
            with mock.patch.object(pl, 'nlctl_candidates', return_value=[mismatched]), mock.patch.object(pl.subprocess, 'run', ran):
                with self.assertRaisesRegex(pl.BundleError, 'no matching nlctl'):
                    VALIDATE_POINTS(self.root, self.identity(tier))
                ran.assert_not_called()
            with mock.patch.object(pl, 'nlctl_candidates', return_value=[mismatched, matching]), mock.patch.object(pl.subprocess, 'run', ran):
                VALIDATE_POINTS(self.root, self.identity(tier))
            self.assertEqual(ran.call_args.args[0], [str(matching), 'check-keys'])
            ran = mock.Mock(return_value=subprocess.CompletedProcess([], 1))
            with mock.patch.object(pl, 'nlctl_candidates', return_value=[matching]), mock.patch.object(pl.subprocess, 'run', ran):
                with self.assertRaisesRegex(pl.BundleError, 'unusable'):
                    VALIDATE_POINTS(self.root, self.identity(tier))

    def test_the_nlctl_built_beside_the_loader_comes_first(self):
        build = self.root / 'loader' / 'proxy'
        self.assertEqual(pl.nlctl_candidates(build)[0], self.root / 'loader' / 'cli' / 'nlctl.exe')

    @unittest.skipUnless(built_cli(), 'nlctl.exe is not built (tools\\build.ps1)')
    def test_this_checkouts_nlctl_vouches_for_its_own_tier(self):
        """Whichever tier this checkout was built with (the ordinary gate: development; the tag's gate and
        tools\\build.ps1 -ReleaseTrust: release), a bundle of that tier's table passes the real check-keys."""
        cli = built_cli()
        tier, identity = pl.linked_table(cli.read_bytes())
        build = self.root / 'build'
        build.mkdir()
        (build / 'winmm.dll').write_bytes(tier_image(tier))
        (build / 'wsock32.dll').write_bytes(forwarder_image(tier))
        with mock.patch.object(pl, 'nlctl_candidates', return_value=[cli]):
            summary = pl.bundle(build, self.root / 'out', '1.2.3', 'abcdef12', require_release=tier == 'release')
        self.assertEqual((summary['build'], summary['key_table_sha256']), (tier, identity))


if __name__ == '__main__':
    unittest.main()
