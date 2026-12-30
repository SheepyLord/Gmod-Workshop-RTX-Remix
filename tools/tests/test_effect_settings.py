"""Everything the package draws, plays or moves can be turned off and down by a player who has never seen a console: every setting
of the effects has a control on a page, a text in every language, a default and a way back. See test_effect_settings.py.md."""
from pathlib import Path
import re
import subprocess
import unittest

from test_companion import LUAJIT, REPO

# Settings without a control, and why. Anything new needs a control, or a reason here.
NO_CONTROL = {
    'rtx_water_defaults': 'the version of the defaults the settings were moved to',
    'rtx_water_cleanup_pending': 'work of the native core that a map change interrupted',
    'rtx_water_underwater_camera': 'kept for a comparison: without it the sky seen from below is black',
    'rtx_glass_debris_collide': 'obsolete, read once',
    'rtx_glass_debris_collision_version': 'the version of a settings move',
    'rtx_glass_debris_sounds': 'the old name of rtx_glass_sounds, read once',
    'mmdhl_active_ragdoll_reactions': "the engine's experimental reactions as a number of bits, for tests",
}
# What a page's reset leaves alone on purpose: the switch of the page itself (New effects puts it back), and the above.
# On Hair and Clothing the button leaves the shortcuts alone and whether names are translated online, which is a choice about privacy.
NOT_RESET = {'mmdhl_life', 'mmdhl_realistic_ragdoll', 'mmdhl_damage', 'mmdhl_active_ragdoll', 'mmdhl_translate_names', 'mmdhl_toggle_physics_key',
             'mmdhl_reset_all_key'}
# An older page, walked for the row about spawning: what it shows is checked, not that each of its settings has a row.
OLDER = 'hair'
# The large switches, at the top of the RTX Remix tab.
LARGE = {'rtx_water_effects', 'rtx_water_wet', 'rtx_glass_windows', 'rtx_fluid_enable', 'nativeloader_lit_smoke', 'mmdhl_life', 'mmdhl_life_body_sounds',
         'mmdhl_realistic_ragdoll', 'mmdhl_active_ragdoll', 'mmdhl_damage'}
# The switches that are off for a new player, and why. Everything else that can be switched off comes switched on.
OFF = {
    'mmdhl_realistic_ragdoll_physical_fingers': 'an experiment that waits for the user\'s word',
    'mmdhl_realistic_ragdoll_finger_contact': 'the same experiment, its first try',
    'mmdhl_physical_fingers_view': 'a picture of the fingers\' shapes, for reports',
    'mmdhl_active_ragdoll_face_eeer': "the add-on EEER moving a face that the active ragdoll moves itself",
    'mmdhl_active_ragdoll_debug': 'lines in the console, for reports',
    'rtx_water_custom': "a look of the water of the player's own, instead of the map's",
    'rtx_water_walk': 'standing on the water changes how a map plays',
}
PAGES = {'RTX Water', 'Glass settings', 'Fire, smoke and blood', 'Hair and Clothing', 'Life and Feelings', 'Joints', 'Experimental fingers', 'Bullet holes', 'Active ragdoll', 'New effects'}
CATALOGS = {'water': 'companion/i18n/addons', 'companion': 'companion/i18n', 'glass': 'glass/i18n', 'fluid': 'fluid/i18n'}
PROPERTIES = REPO / 'packages/model-hotloader/mmd_hotloader/resource/localization'


def walk():
    result = subprocess.run([LUAJIT, str(Path(__file__).with_name('effect_settings_harness.lua')), REPO.as_posix()], cwd=REPO,
                            capture_output=True, encoding='utf8', errors='replace', timeout=120)
    if result.returncode or not result.stdout.rstrip().endswith('done'):
        raise AssertionError(result.stdout[-2000:] + result.stderr)
    return [line.split('\t') for line in result.stdout.splitlines()]


def made_with(patches):
    """{option: default} of the renderer's own options (rtx.gmod.*), as the patches in their order leave them."""
    found = {}
    for text in patches:
        for sign, name, option, default in re.findall(r'^([+ -])\s*RTX_OPTION\w*\("(rtx\.gmod[\w.]*)",\s*\w+,\s*(\w+),\s*([^,)]+?)\s*[,)]', text, re.M):
            if sign != '-':
                found[f'{name}.{option}'] = default
    return found


def number(text):
    text = {'true': '1', 'false': '0'}.get(text.strip().lower(), text.strip())
    return float(text[:-1] if text.endswith('f') else text)


