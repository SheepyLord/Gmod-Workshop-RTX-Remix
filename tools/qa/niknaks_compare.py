"""Compare what NikNaks and the RTX fixes' own map reader answered about one map (niknaks_probe.lua's two files).

Prints each place where the answers differ (numbers within a tolerance count as equal) and the timings side by side.
"""
import argparse
import json
import sys
from pathlib import Path

IGNORED = {'impl', 'ms', 'version', 'source', 'util_GetModelMaterials', 'errors'}


def walk(a, b, path, out, tolerance):
    if isinstance(a, dict) and isinstance(b, dict):
        for key in sorted(set(a) | set(b)):
            if not path and key in IGNORED:
                continue
            walk(a.get(key), b.get(key), f'{path}/{key}', out, tolerance)
        return
    if isinstance(a, list) and isinstance(b, list) and len(a) == len(b):
        for i, (x, y) in enumerate(zip(a, b)):
            walk(x, y, f'{path}[{i}]', out, tolerance)
        return
    if isinstance(a, (int, float)) and isinstance(b, (int, float)) and not isinstance(a, bool) \
            and not isinstance(b, bool):
        if abs(a - b) <= tolerance * max(1.0, abs(a), abs(b)):
            return
    if a != b:
        out.append((path, a, b))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('niknaks', type=Path, help='<map>-niknaks.json')
    parser.add_argument('fallback', type=Path, help='<map>-fallback.json')
    parser.add_argument('--tolerance', type=float, default=1e-3, help='relative tolerance for numbers (1e-3)')
    parser.add_argument('--limit', type=int, default=200, help='differences to print (200)')
    args = parser.parse_args(argv)
    a = json.loads(args.niknaks.read_text(encoding='utf-8'))
    b = json.loads(args.fallback.read_text(encoding='utf-8'))
    diffs = []
    walk(a, b, '', diffs, args.tolerance)
    print(f'{a.get("map")}: {len(diffs)} difference(s)')
    for path, x, y in diffs[:args.limit]:
        print(f'  {path}\n    niknaks:  {json.dumps(x, ensure_ascii=True)[:300]}\n    fallback: {json.dumps(y, ensure_ascii=True)[:300]}')
    for name, errors in (('niknaks', a.get('errors')), ('fallback', b.get('errors'))):
        if errors:
            print(f'  errors ({name}): {json.dumps(errors, ensure_ascii=True)[:500]}')
    print('  milliseconds (niknaks / fallback):')
    for key in sorted(set(a.get('ms', {})) | set(b.get('ms', {}))):
        print(f'    {key}: {a.get("ms", {}).get(key)} / {b.get("ms", {}).get(key)}')
    return 0 if not diffs else 2


if __name__ == '__main__':
    sys.exit(main())
