"""Check the loader-update record's life cycle and the real CLI signing round trip without a release secret."""
import base64
import contextlib
from datetime import datetime, timezone
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import loader_update_release as release
import package_loader

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT/'out/build/win64-release/loader'
SIGNER = BUILD/'cli/nlctl_test.exe'
KEY = ROOT/'loader/tests/keys/test-only.json'
NOW = datetime(2026, 12, 2, 12, 0, 0, tzinfo=timezone.utc)


def table_image(tier):
    """A minimal image that carries a tier's approved key table as package_loader.linked_table reads it from a build
    (a .nltrust section), with the release build's resource mark for the release tier. It is never run."""
    table = package_loader.approved_table(tier)
    data = bytearray(512)
    data[:2] = b'MZ'
    struct.pack_into('<I', data, 60, 64)
    data[64:68] = b'PE\0\0'
    struct.pack_into('<H', data, 70, 1)
    struct.pack_into('<H', data, 84, 240)
    struct.pack_into('<H', data, 88, 0x20b)
    at = 88 + 240
    data[at:at + 8] = b'.nltrust'
    struct.pack_into('<IIII', data, at + 8, len(table), 4096, len(table), len(data))
    return bytes(data) + table + ('NATIVE_LOADER_RELEASE_BUILD'.encode('utf-16-le') if tier == 'release' else b'')


