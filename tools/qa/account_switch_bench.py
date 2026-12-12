"""Measures what a Steam account switch costs the deployer (ADR 0392).

A replica game folder holds content packs for two "accounts" (A and B, each its own packs). Each
nlctl build given deploys A, then switches between B and A a few times, then gives A's files a new
time with the same bytes and starts twice. Per step it records the wall time, the bytes the nlctl
process read and wrote (Windows' I/O counters) and, from builds that report them, the bytes it read
back to verify and the bytes it unpacked.

Usage:
  python -I tools/qa/account_switch_bench.py --work <folder> --nlctl old=<nlctl.exe> --nlctl new=<nlctl.exe>
      [--packs 4] [--pack-mb 512] [--files 256] [--switches 3] [--keep]

Writes <work>/results.json and prints a table. The packs are made once in <work>/packs and reused.
"""
import argparse
import ctypes
import json
import os
import random
import shutil
import struct
import subprocess
import sys
import time
import zlib
import hashlib
from ctypes import wintypes


class IoCounters(ctypes.Structure):
    _fields_ = [(name, ctypes.c_ulonglong) for name in (
        'ReadOperationCount', 'WriteOperationCount', 'OtherOperationCount',
        'ReadTransferCount', 'WriteTransferCount', 'OtherTransferCount')]


_kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
_kernel32.GetProcessIoCounters.argtypes = [wintypes.HANDLE, ctypes.POINTER(IoCounters)]
_kernel32.GetProcessIoCounters.restype = wintypes.BOOL


def file_bytes(pack, number, size):
    """The bytes of one file: incompressible, the same every time they are asked for."""
    return random.Random(f'{pack}/{number}').randbytes(size)


def pack_files(pack, files, size):
    return [(f'native/root/rtx-remix/mods/{pack}/tex_{n:04d}.dds', n) for n in range(files)], size


def write_pack(path, pack, files, size):
    """A layout-1 content package: GMAD version 3, an index with CRC32s, the data, the archive's CRC32."""
    names, size = pack_files(pack, files, size)
    listed, crcs = {}, {}
    for name, n in names:
        data = file_bytes(pack, n, size)
        listed[name] = {'size': size, 'sha256': hashlib.sha256(data).hexdigest()}
        crcs[name] = zlib.crc32(data) & 0xFFFFFFFF
    manifest = json.dumps({'schema': 1, 'id': pack.replace('_', '-'), 'version': '1.0.0', 'kinds': ['root-files'],
                           'root_files': [{'path': f'rtx-remix/mods/{pack}'}], 'files': listed}).encode('utf-8')
    entries = [('native/manifest.json', len(manifest), zlib.crc32(manifest) & 0xFFFFFFFF)]
    entries += [(name, size, crcs[name]) for name, _ in names]
    tmp = path + '.part'
    crc = 0
    with open(tmp, 'wb') as out:
        def put(b):
            nonlocal crc
            crc = zlib.crc32(b, crc)
            out.write(b)
        put(b'GMAD' + bytes([3]) + struct.pack('<QQ', 0, 0) + b'\0')
        for text in (pack, '{"description": "bench", "type": "effects", "tags": []}', 'bench'):
            put(text.encode('utf-8') + b'\0')
        put(struct.pack('<i', 1))
        for number, (name, length, file_crc) in enumerate(entries, 1):
            put(struct.pack('<I', number) + name.encode('utf-8') + b'\0' + struct.pack('<qI', length, file_crc))
        put(struct.pack('<I', 0))
        put(manifest)
        for _, n in names:
            put(file_bytes(pack, n, size))
        out.write(struct.pack('<I', crc & 0xFFFFFFFF))
    os.replace(tmp, path)


