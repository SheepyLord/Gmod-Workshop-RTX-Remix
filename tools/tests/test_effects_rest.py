"""What the effects leave running while nothing happens. See test_effects_rest.py.md."""
import re
import unittest
from collections import defaultdict
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
HOTLOADER = REPO / 'packages/model-hotloader/mmd_hotloader/lua'
PARTS = {
    'water': (REPO / 'packages/fixes/garrysmod/garrysmod/addons/rtx_water/lua', r'.'),
    'glass': (REPO / 'glass/addon/lua', r'.'),
    'fluid': (REPO / 'fluid/addon/lua', r'.'),
    'sounds': (REPO / 'packages/sounds', r'.'),
    'companion': (REPO / 'companion/nativeloader/lua', r'(nativeloader_effects|renderer_options|remix_defaults)'),
    'characters': (HOTLOADER, r'(life|anatomy|damage|secondary_water|active|hands|actors)'),
}
# What the game calls for every frame, every tick, every pair of touching things or every sound.
OFTEN = set("""Think Tick PreRender PostRender RenderScene CalcView CreateMove StartCommand SetupMove Move FinishMove PlayerTick PlayerPostThink
    HUDPaint HUDPaintBackground PostDrawHUD PreDrawOpaqueRenderables PostDrawOpaqueRenderables PreDrawTranslucentRenderables PostDrawTranslucentRenderables
    PreDrawEffects PostDrawEffects PreDrawViewModel PostDrawViewModel RenderScreenspaceEffects PrePlayerDraw PostPlayerDraw UpdateAnimation
    CalcMainActivity InputMouseApply ShouldCollide EntityEmitSound""".split())
# What may stay all the time, and why that costs nothing a player could measure.
STAYS = {
    ('water', 'ShouldCollide', 'RTXWater_Stand'): 'asked only about bodies that wear the mark of standing on water, and nobody else wears it',
    ('characters', 'Think', 'MMDHL.SelectRegisteredPlayer'): 'waits for the player\'s own model once and takes itself down',
    ('characters', 'timer', 'MMDHL.PlayerModelOwnership'): 'older than the effects; one look a second at who wears an imported model',
    ('glass', 'Think', 'NLGlass.Debris'): 'returns while no piece lies about',
    ('glass', 'PostDrawTranslucentRenderables', 'NLGlass.Debris'): 'returns while no piece lies about',
    ('glass', 'SetupMove', 'NLGlass.Touch'): 'on servers only; looks at the player\'s speed first',
}
NAME = re.compile(r"""["']([^"']+)["']""")


def code(path):
    """The file without its comments."""
    text = re.sub(r'--\[\[.*?\]\]', '', path.read_text(encoding='utf-8', errors='replace'), flags=re.S)
    return '\n'.join('' if line.lstrip().startswith('--') else line for line in text.splitlines())


def named(text):
    match = NAME.fullmatch(text.strip())
    return match.group(1) if match else None


def look(files):
    """What the files hang up for good and what they take down: {(event, name): files}, {(event, name)}, for hooks and endless timers."""
    up, down = defaultdict(set), set()
    for path in files:
        text = code(path)
        for event, name in re.findall(r'hook\.Add\(\s*([^,]+),\s*([^,]+),', text):
            if named(event) in OFTEN and named(name):
                up[named(event), named(name)].add(path.name)
        for event, name in re.findall(r'hook\.Remove\(\s*([^,]+),\s*([^)]+)\)', text):
            # (a loop over events takes down every event of that name)
            down.add((named(event) or '*', named(name)))
        for name, times in re.findall(r'timer\.Create\(\s*([^,]+),\s*[^,]+,\s*([^,]+),', text):
            if named(name) and times.strip() == '0':
                up['timer', named(name)].add(path.name)
        for name in re.findall(r'timer\.(?:Remove|Stop|Pause)\(\s*([^)]+)\)', text):
            down.add(('timer', named(name)))
    return up, down


def part(name):
    folder, wanted = PARTS[name]
    return [path for path in sorted(folder.rglob('*.lua')) if re.match(wanted, path.name)]


class EffectsAtRestTests(unittest.TestCase):
    def left(self, name):
        up, down = look(part(name))
        return {key: files for key, files in up.items() if key not in down and ('*', key[1]) not in down}

    def test_every_part_is_there(self):
        for name in PARTS:
            with self.subTest(part=name):
                self.assertTrue(part(name), f'no Lua of {name} found: has it moved?')

    def test_whatever_runs_again_and_again_can_be_taken_down(self):
        for name in PARTS:
            for (event, hook), files in sorted(self.left(name).items()):
                with self.subTest(part=name, event=event, name=hook):
                    self.assertIn((name, event, hook), STAYS,
                                  f'{", ".join(sorted(files))} hangs {hook} on {event} and never takes it down. An effect costs nothing while it is not needed: '
                                  f'hang it up with the first body, pane or drop and take it down with the last, or say in STAYS why it may stay.')

    def test_the_list_of_what_stays_is_true(self):
        for (name, event, hook), why in STAYS.items():
            with self.subTest(part=name, event=event, name=hook):
                self.assertIn((event, hook), self.left(name), 'it is taken down today, or gone: strike it from the list')
                self.assertGreater(len(why), 10)

    def test_the_reader_sees_what_it_should(self):
        import tempfile
        with tempfile.TemporaryDirectory(dir=REPO / 'out' if (REPO / 'out').is_dir() else None) as folder:
            path = Path(folder) / 'probe.lua'
            path.write_text('hook.Add("Think", "A", f)\nhook.Add("Think", "B", f)\nhook.Remove("Think", "B")\n-- hook.Add("Think", "C", f)\n--[[ hook.Add("Tick", "D", f) ]]\n'
                            "timer.Create('T', 1, 0, f)\ntimer.Create('U', 1, 1, f)\nhook.Add('InitPostEntity', 'E', f)\nhook.Add('Tick', 'F', f) for _, e in ipairs(t) do hook.Remove(e, 'F') end\n", encoding='utf-8')
            up, down = look([path])
        self.assertEqual(set(up), {('Think', 'A'), ('Think', 'B'), ('timer', 'T'), ('Tick', 'F')})
        self.assertEqual(down, {('Think', 'B'), ('*', 'F')})


if __name__ == '__main__':
    unittest.main()
