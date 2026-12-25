"""ADR 0206: the companion's clean-up of RTX a removed loader left, and the RTX-start gates (LuaJIT harness); ADR 0395:
the gates of every add-on of the RTX package, its entities, weapons and tools included."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
HARNESS = Path(__file__).with_name('leftovers_harness.lua')
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)
COMPANION = REPO / 'companion/nativeloader/lua/autorun'
FIXES = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/autorun'
COMPANION_GATE = 'if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end'
FIXES_GATE = 'if not (NATIVELOADER_VERIFIED_MULTIPLAYER or NativeLoaderRTXStart and NativeLoaderRTXStart()) then return end'
# The file that answers, the two render-guard files that were RTX-only already, the clean-up itself and the window that
# says RTX was left in the game without its loader (ADR 0235; test_leftovers_popup.py checks its own gate).
UNGATED = {'!!!!nativeloader_engine_guard.lua', '_nativeloader_guard.lua', '_nativeloader_effect_categories.lua',
           'nativeloader_leftovers.lua', 'nativeloader_leftovers_popup.lua'}


def first_code_line(path):
    for line in path.read_text(encoding='utf-8').splitlines():
        stripped = line.strip()
        if stripped and not stripped.startswith('--'):
            return stripped
    return ''


DEBUG = REPO / 'packages/fixes/source/debug/addon/lua/autorun/client/rtx_debug.lua'
LOAD_ACCEL = REPO / 'fs_accel/addon/lua/autorun/!!!!!nlloadaccel.lua'
FIXES_ADDONS = REPO / 'packages/fixes/garrysmod/garrysmod/addons'
RETIRED = {'glass-rewrite-remix', 'niknaks'}  # tools/package_fixes.py's RETIRED_ADDONS, never packaged
CLASS_GATE = {
    'ENT': 'if NativeLoaderRTXStart and not NativeLoaderRTXStart() then '
           'ENT.Type = "anim" ENT.Base = "base_anim" ENT.NativeLoaderStandDown = true return end',
    'SWEP': 'if NativeLoaderRTXStart and not NativeLoaderRTXStart() then SWEP.NativeLoaderStandDown = true return end',
    'TOOL': 'if NativeLoaderRTXStart and not NativeLoaderRTXStart() then TOOL.NativeLoaderStandDown = true return end',
}
# The RTX fixes' lamp and light stand in for Sandbox's classes of the same name, whose files theirs shadow: without RTX
# they run Sandbox's own file instead (seen in the PoC: with a marked copy there was no lamp or light class at all).
SANDBOX_CLASSES = {'gmod_lamp', 'gmod_light'}
SANDBOX_GATE = ('if NativeLoaderRTXStart and not NativeLoaderRTXStart() then '
                'include("sandbox/entities/entities/{}.lua") return end')


def package_addons():
    """ADR 0395: every add-on folder the RTX package deploys, as (source folder, its autoruns' gate, the files the
    packager puts in its place or adds to it): the RTX fixes' (the gate of remixbinary, which the verified
    multiplayer initializer passes) and every other part's (the companion's gate), as tools/workshop.json lists them."""
    out = []
    for folder in sorted(FIXES_ADDONS.iterdir()):
        if folder.is_dir() and folder.name.lower() not in RETIRED:
            out.append((folder, FIXES_GATE, {}))
    out.append((REPO / 'packages/fixes/source/debug/addon', FIXES_GATE, {}))
    workshop = json.loads((REPO / 'tools/workshop.json').read_text(encoding='utf-8'))
    for part in workshop['parts']:
        args = part.get('args', [])
        sources, placed = {}, {}
        for i, arg in enumerate(args):
            if arg == '--addon':
                source = args[i + 1]
                sources[Path(source).name] = source
            elif arg == '--addon-as':
                sources[args[i + 1]] = args[i + 2]
            elif arg in ('--addon-file', '--add-to-addon'):
                placed[args[i + 1]] = args[i + 2]
        for name, source in sources.items():
            if source.startswith('out/inputs/'):
                source = 'packages/' + source[len('out/inputs/'):]
            files = {target.split('/', 1)[1]: REPO / given for target, given in placed.items()
                     if target.split('/', 1)[0] == name}
            out.append((REPO / source, COMPANION_GATE, files))
    return out


def deployed(folder, extra):
    """The add-on's Lua as deployed: its own files, with what the packager puts in their place or adds."""
    files = {p.relative_to(folder).as_posix(): p for p in folder.rglob('*.lua') if p.is_file()} if folder.is_dir() else {}
    files.update({rel: path for rel, path in extra.items() if rel.endswith('.lua')})
    return files


