"""Exercise ordinary package data reached through relocated installation folders."""
import argparse
import json
from pathlib import Path
import shutil
import sys
import tempfile
import _winapi

sys.path.insert(0, str(Path(__file__).resolve().parent))
from e2e_plan import pack, run, write_package


def matrix(tool, base, archive):
    results = {}
    for place in ('item', 'app-content', 'content', 'workshop', 'library', 'local'):
        kinds = ('ordinary', 'junction', 'symlink', 'file-symlink') if place == 'item' else ('ordinary', 'junction', 'symlink')
        for kind in kinds:
            with tempfile.TemporaryDirectory(prefix='link-', dir=base) as scratch:
                root = Path(scratch)
                library = root / 'library'
                game = library / 'steamapps/common/game'
                content = library / 'steamapps/workshop/content/4000'
                folder = {'item': content / '123', 'app-content': content, 'content': content.parent,
                          'workshop': content.parent.parent, 'library': library, 'local': game / 'packages'}[place]
                folder.parent.mkdir(parents=True, exist_ok=True)
                target = root / 'relocated'
                target.mkdir()
                if kind == 'junction':
                    _winapi.CreateJunction(str(target), str(folder))
                elif kind == 'symlink':
                    try:
                        folder.symlink_to(target, target_is_directory=True)
                    except OSError as error:
                        if error.winerror != 1314:
                            raise
                        results[place, kind] = 'creation denied (1314)'
                        continue
                else:
                    folder.mkdir()
                try:
                    (game / 'native-loader').mkdir(parents=True, exist_ok=True)
                    file = (game / 'packages' if place == 'local' else content / '123') / 'fixture.gma'
                    file.parent.mkdir(parents=True, exist_ok=True)
                    if kind == 'file-symlink':
                        try:
                            file.symlink_to(archive)
                        except OSError as error:
                            if error.winerror != 1314:
                                raise
                            results[place, kind] = 'creation denied (1314)'
                            continue
                    else:
                        shutil.copyfile(archive, file)
                    allow = {'local': ['packages/fixture.gma']} if place == 'local' else {'workshop': ['123']}
                    (game / 'native-loader/config.json').write_text(json.dumps({'schema': 1, 'workshop': {'account': 'off'}, 'allow': allow}), encoding='utf-8')
                    def accepted():
                        plan = json.loads(run([str(tool), 'plan', str(game), '--steam-dir', str(root / 'nosteam'),
                                               '--json'], expect=0).stdout)
                        return any(d['active'] and d['package']['id'] == 'fixture' for d in plan['decisions'])
                    results[place, kind] = 'accepted' if accepted() else 'refused'
                    if place != 'local':
                        duplicate = file.with_name('other.gma')
                        shutil.copyfile(archive, duplicate)
                        assert not accepted(), 'an ambiguous Workshop item must still be refused'
                        duplicate.unlink()
                    file.unlink()
                    assert not accepted(), 'missing package must remain unavailable'
                finally:
                    if kind in ('symlink', 'junction'):
                        folder.rmdir()
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--nlctl', required=True, type=Path)
    parser.add_argument('--gmapack', required=True, type=Path)
    parser.add_argument('--scratch', required=True, type=Path)
    args = parser.parse_args()
    base = args.scratch.resolve()
    base.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=base) as scratch:
        root = Path(scratch)
        part = write_package(root / 'source', {'id': 'fixture', 'version': '1.0.0', 'kinds': ['root-files'],
                             'root_files': [{'path': 'rtx-remix/mods/fixture'}]},
                             {'native/root/rtx-remix/mods/fixture/mod.usda': b'#usda 1.0\n'})
        archive = pack(args.gmapack.resolve(), part, root / 'fixture.gma')
        for (place, kind), result in matrix(args.nlctl.resolve(), root, archive).items():
            print(place, kind, result)
            assert result in ('accepted', 'creation denied (1314)')


if __name__ == '__main__':
    main()
