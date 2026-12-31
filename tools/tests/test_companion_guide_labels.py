"""What the RTX Remix guide tells people to click exists. Every label and every path (A > B > C) that its page of things to try and
its sections about the Remix settings, water, glass and imported characters name stands in the add-ons' own texts, and in each
language the guide calls it what the add-on's page calls it there. See test_companion_guide_labels.py.md."""
import re
import subprocess
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import companion_i18n  # noqa: E402
from test_companion import LUAJIT, REPO  # noqa: E402

PAGES = REPO / 'companion' / 'nativeloader' / 'lua' / 'nativeloader' / 'guide_pages.lua'
HOTLOADER = REPO / 'packages' / 'model-hotloader' / 'mmd_hotloader' / 'resource' / 'localization'
CATALOGS = {'companion': REPO / 'companion' / 'i18n', 'addons': REPO / 'companion' / 'i18n' / 'addons', 'glass': REPO / 'glass' / 'i18n',
            'fluid': REPO / 'fluid' / 'i18n'}
LANGUAGES = tuple(companion_i18n.LANGUAGES)

# Which parts of the guide are looked at: a page and its sections (None: all of them). A question of Troubleshooting is found by a label in it.
SCOPE = {'try': None, 'tab': {'water', 'remix'}, 'characters': {'import', 'spawn', 'life', 'active', 'body'}}

# Label -> where its page has it: a catalog, or the key of the Model Hotloader's phrase (one English word can be two phrases there).
COMPANION = ('Start here', 'New effects', 'Everything back to how it came', 'Sky and weather', 'Water and glass', 'Rendering', 'Things to try', 'Characters', 'Performance and memory',
             'Remix settings', 'Common Remix settings', 'RTX path tracing', 'Map renderer', 'Vanilla (Source)', 'Upscaler', 'Quality', 'Frame generation',
             'Reset Source settings', 'Clear RTX overrides', 'Reapply these overrides at every launch', '(leave to Remix)', 'Sky brightness', 'Fog',
             'Post-processing', 'The Remix menu (Alt+X)')
ADDONS = ('RTX Water', 'Enable RTX Water', 'Water effects', 'Wet things', 'Foam, mist and bubbles', 'Sunlight in the water', 'Water type', 'Waves', 'Waves from players, NPCs and objects', 'Auto (map default)', 'Light in the water (%)', 'How lively the water is', 'Gentle',
          'Natural', 'Wild', 'Stand on the water', 'Stand and walk on the water yourself')
GLASS = ('Glass settings', 'Glass left in the frame (%)', 'A touch knocks loose glass out', 'Map windows', 'Automatic', 'Spawned glass', 'Glass pane', 'Glass strength', 'Show cracks', 'Blasts break windows farther away',
         'Shard size', 'Player break speed', 'Debris lifetime', 'Debris budget', 'Glass crumbs and glitter', 'Sounds of glass (%)', "The game's own windows", 'Clear broken glass',
         'Glass & Optics', 'Magnifying glass')
