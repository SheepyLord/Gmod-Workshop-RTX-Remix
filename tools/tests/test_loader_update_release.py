"""Check the loader-update record's life cycle and the real CLI signing round trip without a release secret."""
import base64
import contextlib
from datetime import datetime, timezone
import hashlib
import io
import json
import os
from pathlib import Path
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
