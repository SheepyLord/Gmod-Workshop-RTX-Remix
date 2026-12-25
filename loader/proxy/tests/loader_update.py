"""Exercise the signed updater, native consent window and exit helper on a synthetic game route."""
import argparse
import ctypes
from ctypes import wintypes
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from busy_computer import PATIENCE, keep_normal_priority  # noqa: E402

FILES = ('winmm', 'wsock32')
RUNNING = OFFERED = None  # set in main() from the built proxies' version resources
FINISHED = 'loader.update=The update helper has finished.'
K = ctypes.WinDLL('kernel32', use_last_error=True)
K.CreateFileW.argtypes = (wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, wintypes.LPVOID,
                          wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE)
K.CreateFileW.restype = wintypes.HANDLE
K.CloseHandle.argtypes = (wintypes.HANDLE,)
INVALID = ctypes.c_void_p(-1).value
NT = ctypes.WinDLL('ntdll')
NT.NtQueryInformationFile.argtypes = (wintypes.HANDLE, ctypes.c_void_p, ctypes.c_void_p, wintypes.ULONG, ctypes.c_int)
NT.NtQueryInformationFile.restype = ctypes.c_uint32


def product_version(dll):
    """The ProductVersion string of a built proxy's version resource: the fixtures take every version from the build
    (the installed test proxies carry the project's version, the update-fixture pair one minor version above it), so
    no test depends on the number the project has."""
    v = ctypes.WinDLL('version', use_last_error=True)
    v.GetFileVersionInfoSizeW.argtypes = (wintypes.LPCWSTR, ctypes.POINTER(wintypes.DWORD))
    v.GetFileVersionInfoW.argtypes = (wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p)
    v.VerQueryValueW.argtypes = (ctypes.c_void_p, wintypes.LPCWSTR, ctypes.POINTER(ctypes.c_void_p),
                                 ctypes.POINTER(wintypes.UINT))
    size = v.GetFileVersionInfoSizeW(str(dll), None)
    assert size, dll
    data = ctypes.create_string_buffer(size)
    assert v.GetFileVersionInfoW(str(dll), 0, size, data), dll
    value, length = ctypes.c_void_p(), wintypes.UINT()
    assert v.VerQueryValueW(data, '\\StringFileInfo\\040904b0\\ProductVersion', ctypes.byref(value), ctypes.byref(length))
    return ctypes.wstring_at(value, length.value).rstrip('\0')


def exclusive(path):
    return K.CreateFileW(str(path), 0xC0000000, 0, None, 4, 0x80, None)


def users(path):
    """The other processes that have a file open, or loaded as a DLL. The question opens the file for its attributes
    only, which gets in nobody's way: the waiting update helper reads the installed DLLs twice a second, and cancels the
    approval if one of them is missing or busy just then."""
    handle = K.CreateFileW(str(path), 0x80, 7, None, 3, 0, None)  # FILE_READ_ATTRIBUTES, sharing everything
    assert handle != INVALID, (path, ctypes.get_last_error())
    try:
        status, answer = (ctypes.c_uint64 * 2)(), (ctypes.c_uint64 * 1024)()  # an IO_STATUS_BLOCK; a count and the ids
        failed = NT.NtQueryInformationFile(handle, status, answer, ctypes.sizeof(answer), 47)  # ...ProcessIdsUsingFile
        assert not failed, hex(failed)
        return set(answer[1:1 + (answer[0] & 0xFFFFFFFF)]) - {os.getpid()}
    finally:
        K.CloseHandle(handle)


def processes(folder):
    """The processes that run from a scenario's folder or name it, and so may hold the loader's files: one a line."""
    ps = subprocess.run(['powershell', '-NoProfile', '-Command',
                         "Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like '*" +
                         str(folder) + "\\*' } | ForEach-Object { \"$($_.ProcessId) $($_.CreationDate) $($_.CommandLine)\" }"],
                        capture_output=True, text=True, creationflags=subprocess.CREATE_NO_WINDOW)
    return ps.stdout.strip()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def wait(check, label, seconds=PATIENCE):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if check():
            return
        time.sleep(.05)
    raise AssertionError('Timed out waiting for ' + label)


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes((json.dumps(value) + '\n').encode('utf-8'))


