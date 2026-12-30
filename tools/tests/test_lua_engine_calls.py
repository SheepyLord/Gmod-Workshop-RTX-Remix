"""No shipped Lua calls a function of the game that is known to do harm however it is used.

The functions, each with its reason, are in AVOID. Comments and strings do not count. Tests, sources and licences are not
shipped and not read."""
from pathlib import Path
import re
import unittest

REPO = Path(__file__).resolve().parents[2]
SHIPPED = ('packages', 'companion', 'glass/addon', 'fluid/addon', 'vr/addon', 'fs_accel/addon')
SKIPPED = ('/src/', '/source/', '/tests/', '/licenses/')
AVOID = {
    'file.AsyncRead': "an answer under way when a map ends reaches the next map's Lua, where it gives back the reference that "
                      "now has the number of its callback, somebody else's (docs/RESEARCH.md, 2026-12-24)",
}
TEXT = re.compile(r'--\[(=*)\[.*?\]\1\]|\[(=*)\[.*?\]\2\]|/\*.*?\*/|--[^\n]*|//[^\n]*|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'', re.S)


def code(text):
    """The text without comments and strings, its lines kept."""
    return TEXT.sub(lambda m: '\n' * m[0].count('\n'), text)


def calls(text, name):
    """The lines of a text whose code names a function, also with spaces about the dot."""
    owner, member = name.split('.')
    found = re.compile(rf'\b{owner}\s*\.\s*{member}\b')
    bare = code(text)
    return [bare.count('\n', 0, m.start()) + 1 for m in found.finditer(bare)]


def shipped():
    for folder in SHIPPED:
        for path in sorted((REPO / folder).rglob('*.lua')):
            name = path.relative_to(REPO).as_posix()
            if not any(part in '/' + name for part in SKIPPED):
                yield name, path.read_text(encoding='utf-8', errors='replace')


class EngineCalls(unittest.TestCase):
    def test_no_shipped_file_calls_them(self):
        files = list(shipped())
        self.assertGreater(len(files), 300)
        for avoid, why in AVOID.items():
            found = [f'{name}:{line}' for name, text in files for line in calls(text, avoid)]
            self.assertFalse(found, f'{avoid}: {why}\n' + '\n'.join(found))

    def test_the_reader_sees_calls_and_nothing_else(self):
        self.assertEqual(calls('file.AsyncRead("a","DATA",f)\nlocal r = file . AsyncRead', 'file.AsyncRead'), [1, 2])
        self.assertEqual(calls('--[[ file.AsyncRead\n]] x = "file.AsyncRead" -- file.AsyncRead\n// file.AsyncRead', 'file.AsyncRead'), [])
        self.assertEqual(calls('myfile.AsyncRead() file.AsyncReader()', 'file.AsyncRead'), [])


if __name__ == '__main__':
    unittest.main()
