"""Compare the RTX fixes' map interface's answers from two sources, written by rtx_map_probe.lua.

Usage: python rtx_map_compare.py <map>-niknaks.json <map>-reader.json [--limit N]
Prints each difference (path, both values) up to --limit per section and a count per section; text that reads as a
number is compared as a number, and numbers within 0.01 (or 0.1 % for sums) count as equal. Exit 0 when the answers are
the same, 1 when they differ, 2 on a usage or file error.
"""
import argparse
import json
import math
import sys


def as_number(value):
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        return float(value)
    if isinstance(value, str):
        try:
            return float(value)
        except ValueError:
            return None
    return None


def same(a, b):
    x, y = as_number(a), as_number(b)
    if x is not None and y is not None:
        return math.isclose(x, y, rel_tol=1e-3, abs_tol=0.01)
    return a == b


def walk(a, b, path, out):
    if isinstance(a, dict) and isinstance(b, dict):
        for key in sorted(set(a) | set(b), key=str):
            if key not in a or key not in b:
                out.append((f'{path}/{key}', a.get(key, '<missing>'), b.get(key, '<missing>')))
            else:
                walk(a[key], b[key], f'{path}/{key}', out)
    elif isinstance(a, list) and isinstance(b, list):
        if len(a) != len(b):
            out.append((f'{path}#len', len(a), len(b)))
        for i, (x, y) in enumerate(zip(a, b)):
            walk(x, y, f'{path}[{i}]', out)
    elif not same(a, b):
        out.append((path, a, b))


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('first')
    parser.add_argument('second')
    parser.add_argument('--limit', type=int, default=8)
    args = parser.parse_args(argv)
    try:
        with open(args.first, encoding='utf-8') as fh:
            first = json.load(fh)
        with open(args.second, encoding='utf-8') as fh:
            second = json.load(fh)
    except (OSError, ValueError) as error:
        print(f'rtx_map_compare: {error}', file=sys.stderr)
        return 2
    diffs = []
    for key in ('source', 'seconds'):
        first.pop(key, None)
        second.pop(key, None)
    walk(first, second, '', diffs)
    sections = {}
    for path, a, b in diffs:
        sections.setdefault(path.split('/')[1].split('[')[0].split('#')[0], []).append((path, a, b))
    print(f"{first.get('map')}: {len(diffs)} difference(s)")
    for section, items in sorted(sections.items()):
        print(f'  {section}: {len(items)}')
        for path, a, b in items[:args.limit]:
            print(f'    {path}\n      first:  {json.dumps(a)[:160]}\n      second: {json.dumps(b)[:160]}')
    return 1 if diffs else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