class LoaderUpdateRelease(unittest.TestCase):
    def setUp(self):
        scratch = ROOT/'out/tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        tmp = tempfile.TemporaryDirectory(dir=scratch)
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name)
        self.out = self.path/'publish'

    def bundle(self, version, salt=b''):
        path = self.path/('gmod-native-loader-'+version+'+1234abcd.zip')
        with zipfile.ZipFile(path, 'w') as z:
            for name in ('winmm', 'wsock32'):
                z.writestr('bin/win64/'+name+'.dll', b'MZ'+name.encode()+version.encode()+salt)
        return path

    def run_tool(self, *argv, now=NOW):
        if not SIGNER.is_file():
            self.skipTest('requires the compiled test CLI')
        env = {'NL_FIXTURE_SIGN': base64.b64encode(KEY.read_bytes()).decode('ascii')}
        with patch.dict(os.environ, env), contextlib.redirect_stderr(io.StringIO()) as err:
            status = release.main([*map(str, argv), '--nlctl', str(SIGNER), '--key-env', 'NL_FIXTURE_SIGN',
                                   '--now', now.isoformat()])
        return status, err.getvalue()

    def test_first_release_then_the_next_carries_the_history(self):
        first = self.path/'v0.17.0'
        status, err = self.run_tool('make', '--first', '--bundle', self.bundle('0.17.0'), '--tag', 'v0.17.0',
                                    '--out', first)
        self.assertEqual(status, 0, err)
        r17 = json.loads((first/'loader-update.json').read_bytes())
        self.assertEqual(set(r17), {'schema', 'sequence', 'issued', 'expires', 'disabled', 'known', 'revoked', 'release'})
        self.assertEqual(r17['known'], [])
        self.assertEqual(r17['sequence'], int(NOW.timestamp()))  # the signing time in whole seconds
        self.assertEqual(r17['expires'], '2027-05-31T12:00:00Z')  # 180 days
        for path, item in r17['release']['files'].items():
            self.assertEqual(item, release.asset('gmod-native-loader-0.17.0-'+Path(path).name,
                                                 (first/item['asset']).read_bytes()))
        second = self.path/'v0.18.0'
        status, err = self.run_tool('make', '--previous', first, '--bundle', self.bundle('0.18.0'), '--tag', 'v0.18.0',
                                    '--out', second, now=NOW)  # the same second: the sequence still grows
        self.assertEqual(status, 0, err)
        r18 = json.loads((second/'loader-update.json').read_bytes())
        files = r17['release']['files']
        self.assertEqual(r18['known'], [dict(version='0.17.0', winmm=files['bin/win64/winmm.dll']['sha256'],
                                             wsock32=files['bin/win64/wsock32.dll']['sha256'])])
        self.assertGreater(r18['sequence'], r17['sequence'])
        # Not newer than the published release, or a prerelease without saying so: refused.
        self.assertEqual(self.run_tool('make', '--previous', second, '--bundle', self.bundle('0.18.0', b'x'),
                                       '--tag', 'v0.18.0', '--out', self.path/'again')[0], 1)
        status, err = self.run_tool('make', '--previous', second, '--bundle', self.bundle('0.19.0-rc.1'),
                                    '--tag', 'v0.19.0-rc.1', '--out', self.path/'rc')
        self.assertEqual(status, 1)
        self.assertIn('prerelease', err)
        self.assertEqual(self.run_tool('make', '--previous', second, '--bundle', self.bundle('0.19.0-rc.1'),
                                       '--tag', 'v0.19.0-rc.1', '--out', self.path/'rc', '--allow-prerelease')[0], 0)
        # make needs the published record unless it is said to be the first.
        self.assertEqual(self.run_tool('make', '--bundle', self.bundle('0.20.0'), '--tag', 'v0.20.0',
                                       '--out', self.path/'none')[0], 1)

    def test_an_older_release_dropped_from_the_history_stays_known(self):
        # Loader 1.0.5's record was made as the first one, so it lost 1.0.4. A player who installed a release by hand has
        # no install receipt: their loader finds its release only among the record's known ones, or is offered nothing.
        first = self.path/'v0.17.0'
        self.assertEqual(self.run_tool('make', '--first', '--bundle', self.bundle('0.17.0'), '--tag', 'v0.17.0',
                                       '--out', first)[0], 0)
        broken = self.path/'v0.18.0'
        self.assertEqual(self.run_tool('make', '--first', '--bundle', self.bundle('0.18.0'), '--tag', 'v0.18.0',
                                       '--out', broken)[0], 0)
        third = self.path/'v0.19.0'
        status, err = self.run_tool('make', '--previous', broken, '--known', first, '--bundle', self.bundle('0.19.0'),
                                    '--tag', 'v0.19.0', '--out', third)
        self.assertEqual(status, 0, err)
        r17, r18, r19 = (json.loads((folder/'loader-update.json').read_bytes()) for folder in (first, broken, third))

        def row(record):
            files = record['release']['files']
            return dict(version=record['release']['version'], winmm=files['bin/win64/winmm.dll']['sha256'],
                        wsock32=files['bin/win64/wsock32.dll']['sha256'])
        self.assertEqual(r19['known'], [row(r17), row(r18)])  # oldest first
        self.assertGreater(r19['sequence'], r18['sequence'])
        # A release the history already knows is not listed twice.
        fourth = self.path/'v0.20.0'
        status, err = self.run_tool('make', '--previous', third, '--known', first, '--bundle', self.bundle('0.20.0'),
                                    '--tag', 'v0.20.0', '--out', fourth)
        self.assertEqual(status, 0, err)
        self.assertEqual(json.loads((fourth/'loader-update.json').read_bytes())['known'], [row(r17), row(r18), row(r19)])
        # Refused: a release that is not older than the new one, an unverified record, --known outside make.
        status, err = self.run_tool('make', '--previous', broken, '--known', third, '--bundle', self.bundle('0.19.0', b'y'),
                                    '--tag', 'v0.19.0', '--out', self.path/'same')
        self.assertEqual(status, 1)
        self.assertIn('not older', err)
        tampered = self.path/'tampered'
        shutil.copytree(first, tampered)
        record = tampered/'loader-update.json'
        record.write_bytes(record.read_bytes().replace(b'"known": []', b'"known": [ ]'))
        self.assertEqual(self.run_tool('make', '--previous', broken, '--known', tampered, '--bundle',
                                       self.bundle('0.19.0', b'z'), '--tag', 'v0.19.0', '--out', self.path/'bad')[0], 1)
        self.assertEqual(self.run_tool('renew', '--previous', broken, '--known', first, '--out', self.path/'renew')[0], 1)

    def test_renew_disable_revoke_sign_newer_records_for_the_same_release(self):
        first = self.path/'v0.17.0'
        self.assertEqual(self.run_tool('make', '--first', '--bundle', self.bundle('0.17.0'), '--tag', 'v0.17.0',
                                       '--out', first)[0], 0)
        base = json.loads((first/'loader-update.json').read_bytes())
        later = datetime(2027, 4, 1, tzinfo=timezone.utc)
        digest = 'f'*64
        for mode, extra in (('renew', ()), ('disable', ()), ('revoke', ('--digest', digest))):
            out = self.path/mode
            status, err = self.run_tool(mode, '--previous', first, '--out', out, *extra, now=later)
            self.assertEqual(status, 0, (mode, err))
            r = json.loads((out/'loader-update.json').read_bytes())
            self.assertGreater(r['sequence'], base['sequence'])
            self.assertEqual(r['release'], base['release'])
            self.assertEqual(r['known'], base['known'])
            self.assertEqual(r['issued'], '2027-04-01T00:00:00Z')
            self.assertEqual(r['disabled'], mode == 'disable')
            self.assertEqual(r['revoked'], [digest] if mode == 'revoke' else [])
            self.assertFalse(list(out.glob('*.dll')))  # nothing but the record and its signature
            self.assertTrue((out/'loader-update.json.sig').is_file())
        self.assertEqual(self.run_tool('revoke', '--previous', first, '--out', self.path/'x')[0], 1)
        self.assertEqual(self.run_tool('renew', '--out', self.path/'y')[0], 1)

    def test_an_unverified_previous_record_is_not_believed(self):
        first = self.path/'v0.17.0'
        self.assertEqual(self.run_tool('make', '--first', '--bundle', self.bundle('0.17.0'), '--tag', 'v0.17.0',
                                       '--out', first)[0], 0)
        record = first/'loader-update.json'
        record.write_bytes(record.read_bytes().replace(b'"known": []', b'"known": [ ]'))
        self.assertEqual(self.run_tool('renew', '--previous', first, '--out', self.path/'renew')[0], 1)

    def test_missing_key_and_bad_versions_stop_publication(self):
        for version in ('0.17.0+build', '01.2.3', '0.17.0-01', '1.2.3/'):
            with self.assertRaises(ValueError):
                release.precedence(version)
        with patch.dict(os.environ, {'NL_LOADER_UPDATE_KEY': ''}), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(release.main(['make', '--first', '--bundle', str(self.bundle('0.17.0')), '--tag', 'v0.17.0',
                                           '--out', str(self.out), '--nlctl', 'unused']), 1)
        self.assertFalse(self.out.exists())

    def release(self, version, previous=None, salt=b''):
        out = self.path/('v'+version)
        history = ('--previous', previous) if previous else ('--first',)
        status, err = self.run_tool('make', *history, '--bundle', self.bundle(version), '--tag', 'v'+version, '--out', out)
        self.assertEqual(status, 0, err)
        return out

    # The fixture key stands for a release key where a test passes this table (the real table lists it as none).
    TABLE = 'NL_KEY("test-only", both, "' + 'A' * 86 + '==", release)\n'

    def test_a_published_release_is_imported_as_the_packages_delivered_update(self):
        # ADR 0323: the release's record, signature and two DLLs, checked, replace the previous release's in fixes/loader.
        if not SIGNER.is_file():
            self.skipTest('requires the compiled test CLI')
        packages = self.path/'packages'
        first = self.release('0.17.0')
        summary = release.import_release(first, SIGNER, packages=packages, require_release=False, table=self.TABLE)
        index = json.loads((packages/'fixes/files.json').read_bytes())['files']
        self.assertEqual(sorted(index), sorted('loader/' + n for n in ('loader-update.json', 'loader-update.json.sig',
            'gmod-native-loader-0.17.0-winmm.dll', 'gmod-native-loader-0.17.0-wsock32.dll')))
        self.assertEqual(index['loader/loader-update.json']['sha256'],
                         hashlib.sha256((first/'loader-update.json').read_bytes()).hexdigest())
        self.assertTrue(summary['files'])
        second = self.release('0.18.0', previous=first)
        release.import_release(second, SIGNER, packages=packages, require_release=False, table=self.TABLE)
        index = json.loads((packages/'fixes/files.json').read_bytes())['files']
        self.assertEqual(sorted(index), sorted('loader/' + n for n in ('loader-update.json', 'loader-update.json.sig',
            'gmod-native-loader-0.18.0-winmm.dll', 'gmod-native-loader-0.18.0-wsock32.dll')))  # the old release is gone
        self.assertEqual(release.check_packaged(packages, SIGNER, table=self.TABLE, require_release=False), 4)

    def test_an_import_refuses_what_is_not_the_signed_release(self):
        if not SIGNER.is_file():
            self.skipTest('requires the compiled test CLI')
        packages = self.path/'packages'
        good = self.release('0.17.0')
        cases = {}
        for name in ('tampered-dll', 'extra-file', 'bad-signature', 'missing-dll'):
            folder = self.path/name
            shutil.copytree(good, folder)
            cases[name] = folder
        dll = cases['tampered-dll']/'gmod-native-loader-0.17.0-winmm.dll'
        dll.write_bytes(dll.read_bytes() + b'!')
        (cases['extra-file']/'notes.txt').write_text('x')
        record = cases['bad-signature']/'loader-update.json'
        record.write_bytes(record.read_bytes().replace(b'"disabled": false', b'"disabled":false'))
        (cases['missing-dll']/'gmod-native-loader-0.17.0-wsock32.dll').unlink()
        for name, folder in cases.items():
            with self.assertRaises((ValueError, OSError, subprocess.CalledProcessError), msg=name):
                release.import_release(folder, SIGNER, packages=packages, require_release=False, table=self.TABLE)
        # Signed by a key the real table does not list as a release key for loader-update.
        with self.assertRaises(ValueError):
            release.import_release(good, SIGNER, packages=packages, require_release=False)
        self.assertFalse((packages/'fixes/files.json').exists())  # nothing was stored
        # A prerelease is never carried; the command line also requires release builds (the fixture is none).
        rc = self.path/'rc'
        status, err = self.run_tool('make', '--previous', good, '--bundle', self.bundle('0.18.0-rc.1'), '--tag',
                                    'v0.18.0-rc.1', '--out', rc, '--allow-prerelease')
        self.assertEqual(status, 0, err)
        with self.assertRaises(ValueError):
            release.import_release(rc, SIGNER, packages=packages, require_release=False, table=self.TABLE)
        with self.assertRaises(ValueError):
            release.delivered_files(good)  # not a release build
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(release.main(['import', '--release', str(good), '--nlctl', str(SIGNER)]), 1)

    def test_the_import_needs_a_release_build_nlctl(self):
        # I2: a development or test build's nlctl trusts development keys; the import refuses it before writing. This
        # checkout's own nlctl is a development build in the ordinary gate and a release build in a tag's gate (and
        # under tools\build.ps1 -ReleaseTrust): there the import accepts its tier and stops at the folder, which
        # holds no release. The test CLI is never a release build.
        packages = self.path/'packages'
        built = BUILD/'cli/nlctl.exe'
        for cli in (built, SIGNER):
            if not cli.is_file():
                self.skipTest('requires the built nlctl')
            if cli == built and release.nlctl_tier(cli) == 'release':
                with self.assertRaises(FileNotFoundError):
                    release.import_release(self.path, cli, packages=packages)
                continue
            self.assertNotEqual(release.nlctl_tier(cli), 'release')
            with self.assertRaisesRegex(ValueError, 'release build'):
                release.import_release(self.path, cli, packages=packages)
        self.assertFalse(packages.exists())

    def test_the_tier_check_goes_by_the_nlctls_own_key_table(self):
        # Whichever tier this checkout was built with: an nlctl image that carries the release key table passes the
        # tier check (the import then stops at the folder, which holds no release; the image is never run), and one
        # that carries the development table is refused before anything is read.
        packages = self.path/'packages'
        folder = self.path/'no-release'
        folder.mkdir()
        fake = {tier: self.path/(tier + '-nlctl.exe') for tier in ('release', 'development')}
        for tier, path in fake.items():
            path.write_bytes(table_image(tier))
            self.assertEqual(release.nlctl_tier(path), tier)
        with self.assertRaises(FileNotFoundError):
            release.import_release(folder, fake['release'], packages=packages)
        with self.assertRaisesRegex(ValueError, 'release build'):
            release.import_release(folder, fake['development'], packages=packages)
        self.assertFalse(packages.exists())

    def test_the_packaged_delivered_update_is_a_signed_release(self):
        # I2, the hand route: whatever packages/fixes/loader/ holds (a bare inputs.py import included) must be exactly
        # a release record a release key signed for loader-update and the two DLLs it names. Empty, it checks nothing.
        # Its DLLs are Git LFS content: a checkout without it (GitHub's build.yml checks out pointers) cannot unpack
        # them, so it is skipped there; every gate that publishes the package has the content and checks it.
        import inputs
        held = sorted((inputs.PACKAGES/release.PART/release.FOLDER).glob('*'))
        if any(inputs.lfs_pointer(path) for path in held):
            self.skipTest('packages/fixes/loader/ holds Git LFS pointers in this checkout (no "git lfs pull")')
        cli = BUILD/'cli/nlctl.exe'
        count = release.check_packaged(nlctl=cli if cli.is_file() else None)
        self.assertGreaterEqual(count, 0)

    def test_a_delivered_update_a_development_key_signed_is_refused(self):
        # The same check on a temporary packages/: a bare inputs.py import of a development-signed release is refused,
        # and passes only against a table that trusts the development key. Needs no Git LFS content.
        if not SIGNER.is_file():
            self.skipTest('requires the compiled test CLI')
        import inputs
        packages = self.path/'packages'
        good = self.release('0.17.0')
        inputs.import_files('fixes', [(good, 'loader')], [], None, True, packages=packages, log=lambda *_: None)
        with self.assertRaises(ValueError):  # signed by a development key: never published
            release.check_packaged(packages, SIGNER, require_release=False)
        self.assertEqual(release.check_packaged(packages, SIGNER, table=self.TABLE, require_release=False), 4)

    def test_built_bundle_signed_with_fixture_and_refused_by_shipping_trust(self):
        if not SIGNER.is_file():
            self.skipTest('requires the compiled test CLI and bootstrap')
        for name in ('winmm', 'wsock32'):
            image = (BUILD/'proxy'/(name+'.dll')).read_bytes()
            for marker in (b'native-loader/test-update-source', b'fail-trial', 'NATIVE_LOADER_TEST_HOOKS'.encode('utf-16-le')):
                self.assertNotIn(marker, image)
        summary = package_loader.bundle(BUILD/'proxy', self.path, package_loader.project_version(), '1234abcd')
        status, err = self.run_tool('make', '--first', '--bundle', summary['bundle'], '--tag', 'v'+summary['version'],
                                    '--out', self.out)
        self.assertEqual(status, 0, err)
        record = self.out/'loader-update.json'
        manifest = json.loads(record.read_bytes())
        self.assertEqual(manifest['release']['zip']['sha256'], summary['bundle_sha256'])
        for name in ('winmm', 'wsock32'):
            asset = manifest['release']['files']['bin/win64/'+name+'.dll']
            self.assertEqual(asset['sha256'], summary[name+'_sha256'])
            self.assertEqual(hashlib.sha256((self.out/asset['asset']).read_bytes()).hexdigest(), asset['sha256'])
        for tool, purpose in [(SIGNER, 'render-recipes'), (BUILD/'cli/nlctl.exe', 'loader-update')]:
            result = subprocess.run([tool, 'verify', '--purpose', purpose, record], capture_output=True)
            self.assertNotEqual(result.returncode, 0)


if __name__ == '__main__':
    unittest.main()
