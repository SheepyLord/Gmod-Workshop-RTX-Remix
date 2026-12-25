"""Builds the RTX package's sounds: 16-bit masters and two lists beside this file (bank.json, voices.json) become the archives the
game mounts and the Lua tables of the add-on nlsounds.

  python tools/sound/build_sounds.py --masters <folder> [--out out/inputs-alive/sounds] [--cache out/sound-cache] [--loose <folder>] [--jobs N]
  python tools/sound/build_sounds.py --check [--out out/inputs-alive/sounds]       the archives against clips.json, beside this file

See build_sounds.py.md for the masters' folder and the lists.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import math
import re
import shutil
import struct
import subprocess
import sys
import wave
from array import array
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools' / 'gmapack'))
import gmapack  # noqa: E402

HERE = Path(__file__).resolve().parent
ENCODER, BANK, VOICES, CLIPS = (HERE / n for n in ('adpcm.lua', 'bank.json', 'voices.json', 'clips.json'))
LUA = REPO / 'packages' / 'sounds' / 'nlsounds' / 'lua' / 'nlsounds'
ROOT = 'nlsounds/'                      # below sound/ in the archives
# Several archives, because Git LFS and Steam keep whole files: a change of one group leaves the others alone.
ARCHIVES = ('cries', 'women', 'men', 'bodies', 'things')
EARLIER = re.compile(r'_[ab]\d+$')        # masters from the earlier library: the women's hurt sounds, which do not change any more
PLACE = 'addons/nlsounds/data_static/nlsounds/'
RATE, STEPS = 44100, 30                 # mouth: thirty steps a second
MOUTH = ''.join(chr(c) for c in range(35, 127) if c != 92)[:64]   # pick.lua's V.MOUTH: '#' silence, 'c' the loudest
PART = 60000                            # characters of a voices_<n>.lua, about 35 KB compressed
STAMP = 1798000000                      # the archives' time: the same clips always give the same bytes


class SoundError(Exception):
    pass


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def samples(path: Path) -> array:
    with wave.open(str(path), 'rb') as w:
        if (w.getnchannels(), w.getsampwidth(), w.getframerate()) != (1, 2, RATE):
            raise SoundError(f'{path}: a master is 16-bit mono at {RATE}')
        out = array('h')
        out.frombytes(w.readframes(w.getnframes()))
    if sys.byteorder == 'big':
        out.byteswap()
    if len(out) < 400:
        raise SoundError(f'{path}: shorter than a hundredth of a second')
    return out


def mouth(x: array) -> str:
    """How loud each thirtieth of a second is against the loudest, one character each."""
    n = RATE // STEPS
    rms = [math.sqrt(sum(v * v for v in x[i:i + n]) / n) for i in range(0, len(x) - n // 10, n)]     # a last crumb of a step is none
    top = max(max(rms), 1e-9)
    return ''.join(MOUTH[int(v / top * 63 + .5)] for v in rms)


def natural(path: Path):
    return [int(t) if t.isdigit() else t for t in re.split(r'(\d+)', path.name)]


class Build:
    """What goes into the archives: (archive, path below sound/, master, loop)."""

    def __init__(self, masters: Path, bank: dict, voices: dict):
        self.masters, self.bank, self.voices = masters, bank, voices
        self.files: list[tuple[str, str, Path, bool]] = []
        self.lengths: dict[str, int] = {}       # path below sound/ -> samples
        self.voice_clips: dict[str, dict[str, list[tuple[str, Path]]]] = {}
        alias = masters / 'alias.json'           # {voice: {moment: [names of its own clips that serve here too]}}
        self.alias = json.loads(alias.read_text(encoding='utf-8')) if alias.is_file() else {}
        self.collect()

    def add(self, archive: str, path: str, master: Path, loop: bool = False) -> str:
        self.files.append((archive, ROOT + path, master, loop))
        return ROOT + path

    def collect(self) -> None:
        kinds = self.voices['kinds']
        ids = [v['id'] for v in self.voices['list']]
        men = {i for v in self.voices['list'] if v['gender'] == 'male' for i in (v['id'], v.get('timbre'))}
        timbres = sorted({v['timbre'] for v in self.voices['list'] if v.get('timbre')} - set(ids))
        for who in [*ids, *timbres]:
            named: dict[str, tuple[str, Path]] = {}
            folder = self.masters / 'v' / who
            found = sorted(folder.glob('*.wav'), key=natural) if folder.is_dir() else []
            of = self.voice_clips[who] = {}
            for f in found:
                moment = f.stem.split('_')[0]
                if moment not in kinds:
                    raise SoundError(f'{f}: no such moment in voices.json')
                clips = of.setdefault(moment, [])
                archive = 'men' if who in men else 'cries' if EARLIER.search(f.stem) else 'women'
                clips.append((self.add(archive, f'v/{who}/{moment}_{len(clips) + 1:02d}.wav', f), f))
                named[f.stem] = clips[-1]
            for moment, names in self.alias.get(who, {}).items():
                if moment not in kinds or any(n not in named for n in names):
                    raise SoundError(f'alias.json, {who}: {moment} {names}')
                of.setdefault(moment, []).extend(named[n] for n in names)
            if not of:
                raise SoundError(f'{folder}: no clips for {who}')
        for f in sorted((self.masters / 'b').rglob('*.wav')):
            rel = f.relative_to(self.masters / 'b').as_posix()
            self.add('bodies', 'b/' + rel, f, rel.startswith(('cs/', 'bs/')))
        for name, g in self.bank['groups'].items():
            if 'stock' in g or 'files' in g or 'like' in g:
                continue
            folder = self.masters / 't' / name
            tiers: dict[int, int] = {}
            for f in sorted(folder.glob('*.wav'), key=natural) if folder.is_dir() else []:
                tier = int(f.stem.split('_')[0])
                tiers[tier] = tiers.get(tier, 0) + 1
                self.add('things', f"t/{name.replace('.', '/')}_{tier}_{tiers[tier]:02d}.wav", f, bool(g.get('loop')))
            if not tiers or sorted(tiers) != list(range(1, len(tiers) + 1)):
                raise SoundError(f'{folder}: clips named <tier>_<number>.wav, tiers from 1 on')
            g['_tiers'] = [tiers[t] for t in sorted(tiers)]
        seen: set[str] = set()
        for _, path, _, _ in self.files:
            if path in seen or not re.fullmatch(r'[a-z0-9_./]+', path):
                raise SoundError(f'{path}: twice, or a name the game would change')
            seen.add(path)

    def encode(self, cache: Path, jobs: int) -> dict[str, Path]:
        """Each master as ADPCM, from the cache where it was encoded before by this encoder."""
        cache.mkdir(parents=True, exist_ok=True)
        tool = sha(ENCODER.read_bytes())[:16]
        out, todo = {}, []
        for _, path, master, loop in self.files:
            data = master.read_bytes()
            target = cache / f"{sha(data + bytes([loop]) + tool.encode())[:40]}.wav"
            out[path] = target
            if not target.is_file():
                todo.append(f"{master}|{target}|{'loop' if loop else ''}")
        todo = sorted(set(todo))
        lots = [todo[i::jobs] for i in range(jobs) if todo[i::jobs]]

        def run(lot: list[str]) -> None:
            done = subprocess.run(['luajit', str(ENCODER)], input='\n'.join(lot) + '\n', capture_output=True, text=True, encoding='utf-8')
            ok = [line.split('|') for line in done.stdout.splitlines() if line.startswith('OK|')]
            if done.returncode or len(ok) != len(lot):
                raise SoundError(f'the encoder failed: {done.stderr[-400:]}')
            for row in ok:
                if float(row[4]) < 12 or float(row[5]) > 1.5:
                    raise SoundError(f'{row[1]}: signal to noise {row[4]} dB, seam {row[5]}')
        with concurrent.futures.ThreadPoolExecutor(max(1, jobs)) as pool:
            list(pool.map(run, lots))
        for path, target in out.items():
            self.lengths[path] = length(target.read_bytes(), str(target))
        print(f'{len(out)} clips, {len(todo)} newly encoded', flush=True)
        return out

    # ------------------------------------------------------------ the Lua tables
    def voices_lua(self) -> list[str]:
        out = [HEAD, 'return {', 'list = {']
        for v in self.voices['list']:
            keys = ('id', 'name', 'gender', 'style', 'temper', 'hz', 'timbre', 'kin', 'turn')
            out.append('{' + ', '.join(f'{k} = {lua(v[k])}' for k in keys if v.get(k) is not None) + '},')
        out += ['},', 'kinds = {']
        for name, k in self.voices['kinds'].items():
            out.append(f"{name} = {{kind = {lua(k['kind'])}, level = {k['level']}, gain = {k['gain']}}},")
        # The clips in files of their own: the game sends a Lua file to a client only up to 64 KB, compressed.
        parts, part, size = [], [], 0
        for who, of in self.voice_clips.items():
            block = [f'{who} = {{']
            for moment in self.voices['kinds']:
                if moment in of:
                    rows = []
                    for i, (p, m) in enumerate(of[moment], 1):
                        name = p.rsplit('/', 1)[1][:-4]
                        rows.append(f'{round(self.lengths[p] / RATE * 1000)}:{mouth(samples(m))}' + ('' if name == f'{moment}_{i:02d}' else '|' + name))
                    block.append(f'{moment} = {{' + ', '.join(f'"{r}"' for r in rows) + '},')
            text = '\n'.join([*block, '},'])
            if part and size + len(text) > PART:
                parts.append(part)
                part, size = [], 0
            part.append(text)
            size += len(text)
        parts.append(part)
        out += ['},', f'parts = {len(parts)},', 'clips = {},', '}', '']
        return ['\n'.join(out), *('\n'.join([HEAD, 'return {', *p, '}', '']) for p in parts)]

    def bank_lua(self) -> str:
        out = [HEAD, 'return {', 'archives = {']
        for name in ARCHIVES:
            probe = next(path for archive, path, _, _ in self.files if archive == name)
            out.append(f'{name} = {{probe = {lua(probe)}, paths = {{{lua(PLACE + name + ".gma")}}}}},')
        out.append('},')
        for name, g in self.bank['groups'].items():
            keep = {k: v for k, v in g.items() if k in ('level', 'quiet', 'gain', 'turn', 'pitch', 'loop', 'crowd')}
            if 'stock' in g:
                keep['f'], keep['ms'] = [list(t) for t in g['stock']], [' '.join(str(t[p]) for p in t) for t in g['stock']]
            elif 'files' in g:
                paths = [[ROOT + f + '.wav' for f in tier] for tier in g['files']]
                keep['a'], keep['f'], keep['ms'] = 'bodies', paths, [' '.join(str(self.ms(p)) for p in tier) for tier in paths]
            else:
                source = g.get('like', name)     # another group's takes
                base = f"t/{source.replace('.', '/')}"
                keep['a'], keep['n'] = 'things', base
                keep['ms'] = [' '.join(str(self.ms(f'{ROOT}{base}_{t}_{i:02d}.wav')) for i in range(1, n + 1)) for t, n in enumerate(self.bank['groups'][source]['_tiers'], 1)]
            order = ('a', 'n', 'f', 'ms', 'level', 'quiet', 'gain', 'turn', 'pitch', 'loop', 'crowd')
            out.append(f'[{lua(name)}] = {{' + ', '.join(f'{k} = {lua(keep[k])}' for k in order if k in keep) + '},')
        return '\n'.join([*out, '}', ''])

    def ms(self, path: str) -> int:
        if path not in self.lengths:
            raise SoundError(f'bank.json names {path}, which no master makes')
        return round(self.lengths[path] / RATE * 1000)


HEAD = '-- Made by tools/sound/build_sounds.py from bank.json and voices.json beside it: change those, not this. How it is read: pick.lua.'


def lua(v) -> str:
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, list):
        return '{' + ', '.join(lua(x) for x in v) + '}'
    return json.dumps(v, ensure_ascii=False)


def length(data: bytes, name: str) -> int:
    """The samples a wave of format 2 says it has."""
    at = 12
    if data[:4] == b'RIFF' and data[8:12] == b'WAVE':
        while at + 8 <= len(data):
            kind, size = data[at:at + 4], struct.unpack_from('<I', data, at + 4)[0]
            if kind == b'fact':
                return struct.unpack_from('<I', data, at + 8)[0]
            at += 8 + size + size % 2
    raise SoundError(f'{name}: no ADPCM wave')


def pack(archive: str, files: dict[str, Path], out: Path, work: Path) -> None:
    folder = work / archive
    shutil.rmtree(folder, ignore_errors=True)
    for path, source in files.items():
        target = folder / 'sound' / path
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
    out.mkdir(parents=True, exist_ok=True)
    made = work / f'{archive}.gma'
    made.unlink(missing_ok=True)
    done = subprocess.run([sys.executable, '-I', '-B', str(REPO / 'tools/gmapack/gmapack.py'), 'create', '-folder', str(folder), '-out', str(made),
                           '--title', f'nlsounds {archive}', '--desc', 'Sounds of the RTX package: part of it, not a sound library. See SOUNDS-LICENSE.txt.',
                           '--timestamp', str(STAMP), '--strict', '--quiet'], capture_output=True, text=True)
    if done.returncode:
        raise SoundError(f'{archive}: {done.stderr.strip()[-400:]}')
    made.replace(out / f'{archive}.gma')
    shutil.rmtree(folder, ignore_errors=True)


def listing(out: Path) -> dict:
    """What lies in the archives: {archive: {bytes, sha256, clips: {path: [milliseconds, bytes, first 16 of its sha256]}}}."""
    result = {}
    for archive in ARCHIVES:
        path = out / f'{archive}.gma'
        if not path.is_file():
            raise SoundError(f'{path} is not there')
        gma = gmapack.read_gma(str(path))
        clips = {}
        with open(path, 'rb') as f:
            for e in gma.files:
                f.seek(e['offset'])
                data = f.read(e['size'])
                clips[e['name']] = [round(length(data, e['name']) / RATE * 1000), len(data), sha(data)[:16]]
        gma.close()
        result[archive] = {'bytes': path.stat().st_size, 'sha256': sha(path.read_bytes()), 'clips': dict(sorted(clips.items()))}
    return result


def dump(record: dict) -> str:
    """One line a clip, so that a change reads as one."""
    lines = ['{']
    for i, (archive, a) in enumerate(record.items()):
        lines.append(f' {json.dumps(archive)}: {{"bytes": {a["bytes"]}, "sha256": "{a["sha256"]}", "clips": {{')
        rows = [f'  {json.dumps(p)}: {json.dumps(c)}' for p, c in a['clips'].items()]
        lines += [',\n'.join(rows), ' }}' + (',' if i < len(record) - 1 else '')]
    return '\n'.join([*lines, '}', ''])


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--masters', type=Path)
    parser.add_argument('--out', type=Path, default=REPO / 'out/inputs-alive/sounds')
    parser.add_argument('--cache', type=Path, default=REPO / 'out/sound-cache')
    parser.add_argument('--loose', type=Path, help='also as single files, for a film\'s sound track')
    parser.add_argument('--jobs', type=int, default=4)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args(argv)
    try:
        if args.check:
            now, kept = listing(args.out), json.loads(CLIPS.read_text(encoding='utf-8'))
            wrong = [a for a in ARCHIVES if now[a] != kept.get(a)]
            if wrong:
                raise SoundError(f'{", ".join(wrong)}: not the archives clips.json describes')
            print('the archives are the ones described')
            return 0
        if not args.masters:
            parser.error('--masters is needed')
        build = Build(args.masters, json.loads(BANK.read_text(encoding='utf-8')), json.loads(VOICES.read_text(encoding='utf-8')))
        made = build.encode(args.cache, args.jobs)
        work = args.cache / 'pack'
        for archive in ARCHIVES:
            pack(archive, {path: made[path] for a, path, _, _ in build.files if a == archive}, args.out, work)
        for old in LUA.glob('voices_*.lua'):
            old.unlink()
        for i, text in enumerate(build.voices_lua()):
            (LUA / (f'voices_{i}.lua' if i else 'voices.lua')).write_text(text, encoding='utf-8', newline='\n')
        (LUA / 'bank.lua').write_text(build.bank_lua(), encoding='utf-8', newline='\n')
        record = listing(args.out)
        CLIPS.parent.mkdir(parents=True, exist_ok=True)
        CLIPS.write_text(dump(record), encoding='utf-8', newline='\n')
        if args.loose:
            for _, path, _, _ in build.files:
                target = args.loose / 'sound' / path
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(made[path], target)
        for a, r in record.items():
            print(f"{a:7s} {len(r['clips']):5d} clips {sum(c[0] for c in r['clips'].values()) / 1000:7.1f} s {r['bytes']:12,d} bytes")
    except (SoundError, OSError, ValueError, KeyError) as error:
        print(f'build_sounds: {error}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
