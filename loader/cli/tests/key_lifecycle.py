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


advapi = ctypes.WinDLL('advapi32', use_last_error=True)
advapi.GetNamedSecurityInfoW.argtypes = (wintypes.LPCWSTR, ctypes.c_int, wintypes.DWORD, ctypes.POINTER(ctypes.c_void_p),
                                         ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_void_p),
                                         ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_void_p))
advapi.GetNamedSecurityInfoW.restype = wintypes.DWORD
advapi.GetSecurityDescriptorControl.argtypes = (ctypes.c_void_p, ctypes.POINTER(wintypes.WORD), ctypes.POINTER(wintypes.DWORD))
advapi.GetAclInformation.argtypes = (ctypes.c_void_p, ctypes.c_void_p, wintypes.DWORD, ctypes.c_int)
advapi.GetAce.argtypes = (ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(ctypes.c_void_p))
advapi.ConvertSidToStringSidW.argtypes = (ctypes.c_void_p, ctypes.POINTER(ctypes.c_wchar_p))
advapi.OpenProcessToken.argtypes = (wintypes.HANDLE, wintypes.DWORD, ctypes.POINTER(wintypes.HANDLE))
advapi.GetTokenInformation.argtypes = (wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD))
kernel.GetCurrentProcess.restype = wintypes.HANDLE
kernel.LocalFree.argtypes = (ctypes.c_void_p,)


def sid_text(sid):
    text = ctypes.c_wchar_p()
    if not advapi.ConvertSidToStringSidW(sid, ctypes.byref(text)):
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        return text.value
    finally:
        kernel.LocalFree(text)


def account_sid():
    """The SID of the account this test runs as (the token's user), as text."""
    token = wintypes.HANDLE()
    if not advapi.OpenProcessToken(kernel.GetCurrentProcess(), 0x0008, ctypes.byref(token)):  # TOKEN_QUERY
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        size = wintypes.DWORD()
        advapi.GetTokenInformation(token, 1, None, 0, ctypes.byref(size))  # TokenUser
        buffer = ctypes.create_string_buffer(size.value)
        if not advapi.GetTokenInformation(token, 1, buffer, size, ctypes.byref(size)):
            raise ctypes.WinError(ctypes.get_last_error())
        return sid_text(ctypes.cast(buffer, ctypes.POINTER(ctypes.c_void_p))[0])
    finally:
        kernel.CloseHandle(token)


def file_security(path):
    """The file's owner, whether its DACL is protected, and every ACE as (type, flags, mask, SID), straight from Windows
    (no PowerShell: a Windows PowerShell started from a PowerShell 7 step inherits a module path it may not load from)."""
    owner, dacl, descriptor = ctypes.c_void_p(), ctypes.c_void_p(), ctypes.c_void_p()
    # SE_FILE_OBJECT; OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION
    error = advapi.GetNamedSecurityInfoW(str(path), 1, 0x1 | 0x4, ctypes.byref(owner), None, ctypes.byref(dacl), None,
                                         ctypes.byref(descriptor))
    if error:
        raise ctypes.WinError(error)
    try:
        control, revision = wintypes.WORD(), wintypes.DWORD()
        if not advapi.GetSecurityDescriptorControl(descriptor, ctypes.byref(control), ctypes.byref(revision)):
            raise ctypes.WinError(ctypes.get_last_error())
        entries = []
        if dacl:
            info = (wintypes.DWORD * 3)()  # ACL_SIZE_INFORMATION: AceCount, AclBytesInUse, AclBytesFree
            if not advapi.GetAclInformation(dacl, info, ctypes.sizeof(info), 2):  # AclSizeInformation
                raise ctypes.WinError(ctypes.get_last_error())
            for index in range(info[0]):
                ace = ctypes.c_void_p()
                if not advapi.GetAce(dacl, index, ctypes.byref(ace)):
                    raise ctypes.WinError(ctypes.get_last_error())
                kind, flags = ctypes.string_at(ace.value, 2)
                mask = int.from_bytes(ctypes.string_at(ace.value + 4, 4), 'little')
                # The SID follows the header and mask in the ACCESS_ALLOWED and ACCESS_DENIED ACEs; other kinds keep None.
                entries.append((kind, flags, mask, sid_text(ace.value + 8) if kind in (0, 1) else None))
        return {'owner': sid_text(owner), 'protected': bool(control.value & 0x1000), 'dacl_present': bool(dacl),
                'entries': entries}  # SE_DACL_PROTECTED
    finally:
        kernel.LocalFree(descriptor)


def private_acl(path):
    """keygen's promise: the account that made the key owns it, and its protected DACL has one explicit Allow entry,
    for that account. Owner, flags and entries (SIDs and masks; nothing secret) are printed when it does not hold."""
    me, found = account_sid(), file_security(path)
    entries = found['entries']
    private = (found['owner'] == me and found['protected'] and found['dacl_present'] and len(entries) == 1 and
               entries[0][0] == 0 and not entries[0][1] & 0x10 and entries[0][3] == me)  # ACCESS_ALLOWED, not INHERITED
    assert private, f'{path.name} is not private to {me}: {found}'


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