def translated(folder):
    """{language: the English texts it has a translation for}"""
    found = {}
    for po in sorted((REPO / folder).glob('*.po')):
        text = po.read_text(encoding='utf-8').replace('\r\n', '\n')
        found[po.stem] = {re.sub(r'\\(.)', r'\1', msgid) for msgid in
                          re.findall(r'^msgid "((?:[^"\\]|\\.)+)"\nmsgstr "(?:[^"\\]|\\.)+"', text, re.M)}
    return found


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class EffectSettingsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        rows = walk()
        cls.settings = {r[2]: r for r in rows if r[0] == 'setting'}
        cls.controls = [r for r in rows if r[0] == 'control']
        cls.resets = {r[1] for r in rows if r[0] == 'reset'}
        cls.kept = {(r[1], r[2]) for r in rows if r[0] == 'kept'}
        cls.renderer = {r[1]: r[2] for r in rows if r[0] == 'renderer'}

    def test_the_walk_sees_the_pages(self):
        self.assertEqual({c[1] for c in self.controls}, PAGES)
        self.assertGreater(len(self.settings), 150)

    def test_every_setting_has_a_control(self):
        without = {name for name, row in self.settings.items() if row[1] != OLDER} - {c[3] for c in self.controls}
        self.assertEqual(without - set(NO_CONTROL), set(), 'no control on any page: add one, or say why not in NO_CONTROL')
        self.assertEqual(set(NO_CONTROL) - without, set(), 'has a control now: take it out of NO_CONTROL')

    def test_every_control_has_a_text_in_every_language(self):
        catalogs = {name: translated(folder) for name, folder in CATALOGS.items()}
        for name, found in catalogs.items():
            self.assertEqual(set(found), {'zh-CN', 'zh-TW', 'ja', 'ko', 'fr', 'ru'}, name)
        keys = {}
        for file in sorted(PROPERTIES.glob('*/mmdhl.properties')):
            pairs = (line.split('=', 1) for line in file.read_text(encoding='utf-8').splitlines() if '=' in line and not line.startswith('#'))
            keys[file.parent.name] = {key.strip() for key, value in pairs if value.strip()}
        self.assertEqual(len(keys), 7)
        for _, page, _, setting, text, *_ in self.controls:
            catalog, _, words = text.partition(':')
            with self.subTest(page=page, setting=setting, text=text):
                self.assertTrue(words.strip(), 'no words')
                if catalog == 'characters':
                    missing = [language for language, there in keys.items() if 'mmdhl.' + words not in there]
                else:
                    missing = [language for language, there in catalogs[catalog].items() if words not in there]
                self.assertEqual(missing, [])

    def test_no_slider_goes_beyond_its_setting(self):
        for _, page, _, name, _, least, most in self.controls:
            setting = self.settings[name]
            if least and setting[4]:
                with self.subTest(page=page, setting=name):
                    self.assertGreaterEqual(float(least), float(setting[4]))
                    self.assertLessEqual(float(most), float(setting[5]))

    def test_every_default_is_a_value_the_setting_can_hold(self):
        for _, _, name, default, least, most in self.settings.values():
            if least and most:
                with self.subTest(setting=name):
                    self.assertTrue(float(least) <= float(default) <= float(most))

    def test_every_page_has_a_way_back_to_all_of_its_defaults(self):
        self.assertEqual(self.resets, PAGES)
        self.assertEqual({name for _, name in self.kept} - set(NO_CONTROL) - NOT_RESET, set(), "the page's reset button does not put this back")

    def test_a_hundred_percent_is_what_the_renderer_is_made_with(self):
        """A page writes the renderer's numbers itself once somebody has touched it: at its default it has to say what the renderer says."""
        self.assertGreaterEqual(len(self.renderer), 16)
        made = made_with(p.read_text(encoding='utf-8', errors='replace') for p in sorted((REPO / 'runtime/patches').glob('*.patch')))
        # (fire and smoke: the renderer's patches with those options come from a branch of their own)
        waiting = {option for option in self.renderer if option.startswith('rtx.gmod.fluid.')} if not any(o.startswith('rtx.gmod.fluid.') for o in made) else set()
        known = set(made) & set(self.renderer)
        if not known:
            self.skipTest('the patches in runtime/ do not have these options yet')
        self.assertEqual(set(self.renderer) - known - waiting, set(), 'the renderer has no such option')
        for option in sorted(known):
            with self.subTest(option=option):
                self.assertAlmostEqual(number(self.renderer[option]), number(made[option]), places=3)

    def test_the_patches_are_read_in_their_order(self):
        old = '+    RTX_OPTION_ARGS("rtx.gmod.water", float, shoreReach, 4.0f,\n+  RTX_OPTION("rtx.gmod.water", bool, foam, true, "help")\n+    RTX_OPTION("rtx.other", bool, foam, false,'
        new = '-    RTX_OPTION_ARGS("rtx.gmod.water", float, shoreReach, 4.0f,\n+    RTX_OPTION_ARGS("rtx.gmod.water", float, shoreReach, 2.0f,\n     RTX_OPTION("rtx.gmod", bool, glassLight, true, "help"),'
        self.assertEqual(made_with([old, new]), {'rtx.gmod.water.shoreReach': '2.0f', 'rtx.gmod.water.foam': 'true', 'rtx.gmod.glassLight': 'true'})
        self.assertEqual([number(v) for v in ('2.0f', 'true', 'False', '1.500')], [2.0, 1.0, 0.0, 1.5])

    def test_one_button_puts_everything_back(self):
        # New effects' button: water, glass, lit smoke, active ragdolls, life, joints, fingers and holes, the pages' own switches among them
        self.assertEqual({name for page, name in self.kept if page == 'New effects'} - set(NO_CONTROL), set())

    def test_a_new_player_has_all_of_it(self):
        self.assertEqual({name for name in LARGE if self.settings[name][3] in ('0', 'game')}, set(), 'a large switch that is off from the start')
        off = {name for name, row in self.settings.items() if row[1] != OLDER and row[3:] == ['0', '0', '1']} - set(NO_CONTROL)
        self.assertEqual(off, set(OFF), 'off from the start: say why in OFF, or switch it on')

    def test_the_large_switches_stand_in_one_place(self):
        self.assertEqual({c[3] for c in self.controls if c[1] == 'New effects' and c[2] == 'check'}, LARGE)


if __name__ == '__main__':
    unittest.main()
