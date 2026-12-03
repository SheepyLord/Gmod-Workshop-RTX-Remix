"""Windows key-file ACL, diagnostic redaction and signing-transaction tests on disposable fixtures."""
import base64
import ctypes
from ctypes import wintypes
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import uuid

kernel = ctypes.WinDLL('kernel32', use_last_error=True)
kernel.CreateEventW.argtypes = (ctypes.c_void_p, wintypes.BOOL, wintypes.BOOL, wintypes.LPCWSTR)
kernel.CreateEventW.restype = wintypes.HANDLE
kernel.SetEvent.argtypes = (wintypes.HANDLE,)
kernel.CloseHandle.argtypes = (wintypes.HANDLE,)
kernel.WaitForSingleObject.argtypes = (wintypes.HANDLE, wintypes.DWORD)


def call(*args, ok=True, env=None):
    p = subprocess.run(list(map(str, args)), capture_output=True, env=env, timeout=25)
    assert (p.returncode == 0) == ok, (str(args[1]), p.returncode)
    return p.stdout + p.stderr


def private_acl(path):
    cmd = """
$ErrorActionPreference='Stop'
$a=Get-Acl -LiteralPath $env:NL_ACL_FILE
$id=[Security.Principal.WindowsIdentity]::GetCurrent().User
$r=@($a.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
if (!$a.AreAccessRulesProtected -or $a.GetOwner([Security.Principal.SecurityIdentifier]) -ne $id -or
    $r.Count -ne 1 -or $r[0].IdentityReference -ne $id -or $r[0].IsInherited -or
    $r[0].AccessControlType -ne 'Allow') {exit 1}
"""
    call('powershell', '-NoProfile', '-NonInteractive', '-Command', cmd, env=dict(os.environ, NL_ACL_FILE=str(path)))


class Paused:
    def __init__(self, argv):
        name = 'Local\\NLKeyTest-' + uuid.uuid4().hex
        self.ready = kernel.CreateEventW(None, True, False, name + '.ready')
        self.resume = kernel.CreateEventW(None, True, False, name + '.resume')
        self.proc = subprocess.Popen(list(map(str, argv)), stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                     env=dict(os.environ, NL_TEST_SIGNING_EVENTS=name))
    def __enter__(self):
        assert kernel.WaitForSingleObject(self.ready, 15000) == 0, 'signer never acquired its handles'
        return self
    def __exit__(self, *exc):
        kernel.SetEvent(self.resume)
        self.proc.communicate(timeout=20)
        kernel.CloseHandle(self.ready)
        kernel.CloseHandle(self.resume)


def main():
    cli, test, fixture, scratch = map(Path, sys.argv[1:])
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch) as name:
        folder = Path(name)
        call('icacls', folder, '/grant', '*S-1-5-32-545:(OI)(CI)R')
        for mode in ([], ['--unprotected']):
            key = folder / ('plain' if mode else 'protected')
            call(cli, 'keygen', '--id', 'ephemeral', '--out', key, *mode)
            private_acl(key)
            target = folder / (key.name + '-interrupted')
            with Paused([test, 'keygen', '--id', 'interrupted', '--out', target, *mode]) as paused:
                paused.proc.kill()
                paused.proc.wait(timeout=10)
            assert not target.exists()
            private_acl(next(folder.glob(target.name + '.tmp-*')))
        doc = folder / 'document'
        doc.write_bytes(b'one revision')
        marker = 'RAW_KEY_OPERAND_MUST_STAY_PRIVATE_874329'
        argv = [cli, 'sign', '--purpose', 'render-recipes']
        for flag in ('--key', '--key-env'):
            output = call(*argv, flag, marker, doc, ok=False)
            assert marker.encode() not in output
        invalid = folder / marker
        invalid.write_bytes(json.dumps({marker: marker}).encode())
        assert marker.encode() not in call(*argv, '--key', invalid, doc, ok=False)
        env = dict(os.environ, NL_BAD_CI=base64.b64encode(invalid.read_bytes()).decode())
        err = call(*argv, '--key-env', 'NL_BAD_CI', doc, ok=False, env=env)
        assert marker.encode() not in err and env['NL_BAD_CI'].encode() not in err
        Path(str(doc) + '.sig.lock').touch()  # unheld entry from a backup
        with Paused([test, 'sign', '--key', fixture, '--purpose', 'render-recipes', doc]) as paused:
            for operation in (lambda: doc.write_bytes(b'edit'), lambda: doc.rename(folder / 'replaced')):
                try: operation()
                except PermissionError: pass
                else: raise AssertionError('signer did not hold the input')
            second = subprocess.Popen(list(map(str, [*argv, '--key', folder / 'plain', doc])), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        second.communicate(timeout=15)
        assert paused.proc.returncode == second.returncode == 0
        assert {s['key'] for s in json.loads(Path(str(doc) + '.sig').read_bytes())['signatures']} == {'ephemeral', 'test-only'}
        call(test, 'verify', '--purpose', 'render-recipes', doc)
        with Paused([test, 'sign', '--key', fixture, '--purpose', 'render-recipes', doc]) as paused:
            paused.proc.kill(); paused.proc.wait(timeout=10)
        doc.write_bytes(b'later revision')
        call(*argv, '--key', fixture, doc)
        call(test, 'verify', '--purpose', 'render-recipes', doc)


if __name__ == '__main__':
    main()
