"""ADR 0322: the companion's notice for players on the x86-64 beta, in the menu realm (LuaJIT harness), in the menu page
(Node), its seven languages and the release record it waits for."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / 'companion' / 'nativeloader' / 'lua' / 'nativeloader' / 'menu' / 'branch_notice.lua'
RECORD = REPO / 'companion' / 'nativeloader' / 'resource' / 'loader-release.json'
GUARD = REPO / 'companion' / 'nativeloader' / 'lua' / 'autorun' / '_nativeloader_guard.lua'
LANGUAGES = ('fr', 'ja', 'ko', 'ru', 'zh-CN', 'zh-TW')
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)
NODE = shutil.which('node')


def lua_unescape(text):
    return re.sub(r'\\(.)', lambda m: {'n': '\n', 't': '\t'}.get(m.group(1), m.group(1)), text)


def english_texts():
    source = SCRIPT.read_text(encoding='utf-8')
    block = source[source.index('local TEXT = {'):source.index('\n}\n', source.index('local TEXT = {'))]
    return {key: lua_unescape(value) for key, value in re.findall(r'^\s+(\w+) = N"((?:[^"\\]|\\.)*)",?$', block, re.M)}


def po_entries(path):
    entries, msgid, field = {}, None, None
    for line in path.read_text(encoding='utf-8').splitlines():
        match = re.match(r'^(msgid|msgstr) "(.*)"$', line)
        if match:
            field = match.group(1)
            value = lua_unescape(match.group(2))
            if field == 'msgid':
                msgid = value
            else:
                entries[msgid] = value
        elif line.startswith('"') and field:
            value = lua_unescape(line[1:-1])
            if field == 'msgid':
                msgid += value
            else:
                entries[msgid] += value
    return entries


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class BranchNoticeMenuTests(unittest.TestCase):
    def run_case(self, scenario):
        done = subprocess.run([LUAJIT, str(Path(__file__).with_name('branch_notice_harness.lua')), str(REPO), scenario],
                              capture_output=True, text=True, timeout=20)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('PASS ' + scenario, done.stdout)

    def test_shown_on_the_x86_64_beta_with_the_record_at_the_first_default_branch_loader(self):
        self.run_case('shown')

    def test_a_newer_record_shows_it_and_a_prerelease_does_not(self):
        self.run_case('newer-record')

    def test_never_while_the_record_names_an_older_loader(self):
        self.run_case('old-record')

    def test_the_shipped_record_names_a_loader_for_the_default_branch_and_shows_it(self):
        self.run_case('shipped-record')

    def test_never_on_another_branch_or_an_unexpected_branch_value(self):
        self.run_case('other-branches')

    def test_the_layout_decides_since_branch_says_x86_64_in_the_default_versions_64_bit_game(self):
        self.run_case('layouts')

    def test_a_missing_or_invalid_record_shows_nothing_and_raises_nothing(self):
        self.run_case('bad-record')

    def test_the_baidu_button_only_with_a_baidu_link(self):
        self.run_case('mirror')

    def test_a_loader_that_already_runs_there_has_nothing_to_download(self):
        self.run_case('ready')

    def test_a_whole_1_0_4_is_not_reminded_of_1_0_5(self):
        self.run_case('not-needed')

    def test_hidden_until_the_next_start_and_the_periodic_work_stops(self):
        self.run_case('hide')

    def test_nothing_while_a_game_runs(self):
        self.run_case('in-game')

    def test_a_menu_panel_that_comes_later_or_has_no_call(self):
        self.run_case('panel-late')

    def test_a_translation_format_refuses_falls_back_to_english_said_once(self):
        self.run_case('format')

    def test_the_preview_command_shows_it_before_the_release(self):
        self.run_case('preview')

    def test_nothing_is_queued_while_the_menu_page_loads(self):
        self.run_case('loading-page')

    def test_translated_from_the_companion_catalog(self):
        self.run_case('translation')

    def test_nothing_outside_the_menu_realm(self):
        self.run_case('not-menu')


@unittest.skipUnless(NODE, 'Node.js is not installed')
class BranchNoticePageTests(unittest.TestCase):
    def test_the_page_half(self):
        done = subprocess.run([NODE, str(Path(__file__).with_name('branch_notice_page.js')), str(SCRIPT)],
                              capture_output=True, text=True, timeout=20)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        for name in ('below-warning', 'news-column', 'fixed-fallback', 'home-only', 'hide', 'reinstall', 'buttons',
                     'rebuilt-column', 'diagnostics', 'short-window', 'robust'):
            self.assertIn('PASS ' + name, done.stdout)


class BranchNoticeFilesTests(unittest.TestCase):
    def test_every_text_in_all_seven_languages(self):
        texts = english_texts()
        self.assertEqual(len(texts), 10, texts)
        for language in LANGUAGES:
            entries = po_entries(REPO / 'companion' / 'i18n' / (language + '.po'))
            for key, english in texts.items():
                with self.subTest(language=language, key=key):
                    self.assertIn(english, entries)
                    self.assertTrue(entries[english].strip(), 'untranslated')
                    self.assertNotEqual(entries[english], english)
                    self.assertEqual(re.findall(r'%\w', entries[english]), re.findall(r'%\w', english))
                    # No percent sign string.format would refuse: only %s, or %% for a literal one.
                    self.assertNotIn('%', re.sub(r'%[s%]', '', entries[english]), 'a stray percent sign')

    def test_the_record_keeps_its_two_fields_and_the_threshold_is_one_constant(self):
        # Loader 0.16.0 (loader/proxy/loader_release.cpp) and the client reminder accept exactly these two fields.
        record = json.loads(RECORD.read_text(encoding='utf-8'))
        self.assertEqual(sorted(record), ['url', 'version'])
        self.assertEqual(record['url'], 'https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v' + record['version'])
        source = SCRIPT.read_text(encoding='utf-8')
        self.assertEqual(re.findall(r'^local FIRST_DEFAULT_BRANCH_LOADER = "([^"]+)"$', source, re.M), ['1.0.4'])
        self.assertEqual(source.count('"1.0.4"'), 1, 'the threshold is written once')

    def test_the_baidu_link_is_empty_or_one_the_script_accepts(self):
        # The lead fills it in at the release: empty, or a link that passes the script's own rule in mirror().
        source = SCRIPT.read_text(encoding='utf-8')
        found = re.findall(r'^local MIRROR_CN = "([^"\\]*)"$', source, re.M)
        self.assertEqual(len(found), 1, 'one constant, a plain string')
        self.assertIn('MIRROR_CN:match("^https://pan%.baidu%.com/[%w%-%._~/%?=&]+$")', source, 'the rule this test mirrors')
        link = found[0]
        if link:
            self.assertLessEqual(len(link), 512)
            self.assertRegex(link, r'\Ahttps://pan\.baidu\.com/[A-Za-z0-9\-._~/?=&]+\Z')

    def test_the_main_button_opens_the_latest_release(self):
        source = SCRIPT.read_text(encoding='utf-8')
        self.assertIn('local LATEST_URL = "https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/latest"\n', source)

    def test_listed_in_the_render_guards_bundled_files(self):
        self.assertIn('\nlua/nativeloader/menu/branch_notice.lua\n', GUARD.read_text(encoding='utf-8'))

    def test_the_page_never_takes_an_address_from_the_page(self):
        source = SCRIPT.read_text(encoding='utf-8')
        page = source[source.index('local PAGE = [['):source.index(']]', source.index('local PAGE = [['))]
        self.assertNotIn('innerHTML', page)
        self.assertNotIn('OpenURL', page)
        self.assertNotIn('=>', page, 'plain ES5')
        self.assertNotRegex(page, r'\b(let|const)\s')


if __name__ == '__main__':
    unittest.main()