FLUID = ('Fire, smoke and blood',)
PHRASES = {
    'External Models': 'common.external_models', 'Import Character Models': 'ui.import_characters', 'Physics & Performance': 'ui.tab.physics',
    'Spawn Ragdoll': 'ui.spawn.ragdoll', 'Spawn Friendly NPC': 'ui.spawn.friendly_npc', 'Spawn Hostile NPC': 'ui.spawn.hostile_npc',
    'Use as Player Model': 'ui.spawn.player_model', 'Life and Feelings': 'physics.subtab.life', 'Bullet holes': 'physics.subtab.damage',
    'Dynamic Ragdoll Collision Joint': 'physics.subtab.ragdoll', 'Bring characters to life': 'life.enable', 'The character in front of you': 'life.this',
    'How they feel': 'life.feel', 'Ragdolls use their muscles': 'life.muscles', 'A ragdoll you spawn is': 'life.ragdoll_state',
    'How loud they are': 'life.sound', 'Voice': 'life.voice', 'Temper': 'life.temper', 'Greet': 'life.try.greet', 'Startle': 'life.try.startle',
    'Comfort': 'life.try.calm', 'Character': 'life.menu', 'State': 'life.menu.state', 'Physics': 'life.menu.physics',
    'Behaviour': 'life.menu.behaviour', 'Sleep': 'life.menu.sleep', 'Wake': 'life.menu.wake', 'Faint now': 'life.menu.faint',
    'Passive now': 'life.menu.passive', 'Fully kill now': 'life.menu.kill', 'Make lifeless': 'life.menu.lifeless',
    'Contact sound': 'life.menu.falls', 'Temperament': 'life.menu.temper', 'Stand up': 'life.menu.stand',
    'Use dynamic ragdoll joints': 'anatomy.enable', 'Limpness': 'anatomy.limpness', 'Let shots tear holes in imported characters': 'damage.enable',
    'Show holes on this computer': 'damage.show', 'Clear all holes': 'damage.clear_all',
    'Dynamic Active Ragdoll': 'physics.subtab.active', 'Use active ragdolls': 'active.enable', 'After a deadly hit': 'life.after', 'Under water': 'life.water',
    'Bring to life': 'life.menu.alive', 'Put down': 'active.property.rest',
    'Lifeless': 'life.state.lifeless', 'Awake': 'life.state.awake', 'Asleep': 'life.state.asleep',
    'Face Poser': 'editor.faceposer', 'Resume live expressions': 'faceposer.resume',
}
# The game's own words, in the order of LANGUAGES, from its resource/localization (spawnmenu, entities and main menu .properties).
GAME = {
    'Weapons': ('武器', '武器', '武器', '무기', 'Armes', 'Оружие'),
    'Entities': ('实体', '實體', 'エンティティ', '엔티티', 'Entités', 'Энтити'),
    'Camera': ('摄像机', '攝影機', 'カメラ', '카메라', 'Caméra', 'Камера'),
    'NPCs': ('NPC', 'NPC', 'NPC', 'NPC', 'PNJ', 'НИПы'),
    'Weapon Override': ('覆盖武器', '武器覆寫', '武器のオーバーライド', '무기 변경', 'Arme de substitution', 'Выбор оружия'),
    'None': ('无', '無音效', '無し', '없음', 'Aucun', 'Ничего'),
}
# Names nobody translates, a label with a gap, and what stands in a path without being a label.
NAMES = ("Garry's Mod", 'RTX Remix', 'RTX', 'Remix', 'Source', 'Alt+X', 'Set ... here', 'Linlong', 'Glass Rewrite', 'NPC')
KEYS = {'C', 'E', 'F', 'Q'}
PATH_WORDS = {'RTX Remix tab'}
# How the legends of the pictures begin that describe something else than the control beside their number.
DESCRIBED = {'For a ragdoll', 'Untick an effect that you do not like. They stand in the order of what they cost', "The water's own waves",
             'Splashes', 'Click these two to unfold them', 'Spawn it'}

EXTRACT = r'''
local pages = dofile(arg[1]).pages
local function out(page, section, kind, text) io.write(page, "\31", section, "\31", kind, "\31", text, "\30") end
for _, page in ipairs(pages) do
  local section = ""
  out(page.id, "", "title", page.title)
  for _, item in ipairs(page.items) do
    local kind, from, to = item[1], 2, #item
    if kind == "h" then section = item.id or "" end
    if kind == "image" then from = 3 elseif kind == "code" then to = 1 elseif kind == "button" or kind == "link" then to = 2 end
    for i = from, to do out(page.id, section, kind, type(item[i]) == "table" and item[i][1] or item[i]) end
  end
end
'''


def phrases(language):
    """The Model Hotloader's phrases of a language by key."""
    lines = (HOTLOADER / language / 'mmdhl.properties').read_text(encoding='utf-8-sig').splitlines()
    pairs = (line.split('=', 1) for line in lines if '=' in line and not line.startswith('#'))
    return {key.strip(): value.strip() for key, value in pairs}


def catalog(kind, language):
    return {e['msgid']: e['msgstr'] for e in companion_i18n.read_po(str(CATALOGS[kind] / f'{language}.po')) if e['msgid']}


