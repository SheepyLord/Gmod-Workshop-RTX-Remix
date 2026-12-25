"""The RTX package's sounds (part `sounds`, ADR 0538): the add-on's tables name only clips that are there, every voice answers every moment, what is
chosen and played keeps its limits (sounds_harness.lua under LuaJIT), the encoder gives back what it was given, the builder and the packager take
only what they know, and no recording lies in the repository without the user's word."""
import array
import contextlib
import io
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
import wave

REPO = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(REPO / 'tools'), str(REPO / 'tools/sound')]
import build_sounds  # noqa: E402
import package_sounds  # noqa: E402
import package_content  # noqa: E402

LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
HARNESS = REPO / 'tools/tests/sounds_harness.lua'
ADDON = REPO / 'packages/sounds/nlsounds'
CLIPS = json.loads((REPO / 'tools/sound/clips.json').read_text(encoding='utf-8'))
VOICES = json.loads((REPO / 'tools/sound/voices.json').read_text(encoding='utf-8'))
BANK = json.loads((REPO / 'tools/sound/bank.json').read_text(encoding='utf-8'))
TEMP = REPO / 'out' / 'tmp'      # AGENTS.md rule 9
have_lua = unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
# What the other parts of the package call by name: water, glass, the Model Hotloader (reports of the lanes; ADR 0538).
WATER = 'drip drip_land plop foot hand limb body belly dive crate fallback rise wade under bubbles pop pour drag spit'.split()
GLASS = 'crack strain break_small break_medium break_large body shatter pour tick ring burst settle step scrape kick plough spray frame curtain'.split()
GROUND = 'concrete tile wood metal grate glass plastic drywall flesh dirt grass gravel sand mud water snow soft'.split()
MOMENTS = ('hurt1 hurt2 hurt3 hurt4 startle fear effort strain drop land cold air cough shiver sigh tired yawn hum yes laugh oh last press gulp rattle '
           'in1 out1 in2 out2 in3 out3 in4 out4 puff1 puff2 puff3 sink1 sink2 sink3 slump1 slump2 slump3').split()


def scratch() -> Path:
    TEMP.mkdir(parents=True, exist_ok=True)
    return TEMP


def run(scenario):
    done = subprocess.run([LUA, str(HARNESS), scenario, str(ADDON / 'lua')], capture_output=True, text=True, encoding='utf-8', timeout=120)
    if done.returncode or f'PASS {scenario}' not in done.stdout:
        raise AssertionError((done.stdout[-600:] + done.stderr)[-1500:])
    return done.stdout


def tone(path: Path, seconds=.3, hz=440, loud=.5, attack=200):
    path.parent.mkdir(parents=True, exist_ok=True)
    data = array.array('h', (int(32767 * loud * math.sin(2 * math.pi * hz * i / 44100) * min(1, (i + 1) / attack)) for i in range(int(seconds * 44100))))
    with wave.open(str(path), 'wb') as w:
        w.setnchannels(1), w.setsampwidth(2), w.setframerate(44100), w.writeframes(data.tobytes())
    return path


