"""Builds the package's part "sounds": the add-on nlsounds with its recordings, which lie in archives of their own.

The archives are not in git (whether they may lie in the public repository is the user's decision): they are taken from
out/inputs-alive/sounds of this checkout, else of the main checkout of a work tree, or from packages/sounds once they are
imported there, and only if they are the ones tools/sound/clips.json describes. Everything else is package_content.py's work.

Usage: python tools/package_sounds.py --out <folder> [--gma <file>] [--archives <folder>] [--force] [--json]
See package_sounds.py.md.
"""
import argparse
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import package_content  # noqa: E402

REPO = Path(__file__).resolve().parents[1]
CLIPS = REPO / 'tools' / 'sound' / 'clips.json'
INPUTS = REPO / 'out' / 'inputs' / 'sounds'
INSIDE = 'nlsounds/data_static/nlsounds'


def main_checkout(repo: Path = REPO) -> Path | None:
    """The checkout a work tree belongs to, or None."""
    done = subprocess.run(['git', 'rev-parse', '--path-format=absolute', '--git-common-dir'], cwd=repo, capture_output=True, text=True, encoding='utf-8')
    folder = Path(done.stdout.strip()) if done.returncode == 0 and done.stdout.strip() else None
    return folder.parent if folder and folder.name == '.git' else None


def sha256(path: Path) -> str:
    with open(path, 'rb') as handle:
        return hashlib.file_digest(handle, 'sha256').hexdigest()


def find_archives(given: Path | None = None, repo: Path = REPO, clips: Path = CLIPS) -> dict[str, Path]:
    """Each archive of clips.json, from the first place that has them all as described."""
    wanted = {name: entry['sha256'] for name, entry in json.loads(clips.read_text(encoding='utf-8')).items()}
    if given:
        places = [given]
    else:
        main = main_checkout(repo)
        places = [repo / 'out/inputs/sounds' / INSIDE, repo / 'out/inputs-alive/sounds', *([main / 'out/inputs-alive/sounds'] if main and main != repo else [])]
    why = []
    for place in places:
        files = {name: place / f'{name}.gma' for name in wanted}
        missing = [name for name, path in files.items() if not path.is_file()]
        wrong = [name for name, path in files.items() if name not in missing and sha256(path) != wanted[name]]
        if not missing and not wrong:
            return files
        why.append(f'{place}: ' + ', '.join([f'no {n}.gma' for n in missing] + [f'{n}.gma is another one than clips.json describes' for n in wrong]))
    raise package_content.PackageError('the sound archives are not here. Copy them to out/inputs-alive/sounds, or build them with tools/sound/build_sounds.py.\n  ' + '\n  '.join(why))


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--out')
    parser.add_argument('--gma')
    parser.add_argument('--archives', type=Path)
    parser.add_argument('--addon', type=Path, default=INPUTS / 'nlsounds', help='the unpacked add-on (default out/inputs/sounds/nlsounds)')
    parser.add_argument('--force', action='store_true')
    parser.add_argument('--json', action='store_true')
    args = parser.parse_args(argv)
    try:
        archives = find_archives(args.archives)
    except (package_content.PackageError, OSError, ValueError) as error:
        print(f'package_sounds: {error}', file=sys.stderr)
        return 1
    command = ['--id', 'sounds', '--name', 'Sounds of the RTX package', '--requires-remix', '--addon', str(args.addon),
               '--add-to-addon', 'nlsounds/LICENSE', str(REPO / 'LICENSE'),
               '--add-to-addon', 'nlsounds/SOUNDS-LICENSE.txt', str(REPO / 'packages/sounds/licenses/SOUNDS-LICENSE.txt')]
    if not (args.addon / 'data_static').exists():
        for name, path in archives.items():
            command += ['--add-to-addon', f'{INSIDE}/{name}.gma', str(path)]
    for flag in ('out', 'gma'):
        if getattr(args, flag):
            command += [f'--{flag}', getattr(args, flag)]
    command += [f'--{flag}' for flag in ('force', 'json') if getattr(args, flag)]
    return package_content.main(command)


if __name__ == '__main__':
    sys.exit(main())