def run_nlctl(nlctl, root):
    started = time.perf_counter()
    proc = subprocess.Popen([nlctl, 'apply', root, '--json'], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    out, err = proc.communicate()
    seconds = time.perf_counter() - started
    io = IoCounters()
    if not _kernel32.GetProcessIoCounters(wintypes.HANDLE(int(proc._handle)), ctypes.byref(io)):
        raise OSError(ctypes.get_last_error(), 'GetProcessIoCounters')
    try:
        report = json.loads(out.decode('utf-8'))
    except ValueError:
        raise SystemExit(f'nlctl gave no JSON (exit {proc.returncode}): {err.decode("utf-8", "replace")[:500]}')
    return {'outcome': report.get('outcome'), 'seconds': round(seconds, 2),
            'read_mb': round(io.ReadTransferCount / 2**20, 1), 'written_mb': round(io.WriteTransferCount / 2**20, 1),
            'verified_mb': None if 'verified_bytes' not in report else round(report['verified_bytes'] / 2**20, 1),
            'unpacked_mb': None if 'unpacked_bytes' not in report else round(report['unpacked_bytes'] / 2**20, 1),
            'operations': report.get('operations'), 'error': report.get('error') or ''}


def allow(root, packs):
    config = {'schema': 1, 'allow': {'local': [f'garrysmod/addons/{p}.gma' for p in packs]}}
    with open(os.path.join(root, 'native-loader', 'config.json'), 'w', encoding='utf-8') as fh:
        json.dump(config, fh)


def touch_all(root, pack, seconds=10):
    folder = os.path.join(root, 'rtx-remix', 'mods', pack)
    for name in os.listdir(folder):
        path = os.path.join(folder, name)
        st = os.stat(path)
        os.utime(path, ns=(st.st_atime_ns, st.st_mtime_ns + seconds * 10**9))


def bench(label, nlctl, work, accounts, switches, keep):
    root = os.path.join(work, label, 'game')
    shutil.rmtree(os.path.join(work, label), ignore_errors=True)
    for folder in ('bin/win64', 'garrysmod/cfg', 'garrysmod/addons', 'native-loader'):
        os.makedirs(os.path.join(root, folder), exist_ok=True)
    open(os.path.join(root, 'bin', 'win64', 'gmod.exe'), 'wb').close()
    for packs in accounts.values():
        for p in packs:  # the game's copies of the archives: hard links, no second copy of the data
            os.link(os.path.join(work, 'packs', p + '.gma'), os.path.join(root, 'garrysmod', 'addons', p + '.gma'))
    steps = []

    def step(name, packs):
        allow(root, packs)
        result = run_nlctl(nlctl, root)
        result['step'] = name
        steps.append(result)
        print(f'  {label:5} {name:28} {result["outcome"]:9} {result["seconds"]:8.2f} s  read {result["read_mb"]:9.1f} MB'
              f'  written {result["written_mb"]:9.1f} MB  verified {result["verified_mb"]}  unpacked {result["unpacked_mb"]}'
              + (f'  ERROR {result["error"][:120]}' if result['error'] else ''), flush=True)

    step('install A', accounts['A'])
    for n in range(switches):
        step(f'switch to B ({n + 1})', accounts['B'])
        step(f'switch to A ({n + 1})', accounts['A'])
    for p in accounts['A']:
        touch_all(root, p)
    step('A, new times, start 1', accounts['A'])
    step('A, new times, start 2', accounts['A'])
    if not keep:
        shutil.rmtree(os.path.join(work, label), ignore_errors=True)
    return steps


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--work', required=True, help='folder on the volume to measure; packs and game copies go there')
    parser.add_argument('--nlctl', action='append', required=True, help='label=path of an nlctl.exe (repeatable)')
    parser.add_argument('--packs', type=int, default=4, help='content packs per account')
    parser.add_argument('--pack-mb', type=int, default=512, help='size of each pack')
    parser.add_argument('--files', type=int, default=256, help='files per pack')
    parser.add_argument('--switches', type=int, default=3)
    parser.add_argument('--keep', action='store_true', help='keep the game copies')
    args = parser.parse_args(argv)
    builds = []
    for item in args.nlctl:
        label, _, path = item.partition('=')
        if not path or not os.path.isfile(path):
            parser.error(f'--nlctl {item}: give label=path of an existing nlctl.exe')
        builds.append((label, os.path.abspath(path)))
    work = os.path.abspath(args.work)
    size = args.pack_mb * 2**20 // args.files
    accounts = {k: [f'bench_{k.lower()}{n}' for n in range(1, args.packs + 1)] for k in ('A', 'B')}
    os.makedirs(os.path.join(work, 'packs'), exist_ok=True)
    for packs in accounts.values():
        for p in packs:
            path = os.path.join(work, 'packs', p + '.gma')
            stamp = path + f'.{args.files}x{size}'
            if not (os.path.isfile(path) and os.path.isfile(stamp)):
                print(f'making {p} ({args.files} files of {size} bytes)', flush=True)
                write_pack(path, p, args.files, size)
                open(stamp, 'w').close()
    results = {'packs_per_account': args.packs, 'pack_mb': args.pack_mb, 'files_per_pack': args.files, 'builds': {}}
    for label, path in builds:
        print(f'{label}: {path}', flush=True)
        results['builds'][label] = bench(label, path, work, accounts, args.switches, args.keep)
    with open(os.path.join(work, 'results.json'), 'w', encoding='utf-8') as fh:
        json.dump(results, fh, indent=1)
    print(f'results: {os.path.join(work, "results.json")}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
