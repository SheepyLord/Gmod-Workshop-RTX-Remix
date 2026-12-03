"""Exercise project key generation, signing and verification with disposable files under the build tree."""
import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def run(argv, code=0, env=None):
    done = subprocess.run(list(map(str, argv)), capture_output=True, text=True, encoding='utf-8',
                          errors='replace', env=env, timeout=20)
    if done.returncode != code:
        raise AssertionError(f'{Path(argv[0]).name} {argv[1]} exited {done.returncode}, expected {code}')
    return done.stdout + done.stderr


def independent_check(point, raw, purpose, data):
    # The OS implementation via .NET, independent of nlctl's key binding, framing and base64.
    digest = hashlib.sha256(b'gmod-native-loader signed file v1\n' + purpose.encode() + b'\n' + data).digest()
    blob = b'ECS1' + (32).to_bytes(4, 'little') + base64.b64decode(point, validate=True)
    env = dict(os.environ, NL_PUBLIC=base64.b64encode(blob).decode(), NL_HASH=base64.b64encode(digest).decode(),
               NL_SIGNATURE=raw)
    command = """
$ErrorActionPreference = 'Stop'
$key = [Security.Cryptography.CngKey]::Import([Convert]::FromBase64String($env:NL_PUBLIC),
                                              [Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)
$ec = [Security.Cryptography.ECDsaCng]::new($key)
if (!$ec.VerifyHash([Convert]::FromBase64String($env:NL_HASH), [Convert]::FromBase64String($env:NL_SIGNATURE))) { exit 1 }
"""
    run(['powershell', '-NoProfile', '-NonInteractive', '-Command', command], env=env)


def main():
    cli, test_cli, fixture, scratch = map(Path, sys.argv[1:])
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch) as name:
        root = Path(name)
        target = root / 'file.bin'
        data = bytes(range(256)) * 301 + b'\0\r\n'
        target.write_bytes(data)
        sidecar = root / 'file.bin.sig'
        key = root / 'current-user.json'
        public = run([cli, 'keygen', '--id', 'ephemeral', '--out', key])
        keyfile = json.loads(key.read_bytes())
        assert keyfile['protection'] == 'dpapi-user' and keyfile['secret'] not in public
        point = json.loads(public.splitlines()[0])['point']
        assert f'NL_KEY("ephemeral", both, "{point}", development)' in public
        kept = key.read_bytes()
        run([cli, 'keygen', '--id', 'ephemeral', '--out', key], code=1)
        assert key.read_bytes() == kept
        run([cli, 'sign', '--purpose', 'loader-update', '--key', key, target])
        first = json.loads(sidecar.read_bytes())['signatures'][0]
        independent_check(point, first['signature'], 'loader-update', data)
        verify = [test_cli, 'verify', '--purpose', 'loader-update', target]
        run(verify, code=1)  # the freshly generated local key is unknown, even to the test build
        secret = base64.b64encode(fixture.read_bytes()).decode()
        env = dict(os.environ, NL_FIXTURE_SIGNING_KEY=secret)
        sign = [cli, 'sign', '--key-env', 'NL_FIXTURE_SIGNING_KEY', '--purpose', 'loader-update', target]
        assert secret not in run(sign, env=env)
        check = json.loads(sidecar.read_bytes())['signatures']
        assert len(check) == 2 and check[0] == first and check[1]['key'] == 'test-only'
        run(sign, env=env)  # replace, keep the other signature unchanged
        check = json.loads(sidecar.read_bytes())['signatures']
        assert len(check) == 2 and check[0] == first and 'test-only' in run(verify)
        run([cli, *verify[1:]], code=1)  # the shipped build has no test key
        run([test_cli, 'verify', '--purpose', 'render-recipes', target], code=1)
        target.write_bytes(data + b'x')
        run(verify, code=1)
        target.write_bytes(data)
        protected = base64.b64encode(key.read_bytes()).decode()
        env['NL_FIXTURE_SIGNING_KEY'] = protected
        assert protected not in run(sign, code=1, env=env)
        sidecar.write_bytes(b'bad sidecar')
        run([cli, 'sign', '--purpose', 'loader-update', '--key', key, target], code=1)
        assert sidecar.read_bytes() == b'bad sidecar'
        plain = root / 'plain.json'
        output = run([cli, 'keygen', '--id', 'plain', '--out', plain, '--unprotected'])
        private = json.loads(plain.read_bytes())
        assert private['protection'] == 'unprotected' and private['secret'] not in output
        sidecar.unlink()
        env['NL_FIXTURE_SIGNING_KEY'] = base64.b64encode(plain.read_bytes()).decode()
        run(sign, env=env)
        independent_check(json.loads(output.splitlines()[0])['point'], json.loads(sidecar.read_bytes())['signatures'][0]['signature'],
                          'loader-update', data)
        run([cli, 'verify', '--purpose', 'loader-update', target], code=1)
    print('DPAPI, CI key, purpose separation, co-signing and production/test trust passed')


if __name__ == '__main__':
    main()