def setup(args, folder, case):
    apps = folder / 'steamapps'
    if case == 'junction':
        # Players move Steam libraries with junctions; the updater pins only what lies below the game root.
        real = folder / 'moved-library'
        real.mkdir(parents=True)
        subprocess.run(['cmd', '/d', '/c', 'mklink', '/J', str(apps), str(real)], check=True, capture_output=True)
    root = apps / 'common/Synthetic Game'
    bin_dir = root / 'bin/win64'
    bin_dir.mkdir(parents=True)
    source = root / 'native-loader/test-update-source'
    source.mkdir(parents=True)
    exe = (root / 'gmod_win64.exe') if args.launcher else (bin_dir / 'gmod.exe')
    shutil.copyfile(args.host, exe)
    if args.launcher:
        shutil.copyfile(args.launcher, bin_dir / 'launcher.dll')
    write(root / 'native-loader/config.json', {'schema': 1, 'allow': {'workshop': []}})
    old = {}
    for name in FILES:
        dll = name + '.dll'
        shutil.copyfile(args.old / dll, bin_dir / dll)
        old[name] = digest((bin_dir / dll).read_bytes())
        (bin_dir / (name + '.pdb')).write_bytes(name.encode())
    stem = 'gmod-native-loader-' + OFFERED
    files = {}
    for name in FILES:
        dll = name + '.dll'
        image = (args.new / dll).read_bytes()
        asset = stem + '-' + dll
        (source / asset).write_bytes(image)
        files['bin/win64/' + dll] = dict(asset=asset, size=len(image), sha256=digest(image))
    now = datetime.now(timezone.utc)
    stamp = lambda dt: dt.strftime('%Y-%m-%dT%H:%M:%SZ')
    record = dict(schema=1, sequence=int(now.timestamp()), issued=stamp(now-timedelta(days=1)),
                  expires=stamp(now+timedelta(days=1)), disabled=False, known=[dict(version=RUNNING, **old)],
                  revoked=[], release=dict(version=OFFERED,
                                           url='https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v' + OFFERED,
                                           zip=dict(asset=stem+'+1234abcd.zip', size=20, sha256='e'*64), files=files))
    publish(args, source, record)
    return root, exe, source, record


def publish(args, source, record):
    file = source / 'loader-update.json'
    write(file, record)
    subprocess.run([args.nlctl, 'sign', '--purpose', 'loader-update', '--key',
                    args.repo / 'loader/tests/keys/test-only.json', file], check=True, capture_output=True)


