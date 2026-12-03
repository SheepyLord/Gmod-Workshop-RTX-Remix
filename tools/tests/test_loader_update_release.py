"""Check release metadata and the actual CLI signing round trip without using a release secret."""
import base64
import contextlib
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


class LoaderUpdateRelease(unittest.TestCase):
    def setUp(self):
        scratch = ROOT/'out/tmp'
        scratch.mkdir(parents=True,exist_ok=True)
        tmp = tempfile.TemporaryDirectory(dir=scratch)
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name)
        self.policy = self.path/'policy.json'
        self.policy.write_text(json.dumps(dict(sequence=8,disabled=False,revoked=[],known=[])),encoding='utf-8')
        self.bundle = self.path/'gmod-native-loader-0.17.0+1234abcd.zip'
        with zipfile.ZipFile(self.bundle,'w') as z:
            for name in ('winmm','wsock32'):
                z.writestr('bin/win64/'+name+'.dll',b'MZ'+name.encode())
        self.out = self.path/'publish'

    def test_generated_record_names_every_hash_and_size(self):
        r = json.loads(release.prepare(self.bundle,'0.17.0',release.policy_for(self.policy,'0.17.0'),self.out).read_bytes())
        self.assertEqual(set(r),{'schema','sequence','issued','expires','disabled','known','revoked','release'})
        self.assertEqual(r['release']['zip'],release.asset(self.bundle.name,self.bundle.read_bytes()))
        self.assertEqual(r['release']['url'],release.PROJECT+'/tag/v0.17.0')
        for path, asset in r['release']['files'].items():
            data = (self.out/asset['asset']).read_bytes()
            self.assertEqual(asset,release.asset('gmod-native-loader-0.17.0-'+Path(path).name,data))
        with self.assertRaises(ValueError):
            release.prepare(self.bundle,'0.17.0',{},self.out,require_release=True)

    def test_bad_policy_and_missing_key_stop_publication(self):
        for version in ('0.17.0+build','01.2.3','0.17.0-01','1.2.3/'):
            with self.assertRaises(ValueError): release.precedence(version)
        good = dict(sequence=3,disabled=False,revoked=[],known=[])
        for change in [dict(sequence=0),dict(sequence=True),dict(disabled=1),dict(revoked=['x']),
                       dict(known=[dict(version='0.16.0',winmm=None)]),dict(extra=True)]:
            self.policy.write_text(json.dumps(dict(good,**change)),encoding='utf-8')
            with self.assertRaises(ValueError): release.policy_for(self.policy,'0.17.0')
        with patch.dict(os.environ,{'NL_LOADER_UPDATE_KEY':''}), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(release.main(['--bundle',str(self.bundle),'--tag','v0.17.0','--out',str(self.out),
                                           '--nlctl','unused']),1)
        self.assertFalse(self.out.exists())

    def test_built_bundle_signed_with_fixture_and_refused_by_shipping_trust(self):
        build = ROOT/'out/build/win64-release/loader'
        signer = build/'cli/nlctl_test.exe'
        if not signer.is_file(): self.skipTest('requires the compiled test CLI and bootstrap')
        for name in ('winmm','wsock32'):
            image = (build/'proxy'/(name+'.dll')).read_bytes()
            for marker in (b'native-loader/test-update-source',b'fail-trial','NATIVE_LOADER_TEST_HOOKS'.encode('utf-16-le')):
                self.assertNotIn(marker,image)
        summary = package_loader.bundle(build/'proxy',self.path,package_loader.project_version(),'1234abcd')
        private = ROOT/'loader/tests/keys/test-only.json'
        with patch.dict(os.environ,{'NL_FIXTURE_SIGN':base64.b64encode(private.read_bytes()).decode('ascii')}):
            status = release.main(['--bundle',summary['bundle'],'--tag','v'+summary['version'],'--out',str(self.out),
                                   '--policy',str(self.policy),'--nlctl',str(signer),'--key-env','NL_FIXTURE_SIGN'])
        self.assertEqual(status,0)
        record = self.out/'loader-update.json'
        manifest = json.loads(record.read_bytes())
        self.assertEqual(manifest['release']['zip']['sha256'],summary['bundle_sha256'])
        for name in ('winmm','wsock32'):
            asset = manifest['release']['files']['bin/win64/'+name+'.dll']
            self.assertEqual(asset['sha256'],summary[name+'_sha256'])
            self.assertEqual(hashlib.sha256((self.out/asset['asset']).read_bytes()).hexdigest(),asset['sha256'])
        for tool, purpose in [(signer,'render-recipes'),(build/'cli/nlctl.exe','loader-update')]:
            result = subprocess.run([tool,'verify','--purpose',purpose,record],capture_output=True)
            self.assertNotEqual(result.returncode,0)
