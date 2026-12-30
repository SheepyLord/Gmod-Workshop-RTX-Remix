"""Makes the head table of the 3D audio (packages/audio, nlaudio's data_static/nlaudio/heads.dat) from the SADIE II recordings.

  python tools/audio/build_heads.py --from <folder with D1.zip, D2.zip, H*.zip> --out heads.dat "KU 100=D1" "KEMAR=D2" ... [--report heads.json]
"""
import argparse
import hashlib
import io
import json
import re
import struct
import sys
import wave
import zipfile
from pathlib import Path

import numpy as np
from scipy.spatial import ConvexHull

RATE, TAPS, CUTS, FFT = 44100, 96, 12, 4096
# SADIE II v2-2, University of York, Apache-2.0: https://zenodo.org/records/12092466 (MD5 there, SHA-256 of the same files).
KNOWN = {
    'D1.zip': 'e5b58f6479d90cbc692a75ac2ccb8ad4385d22544121300733d2ef70bf2339e2',
    'D2.zip': '4e46e1f7543c79a25c3d467592dd557d636a489fdbbe03ab126a55fede3d5785',
    'H3.zip': '6ca4841563734a31955fa8841104cf5148302a7a1c823a809ae1ac635d22b6ea',
    'H8.zip': '9b531ec12758e05eae57fecd838e6d38b605581fcc31acf96c9acc4d713372ce',
    'H12.zip': '10b0f00536c9a2a1bc3478329be8cf89f007d818dcaf00cc12f8ca53c05ef7f5',
    'H15.zip': 'a415b4203cb9284a5e47a827ca2a7b944e734fb292ac75fbeb0fd974dba86008',
}
FACES = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
         (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]


def grid() -> np.ndarray:
    """The directions, in the order of audio/native/heads.cpp: x ahead, y left, z up."""
    g = (1 + 5 ** .5) / 2
    v = np.array([(-1, g, 0), (1, g, 0), (-1, -g, 0), (1, -g, 0), (0, -1, g), (0, 1, g), (0, -1, -g), (0, 1, -g), (g, 0, -1), (g, 0, 1),
                  (-g, 0, -1), (-g, 0, 1)], float)
    v /= np.linalg.norm(v, axis=1, keepdims=True)
    known, out = {}, []
    for f in FACES:
        for i in range(CUTS + 1):
            for j in range(CUTS + 1 - i):
                share = (i, j, CUTS - i - j)
                key = tuple(sorted((c, s) for c, s in zip(f, share) if s))
                if key not in known:
                    known[key] = len(out)
                    p = sum(v[c] * s for c, s in zip(f, share))
                    out.append(p / np.linalg.norm(p))
    return np.array(out)


def recordings(path: Path):
    """Directions and the two ears' impulse responses at 44.1 kHz."""
    if hashlib.sha256(path.read_bytes()).hexdigest() != KNOWN.get(path.name):
        raise SystemExit(f'{path.name}: not the file this tool knows (SHA-256)')
    directions, ears = [], []
    with zipfile.ZipFile(path) as z:
        for name in sorted(z.namelist()):
            m = re.search(r'^(?!__MACOSX).*HRIR_WAV/44K_16bit/azi_([-\d]+),(\d)_ele_([-\d]+),(\d)\.wav$', name)
            if not m:
                continue
            number = lambda whole, part: float(f'{whole}.{part}')
            a, e = np.radians(number(m[1], m[2])), np.radians(number(m[3], m[4]))
            with wave.open(io.BytesIO(z.read(name))) as w:
                assert w.getframerate() == RATE and w.getnchannels() == 2 and w.getsampwidth() == 2
                x = np.frombuffer(w.readframes(w.getnframes()), '<i2').reshape(-1, 2).T / 32768
            directions.append((np.cos(e) * np.cos(a), np.cos(e) * np.sin(a), np.sin(e)))
            ears.append(x)
    directions = np.array(directions)
    _, first = np.unique(np.round(directions, 5), axis=0, return_index=True)
    return directions[first], np.array(ears)[first]


