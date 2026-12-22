import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import check_repo

REPO = Path(__file__).resolve().parents[2]
SCRATCH = REPO / 'out' / 'tmp'  # AGENTS.md rule 9, whoever runs the tests and whatever TEMP says


def scratch_folder():
    SCRATCH.mkdir(parents=True, exist_ok=True)
    return tempfile.TemporaryDirectory(dir=SCRATCH, prefix='check-repo-')


def make_repo(root, extra=None):
    """A minimal repo that satisfies every rule; `extra` adds or overrides files."""
    files = {
        'AGENTS.md': '# Agents\n',
        'CLAUDE.md': '@AGENTS.md\n',
        'CHANGELOG.md': '# Changelog\n\n## [Unreleased]\n',
        'docs/COMPONENTS.md': 'loader/core and tools/lib\n',
        'loader/core/CMakeLists.txt': '',
        'loader/core/README.md': 'version.cpp builds the version string.\n',
        'loader/core/src/version.cpp': '',
        'tools/lib/env.ps1': '',
        'tools/lib/env.ps1.md': 'Imports the build environment. See [the docs](../../docs/COMPONENTS.md).\n',
    }
    files.update(extra or {})
    for rel, text in files.items():
        if text is None:
            continue
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding='utf-8')


class CheckRepoTests(unittest.TestCase):
    def setUp(self):
        self.tmp = scratch_folder()
        self.root = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_scratch_is_in_the_repo_whatever_the_temp_folder(self):
        # A temp folder that does not exist: a fixture that used it would fail to start.
        with mock.patch.object(tempfile, 'tempdir', str(REPO / 'out' / 'no-such-temp-folder')):
            self.tearDown()
            self.setUp()
        self.assertEqual(self.root.resolve().parent, SCRATCH.resolve())

    def problems(self, extra=None):
        make_repo(self.root, extra)
        return check_repo.check(self.root)

    def test_clean_repo_passes(self):
        self.assertEqual(self.problems(), [])

    def test_script_without_doc(self):
        self.assertEqual(self.problems({'tools/lib/new.py': ''}), ['tools/lib/new.py: missing new.py.md beside it'])

    def test_module_readme_must_name_sources(self):
        self.assertEqual(self.problems({'loader/core/src/gma.cpp': ''}),
                         ['loader/core/README.md: does not mention src/gma.cpp'])

    def test_nested_module_has_its_own_readme(self):
        found = self.problems({'loader/core/sub/CMakeLists.txt': '', 'loader/core/sub/x.cpp': ''})
        self.assertEqual(found, ['loader/core/sub/: module folder has no README.md'])

    def test_broken_relative_link(self):
        found = self.problems({'docs/A.md': 'see [b](B.md), [web](https://example.com) and `[x](nope.md)`\n'})
        self.assertEqual(found, ['docs/A.md: broken link -> B.md'])

    def test_links_inside_code_fences_are_ignored(self):
        self.assertEqual(self.problems({'docs/A.md': '```\n[x](missing.md)\n```\n'}), [])

    def test_changelog_needs_unreleased_section(self):
        self.assertEqual(self.problems({'CHANGELOG.md': '# Changelog\n'}),
                         ['CHANGELOG.md has no "## [Unreleased]" section'])

    def test_components_must_list_every_folder(self):
        self.assertEqual(self.problems({'tools/steam/README.txt': ''}),
                         ['docs/COMPONENTS.md does not mention tools/steam'])

    def test_claude_md_imports_agents_md(self):
        self.assertEqual(self.problems({'CLAUDE.md': 'nothing here\n'}), ['CLAUDE.md must exist and import @AGENTS.md'])

    def test_agents_md_stays_small(self):
        self.assertEqual(self.problems({'AGENTS.md': 'x' * (check_repo.AGENTS_LIMIT - 1)}), [])
        found = self.problems({'AGENTS.md': 'x' * check_repo.AGENTS_LIMIT})
        self.assertEqual(len(found), 1)
        self.assertIn(f'AGENTS.md: {check_repo.AGENTS_LIMIT} bytes', found[0])
        # Written with CRLF on Windows, where this is over the limit: git stores LF, and that counts.
        self.assertEqual(self.problems({'AGENTS.md': 'xxxxxxxxx\n' * (check_repo.AGENTS_LIMIT // 10 - 1)}), [])

    def test_packages_name_no_windows_account_folder(self):
        # Review finding 19: rtx_agent's README shipped a maintainer's C:\Users\<account>\ harness path in every
        # package. Any text file under packages/ fails the checks with one, however the path is written.
        found = self.problems({
            'packages/fixes/addons/rtx_agent/README.md': 'Run `C:\\Users\\some-one\\.rpai\\session_run.py` first.\n',
            'packages/fixes/files.json': '{"source": "c:\\\\users\\\\Other\\\\Downloads\\\\x.png"}\n',
            'packages/fixes/addons/a/lua/b.lua': '-- see\n-- C:/Users/third/notes.txt\n',
        })
        self.assertEqual(sorted(found), [
            'packages/fixes/addons/a/lua/b.lua:2: names a Windows account folder (C:/Users/third); '
            'packages/ is published, write a placeholder or leave the path out',
            'packages/fixes/addons/rtx_agent/README.md:1: names a Windows account folder (C:\\Users\\some-one); '
            'packages/ is published, write a placeholder or leave the path out',
            'packages/fixes/files.json:1: names a Windows account folder (c:\\\\users\\\\Other); '
            'packages/ is published, write a placeholder or leave the path out',
        ])
        # Placeholders, binary files and the xz-compressed inputs are fine, and so is the rest of the repository.
        for rel in ('packages/fixes/addons/rtx_agent/README.md', 'packages/fixes/files.json',
                    'packages/fixes/addons/a/lua/b.lua'):
            (self.root / rel).unlink()
        self.assertEqual(self.problems({
            'packages/x/source/tests/writer_tests.cpp': '// path (C:\\Users\\NAME~1\\...)\n',
            'packages/x/source/file_access.cpp': '// C:\\Users\\me\\AppData holds Roaming and Local\n',
            'packages/x/README.md': 'Under `C:\\Users\\<account>\\` or %USERPROFILE% (C:\\Users\\%USERNAME%).\n',
            'packages/x/bin/tool.dll': None,
            'docs/notes.md': 'C:\\Users\\Someone).\n',
        }), [])
        (self.root / 'packages/x/bin').mkdir(parents=True, exist_ok=True)
        (self.root / 'packages/x/bin/tool.dll').write_bytes(b'MZ\0\0C:\\Users\\some-one\\x.pdb')
        (self.root / 'packages/x/bin/tool.dll.xz').write_bytes(b'C:\\Users\\some-one\\x')
        self.assertEqual(check_repo.check(self.root), [])

    def test_no_text_file_holds_a_steam_account_id(self):
        # The security review of 2026-12-21 (ADR 0454): ids of the maintainers' accounts in the research notes and two
        # reports. The problem names the file and line, never the id.
        ids = ('userdata\\12345', 'userdata/123456789/ugc', '"userdata\\\\123456789\\\\x"', '[U:1:123456789]', 'STEAM_0:1:1234567',
               '7656119' + '0123456789')
        for n, text in enumerate(ids, 1):
            found = self.problems({'docs/a.md': f'one\n\nsee `{text}` here\n', 'packages/x/b.txt': None})
            self.assertEqual(found, ['docs/a.md:3: holds a Steam account id; the repository is public, write <account>, or '
                                     '<account A> and <account B> where two are told apart'], n)
            self.assertNotIn('123', found[0], n)
        self.assertEqual(len(self.problems({'docs/a.md': '\n'.join(ids) + '\n'})), len(ids))
        self.assertEqual([p.split(': ')[0] for p in self.problems({'docs/a.md': 'none\n', 'packages/x/b.lua': '-- [U:1:42]\n'})],
                         ['packages/x/b.lua:1'])
        # Placeholders, other numbers, test folders and the credits are fine.
        self.assertEqual(self.problems({
            'packages/x/b.lua': 'print(76561198)\n',
            'docs/a.md': 'userdata\\<account A>\\ugc, userdata\\1234, [U:1:<id>], 76561190123456789012, item 3829070317\n',
            'loader/tests/discovery.txt': ids[4] + ' ' + ids[5] + '\n',
            'tools/x/tests/session.txt': ids[3] + '\n',
            'docs/COMPONENTS.md': 'loader/core, loader/tests, tools/lib and tools/x\n',
            'Workshop Page.txt': 'https://steamcommunity.com/profiles/' + ids[5] + '\n',
        }), [])

    def test_this_computers_steam_accounts_are_named_nowhere(self):
        # Most of the ids found on 2026-12-21 were bare numbers, which no form tells from another number.
        with mock.patch.object(check_repo, '_steam_accounts', return_value={'4000000001', '76561201960265729'}):
            found = self.problems({'docs/a.md': 'account 4000000001\nfine: 140000000010, 400000000\nand 76561201960265729\n',
                                   'packages/x/b.json': '{"id": "4000000001"}\n', 'loader/tests/x.txt': '4000000001\n',
                                   'docs/COMPONENTS.md': 'loader/core, loader/tests and tools/lib\n',
                                   'Workshop Page.txt': 'https://steamcommunity.com/profiles/76561201960265729\n'})
            self.assertEqual(sorted(p.split(': ')[0] for p in found),
                             ['docs/a.md:1', 'docs/a.md:3', 'loader/tests/x.txt:1', 'packages/x/b.json:1'])
            self.assertNotIn('4000000001', ''.join(found))
        # The ids come from the folder names in Steam's userdata, and only from those that are an id.
        steam = self.root / 'Steam'
        for name in ('4000000001', '0', 'ac', '123', 'anonymous'):
            (steam / 'userdata' / name).mkdir(parents=True)
        with mock.patch.dict('os.environ', {'ProgramFiles(x86)': str(self.root), 'ProgramFiles': str(self.root / 'none')}), \
                mock.patch.dict('sys.modules', {'winreg': None}):
            self.assertEqual(check_repo._steam_accounts(), {'4000000001', '76561201960265729'})
        with mock.patch.dict('os.environ', {'ProgramFiles(x86)': str(self.root / 'none')}), \
                mock.patch.dict('sys.modules', {'winreg': None}):
            os.environ.pop('ProgramFiles', None)
            self.assertEqual(check_repo._steam_accounts(), set())

    def test_package_indexes_name_no_local_path_where_a_part_came_from(self):
        # AGENTS.md rule 10: tools/inputs.py import wrote the importing checkout's drive paths into files.json until
        # 2026-12-17 (about 200 in 11 parts), and a hand clean-up of the fixes part did not last past later imports.
        def origin(source, repository=None, remote='https://example.com/r.git'):
            git = None if repository is None else {'repository': repository, 'remote': remote, 'commit': 'c0ffee',
                                                   'dirty': False}
            return {'source': source, 'git': git, 'imported': '2026-12-17T00:00:00+00:00'}

        def index(origins):
            return json.dumps({'schema': 1, 'part': 'p', 'origins': origins, 'files': {}}, indent=1) + '\n'

        found = self.problems({
            'packages/p/files.json': index({
                'a': origin('X:\\Work\\checkout\\out\\worktrees\\w\\a.lua', 'X:/Work/checkout/out/worktrees/w'),
                'b': origin('<repo>\\out\\b.lua', 'd:/elsewhere/clone', 'file:///D:/elsewhere/origin.git'),
                'c': origin('\\\\server\\share\\c.dll'),
                'd': origin('/home/someone/d.lua', '<repo>'),
                'e': origin('Z:'),
            }),
            'packages/q/files.json': '{"schema": 1, "origins": {\n',
        })
        hint = '; the repository is public, write placeholders (python tools\\inputs.py origins --fix)'
        self.assertEqual(found, [
            'packages/p/files.json: origin "a": its source and git repository are absolute local paths' + hint,
            'packages/p/files.json: origin "b": its git repository and git remote are absolute local paths' + hint,
            'packages/p/files.json: origin "c": its source is an absolute local path' + hint,
            'packages/p/files.json: origin "d": its source is an absolute local path' + hint,
            'packages/p/files.json: origin "e": its source is an absolute local path' + hint,
            'packages/q/files.json: cannot be read as JSON',
        ])
        # What an import writes now passes: placeholders, a relative path (the fixes part's recipe files), a URL.
        (self.root / 'packages/q/files.json').unlink()
        (self.root / 'packages/p/files.json').unlink()
        self.assertEqual(self.problems({'packages/p/files.json': index({
            'a': origin('<repo>\\out\\worktrees\\w\\a.lua', '<repo>/out/worktrees/w'),
            'b': origin('<modding>\\ipg\\Remove_halo'),
            'c': origin('<SteamLibrary>\\steamapps\\common\\GarrysMod\\garrysmod\\addons\\x', None),
            'd': origin('<source checkout>/lua/d.lua', '<source checkout>', 'git@github.com:Owner/d.git'),
            'e': {'source': 'recipes/render-recipes.json', 'imported': '2026-12-17T00:00:00+00:00'},
            'f': origin('%USERPROFILE%\\Downloads\\f.exe'),
            'g': origin('<local>\\g.dll'),
        })}), [])

    def test_no_file_names_a_windows_account_folder(self):
        # AGENTS.md rule 10: the repository is public, so the rest of it follows packages/ (rule 9).
        found = self.problems({'docs/notes.md': 'Run `C:\\Users\\some-one\\.rpai\\run.py`.\n',
                               'tools/lib/env.ps1.md': 'Imports the build environment from C:/Users/Other/x.\n'})
        self.assertEqual(sorted(found), [
            'docs/notes.md:1: names a Windows account folder (C:\\Users\\some-one); the repository is public, '
            'write %USERPROFILE%, ~ or a placeholder',
            'tools/lib/env.ps1.md:1: names a Windows account folder (C:/Users/Other); the repository is public, '
            'write %USERPROFILE%, ~ or a placeholder',
        ])
        # Placeholders, punctuation after one, and a one-letter name cut by a C escape are not accounts.
        (self.root / 'docs/notes.md').unlink()
        self.assertEqual(self.problems({'docs/notes.md': 'Under %USERPROFILE% (C:\\Users\\<user>\\), C:\\Users\\Someone). '
                                                         'and C:\\Users\\J\\xFCrgen in a C string.\n'}), [])

    def test_the_account_running_the_check_is_named_nowhere(self):
        # AGENTS.md rule 10: not in a path, not on its own, not in packages/; the problem does not repeat the name.
        with mock.patch.object(check_repo, '_account_names', return_value={'pat-example', 'pat-ex~1'}):
            found = self.problems({'docs/notes.md': 'The checkout belongs to `Pat-Example`.\n',
                                   'packages/fixes/README.md': 'Short form: PAT-EX~1\\Desktop\n',
                                   'tools/lib/env.ps1.md': 'compat-examples and pat-example2 are other words.\n'})
        self.assertEqual(sorted(found), [
            'docs/notes.md:1: names the Windows account this check runs under; the repository is public, '
            'write %USERPROFILE%, ~ or <user>',
            'packages/fixes/README.md:1: names the Windows account this check runs under; the repository is public, '
            'write %USERPROFILE%, ~ or <user>',
        ])

    def test_short_and_common_account_names_are_not_looked_for(self):
        home = Path('C:/Users/no-such-profile-folder')
        with mock.patch.object(check_repo.Path, 'home', return_value=home):
            with mock.patch.dict(check_repo.os.environ, {'USERNAME': 'runneradmin'}):
                self.assertEqual(check_repo._account_names(), {'no-such-profile-folder'})
            with mock.patch.dict(check_repo.os.environ, {'USERNAME': 'Pat-Example'}):
                self.assertEqual(check_repo._account_names(), {'pat-example', 'no-such-profile-folder'})
        with mock.patch.object(check_repo.Path, 'home', return_value=Path('C:/Users/me')), \
                mock.patch.dict(check_repo.os.environ, {'USERNAME': 'dev'}):
            self.assertEqual(check_repo._account_names(), set())

    def test_a_tests_temporary_folders_are_not_left_to_temp(self):
        # AGENTS.md rule 9. The gate points TEMP at out\tmp; a test run by its documented command has the system's.
        refused = {
            'tools/lib/tests/test_a.py': 'import tempfile\n\n\ndef f():\n    return tempfile.TemporaryDirectory(prefix="a-")\n',
            'tools/lib/tests/test_b.py': 'from tempfile import mkdtemp\nprint(mkdtemp(),\n      mkdtemp())\n',
            'loader/core/tests/helper.py': 'import tempfile\ntempfile.NamedTemporaryFile("w")\n',  # beside tests, not named test_
            # Setting the default for a moment is not setting it for the file.
            'tools/lib/tests/test_c.py': 'import tempfile\ndef f(): tempfile.tempdir = "x"\ntempfile.mkstemp()\n'}
        passing = {
            'tools/lib/tests/test_d.py': 'import tempfile\ntempfile.TemporaryDirectory(dir=SCRATCH)\ntempfile.mkdtemp(**options)\n',
            'tools/lib/tests/test_e.py': 'import tempfile\ntempfile.tempdir = str(SCRATCH)\ntempfile.TemporaryDirectory()\n',
            'tools/lib/tests/test_f.py': 'TEXT = "tempfile.TemporaryDirectory()"  # tempfile.mkdtemp()\n',
            'tools/lib/tool.py': 'import tempfile\ntempfile.TemporaryDirectory()\n'}  # a tool's user chooses TEMP
        docs = {f'{rel}.md': '' for rel in (*refused, *passing)}
        found = self.problems({**refused, **passing, **docs})
        self.assertEqual(sorted(p.split(': ')[0] for p in found),
                         ['loader/core/tests/helper.py:2', 'tools/lib/tests/test_a.py:5', 'tools/lib/tests/test_b.py:2',
                          'tools/lib/tests/test_b.py:3', 'tools/lib/tests/test_c.py:3'])
        self.assertTrue(all('pass dir=' in p for p in found), found)

    def test_other_checkouts_inside_are_not_this_repos_files(self):
        # A worktree another session keeps in .claude/worktrees has its own .git file; its files are not
        # this checkout's (it had failed the checks of main with every script of its packages/).
        self.assertEqual(self.problems({'.claude/worktrees/side/.git': 'gitdir: elsewhere\n',
                                        '.claude/worktrees/side/tools/new.py': ''}), [])

    def test_the_stored_runtime_must_be_what_runtime_builds(self):
        # R3-014: a patch, a submodule setting or a clone changed without a new build fails the checks.
        import hashlib
        import json
        patch = 'From 1\nSubject: [PATCH] x\n\n'
        files = {'runtime/patches/0001-x.patch': patch, 'runtime/submodules/a.patch': 'diff\n',
                 'packages/runtime/files.json': json.dumps({'files': {'files/d3d9.dll': {'sha256': 'dd'}}})}
        make_repo(self.root, files)  # the record holds the bytes as written (Windows writes CRLF)
        sha = lambda rel: hashlib.sha256((self.root / 'runtime' / rel).read_bytes()).hexdigest()
        subs = {'submodules/a': {'commit': 'abc', 'why': 'because'}}
        record = {'d3d9.dll': 'dd', 'commit': 'c1', 'submodules': subs, 'clones': {},
                  'files': {'patches/0001-x.patch': sha('patches/0001-x.patch'), 'submodules/a.patch': sha('submodules/a.patch')}}
        base = {'commit': 'c1', 'submodules': subs, 'packaged': record}
        files['runtime/base.json'] = json.dumps(base)
        self.assertEqual(self.problems(files), [])
        reworded = dict(base, submodules={'submodules/a': {'commit': 'abc', 'why': 'reworded'}})
        self.assertEqual(self.problems({**files, 'runtime/base.json': json.dumps(reworded)}), [])  # explanations aside
        changed = self.problems({**files, 'runtime/patches/0001-x.patch': patch + 'more\n'})
        self.assertEqual(len(changed), 1)
        self.assertIn('the files differ', changed[0])
        other = dict(base, submodules={'submodules/a': {'commit': 'def'}})
        self.assertIn('the submodules differ', self.problems({**files, 'runtime/patches/0001-x.patch': patch,
                                                               'runtime/base.json': json.dumps(other)})[0])
        stored = self.problems({**files, 'runtime/base.json': json.dumps(base),
                                'packages/runtime/files.json': json.dumps({'files': {'files/d3d9.dll': {'sha256': 'ee'}}})})
        self.assertEqual(stored, ['packages/runtime/files/d3d9.dll is not the d3d9.dll runtime/base.json "packaged" records'])

    def test_the_stored_repository_modules_must_be_what_their_sources_build(self):
        # ADR 0126 (after R20-Q: an R4 build of the client module shipped until R20): a module this repository
        # compiles and stores in packages/ fails the checks while a source differs from its record.
        import json
        import repo_builds
        entry = {'part': 'glass', 'path': 'bin/m.dll', 'from': 'out/build/win64-release/m/m.dll', 'target': 'm',
                 'sources': ['CMakeLists.txt', 'mod'], 'not_sources': ['mod/tests']}
        files = {'docs/COMPONENTS.md': 'loader/core, tools/lib and tools/ci\n', 'CMakeLists.txt': 'project(x)\n',
                 'mod/a.cpp': 'int a;\n', 'mod/a.h': '#pragma once\n', 'mod/README.md': 'a.cpp\n',
                 'mod/tests/t.cpp': 'int t;\n',
                 'packages/glass/files.json': json.dumps({'files': {'bin/m.dll': {'sha256': 'aa'}}})}
        make_repo(self.root, files)  # write_text: CRLF on Windows
        record = {'sha256': 'aa', 'sources': repo_builds.source_digests(self.root, entry)}
        files['tools/ci/pins.json'] = json.dumps({'repository_builds': [dict(entry, packaged=record)]})
        self.assertEqual(self.problems(files), [])
        # Documentation, what not_sources leaves out, and a checkout's line endings are not sources.
        self.assertEqual(self.problems({**files, 'mod/README.md': 'more\n', 'mod/tests/t.cpp': 'int u;\n'}), [])
        (self.root / 'mod' / 'a.cpp').write_bytes(b'int a;\n')
        self.assertEqual(check_repo.check(self.root), [])
        changed = self.problems({**files, 'mod/a.cpp': 'int b;\n'})
        self.assertEqual(len(changed), 1)
        self.assertIn('packages/glass/bin/m.dll was built from other sources', changed[0])
        self.assertIn(': mod changed;', changed[0])
        self.assertIn('repo_builds.py refresh glass/bin/m.dll', changed[0])
        self.assertEqual(self.problems(files), [])
        (self.root / 'mod' / 'a.cpp').rename(self.root / 'mod' / 'b.cpp')  # the same content under another name
        self.assertIn(': mod changed;', check_repo.check(self.root)[0])
        (self.root / 'mod' / 'b.cpp').rename(self.root / 'mod' / 'a.cpp')
        more = json.dumps({'repository_builds': [dict(entry, sources=['CMakeLists.txt', 'mod', 'extra.h'], packaged=record)]})
        self.assertIn(': extra.h is missing;', self.problems({**files, 'tools/ci/pins.json': more})[0])
        self.assertIn(': extra.h is new;', self.problems({**files, 'extra.h': '', 'tools/ci/pins.json': more})[0])
        fewer = json.dumps({'repository_builds': [dict(entry, sources=['mod'], packaged=record)]})
        self.assertIn(': CMakeLists.txt is no longer a source;', self.problems({**files, 'tools/ci/pins.json': fewer})[0])
        self.assertEqual(self.problems({**files, 'packages/glass/files.json': json.dumps(
            {'files': {'bin/m.dll': {'sha256': 'bb'}}})}),
            ['packages/glass/bin/m.dll is not the module tools/ci/pins.json "packaged" records; '
             'python tools/ci/repo_builds.py refresh glass/bin/m.dll'])
        unrecorded = self.problems({**files, 'tools/ci/pins.json': json.dumps({'repository_builds': [entry]})})
        self.assertEqual(len(unrecorded), 1)
        self.assertIn('has no "packaged" record', unrecorded[0])


if __name__ == '__main__':
    unittest.main()
