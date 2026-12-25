"""README.md's list of what to delete by hand names everything the RTX package puts into the game folder.

A player who deleted the loader while RTX Remix was installed removes the rest with that list. In December it had
fallen behind by four names, one of them a folder of 1 GB. The package's side is read from tools/workshop.json, the
packagers' own constants and the parts' indexes, so nothing is built and no Git LFS content is needed."""
import json
from pathlib import Path
import re
import sys
import unittest

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools'))
import package_fixes  # noqa: E402
import package_sounds  # noqa: E402

START = '**Or remove it by hand**'
END = 'To play one session without RTX'
# Parts that come as a finished package: what each puts into the game folder.
READY = {'emissives': {'rtx-remix/mods/Emissives'}}
NO_ROOT_FILES = {'package_runtime', 'package_reshade'}  # their files stay under native-loader
# The owner keeps this experiment off the GitHub page until they decide about it (ADR 0303). The list ends its
# lua\bin line with "any other file that window lists", which is where a player sees these.
WITHHELD = {'garrysmod/lua/bin/gmsv_nldelirium_win64.dll', 'garrysmod/lua/bin/nldelirium-LICENSE.txt',
            'garrysmod/lua/bin/nldelirium-NOTICE.txt'}
# Shipped by earlier packages, so a game whose loader went away long ago can still have them (NikNaks: ADR 0389).
EARLIER = {'garrysmod/addons/niknaks'}


def options(args: list[str]) -> list[tuple[str, list[str]]]:
    """A packager's arguments as (option, its values)."""
    found = []
    for word in args:
        if word.startswith('--'):
            found.append((word, []))
        else:
            found[-1][1].append(word)
    return found


def folders(part: str, prefix: str) -> set[str]:
    """The names right under a folder of a part, from its index."""
    index = json.loads((REPO / 'packages' / part / 'files.json').read_text(encoding='utf-8'))
    return {path[len(prefix):].split('/')[0] for path in index['files'] if path.startswith(prefix)}


def last(path: str) -> str:
    return path.replace('\\', '/').rstrip('/').split('/')[-1]


def fixes_part(args: list[str]) -> set[str]:
    """What tools/package_fixes.py writes as root_files for the fixes part."""
    given = options(args)
    names = {name for name, _ in given}
    addons = {name for name in folders('fixes', 'garrysmod/garrysmod/addons/')
              if name.lower() not in package_fixes.RETIRED_ADDONS} | {package_fixes.COMPANION_NAME}
    modules = set(package_fixes.MODULES) | {last(values[0]) for name, values in given if name == '--lua-bin'}
    if '--with-debug-module' in names:
        addons.add(package_fixes.DEBUG_ADDON)
        modules |= set(package_fixes.DEBUG_MODULES)
    if '--client-bootstrap' in names:
        modules.add(package_fixes.CLIENT_BOOTSTRAP)
    return ({f'garrysmod/addons/{name}' for name in addons} | {f'garrysmod/lua/bin/{name}' for name in modules}
            | {f'rtx-remix/mods/{name}' for name in folders('fixes', 'garrysmod/rtx-remix/mods/')}
            | {package_fixes.STARTUP_TEXT}
            | {f'garrysmod/data/{name}' for name in folders('fixes', 'garrysmod/garrysmod/data/')})


def content_part(args: list[str]) -> set[str]:
    """What tools/package_content.py writes as root_files."""
    found = set()
    for name, values in options(args):
        if name == '--addon':
            found.add('garrysmod/addons/' + last(values[0]))
        elif name == '--addon-as':
            found.add('garrysmod/addons/' + values[0])
        elif name == '--mod':
            found.add('rtx-remix/mods/' + last(values[0]))
        elif name == '--lua-bin':
            found.add('garrysmod/lua/bin/' + last(values[0]))
    return found


def package_files() -> set[str]:
    """Every root file and folder of the package, from the game's folder."""
    found = set()
    for part in json.loads((REPO / 'tools' / 'workshop.json').read_text(encoding='utf-8'))['parts']:
        build = part.get('build')
        if build == 'package_fixes':
            found |= fixes_part(part['args'])
        elif build == 'package_content':
            found |= content_part(part['args'])
        elif build == 'package_sounds':
            found.add('garrysmod/addons/' + package_sounds.INSIDE.split('/')[0])
        elif build is None:
            found |= READY[part['name']]  # a new ready-made part needs its line in READY
        elif build not in NO_ROOT_FILES:
            raise AssertionError(f'{part["name"]}: this test does not know what {build} puts into the game folder')
    return found


def listed(readme: str) -> set[str]:
    """The files and folders the README's list names, from the game's folder."""
    section = readme[readme.index(START):readme.index(END)]
    found = set()
    for bullet in re.split(r'\n  - ', section)[1:]:
        spans = re.findall(r'`([^`]+)`', bullet)
        if not bullet.startswith('from `GarrysMod\\'):
            continue
        folder = spans[0]
        for span in spans[1:]:
            path = span if span.startswith('GarrysMod\\') else f'{folder}\\{span}'
            found.add(path.removeprefix('GarrysMod\\').replace('\\', '/'))
    return found


class RemovalList(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.readme = (REPO / 'README.md').read_text(encoding='utf-8')
        cls.package = package_files()

    def test_the_package_side_is_read_right(self):
        """One known name of each kind, so an empty or half-read list cannot pass."""
        for path in ('garrysmod/addons/nativeloader', 'garrysmod/addons/nlglass', 'garrysmod/addons/nlsounds',
                     'garrysmod/addons/remixbinary',
                     'garrysmod/lua/bin/gmcl_RTXFixesBinaryMain_win64.dll', 'garrysmod/lua/bin/openvr_api.dll',
                     'garrysmod/data/remix_map_configs', 'rtx-remix/mods/nativeloader_ui',
                     'rtx-remix/mods/!hl2_pbr_rtx_shipped_2k'):
            self.assertIn(path, self.package)
        self.assertNotIn('garrysmod/addons/Glass-Rewrite-Remix', self.package)
        self.assertLessEqual(WITHHELD, self.package, 'the withheld files are no longer packaged: drop them here')

    def test_every_file_of_the_package_is_named(self):
        self.assertEqual(sorted(self.package - listed(self.readme) - WITHHELD), [],
                         'README.md, "Or remove it by hand": add these')

    def test_nothing_is_named_that_no_package_has_had(self):
        self.assertEqual(sorted(listed(self.readme) - self.package - EARLIER), [],
                         'README.md, "Or remove it by hand": the package does not have these')

    def test_the_withheld_files_stay_out_and_the_list_points_to_the_window(self):
        self.assertEqual(sorted(listed(self.readme) & WITHHELD), [])
        section = self.readme[self.readme.index(START):self.readme.index(END)]
        self.assertIn('any other file that window lists', ' '.join(section.split()))


if __name__ == '__main__':
    unittest.main()