def entry_kind(rel):
    """The kind of class whose entry file rel is (ENT, SWEP, TOOL), or None; GMod runs these files by itself."""
    parts = rel.split('/')
    if parts[:4] == ['lua', 'weapons', 'gmod_tool', 'stools'] and len(parts) == 5:
        return 'TOOL'
    for top, kind in (('entities', 'ENT'), ('weapons', 'SWEP')):
        if parts[:2] == ['lua', top] and parts[2:3] != ['gmod_tool']:
            if len(parts) == 3:
                return kind
            if len(parts) == 4 and parts[3] in ('init.lua', 'cl_init.lua'):
                return kind
    return None


def gated():
    files = [(path, COMPANION_GATE) for path in sorted(COMPANION.rglob('*.lua')) if path.name not in UNGATED]
    files += [(path, FIXES_GATE) for path in sorted(FIXES.glob('*.lua'))]
    files.append((DEBUG, FIXES_GATE))  # the fixes' debug add-on, which loads its own module (seen on the PoC)
    # ADR 0395: every other add-on of the package, its autoruns and the entry files of its classes
    seen = {path for path, _ in files}
    for folder, gate, extra in package_addons():
        for rel, path in sorted(deployed(folder, extra).items()):
            if path in seen or path == LOAD_ACCEL or path.parent.parent == COMPANION or path.parent == COMPANION:
                continue
            if re.fullmatch(r'lua/autorun/(client/|server/)?[^/]+\.lua', rel):
                files.append((path, gate))
                seen.add(path)
            elif entry_kind(rel):
                cls = rel.split('/')[2].removesuffix('.lua')
                if entry_kind(rel) == 'ENT' and cls in SANDBOX_CLASSES and folder.name == 'remixbinary':
                    files.append((path, SANDBOX_GATE.format(cls)))
                else:
                    files.append((path, CLASS_GATE[entry_kind(rel)]))
                seen.add(path)
    return files


def gate_kind(gate):
    """What the LuaJIT harness checks for a gate: autorun, ENT, SWEP, TOOL or sandbox:<class>."""
    for kind, class_gate in CLASS_GATE.items():
        if gate == class_gate:
            return kind
    for cls in SANDBOX_CLASSES:
        if gate == SANDBOX_GATE.format(cls):
            return 'sandbox:' + cls
    return 'autorun'


