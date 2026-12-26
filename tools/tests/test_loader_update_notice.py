"""ADR 0394: the companion's loader update notice in the menu realm (LuaJIT harness), its six translations, and the
digest of the update code reviewed for loaders 1.0.4, 1.0.5, 1.1.0 and 1.1.1."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / 'companion' / 'nativeloader' / 'lua' / 'nativeloader' / 'menu' / 'loader_update.lua'
LANGUAGES = ('fr', 'ja', 'ko', 'ru', 'zh-CN', 'zh-TW')
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)

# The loader's update code the RTX client module compiles (loader/client/update_consent.cpp) to record a consent the
# installed loader's own helper honours. Version 1.1.1 changes the helper's retry loop outside the consent-only
# build and reads the staged version via an extended path. Both still use the same signed record, approval
# and journal as 1.0.4, 1.0.5 and 1.1.0. Check compatibility with each version in kKnownLoaders before
# changing the list or recording a new digest.
UPDATE_CODE = ('loader/proxy/update.cpp', 'loader/proxy/update_package.cpp', 'loader/proxy/update_package.h',
               'loader/proxy/update_image.cpp', 'loader/proxy/update.h', 'loader/core/src/update_files.cpp',
               'loader/core/src/loader_update.cpp', 'loader/core/include/nl/update_files.h',
               'loader/core/include/nl/loader_update.h')
UPDATE_CODE_DIGEST = '6b16f22020ae0c4be6d9d8c70dfc0d0223b6ee908f0c3a6ecf83ffb8cb8ff5b4'


def lua_unescape(text):
    return re.sub(r'\\(.)', lambda m: {'n': '\n', 't': '\t'}.get(m.group(1), m.group(1)), text)


def marked_texts():
    return [lua_unescape(t) for t in re.findall(r'\bN"((?:[^"\\\n]|\\.)*)"', SCRIPT.read_text(encoding='utf-8'))]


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


def update_code_digest():
    digest = hashlib.sha256()
    for rel in UPDATE_CODE:
        digest.update(rel.encode() + b'\0')
        digest.update((REPO / rel).read_bytes().replace(b'\r\n', b'\n'))
    return digest.hexdigest()


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class LoaderUpdateNoticeMenuTests(unittest.TestCase):
    def run_case(self, scenario):
        done = subprocess.run([LUAJIT, str(Path(__file__).with_name('loader_update_notice_harness.lua')), str(REPO),
                               scenario], capture_output=True, text=True, timeout=20)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('PASS ' + scenario, done.stdout)

    def test_a_delivered_update_installs_by_itself_and_says_so(self):
        self.run_case('automatic')

    def test_offer_111_respects_choices_and_shows_the_current_summary(self):
        self.run_case('offer111')

    def test_a_declined_version_neither_installs_nor_shows(self):
        self.run_case('declined')

    def test_with_automatic_installs_off_the_box_offers_install(self):
        self.run_case('manual')

    def test_choices_that_cannot_be_read_install_nothing_by_themselves(self):
        self.run_case('unreadable')

    def test_dont_install_withdraws_a_waiting_approval(self):
        self.run_case('pending')

    def test_dont_install_while_the_consent_is_written_waits_for_it(self):
        self.run_case('dont_while_preparing')

    def test_a_failed_consent_offers_the_loaders_own_review(self):
        self.run_case('failed')

    def test_a_loader_the_module_does_not_carry_is_left_to_its_own_reminder(self):
        self.run_case('not_eligible')

    def test_the_tick_stores_the_automatic_choice(self):
        self.run_case('choice')

    def test_the_box_speaks_the_players_language(self):
        self.run_case('language')

    def test_the_preview_shows_the_box_and_changes_nothing(self):
        self.run_case('preview')


class LoaderUpdateNoticeTextTests(unittest.TestCase):
    def test_every_text_is_translated_in_the_six_languages(self):
        texts = marked_texts()
        self.assertGreaterEqual(len(texts), 18)
        for language in LANGUAGES:
            entries = po_entries(REPO / 'companion' / 'i18n' / (language + '.po'))
            for text in texts:
                self.assertTrue(entries.get(text), f'{language}: {text!r} has no translation')

    def test_whats_new_lines_stay_short(self):
        # A few short lines a player understands at a glance (the user's request of 2026-12-12).
        source = SCRIPT.read_text(encoding='utf-8')
        block = source[source.index('local WHATS_NEW = {'):source.index('\n}\n', source.index('local WHATS_NEW = {'))]
        for version, body in re.findall(r'\["([0-9.]+)"\] = \{(.*?)\n    \},', block, re.S):
            lines = re.findall(r'N"((?:[^"\\\n]|\\.)*)"', body)
            self.assertTrue(1 <= len(lines) <= 4, (version, len(lines)))
            for line in lines:
                self.assertLessEqual(len(line), 160, (version, line))


class UpdateCodeDigestTests(unittest.TestCase):
    def test_the_update_code_the_module_carries_is_the_known_loaders(self):
        self.assertEqual(update_code_digest(), UPDATE_CODE_DIGEST,
                         'The loader update code changed. A consent the RTX client module records must still be the one '
                         'the loaders in kKnownLoaders (loader/client/update_consent.h) honour: check it, close or '
                         'extend that list, then record the new digest in this test (ADR 0394).')

    def test_only_loaders_with_reviewed_consent_compatibility_are_known(self):
        header = (REPO / 'loader' / 'client' / 'update_consent.h').read_text(encoding='utf-8')
        self.assertIn('kKnownLoaders[] = {"1.0.4", "1.0.5", "1.1.0", "1.1.1"}', header)


if __name__ == '__main__':
    unittest.main()