def scenario(args, folder, case):
    root, exe, source, record = setup(args, folder, case)
    state = root / 'native-loader'
    updates = state / 'updates'
    status = root / 'garrysmod/data/native-loader/status.json'
    before_config = (state / 'config.json').read_bytes()
    marker = root / 'review.txt'
    rundll32 = Path(os.environ['SystemRoot']) / 'System32/rundll32.exe'
    env = dict(os.environ, NATIVE_LOADER_EXIT_REPORT='quiet', NATIVE_LOADER_LOADING_WINDOW='off')
    env.pop('NATIVE_LOADER_DISABLE', None)
    # The helper is a copy of the running loader, winmm.dll on both routes: the forwarding wsock32.dll holds none of it (ADR 0324).
    old_helper = digest((args.old / 'winmm.dll').read_bytes())

    def game(*argv):
        return subprocess.Popen([str(exe), *map(str, argv), '+gmod_language', 'en'], env=env, cwd=root,
                                creationflags=subprocess.CREATE_NO_WINDOW)

    def start(*extra):
        return game(root / 'entry.txt', state / 'logs/loader.log', *extra).wait(timeout=PATIENCE)

    def journal():
        # A finished update is retired to last-journal.json at once; no start reads it.
        for name, prefix in (('journal.json', ''), ('last-journal.json', 'retired:')):
            try:
                value = json.loads((updates / name).read_bytes())
                value['phase'] = prefix + value['phase']
                return value
            except (OSError, ValueError):
                continue
        return {}

    def phase():
        return journal().get('phase', '')

    def log_text():
        try:
            return (updates / 'update.log').read_text(encoding='utf-8')
        except OSError:
            return ''

    def finished():
        return log_text().count(FINISHED)

    def wait_helper(before, label):
        # Synchronised with the helper's exit (its last line), never with a journal phase it may still be writing. It
        # begins once the game's observer has let go of the installed DLL.
        try:
            wait(lambda: finished() > before, label, PATIENCE + 60)
        except AssertionError as e:
            raise AssertionError((case, label, phase(), log_text(), processes(folder))) from e

    def helper_running():
        lock = exclusive(updates / 'helper.lock')
        if lock == INVALID:
            return True
        K.CloseHandle(lock)
        return False

    def read_marker():
        # The probe renames its finished marker into place; a scanner may still hold it for a moment.
        found = []

        def readable():
            try:
                found.append(marker.read_text(encoding='utf-8'))
                return True
            except PermissionError:
                return False
        wait(readable, 'the review marker to be readable')
        return found[-1]

    def staged():
        return list((updates / 'stage').iterdir()) if (updates / 'stage').exists() else []

    def check_files(expected):
        for name in FILES:
            dll = name + '.dll'
            assert (root / 'bin/win64' / dll).read_bytes() == (expected / dll).read_bytes(), (case, dll)

    def review(clicked='Both files are ready.'):
        p = game('--check-update', marker)
        wait(lambda: marker.exists() or p.poll() is not None, 'review window', PATIENCE + 90)
        assert marker.exists(), (case, p.poll())
        message = read_marker()
        marker.unlink()
        assert message.startswith(clicked), (case, message)
        return p

    assert start() == 0 and not updates.exists()  # no background check on the normal entry point
    if case.startswith('pkg'):
        # ADR 0323: the RTX package (gmod-rtx-remix, from an allowlisted development folder here) carries a released
        # loader's record, its signature and its two DLLs as ordinary payload under native/payload/loader/.
        package = folder / 'package'
        subprocess.run([sys.executable, '-I', '-B', args.repo / 'tools/package_runtime.py', '--runtime', args.runtime,
                        '--out', package, '--id', 'gmod-rtx-remix', '--version', '1.0.0', '--no-system-vulkan'],
                       check=True, capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
        loader = package / 'native/payload/loader'
        base_manifest = json.loads((package / 'native/manifest.json').read_bytes())
        test_key = args.repo / 'loader/tests/keys/test-only.json'

        def sign(file, key=test_key):
            subprocess.run([args.nlctl, 'sign', '--purpose', 'loader-update', '--key', key, file],
                           check=True, capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)

        def pack(delivered, images=args.new, key=test_key, tamper=None):
            """(Re)write the package's loader folder and manifest; None delivers nothing (a withdrawn update)."""
            shutil.rmtree(loader, ignore_errors=True)
            manifest = json.loads(json.dumps(base_manifest))
            if delivered is not None:
                loader.mkdir(parents=True)
                for name in FILES:
                    asset = delivered['release']['files']['bin/win64/' + name + '.dll']['asset']
                    data = (images / (name + '.dll')).read_bytes()
                    if tamper == 'file' and name == 'winmm':
                        data = data[:-1] + bytes([data[-1] ^ 1])  # not the bytes the signed record names
                    (loader / asset).write_bytes(data)
                write(loader / 'loader-update.json', delivered)
                sign(loader / 'loader-update.json', key)
                if tamper == 'record':
                    text = (loader / 'loader-update.json').read_bytes()
                    (loader / 'loader-update.json').write_bytes(text.replace(b'"disabled": false', b'"disabled":false'))
                for item in loader.iterdir():
                    data = item.read_bytes()
                    manifest['files']['native/payload/loader/' + item.name] = {'size': len(data), 'sha256': digest(data)}
            write(package / 'native/manifest.json', manifest)
            # A schema-1 manifest with no new key or kind: the loader's own checks accept it as it is.
            subprocess.run([args.nlctl, 'manifest', package], check=True, capture_output=True,
                           creationflags=subprocess.CREATE_NO_WINDOW)

        def on_github(value):
            """The record (signed with the fixture key) on "GitHub", the local test source; None empties it."""
            for item in source.iterdir():
                item.unlink()
            if value is not None:
                write(source / 'loader-update.json', value)
                sign(source / 'loader-update.json')
                for name in FILES:
                    asset = value['release']['files']['bin/win64/' + name + '.dll']['asset']
                    shutil.copyfile(args.new / (name + '.dll'), source / asset)

        def lines():
            text = (state / 'logs/loader.log').read_text(encoding='utf-8', errors='replace')
            return [l for l in text.splitlines() if 'delivered with the RTX package' in l]

        def traced():
            file = source / 'trace.txt'
            return file.read_text(encoding='utf-8').splitlines() if file.exists() else []

        def window(flag, ending=('Both files are ready.',)):
            p = game(flag, marker)
            wait(lambda: marker.exists() or p.poll() is not None, 'review window', PATIENCE + 90)
            assert marker.exists(), (case, p.poll())
            message = read_marker()
            marker.unlink()
            assert any(e in message for e in ending), (case, message)
            return p, message

        delivered = json.loads(json.dumps(record))
        images = args.new
        key = test_key
        if case == 'pkg-current':
            # The record of the release that is already installed (and running): the steady state.
            stem = 'gmod-native-loader-' + RUNNING
            delivered['release'].update(version=RUNNING, url=delivered['release']['url'].replace(OFFERED, RUNNING),
                                        zip=dict(asset=stem + '+1234abcd.zip', size=20, sha256='e' * 64))
            delivered['known'] = []
            images = args.old
            for name in FILES:
                data = (args.old / (name + '.dll')).read_bytes()
                delivered['release']['files']['bin/win64/' + name + '.dll'] = dict(
                    asset=stem + '-' + name + '.dll', size=len(data), sha256=digest(data))
        if case == 'pkg-expired':
            now = datetime.now(timezone.utc)
            delivered.update(issued=(now - timedelta(days=3)).strftime('%Y-%m-%dT%H:%M:%SZ'),
                             expires=(now - timedelta(days=1)).strftime('%Y-%m-%dT%H:%M:%SZ'))
        if case == 'pkg-untrusted':
            # A key no build enrolls: the record is not trusted (the release tier's refusal of a development key is
            # tested in nl_release_policy_tests).
            key = folder / 'release-key.json'
            subprocess.run([args.nlctl, 'keygen', '--id', 'release-only', '--out', key, '--unprotected'],
                           check=True, capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
        pack(delivered, images, key, tamper={'pkg-tampered-record': 'record', 'pkg-tampered-file': 'file'}.get(case))
        on_github(None)  # nothing on "GitHub" unless a case puts it there: a review that reached for it finds nothing
        if case == 'pkg-both':
            shutil.copyfile(loader / 'loader-update.json', source / 'loader-update.json')  # the same signed record
            shutil.copyfile(loader / 'loader-update.json.sig', source / 'loader-update.json.sig')
        newer = dict(json.loads(json.dumps(delivered)), sequence=delivered['sequence'] + 1)
        if case == 'pkg-github-newer':
            on_github(newer)  # the same release, renewed on GitHub: the newer record governs
        if case == 'pkg-github-disabled':
            on_github(dict(newer, disabled=True))
        if case == 'pkg-github-revoked':
            on_github(dict(newer, revoked=[delivered['release']['files']['bin/win64/winmm.dll']['sha256']]))
        write(state / 'config.json', {'schema': 1, 'allow': {'workshop': [], 'dev_folders': [str(package)]}})
        subprocess.run([args.nlctl, 'plan', root], check=True, capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
        if case == 'pkg-older':
            # A newer record was accepted before (from GitHub, say): the delivered one is older. The update log is
            # full: it keeps its newest outcomes in a fresh file (I1).
            write(updates / 'history.json', dict(schema=1, sequence=record['sequence'] + 100, record='a' * 64,
                                                 failed=[], revoked=[]))
            (updates / 'update.log').write_bytes(b'x' * (1024 * 1024 + 10))
        if case == 'pkg-withheld':
            env['NATIVE_LOADER_TEST_WITHHELD'] = '1'
        assert start() == 0
        report = json.loads(status.read_bytes())
        offered = report['loader_update']
        if case in ('pkg-tampered-record', 'pkg-untrusted', 'pkg-older', 'pkg-expired'):
            # A real refusal: no offer, one plain line.
            assert offered is None, (case, offered)
            expected = {'pkg-tampered-record': 'was not accepted', 'pkg-untrusted': 'was not accepted',
                        'pkg-older': 'older than one already accepted', 'pkg-expired': 'validity'}[case]
            assert len(lines()) == 1 and expected in lines()[0], (case, lines())
            if case == 'pkg-older':
                assert (updates / 'update.log.1').stat().st_size > 1024 * 1024
                assert 'older than one already accepted' in log_text() and len(log_text()) < 4096, log_text()
            if case == 'pkg-expired':
                window('--review-update', ('No update information',))[0].wait(timeout=PATIENCE)
            assert not (updates / 'journal.json').exists()
            check_files(args.old)
            return
        if case in ('pkg-current', 'pkg-withheld'):
            # The steady state (I1): the delivered record names the running release, nothing is verified, hashed or
            # logged; a start that withholds its Workshop packages offers nothing and its review reads none of them.
            assert offered is None, (case, offered)
            assert lines() == [] and traced() == [], (case, lines(), traced())
            assert not updates.exists() or not (updates / 'update.log').exists(), log_text()
            if case == 'pkg-withheld':
                window('--review-update', ('No update information',))[0].wait(timeout=PATIENCE)
            check_files(args.old)
            return
        assert offered == {'version': OFFERED, 'source': 'package'}, (case, offered)
        if case == 'pkg-changed-file':
            # A delivered file changed after deployment, its size and time kept (a change the deployer's quick check of
            # an unchanged generation does not repair): the start is unaffected, and the update is refused when its
            # bytes are read and compared with the journal.
            state_json = json.loads((state / 'state.json').read_bytes())
            deployed = root / next(p['payload'] for p in state_json['current']['packages'] if p['id'] == 'gmod-rtx-remix')
            dll = deployed / 'loader' / delivered['release']['files']['bin/win64/winmm.dll']['asset']
            stamp = dll.stat()
            data = bytearray(dll.read_bytes())
            data[-1] ^= 1
            dll.write_bytes(bytes(data))
            os.utime(dll, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
            assert start() == 0
            again = json.loads(status.read_bytes())
            assert again['activation']['outcome'] == report['activation']['outcome'], again['activation']
            p, message = window('--review-update', ('stopped',))
            assert 'differs from what the loader deployed' in message, message
            p.wait(timeout=PATIENCE)
            assert not (updates / 'journal.json').exists() and not staged()
            check_files(args.old)
            return
        flag = '--check-update' if case in ('pkg-both', 'pkg-github-newer', 'pkg-github-disabled',
                                             'pkg-github-revoked') else '--review-update'
        # ADR 0394: the RTX client module's automatic consent, its own copy of the loader's review and consent code.
        automatic = case.startswith('pkg-auto')
        if automatic:
            flag = '--auto-update'
        if case in ('pkg-github-disabled', 'pkg-github-revoked'):
            # Nobody offers: the governing (newer, GitHub's) record says why, not the package's older one (M6).
            p, message = window(flag, ('paused',) if case == 'pkg-github-disabled' else ('revoked',))
            p.wait(timeout=PATIENCE)
            assert 'older than one' not in message, message
            assert not (updates / 'journal.json').exists()
            return
        (source / 'hold').touch()
        if case in ('pkg-withdrawn', 'pkg-renewed', 'pkg-rolled-back'):
            (source / 'hold-final').touch()  # the helper pauses before it asks the package for the last time
        p = None
        try:
            if case == 'pkg-tampered-file':
                p, message = window(flag, ('SHA-256',))
                # The delivered file is compared with the signed record's SHA-256 before anything is staged.
                assert not (updates / 'journal.json').exists() and not staged(), staged()
                check_files(args.old)
                return
            p, message = window(flag, ('approved: ' + OFFERED,) if automatic else ('Both files are ready.',))
            expected_source = 'github' if case == 'pkg-github-newer' else 'package'
            assert phase() == 'pending' and journal()['source'] == expected_source, journal()
            if automatic:
                assert 'Automatic loader updates approved the two verified DLLs' in log_text(), log_text()
            if case == 'pkg-auto-withdraw':
                # Don't install: the module withdraws the waiting approval in a later start of the game; nothing is
                # replaced when the game closes, and the helper the approval started finds nothing to do.
                q, said = window('--auto-withdraw', ('withdrawn: ',))
                assert phase() == 'retired:cancelled', (case, phase(), log_text())
                assert 'The player withdrew the approved update' in log_text(), log_text()
                (source / 'hold').unlink()
                assert p.wait(timeout=PATIENCE) == 0 and q.wait(timeout=PATIENCE) == 0
                check_files(args.old)
                return
            helpers = finished()
            (source / 'hold').unlink()
            assert p.wait(timeout=PATIENCE) == 0
            if case in ('pkg-withdrawn', 'pkg-renewed', 'pkg-rolled-back'):
                # The package changes between the consent and the swap; the helper's last look is at the package only.
                if case == 'pkg-withdrawn':
                    pack(None)
                else:
                    pack(dict(json.loads(json.dumps(delivered)),
                              sequence=delivered['sequence'] + (1 if case == 'pkg-renewed' else -1)))
                subprocess.run([args.nlctl, 'apply', root], check=True, capture_output=True,
                               creationflags=subprocess.CREATE_NO_WINDOW)
                (source / 'hold-final').unlink()
                wait_helper(helpers, 'the final check of the changed package')
                if case != 'pkg-renewed':
                    assert phase() == 'retired:cancelled', (case, phase(), log_text())
                    assert ('no longer delivers' if case == 'pkg-withdrawn' else 'older update record') in log_text()
                    check_files(args.old)
                    return
            else:
                wait_helper(helpers, 'the delivered installation')
            assert phase() == 'trial', (case, phase(), log_text())
            check_files(args.new)
            assert start() == 0
            assert phase() == 'retired:committed' and journal()['source'] == expected_source, journal()
            check_files(args.new)
            # The committed update is not offered again, and nothing is logged about it.
            assert json.loads(status.read_bytes())['loader_update'] is None
            assert lines() == [], lines()
            return
        finally:
            for name in ('hold', 'hold-final'):
                (source / name).unlink(missing_ok=True)
            if p:
                p.wait(timeout=PATIENCE)
    if case == 'review-only':
        # ADR 0323: Review update asks only the RTX package. GitHub's record (the local test source) is not contacted:
        # with no delivered update there is no update information. The GitHub cases below use the explicit check.
        p = game('--review-update', marker)
        wait(lambda: marker.exists() or p.poll() is not None, 'review window', PATIENCE + 90)
        message = read_marker()
        assert message.startswith('No update information'), (case, message)
        assert p.wait(timeout=PATIENCE) == 0 and not (updates / 'journal.json').exists()
        assert 'GitHub release record' not in log_text()
        return
    if case == 'missing':
        # capabilities.cpp names "self-update" when the build trusts a loader-update key (the test proxies' fixture
        # key does) and System32 holds winhttp.dll.
        assert 'self-update' in json.loads(status.read_bytes())['capabilities'], case
        (source / 'loader-update.json').unlink()
    if case == 'decline':
        (source / 'decline').touch()
    if case == 'truncated':
        (source / record['release']['files']['bin/win64/wsock32.dll']['asset']).write_bytes(b'MZ')
    if case in ('wrong-name', 'wrong-version', 'wrong-pe'):
        image = b'not a PE file' if case == 'wrong-pe' else (args.old / ('wsock32.dll' if case == 'wrong-name' else 'winmm.dll')).read_bytes()
        entry = record['release']['files']['bin/win64/winmm.dll']
        entry.update(sha256=digest(image), size=len(image))
        (source / entry['asset']).write_bytes(image)
        publish(args, source, record)
    if case == 'repair':
        hashes = record['known'][0]
        foreign = state / 'original/winmm.dll'
        foreign.parent.mkdir()
        foreign.write_bytes(b'original sound mod')
        original = {'dll_sha256': digest(foreign.read_bytes()).upper(), 'pdb_sha256': None}
        receipt_before = dict(schema=1, version=RUNNING, dll_sha256=hashes['winmm'].upper(), pdb_sha256=digest(b'winmm').upper(),
                              wsock32=dict(dll_sha256=hashes['wsock32'].upper(), pdb_sha256=digest(b'wsock32').upper()), original=original)
        write(state / 'bootstrap-install.json', receipt_before)
        saved_receipt = (state / 'bootstrap-install.json').read_bytes()
    (source / 'hold').touch()
    lock = INVALID
    p = None
    try:
        p = game('--check-update', marker)
        wait(lambda: marker.exists() or p.poll() is not None, 'review window', PATIENCE + 90)
        assert marker.exists(), (case, p.poll())
        message = read_marker()
        marker.unlink()
        if case in ('missing', 'decline', 'truncated', 'wrong-name', 'wrong-version', 'wrong-pe'):
            expected = {'missing': 'No update information', 'decline': 'Declined.', 'truncated': 'wrong length',
                        'wrong-name': 'identity', 'wrong-version': 'version', 'wrong-pe': 'image header'}[case]
            assert expected in message and not phase(), (case, message)
            check_files(args.old)
            return
        assert message.startswith('Both files are ready.'), (case, message)
        assert phase() == 'pending', (case, phase())
        check_files(args.old)
        helpers = finished()
        if case == 'withdraw':
            # I5: a second game's review shows the waiting approval and withdraws it. Nothing is replaced.
            other = review('The approval was withdrawn.')
            assert phase() == 'retired:cancelled', phase()
            (source / 'hold').unlink()
            assert other.wait(timeout=PATIENCE) == 0 and p.wait(timeout=PATIENCE) == 0
            wait(lambda: not helper_running(), 'the waiting helper to leave')
            check_files(args.old)
            assert not staged(), 'staging left behind'
            return
        if case in ('race', 'edited'):
            assert start() == 0 and phase() == 'pending'
            lock = exclusive(state / 'lock')
            assert lock != INVALID, 'could not hold the deployment lock'
        if case == 'offline':
            (source / 'loader-update.json').unlink()
        if case in ('kill', 'renew', 'revoked'):
            record['sequence'] += 1
            record['disabled'] = case == 'kill'
            if case == 'revoked':
                record['revoked'].append(record['release']['files']['bin/win64/wsock32.dll']['sha256'])
            publish(args, source, record)
        if case in ('mid-swap', 'interrupted'):
            (source / ('hold-swap' if case == 'mid-swap' else 'interrupt-swap')).touch()
        if case == 'busy':
            (source / 'busy-swap').touch()
        (source / 'hold').unlink()
        assert p.wait(timeout=PATIENCE) == 0
        if case == 'edited':
            dll = root / 'bin/win64/winmm.dll'

            def replace_with_foreign():
                try:
                    dll.write_bytes(b'someone else installed a sound mod')
                    return True
                except PermissionError:
                    return False
            wait(replace_with_foreign, 'observer to release the old winmm')
            K.CloseHandle(lock)
            lock = INVALID
            wait_helper(helpers, 'the helper to set the update aside')
            # The files are no longer this update's: its journal is retired, nothing of the player's is touched.
            # The helper may see the new file at its first look (set aside as it is) or while it verifies the
            # approval (cancelled with the reason): the file only becomes writable once the game has gone, so the
            # two moments race; both end the update without touching the player's file.
            assert phase() in ('retired:pending', 'retired:cancelled'), phase()
            assert dll.read_bytes() == b'someone else installed a sound mod'
            assert (root / 'bin/win64/wsock32.dll').read_bytes() == (args.old / 'wsock32.dll').read_bytes()
            return
        if case == 'race':
            # The helper runs from its own copy and is waiting for the deployment lock; a second one ends at once.
            file = next(updates.glob('helper-*.dll'))
            command = '"{}" "{}",NativeLoaderUpdate'.format(rundll32, file)
            subprocess.run(command, timeout=PATIENCE, check=True, creationflags=subprocess.CREATE_NO_WINDOW)
            # So the installed files are free as soon as the observer has ended, beside the helper that waits.
            for name in FILES:
                dll = root / 'bin/win64' / (name + '.dll')
                wait(lambda: not users(dll), 'every process to let go of ' + dll.name)
            assert helper_running() and phase() == 'pending'
            # One look at the files that Windows refuses for another reason than a program that has them open (here: to write
            # to a read-only file) is no end either. The helper says so once, and looks again.
            dll = root / 'bin/win64/winmm.dll'
            original_mode = dll.stat().st_mode
            dll.chmod(0o444)
            try:
                wait(lambda: 'Windows could not lock the update file.' in log_text(), 'the helper to be refused')
                time.sleep(1.5)  # three more looks
            finally:
                dll.chmod(original_mode)
            assert helper_running() and phase() == 'pending', log_text()
            assert log_text().count('Windows could not lock the update file.') == 1, log_text()
            K.CloseHandle(lock)
            lock = INVALID
        if case in ('kill', 'revoked'):
            wait_helper(helpers, 'the withdrawal')
            assert phase() == 'retired:cancelled', phase()
            check_files(args.old)
            return
        if case == 'offline':
            wait_helper(helpers, 'offline deferral')
            assert phase() == 'pending' and journal()['tries'] == 1, journal()
            check_files(args.old)
            publish(args, source, record)
            helpers = finished()
            assert start() == 0  # the next start relaunches the saved helper, which installs after this exit
        if case in ('mid-swap', 'interrupted'):
            winmm = root / 'bin/win64/winmm.dll'
            target = digest((args.new / 'winmm.dll').read_bytes())
            def renamed():
                try:  # the helper may be renaming the file at this very moment
                    return phase() == 'swapping' and digest(winmm.read_bytes()) == target
                except PermissionError:
                    return False
            wait(renamed, 'first real rename')
            assert (root / 'bin/win64/wsock32.dll').read_bytes() == (args.old / 'wsock32.dll').read_bytes()
            if case == 'interrupted':
                wait(lambda: not helper_running(), 'the interrupted helper to end')
                (source / 'interrupt-swap').unlink()
            previous_status = status.read_bytes()
            # The one start that does no loader work: the journal says swapping and the pair is the mixed one.
            assert start() == 0 and status.read_bytes() == previous_status, 'a mixed start performed loader work'
            if case == 'mid-swap':
                (source / 'hold-trial').touch()
                (source / 'hold-swap').unlink()
                wait(lambda: phase() == 'trial', 'trial published under the game lock')
                # The helper has published "trial" and still holds the game lock. A start now waits for it, then
                # counts and acknowledges the trial; it does not start without the loader and leave it open.
                racer = game(root / 'entry.txt', state / 'logs/loader.log')
                time.sleep(.5)
                assert racer.poll() is None, 'a start did not wait for the helper to let go'
                (source / 'hold-trial').unlink()
                assert racer.wait(timeout=PATIENCE) == 0
                wait_helper(helpers, 'the mid-swap helper')
                assert phase() == 'retired:committed' and journal()['attempts'] == 1, journal()
                check_files(args.new)
                return
        wait_helper(helpers, 'the installation')
        assert phase() == 'trial', (case, phase(), log_text())
        held = [line.split('game lock for ')[1].split(' ms')[0] for line in log_text().splitlines()
                if 'game lock for ' in line]
        print(case, 'swap held the game lock (ms):', ' '.join(held), flush=True)
        check_files(args.new)
        if case == 'interrupted':
            # The interrupted swap was undone and installed again under the same approval (one more try).
            assert journal()['tries'] == 1, journal()
            assert 'The interrupted installation was undone.' in log_text()
        if case == 'busy':
            # The first rename met a mapped DLL with nothing replaced: the approval waited and was installed after.
            assert 'Nothing was replaced' in log_text() and journal()['tries'] == 1, (journal(), log_text())
        for name in FILES:
            pdb = root / 'bin/win64' / (name + '.pdb')
            if case == 'repair':  # the receipt proves these symbols are the loader's: retired with the DLLs
                assert not pdb.exists()
                assert (updates / 'backup' / RUNNING / (name + '.pdb')).read_bytes() == name.encode()
            else:  # nobody vouched for them: left where they are
                assert pdb.read_bytes() == name.encode()
        if case == 'image':
            # M7: a start whose image check fails is a counted, failed attempt: two of them roll the update back.
            (source / 'fail-image').touch()
            assert start() == 0 and journal()['attempts'] == 1, journal()
            assert start() == 0 and journal()['attempts'] == 2, journal()
            (source / 'fail-image').unlink()
            helpers = finished()
            assert start() == 0
            wait_helper(helpers, 'the rollback after failed image checks')
            assert phase() == 'retired:rolled_back', phase()
            check_files(args.old)
            return
        if case in ('rollback', 'retry'):
            for switch in ('command', 'file', 'environment'):
                if switch == 'file':
                    (state / 'disable').touch()
                if switch == 'environment':
                    env['NATIVE_LOADER_DISABLE'] = '1'
                assert start(*(['-nonativeloader'] if switch == 'command' else [])) == 0
                (state / 'disable').unlink(missing_ok=True)
                env.pop('NATIVE_LOADER_DISABLE', None)
                assert journal()['attempts'] == 0
            (source / 'fail-trial').touch()
            assert start() == 83
            if case == 'rollback':
                assert start() == 83
            (source / 'fail-trial').unlink()
        helpers = finished()
        assert start() == 0
        if case == 'rollback':
            wait_helper(helpers, 'the rollback')
            assert phase() == 'retired:rolled_back', phase()
            check_files(args.old)
            assert OFFERED in json.loads((updates / 'history.json').read_bytes())['failed']
            assert not (state / 'bootstrap-install.json').exists()
            # I2: every helper that ran was the saved copy of the loader that approved the update, never the new one.
            ran = [line for line in log_text().splitlines() if line.startswith('loader.update=The update helper ') and
                   line.endswith(' is running.')]
            assert ran and all(old_helper in line for line in ran), ran
            # M2: the version is not offered by itself again, but the player may choose it deliberately.
            (source / 'hold').touch()
            again = review('Both files are ready.')
            assert phase() == 'pending'
            assert OFFERED not in json.loads((updates / 'history.json').read_bytes())['failed']
            helpers = finished()
            (source / 'hold').unlink()
            assert again.wait(timeout=PATIENCE) == 0
            wait_helper(helpers, 'the deliberate reinstallation')
            assert phase() == 'trial'
            assert start() == 0
        assert phase() == 'retired:committed', (case, phase(), log_text())
        check_files(args.new)
        receipt = json.loads((state / 'bootstrap-install.json').read_bytes())
        assert receipt['dll_sha256'] == digest((args.new / 'winmm.dll').read_bytes()).upper()
        assert receipt['wsock32']['pdb_sha256'] is None
        # M5: nothing of the update is left but its one backup and the helper that can restore it.
        assert not staged(), staged()
        assert [f.name for f in updates.glob('helper-*.dll')] == ['helper-' + journal()['helper'] + '.dll']
        if case == 'manual':
            # B1: a pair installed by hand after an update starts normally, even with a journal left in place.
            shutil.copyfile(updates / 'last-journal.json', updates / 'journal.json')
            for name in FILES:
                def copy_by_hand():
                    try:
                        shutil.copyfile(args.old / (name + '.dll'), root / 'bin/win64' / (name + '.dll'))
                        return True
                    except PermissionError:
                        return False
                wait(copy_by_hand, 'observer to release ' + name)
            previous_status = status.read_bytes()
            assert start() == 0 and status.read_bytes() != previous_status, 'the hand-installed loader did not run'
            assert not (updates / 'journal.json').exists() and not helper_running()
            assert start() == 0
            # M1: the repair command says why it does nothing.
            command = '"{}" "{}",NativeLoaderRepair'.format(rundll32, updates / ('helper-' + journal()['helper'] + '.dll'))
            subprocess.run(command, check=True, timeout=PATIENCE, creationflags=subprocess.CREATE_NO_WINDOW)
            assert (updates / 'last-result.txt').read_text(encoding='utf-8').startswith(
                'There is no installed loader update to undo.')
            check_files(args.old)
        if case == 'repair':
            assert receipt['original'] == original
            # M1: an off switch does not stop the player's explicit repair command.
            (state / 'disable').touch()
            helper = updates / ('helper-' + journal()['helper'] + '.dll')
            command = '"{}" "{}",NativeLoaderRepair'.format(rundll32, helper)
            subprocess.run(command, check=True, timeout=PATIENCE, creationflags=subprocess.CREATE_NO_WINDOW)
            (state / 'disable').unlink()
            assert phase() == 'retired:rolled_back', (phase(), log_text())
            assert (updates / 'last-result.txt').read_text(encoding='utf-8').startswith('The previous loader')
            check_files(args.old)
            for name in FILES:  # the receipt's symbols are back
                assert (root / 'bin/win64' / (name + '.pdb')).read_bytes() == name.encode()
            assert (state / 'bootstrap-install.json').read_bytes() == saved_receipt
            assert foreign.read_bytes() == b'original sound mod'
        assert (state / 'config.json').read_bytes() == before_config
    finally:
        for name in ('hold', 'hold-trial', 'hold-swap', 'interrupt-swap', 'busy-swap', 'fail-image'):
            (source / name).unlink(missing_ok=True)
        if lock != INVALID:
            K.CloseHandle(lock)
        if p:
            p.wait(timeout=PATIENCE)


def main():
    p = argparse.ArgumentParser()
    for name in ('host', 'old', 'new', 'repo', 'nlctl', 'scratch'):
        p.add_argument('--' + name, type=Path, required=True)
    p.add_argument('--launcher', type=Path)
    p.add_argument('--runtime', type=Path, required=True, help='the fixture runtime folder for the RTX package (ADR 0323)')
    p.add_argument('--cases', help='comma-separated subset, for focused runs')
    args = p.parse_args()
    keep_normal_priority()
    global RUNNING, OFFERED
    RUNNING, OFFERED = product_version(args.old / 'winmm.dll'), product_version(args.new / 'winmm.dll')
    assert RUNNING != OFFERED, (RUNNING, OFFERED)
    assert args.scratch.resolve().is_relative_to((args.repo/'out').resolve())
    args.scratch.mkdir(parents=True, exist_ok=True)
    # Retain a failed library for inspection.
    base = Path(tempfile.mkdtemp(dir=args.scratch, prefix='run-'))
    cases = ('review-only', 'missing', 'decline', 'truncated', 'wrong-name', 'wrong-version', 'wrong-pe', 'race', 'retry',
             'rollback', 'offline', 'kill', 'renew', 'revoked', 'edited', 'withdraw', 'mid-swap', 'interrupted',
             'busy', 'image', 'repair', 'manual', 'junction', 'pkg', 'pkg-both', 'pkg-tampered-record',
             'pkg-tampered-file', 'pkg-older', 'pkg-current', 'pkg-untrusted', 'pkg-expired', 'pkg-github-newer',
             'pkg-github-disabled', 'pkg-github-revoked', 'pkg-withdrawn', 'pkg-renewed', 'pkg-rolled-back',
             'pkg-changed-file', 'pkg-withheld', 'pkg-auto', 'pkg-auto-withdraw', 'long-path')
    # Folder names of one short length: which scenarios meet Windows' path limits must not depend on their names. The
    # scenario 'long-path' does it on purpose: its saved helper and its staged files lie beyond 260 characters.
    helper = base / '00/steamapps/common/Synthetic Game/native-loader/updates' / ('helper-' + 64 * '0' + '.dll')
    long_name = 'x' * max(0, 270 - len(str(helper)))
    left = {}  # finished scenarios whose folder could not be deleted yet, and why

    def delete(folder):
        try:
            shutil.rmtree(folder)  # of a junction (the scenario of that name) the link alone
            left.pop(folder, None)
        except OSError as e:
            left[folder] = e

    for number, case in enumerate(args.cases.split(',') if args.cases else cases):
        folder = base / (f'{number:02}' + (long_name if case == 'long-path' else ''))
        try:
            scenario(args, folder, case)
        except Exception:
            print(f'{case} failed; its folder stays: {folder}\nprocesses:\n{processes(folder)}', flush=True)
            for log in folder.glob('**/native-loader/updates/update.log'):
                print('update.log:', log.read_text(encoding='utf-8'), flush=True)
            raise
        print(case, 'passed', flush=True)
        delete(folder)
    # A scenario's last observer or helper may still be ending, and holds the scenario's files until then. That is no part
    # of the scenario, and the others need not wait for it; but it has to end.
    end = time.monotonic() + PATIENCE
    while left and time.monotonic() < end:
        time.sleep(.1)
        for folder in list(left):
            delete(folder)
    assert not left, ('Still in use %d s after the last scenario: %s\nprocesses:\n%s' %
                      (PATIENCE, {folder.name: str(e) for folder, e in left.items()}, processes(base)))
    base.rmdir()


if __name__ == '__main__':
    main()