class GateSourceTests(unittest.TestCase):
    def test_every_companion_and_fixes_autorun_starts_with_its_gate(self):
        files = gated()
        self.assertGreater(len(files), 80)
        for path, gate in files:
            with self.subTest(path=path.relative_to(REPO).as_posix()):
                self.assertEqual(first_code_line(path), gate)

    def test_a_host_with_rtx_sends_sandboxs_own_lamp_and_light(self):
        # ADR 0561: a guest without RTX includes them; on a host with RTX they never run and so never send themselves.
        for cls in sorted(SANDBOX_CLASSES):
            text = (FIXES / '../entities' / (cls + '.lua')).read_text(encoding='utf-8')
            sends = 'AddCSLuaFile("sandbox/entities/entities/%s.lua")' % cls
            self.assertEqual(text.count(sends), 1, cls)
            self.assertLess(text.index('\nAddCSLuaFile()'), text.index(sends), cls)

    def test_the_answer_is_set_before_the_engine_guard_stops_outside_rtx(self):
        text = (COMPANION / '!!!!nativeloader_engine_guard.lua').read_text(encoding='utf-8')
        answer = text.find('NativeLoaderRTXStart = function() return isRTXStart end')
        stop = text.find('\nif not isRTXStart then\n')
        self.assertGreater(answer, 0)
        self.assertGreater(stop, answer)
        # ADR 0395: before it stops, it keeps the package's marked classes out of the game, and nothing else
        block = text[stop:text.find('\n    return\nend\n', stop)]
        for event in ('PreRegisterSENT', 'PreRegisterSWEP', 'PreRegisterTOOL'):
            self.assertIn(f'hook.Add("{event}", "nativeloader_stand_down", standDown)', block)
        self.assertIn('rawget(t, "NativeLoaderStandDown") == true then return false end', block)
        self.assertNotIn('require', block)
        self.assertLess(text.find('if NativeLoaderEngineGuardAutorun then return end'), answer)
        # It sorts before every other autorun of the package, the RTX fixes' included.
        names = [p.name for p in COMPANION.glob('*.lua')] + [p.name for p in FIXES.glob('*.lua')]
        self.assertEqual(min(n for n in names if n != '!!!!!nlloadaccel.lua'), '!!!!nativeloader_engine_guard.lua')

    def test_the_load_accelerator_decides_for_itself_before_its_module(self):
        # It sorts before the companion's answer, so it carries the same decision; no convar or module before it.
        # The decision is the file's first top-level do ... end block: the RTX decision, then (ADR 0318) the one other
        # way in, the loader's verified grant. Nothing of the add-on comes before the block ends.
        text = LOAD_ACCEL.read_text(encoding='utf-8')
        start = text.find('\ndo\n')
        end = text.find('\nend\n', start)
        self.assertGreater(start, 0)
        self.assertGreater(end, start)
        block = text[start:end]
        decision = block.find('if not rtx then')
        self.assertGreater(decision, 0)
        self.assertIn('native-loader/rtx-session.txt', block[:decision])
        self.assertIn('\'\\n"activation":{"outcome":"active"\'', block[:decision])
        for later in ('CreateConVar(', 'require, "nlfsaccel"'):
            self.assertEqual(text.find(later, 0, start), -1, later)
            self.assertGreater(text.find(later), end, later)
        # Not RTX: every check of the grant returns when it fails, and the grant's checks come after the RTX decision.
        grant = block[decision:]
        for check in ('"accelerator-without-rtx"', 'report.activation.outcome ~= "inactive"',
                      '"native-loader/status.json/" .. marker'):
            self.assertIn(check, grant, check)
            self.assertNotIn(check, block[:decision], check)
        lines = [line.strip() for line in grant.splitlines()[1:] if line.strip() and not line.strip().startswith('--')]
        self.assertEqual(lines[-1], 'end', 'the not-RTX branch closes the block')
        ifs = [line for line in lines if line.startswith('if ') or line.startswith('or ')]
        self.assertTrue(ifs)
        # Every condition of the branch ends in "then return end" (a condition may run over several lines).
        conditions = re.findall(r'\n\s*if (.*?) then(.*?)\n', grant[grant.find('\n'):], re.S)
        self.assertTrue(conditions)
        for condition, action in conditions:
            if 'not capable' in condition or 'not parsed' in condition or 'not born' in condition or \
                    'not listed' in condition:
                self.assertEqual(action.strip(), 'return end', condition)
        # The only statements of the branch outside those guards set up what the guards test (no other way through).
        guarded = [line for line in lines if not line.startswith(('if ', 'or ', 'local ', 'for ', 'end', 'capable',
                                                                       '--'))]
        self.assertEqual(guarded, [], guarded)

    def test_the_clean_up_is_not_sent_to_clients_and_loads_no_module_in_rtx_or_with_the_loader(self):
        text = (COMPANION / 'server/nativeloader_leftovers.lua').read_text(encoding='utf-8')
        self.assertNotIn('AddCSLuaFile', text)
        self.assertLess(text.find('NativeLoaderRTXStart()'), text.find('require'))
        # either of the loader's files keeps the package in the game (ADR 0308, ADR 0459)
        for loader in ('"bin/win64/winmm.dll"', '"bin/win64/wsock32.dll"', 'pcall(file.Exists, name, "BASE_PATH")'):
            self.assertIn(loader, text)
            self.assertLess(text.find(loader), text.find('require'), loader)
        self.assertTrue(re.search(r'hook\.Add\("Initialize", "nativeloader_leftovers"', text))


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class GateRunTests(unittest.TestCase):
    def test_outside_rtx_each_file_returns_before_touching_anything(self):
        for path, gate in gated():
            kind = gate_kind(gate)
            for rtx in ('no', 'yes'):
                with self.subTest(path=path.relative_to(REPO).as_posix(), rtx=rtx):
                    done = subprocess.run([LUAJIT, str(HARNESS), str(REPO), 'gate', str(path), rtx, kind],
                                          capture_output=True, text=True, timeout=20)
                    self.assertEqual(done.returncode, 0, done.stdout + done.stderr)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class TriggerTests(unittest.TestCase):
    def run_case(self, scenario):
        done = subprocess.run([LUAJIT, str(HARNESS), str(REPO), 'trigger', scenario],
                              capture_output=True, text=True, timeout=20, encoding='utf-8')
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('PASS ' + scenario, done.stdout)

    def test_nothing_in_an_rtx_start(self):
        self.run_case('rtx-start')

    def test_nothing_on_a_dedicated_server(self):
        self.run_case('dedicated')

    def test_no_module_is_loaded_while_the_loader_is_installed(self):
        self.run_case('loader-installed')

    def test_the_loaders_second_file_alone_keeps_the_package_in_the_game(self):
        self.run_case('loader-installed-wsock32')

    def test_without_the_module_nothing_happens(self):
        self.run_case('no-module')

    def test_the_modules_no_is_silent(self):
        self.run_case('not-needed')

    def test_an_error_in_the_module_call_is_contained(self):
        self.run_case('module-error')

    def test_a_refusal_is_only_logged(self):
        self.run_case('refused')

    def test_a_removal_restores_the_settings_and_tells_the_player(self):
        self.run_case('removed')

    def test_the_notice_is_in_the_players_language(self):
        self.run_case('french')

    def test_a_partial_removal_lists_what_stayed(self):
        self.run_case('partly')


if __name__ == '__main__':
    unittest.main()