def least_phase(magnitude: np.ndarray) -> np.ndarray:
    """The impulse response of least phase for magnitudes on the bins 0..FFT/2 (last axis)."""
    log = np.log(np.maximum(magnitude, 1e-6))
    cepstrum = np.fft.irfft(log, FFT)
    fold = np.zeros(FFT)
    fold[0] = fold[FFT // 2] = 1
    fold[1:FFT // 2] = 2
    return np.fft.irfft(np.exp(np.fft.rfft(cepstrum * fold)), FFT)


def smooth(power: np.ndarray, part: float) -> np.ndarray:
    """A mean over a part of an octave at each frequency."""
    n = power.shape[-1]
    total = np.concatenate([np.zeros(power.shape[:-1] + (1,)), np.cumsum(power, -1)], -1)
    k = np.arange(n)
    lo, hi = np.floor(k * 2 ** (-part / 2)).astype(int), np.minimum(np.ceil(k * 2 ** (part / 2)).astype(int) + 1, n)
    return (total[..., hi] - total[..., lo]) / (hi - lo)


def head(path: Path, to: np.ndarray):
    directions, ears = recordings(path)
    spectrum = np.fft.rfft(ears, FFT)
    magnitude = np.sqrt(smooth(np.abs(spectrum) ** 2, 1 / 12))
    # Below 250 Hz a head does nothing, but the recordings' loudspeaker and window do.
    low = int(250 * FFT / RATE)
    magnitude[..., :low] = magnitude[..., low:low + 1]
    # When a sound arrives: where the recording and its own response of least phase agree best, to a part of a sample.
    up = 8
    delay = np.zeros(ears.shape[:2])
    for i in range(0, len(ears), 256):
        flat = np.fft.rfft(least_phase(np.abs(spectrum[i:i + 256])), FFT)
        both = spectrum[i:i + 256] * np.conj(flat)
        both[..., int(6000 * FFT / RATE):] = 0  # (the time between the ears is heard in the lower tones)
        delay[i:i + 256] = np.argmax(np.fft.irfft(both, FFT * up)[..., :FFT * up // 2], -1) / up
    between = delay[:, 0] - delay[:, 1]
    # The mean over all directions made flat: what is left is what a direction changes.
    hull = ConvexHull(directions)
    area = np.zeros(len(directions))
    for a, b, c in hull.simplices:
        size = np.linalg.norm(np.cross(directions[b] - directions[a], directions[c] - directions[a])) / 6
        area[[a, b, c]] += size
    mean = np.sqrt(smooth(np.einsum('i,iek->k', area, magnitude ** 2) / (2 * area.sum()), 1 / 3))
    top = int(17000 * FFT / RATE)
    mean[top:] = mean[top]
    magnitude /= np.maximum(mean, mean.max() * 1e-3)
    # Onto the even grid, between the three recorded directions around each of its own.
    corners = directions[hull.simplices]
    inverse = np.linalg.pinv(np.transpose(corners, (0, 2, 1)))
    out_delay, out_taps = np.zeros((len(to), 2)), np.zeros((len(to), 2, TAPS))
    fade = np.ones(TAPS)
    fade[-24:] = .5 + .5 * np.cos(np.linspace(0, np.pi, 25)[1:])
    log = np.log(np.maximum(magnitude, 1e-6))
    for g, d in enumerate(to):
        weight = inverse @ d
        best = np.argmax(weight.min(1))
        w = np.maximum(weight[best], 0)
        w /= w.sum()
        near = hull.simplices[best]
        out_taps[g] = least_phase(np.exp(np.einsum('i,iek->ek', w, log[near])))[..., :TAPS] * fade
        half = float(w @ between[near]) / 2
        out_delay[g] = half, -half
    return out_delay, out_taps, len(directions), between


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--from', dest='source', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--report', type=Path)
    parser.add_argument('heads', nargs='+', metavar='NAME=SUBJECT')
    args = parser.parse_args(argv)
    to = grid()
    data = bytearray(b'NLHEADS1' + struct.pack('<5I', CUTS, len(to), TAPS, len(args.heads), RATE) + to.astype('<f4').tobytes())
    report = []
    for item in args.heads:
        name, subject = item.split('=')
        delay, taps, count, between = head(args.source / f'{subject}.zip', to)
        scale = np.abs(taps).max() / 32767
        data += name.encode('ascii').ljust(32, b'\0')[:32] + struct.pack('<f', scale)
        data += delay.astype('<f4').tobytes() + np.round(taps / scale).astype('<i2').tobytes()
        power = (taps ** 2).sum(-1)
        report.append({'name': name, 'subject': subject, 'directions': count, 'most_between_ears_us': round(float(np.abs(delay[:, 0] - delay[:, 1]).max()) / RATE * 1e6),
                       'mean_power': round(float(power.mean()), 3), 'side_level_db': round(float(10 * np.log10(power[np.argmax(to[:, 1])][0] / power[np.argmax(to[:, 1])][1])), 1)})
        print(report[-1])
    args.out.write_bytes(data)
    print(f'{args.out.name}: {len(data):,} bytes, SHA-256 {hashlib.sha256(data).hexdigest()}')
    if args.report:
        args.report.write_text(json.dumps(report, indent=1) + '\n', encoding='utf-8')
    return 0


if __name__ == '__main__':
    sys.exit(main())