@have_lua
class TableTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.out = run('tables')
        cls.known = {path: clip for archive in CLIPS.values() for path, clip in archive['clips'].items()}

    def test_every_name_leads_to_a_clip(self):
        named = set()
        for path, ms in re.findall(r'^NAME (\S+) (\d+)$', self.out, re.M):
            if path.startswith('nlsounds/'):
                self.assertIn('sound/' + path, self.known)
                self.assertLessEqual(abs(self.known['sound/' + path][0] - int(ms)), 1, path)
                named.add('sound/' + path)
            else:      # a file of the game, by name
                self.assertRegex(path, r'^(player|physics|ambient|npc)/[a-z0-9_/]+\.wav$')
        # What lies in the archives is asked for by somebody: the tables, or life_sound.lua by its rule.
        rest = {p for p in self.known if p not in named and not p.startswith('sound/nlsounds/b/')}
        self.assertEqual(rest, set())

    def test_every_voice_answers_every_moment(self):
        takes = {(v, m): int(n) for v, m, n in re.findall(r'^TAKES (\S+) (\S+) (\d+)$', self.out, re.M)}
        self.assertEqual({m for _, m in takes}, set(MOMENTS))
        voices = [v['id'] for v in VOICES['list']]
        self.assertEqual(len(takes), len(voices) * len(MOMENTS))
        # What is heard most often has enough takes not to repeat itself soon.
        for moment, least in {'hurt1': 8, 'hurt2': 8, 'hurt3': 5, 'startle': 4, 'effort': 5, 'land': 5, 'hum': 5, 'yes': 4, 'in1': 8, 'out1': 8, 'in2': 8, 'out2': 8, 'tired': 6, 'in3': 14, 'out3': 14, 'in4': 10,
                              'out4': 10, 'puff1': 6, 'puff2': 7, 'puff3': 6, 'sink1': 5, 'sink2': 5, 'sink3': 5, 'slump1': 5, 'slump2': 5, 'slump3': 5}.items():
            for v in voices:
                self.assertGreaterEqual(takes[v, moment], least, f'{v} {moment}')

    def test_the_tables_are_made_from_these_lists(self):
        # A list that is changed without a build ships the old numbers.
        voices = (ADDON / 'lua/nlsounds/voices.lua').read_text(encoding='utf-8')
        kinds = {m: (kind, int(level), float(gain)) for m, kind, level, gain in re.findall(r'^(\w+) = \{kind = "(\w+)", level = (\d+), gain = ([\d.]+)\},$', voices, re.M)}
        self.assertEqual(kinds, {m: (k['kind'], k['level'], float(k['gain'])) for m, k in VOICES['kinds'].items()})
        bank = (ADDON / 'lua/nlsounds/bank.lua').read_text(encoding='utf-8')
        for name, g in BANK['groups'].items():
            row = re.search(rf'^\["{re.escape(name)}"\] = \{{(.*)\}},$', bank, re.M)
            self.assertIsNotNone(row, name)
            for key in ('level', 'quiet', 'gain', 'turn', 'pitch'):
                if key in g:
                    self.assertIn(f'{key} = {g[key]!r}', row[1], name)
            self.assertEqual('crowd = ' in row[1], 'crowd' in g, name)

    def test_the_voices(self):
        ids = [v['id'] for v in VOICES['list']]
        self.assertEqual(ids[:4], ['hikari', 'yui', 'akane', 'rin'], 'the order goes over the net and into saves')
        self.assertEqual((sum(v['gender'] == 'female' for v in VOICES['list']), sum(v['gender'] == 'male' for v in VOICES['list'])), (30, 10))
        self.assertEqual(len(set(ids)), len(ids))
        for v in VOICES['list']:
            self.assertNotRegex(v['id'], r'^jp\d', 'a cloned voice')
            self.assertIn(v['temper'], ('balanced', 'cheerful', 'gentle', 'shy', 'brave', 'cool', 'sleepy'))
        self.assertFalse([p for p in self.known if re.search(r'/v/jp\d', p)])

    def test_the_names_others_call(self):
        groups = BANK['groups']
        wanted = [*('water.' + n for n in WATER), *('glass.' + n for n in GLASS), *(f'slide.{s}.{g}' for s in 'cb' for g in GROUND),
                  *('step.shoe.' + g for g in GROUND), 'body.weight_hard', 'body.weight_soft', 'body.weight_hollow']
        self.assertEqual([n for n in wanted if n not in groups], [])
        for name in ('water.pour', 'water.drag', 'glass.scrape', *(f'slide.{s}.{g}' for s in 'cb' for g in GROUND)):
            self.assertTrue(groups[name].get('loop'), name)

    def test_the_bodies_that_life_sound_names_by_rule(self):
        text = (REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_sound.lua').read_text(encoding='utf-8')
        self.assertIn("'nlsounds/b/%s/%s/%s_%s_%%02d.wav'", text)
        self.assertIn('B.TAKES={3,2,2}', text)
        for skin, parts in (('c', 'head torso arm hand leg foot'), ('b', 'torso arm leg foot')):
            for ground in GROUND:
                for part in parts.split():
                    for tier, n in (('soft', 3), ('medium', 2), ('hard', 2)):
                        for i in range(1, n + 1):
                            self.assertIn(f'sound/nlsounds/b/{skin}/{ground}/{part}_{tier}_{i:02d}.wav', self.known)

    def test_what_is_chosen_and_played(self):
        for scenario in ('choose', 'voices', 'play', 'loops', 'ahead', 'absent', 'beside'):
            with self.subTest(scenario):
                run(scenario)

    def test_the_archives_asked_for_are_the_archives_there_are(self):
        text = (ADDON / 'lua/nlsounds/bank.lua').read_text(encoding='utf-8')
        rows = re.findall(r'^(\w+) = \{probe = "([^"]+)", paths = \{"addons/nlsounds/data_static/nlsounds/(\w+)\.gma"\}\}', text, re.M)
        self.assertEqual({name for name, _, _ in rows}, set(CLIPS))
        for name, probe, archive in rows:
            self.assertEqual(name, archive)
            self.assertIn('sound/' + probe, CLIPS[name]['clips'], 'the clip that tells whether the archive is mounted')

    def test_the_tables_are_the_lists(self):
        text = (ADDON / 'lua/nlsounds/bank.lua').read_text(encoding='utf-8')
        self.assertEqual(set(re.findall(r'^\["([^"]+)"\]', text, re.M)), set(BANK['groups']))
        text = (ADDON / 'lua/nlsounds/voices.lua').read_text(encoding='utf-8')
        self.assertEqual(re.findall(r'\{id = "([^"]+)"', text), [v['id'] for v in VOICES['list']])


@have_lua
class EncoderTests(unittest.TestCase):
    def test_clips_come_back_whole(self):
        with tempfile.TemporaryDirectory(dir=scratch()) as folder:
            folder, jobs = Path(folder), []
            for i, seconds in enumerate((.012, .05, .3, 2036 / 44100, 4072 / 44100, 4075 / 44100)):
                jobs.append((tone(folder / f'{i}.wav', seconds), folder / f'{i}.out.wav', 'loop' if i == 4 else ''))
            done = subprocess.run([LUA, str(build_sounds.ENCODER)], input=''.join(f'{a}|{b}|{c}\n' for a, b, c in jobs), capture_output=True, text=True)
            rows = [line.split('|') for line in done.stdout.splitlines()]
            self.assertEqual((done.returncode, len(rows)), (0, len(jobs)), done.stderr)
            for (source, target, loop), row in zip(jobs, rows):
                count = len(build_sounds.samples(source))
                self.assertTrue(count - 3 <= int(row[2]) <= count, (count, row))
                self.assertGreater(float(row[4]), 30, row)
                data = target.read_bytes()
                self.assertEqual(build_sounds.length(data, target.name), int(row[2]))
                self.assertEqual(int.from_bytes(data[4:8], 'little'), len(data) - 8)
                self.assertEqual(b'smpl' in data, bool(loop))
            (folder / 'no.wav').write_bytes(b'RIFF1234WAVEnone')
            done = subprocess.run([LUA, str(build_sounds.ENCODER)], input=f'{folder / "no.wav"}|{folder / "x.wav"}|\n', capture_output=True, text=True)
            self.assertNotEqual(done.returncode, 0)
            self.assertFalse((folder / 'x.wav').exists())


class BuilderTests(unittest.TestCase):
    def setUp(self):
        self.folder = Path(tempfile.mkdtemp(dir=scratch()))
        self.addCleanup(shutil.rmtree, self.folder, True)
        self.voices = {'list': [{'id': 'anna', 'name': 'Anna', 'gender': 'female', 'style': 's', 'temper': 'shy', 'timbre': 'airf'}, {'id': 'otto', 'name': 'Otto', 'gender': 'male', 'style': 's', 'temper': 'shy', 'timbre': 'airf'}],
                       'kinds': {'hum': {'kind': 'breath', 'level': 66, 'gain': .5}, 'in1': {'kind': 'breath', 'level': 60, 'gain': .5}}}
        self.bank = {'groups': {'water.drip': {'level': 60}, 'step.a': {'level': 60, 'like': 'water.drip'}, 'step.b': {'level': 60, 'stock': [{'player/footsteps/dirt1.wav': 500}]}, 'slide.c.wood': {'level': 60, 'loop': True, 'files': [['b/cs/wood_01']]}}}
        for name in ('v/anna/hum_a01', 'v/anna/hum_n10', 'v/anna/hum_n2', 'v/otto/hum_n1', 'v/airf/in1_1', 't/water.drip/1_1', 't/water.drip/2_1', 'b/cs/wood_01'):
            tone(self.folder / f'{name}.wav', .1, *((440, .5, 1) if name.startswith('b/cs') else (300 + 7 * len(name),)))
        (self.folder / 'alias.json').write_text('{"anna": {"in1": ["hum_n2"]}}')

    def build(self):
        return build_sounds.Build(self.folder, json.loads(json.dumps(self.bank)), self.voices)

    def test_what_goes_where(self):
        files = {path: (archive, loop) for archive, path, _, loop in self.build().files}
        self.assertEqual(files, {'nlsounds/v/anna/hum_01.wav': ('cries', False), 'nlsounds/v/anna/hum_02.wav': ('women', False), 'nlsounds/v/anna/hum_03.wav': ('women', False), 'nlsounds/v/otto/hum_01.wav': ('men', False),
                                 'nlsounds/v/airf/in1_01.wav': ('men', False), 'nlsounds/b/cs/wood_01.wav': ('bodies', True), 'nlsounds/t/water/drip_1_01.wav': ('things', False), 'nlsounds/t/water/drip_2_01.wav': ('things', False)})

    @have_lua
    def test_the_same_clips_give_the_same_tables(self):
        build = self.build()
        with contextlib.redirect_stdout(io.StringIO()):
            build.encode(self.folder / 'cache', 2)
        head, clips = build.voices_lua()
        self.assertIn('parts = 1', head)
        self.assertRegex(clips, r'in1 = \{"100:[^"|]+\|hum_02"\}', 'a clip that serves twice is kept once')
        bank = build.bank_lua()
        self.assertIn('["step.a"] = {a = "things", n = "t/water/drip", ms = {"100", "100"}, level = 60}', bank)
        self.assertIn('["step.b"] = {f = {{"player/footsteps/dirt1.wav"}}, ms = {"500"}, level = 60}', bank)

    def test_what_is_wrong_is_refused(self):
        tone(self.folder / 'v/anna/sing_1.wav')
        with self.assertRaisesRegex(build_sounds.SoundError, 'no such moment'):
            self.build()
        (self.folder / 'v/anna/sing_1.wav').unlink()
        (self.folder / 'alias.json').write_text('{"anna": {"in1": ["nothing"]}}')
        with self.assertRaisesRegex(build_sounds.SoundError, 'alias.json'):
            self.build()
        (self.folder / 'alias.json').unlink()
        self.bank['groups']['water.none'] = {'level': 60}
        with self.assertRaisesRegex(build_sounds.SoundError, 'clips named'):
            self.build()


class PackageTests(unittest.TestCase):
    def test_only_the_archives_that_are_described(self):
        with tempfile.TemporaryDirectory(dir=scratch()) as folder:
            folder = Path(folder)
            (folder / 'a.gma').write_bytes(b'one')
            clips = folder / 'clips.json'
            clips.write_text(json.dumps({'a': {'sha256': package_sounds.sha256(folder / 'a.gma')}}))
            self.assertEqual(package_sounds.find_archives(folder, clips=clips), {'a': folder / 'a.gma'})
            (folder / 'a.gma').write_bytes(b'two')
            with self.assertRaisesRegex(package_content.PackageError, 'another one than clips.json describes'):
                package_sounds.find_archives(folder, clips=clips)
            (folder / 'a.gma').unlink()
            with self.assertRaisesRegex(package_content.PackageError, 'no a.gma'):
                package_sounds.find_archives(folder, clips=clips)

    def test_the_package_has_the_part_and_its_notice(self):
        config = json.loads((REPO / 'tools/workshop.json').read_text(encoding='utf-8'))
        self.assertIn({'name': 'sounds', 'build': 'package_sounds', 'args': ['--addon', 'out/inputs/sounds/nlsounds']}, config['parts'])
        notice = (REPO / 'packages/sounds/licenses/SOUNDS-LICENSE.txt').read_text(encoding='utf-8')
        for words in ('not a sound library', 'NOT under the MIT licence', 'no voice was cloned', 'ElevenLabs'):
            self.assertIn(words, notice)
        guard = (REPO / 'companion/nativeloader/lua/autorun/_nativeloader_guard.lua').read_text(encoding='utf-8')
        for f in sorted((ADDON / 'lua').rglob('*.lua')):
            self.assertIn('\nlua/' + f.relative_to(ADDON / 'lua').as_posix() + '\n', guard, 'the render guard does not know it')

    def test_no_recording_lies_in_the_repository(self):
        listed = subprocess.run(['git', 'ls-files', 'packages/sounds', 'tools/sound'], cwd=REPO, capture_output=True, text=True).stdout.split()
        self.assertEqual([f for f in listed if re.search(r'\.(wav|gma|mp3|ogg|flac)(\.xz)?$', f)], [], 'the user decides whether the recordings may be public: ask, then change this test')


if __name__ == '__main__':
    unittest.main()