def bare(text):
    """A label as a sentence names it: without the unit or the hint in brackets at its end, unless that is all that tells it apart."""
    return re.sub(r'\s*[(（][^()（）]*[)）]$', '', text)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class CompanionGuideLabelTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        done = subprocess.run([LUAJIT, '-', str(PAGES)], input=EXTRACT.encode(), capture_output=True, timeout=30, check=True)
        cls.texts = [tuple(row.split('\x1f')) for row in done.stdout.decode('utf-8').split('\x1e') if row]
        english = phrases('en')
        cls.english = {label: bare(english.get('mmdhl.' + key, '')) for label, key in PHRASES.items()}
        cls.labels = {}  # label -> its translation in each language
        for at, language in enumerate(LANGUAGES):
            own = phrases(language.lower())
            tables = {kind: catalog(kind, language) for kind in CATALOGS}
            for kind, labels in (('companion', COMPANION), ('addons', ADDONS), ('glass', GLASS), ('fluid', FLUID)):
                for label in labels:
                    found = tables[kind].get(label)
                    if found is None:  # the page says more than the guide: "Debris lifetime (s; 0 = until cleanup)"
                        found = next((bare(said) for text, said in tables[kind].items() if bare(text) == label), None)
                    cls.labels.setdefault(label, {})[language] = found
            for label, key in PHRASES.items():
                cls.labels.setdefault(label, {})[language] = bare(own.get('mmdhl.' + key, ''))
            for label, words in GAME.items():
                cls.labels.setdefault(label, {})[language] = words[at]
        # With Life disabled the standalone balance controller keeps its original label.
        cls.fallback = {lang: phrases(lang.lower())['mmdhl.active.property.wake'] for lang in ('en', *LANGUAGES)}
        cls.guide = {language: catalog('companion', language) for language in LANGUAGES}
        # The longest first: "Life and Feelings" is not "Life", "Spawned glass" not "Spawn".
        cls.pattern = re.compile('|'.join(r'(?<!\w)' + re.escape(label) + r'(?!\w)' for label in sorted(cls.labels, key=len, reverse=True)))

    def looked_at(self):
        for page, section, kind, text in self.texts:
            if page in SCOPE and (SCOPE[page] is None or section in SCOPE[page]) or page == 'troubleshooting' and re.search('Life and Feelings|Bullet holes|Dynamic Active Ragdoll', text):
                yield page, section, kind, text

    def test_every_label_stands_in_the_add_ons_texts(self):
        self.assertEqual(self.fallback['en'], 'Bring to life')
        self.assertTrue(all(self.fallback.values()))
        for label, said in self.english.items():
            self.assertEqual(said, label, f"the Model Hotloader's {PHRASES[label]} says {said!r}")
        for label, translations in self.labels.items():
            for language, text in translations.items():
                self.assertTrue(text, f'{label!r} is in no catalog of {language}')

    def test_the_guide_names_no_label_this_list_does_not_know(self):
        # A capital letter within a sentence is a label, a name or a key.
        for page, section, kind, text in self.looked_at():
            rest = self.pattern.sub('\0', text)
            for name in NAMES:
                rest = re.sub(r'(?<!\w)' + re.escape(name) + r'(?!\w)', '\0', rest)
            words = set(re.findall(r"(?<![.!?:] )(?<!^)(?<!\w)[A-Z][\w'-]*", rest)) - KEYS
            self.assertFalse(words, f'{page}.{section}: {sorted(words)} in {text!r}')

    def test_a_legend_names_the_control_beside_its_number(self):
        # "Fog: Remix's fog presets, ...": the words before the colon are what the player looks for on the page.
        for page, section, kind, text in self.looked_at():
            begins = text.split(': ', 1)[0]
            if kind == 'image' and begins != text and begins not in DESCRIBED:
                self.assertTrue(self.pattern.search(begins), f'{page}.{section}: no page has {begins!r}')

    def test_every_path_is_made_of_labels(self):
        for page, section, kind, text in self.looked_at():
            # A comma ends a path, but not one within a label ("Fire, smoke and blood").
            text = self.pattern.sub(lambda label: label.group().replace(',', '\0'), text)
            for path in re.findall(r"[^.:,;()]*(?: > [^.:,;()]*)+", text):
                steps = [step.strip().replace('\0', ',') for step in path.split(' > ')]
                for number, step in enumerate(steps):
                    # The first step may end a sentence's words, the last begin them: "choose NPCs > Weapon Override > None and ...".
                    known = step in self.labels or step in PATH_WORDS or step in NAMES
                    if not known and number == 0:
                        known = any(step.endswith(' ' + label) for label in (*self.labels, *PATH_WORDS))
                    if not known and number == len(steps) - 1:
                        known = any(step.startswith(label + ' ') for label in self.labels)
                    self.assertTrue(known, f'{page}.{section}: the path {path.strip()!r} has no label {step!r}')

    def test_each_translation_calls_a_label_what_its_page_calls_it(self):
        for page, section, kind, text in self.looked_at():
            for label in dict.fromkeys(self.pattern.findall(text)):
                if text == label or label == 'Characters' and page != 'troubleshooting':
                    continue  # the title itself; "Characters: ..." begins a line of a list
                for language in LANGUAGES:
                    said, want = self.guide[language].get(text), self.labels[label][language]
                    if said:  # an untranslated text is test_companion_i18n's matter
                        with self.subTest(language=language, label=label, text=text[:80]):
                            self.assertIn(want.casefold(), said.casefold(), f'{page}.{section}: {label!r} is {want!r} on its page')


if __name__ == '__main__':
    unittest.main()
