"""The Lua companion (companion/nativeloader) under LuaJIT, with the GMod functions it uses mocked:
the console summary, and M6's restart notice for a Workshop package Steam has updated since start-up.
Skipped when LuaJIT is not installed."""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
COMPANION = REPO / 'companion' / 'nativeloader' / 'lua' / 'autorun' / 'client' / 'nativeloader.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe']
                                          if p.is_file()), None)


def lua_value(value):
    if value is None:
        return 'nil'
    if isinstance(value, bool):
        return 'true' if value else 'false'
    if isinstance(value, (int, float)):
        return repr(value)
    if isinstance(value, str):
        return '"' + (value.replace('\\', '\\\\').replace('"', '\\"')
                      .replace('\n', '\\n').replace('\r', '\\r').replace('\t', '\\t')) + '"'
    if isinstance(value, list):
        return '{' + ','.join(lua_value(v) for v in value) + '}'
    return '{' + ','.join('[' + lua_value(k) + ']=' + lua_value(v) for k, v in value.items()) + '}'


HARNESS = r'''
CLIENT = true
local out, notices = {}, {}
function MsgN(text) out[#out + 1] = text end
local files = FILES
file = { Exists = function(path) return files[path] ~= nil end, Read = function(path) return files[path] end }
util = { JSONToTable = function(text) return TABLES[text] end }
steamworks = { FileInfo = function(id, callback) callback(WORKSHOP[id]) end }
notification = { AddLegacy = function(text) notices[#notices + 1] = text end }
NOTIFY_HINT = 3
timer = { Create = function() end, Simple = function() end }
local status_command
concommand = { Add = function(name, callback) if name == "nativeloader_status" then status_command = callback end end }
hook = { Add = function() end }
istable = function(value) return type(value) == "table" end
isfunction = function(value) return type(value) == "function" end
if API then RemixLight = { CreateSphere = function() end }; RemixConfig = {} end
dofile(COMPANION)
if LATER then
    files["native-loader/session.json"] = LATER
    status_command()
end
for _, line in ipairs(out) do print("OUT " .. line) end
for _, line in ipairs(notices) do print("NOTICE " .. line) end
'''


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class CompanionTests(unittest.TestCase):
    def run_companion(self, status, workshop, api=False, session=None, later=None):
        text = json.dumps(status)
        files, tables = {'native-loader/status.json': text}, {text: status}
        if session is not None:
            files['native-loader/session.json'] = json.dumps(session)
            tables[files['native-loader/session.json']] = session
        if later is not None:
            tables[json.dumps(later)] = later
        with tempfile.TemporaryDirectory(dir=REPO / 'out' / 'tmp') as scratch:
            script = Path(scratch) / 'harness.lua'
            script.write_text('FILES = ' + lua_value(files) + '\n'
                              'TABLES = ' + lua_value(tables) + '\n'
                              'WORKSHOP = ' + lua_value(workshop) + '\n'
                              'LATER = ' + lua_value(json.dumps(later) if later is not None else None) + '\n'
                              'API = ' + lua_value(api) + '\n'
                              'COMPANION = ' + lua_value(str(COMPANION)) + '\n' + HARNESS, encoding='utf-8')
            done = subprocess.run([LUAJIT, str(script)], capture_output=True, text=True, timeout=30)
        self.assertEqual(done.returncode, 0, done.stderr)
        return done.stdout.splitlines()

    def status(self, packages):
        return {'schema': 1, 'loader_version': '0.2.0', 'utc': '2099-01-01T00:00:00.000Z', 'process_id': 1,
                'deployment': {'outcome': 'unchanged', 'generation': 2}, 'activation': {'outcome': 'active', 'reason': 'runtime x'},
                'session': {'cvars': 2, 'cvars_exec': 'nativeloader_session.cfg', 'recorded': 1, 'notes': []},
                'packages': packages, 'errors': []}

    def test_a_newer_workshop_version_asks_for_a_restart_once(self):
        lines = self.run_companion(self.status([{'id': 'rtx-remix-runtime', 'version': '1.0.0', 'source': 'workshop',
                                                  'label': '123', 'time_updated': 100}]), {'123': {'updated': 200}})
        self.assertTrue(any('newer Workshop version' in line for line in lines if line.startswith('OUT')), lines)
        self.assertEqual(len([line for line in lines if line.startswith('NOTICE')]), 1, lines)
        self.assertTrue(any('session variables: 2 set by nativeloader_session.cfg' in line for line in lines), lines)

    def test_the_deployed_version_or_a_local_package_says_nothing(self):
        lines = self.run_companion(self.status([
            {'id': 'rtx-remix-runtime', 'version': '1.0.0', 'source': 'workshop', 'label': '123', 'time_updated': 200},
            {'id': 'rtx-fixes', 'version': '1.0.0', 'source': 'local', 'label': 'C:/fixes.gma', 'time_updated': None}]),
            {'123': {'updated': 200}})
        self.assertFalse([line for line in lines if line.startswith('NOTICE') or 'newer Workshop version' in line], lines)

    def test_steams_float_rounded_time_of_the_deployed_version_says_nothing(self):
        # steamworks.FileInfo returns times rounded to a 32-bit float (128 s steps today): the
        # Evernight and March 7th item, deployed at 1793444836, came back as 1793444864, and the restart
        # notice came at every start (2026-10-31). A version more than one step later is still announced.
        same = self.run_companion(self.status([{'id': 'evernight-march7th-rtx', 'version': '1.0.0', 'source': 'workshop',
                                                 'label': '3830769477', 'time_updated': 1793444836}]),
                                  {'3830769477': {'updated': 1793444864}})
        self.assertFalse([line for line in same if line.startswith('NOTICE') or 'newer Workshop version' in line], same)
        later = self.run_companion(self.status([{'id': 'evernight-march7th-rtx', 'version': '1.0.0', 'source': 'workshop',
                                                  'label': '3830769477', 'time_updated': 1793444836}]),
                                   {'3830769477': {'updated': 1793445120}})
        self.assertEqual(len([line for line in later if line.startswith('NOTICE')]), 1, later)

    def test_the_session_report_reads_one_row_per_patch_with_its_observations(self):
        # ADR 0311 (N3): one row per prepared patch, its latest result and how often its module was mapped.
        status = self.status([])
        session = {'schema': 1, 'utc': '2099-01-01T00:00:00.000Z', 'process_id': 1, 'patches': [
            {'module': 'engine.dll', 'name': 'a', 'result': 'applied', 'reason': '', 'observations': 3,
             'source': 'manifest'},
            {'module': 'engine.dll', 'name': 'b', 'result': 'applied', 'reason': '', 'observations': 2,
             'missed_before_activation': True, 'source': 'signed-file', 'label': 'x86-64'},
            {'module': 'engine.dll', 'name': 'c', 'result': 'not-recognised', 'reason': 'not patched',
             'observations': 1, 'source': 'signed-file', 'label': 'x86-64'}]}
        lines = self.run_companion(status, {}, session=session)
        self.assertIn('OUT [nativeloader] patches: 2 of 3 applied (latest of 6 module loads)', lines)
        self.assertIn('OUT [nativeloader]   applied engine.dll b: its first load came before activation and was not '
                      'patched (seen 2 times)', lines)
        self.assertIn('OUT [nativeloader]   not-recognised engine.dll c: not patched', lines)
        # A 0.16.0 report: one row per application, no counts.
        old = dict(session, patches=[{'module': 'engine.dll', 'name': 'a', 'result': 'applied', 'reason': ''}] * 2)
        self.assertIn('OUT [nativeloader] patches: 2 of 2 applied', self.run_companion(status, {}, session=old))

    def test_the_status_says_whether_the_remix_api_is_ready(self):
        status = self.status([])
        ready = self.run_companion(status, {}, api=True)
        self.assertIn('OUT [nativeloader] Remix API: ready (RemixLight, RemixConfig)', ready)
        missing = self.run_companion(status, {}, api=False)
        self.assertTrue(any(line.startswith('OUT [nativeloader] Remix API: not available') for line in missing), missing)

    def test_the_status_says_what_reshade_did(self):
        # ADR 0028: loader 0.5.0 reports ReShade under activation; an older loader's status has no such field.
        status = self.status([])
        self.assertFalse([line for line in self.run_companion(status, {}) if 'reshade' in line], status)
        status['activation']['reshade'] = {'outcome': 'active', 'reason': 'ReShade from gmod-rtx-remix 1.0.0',
                                           'package': 'gmod-rtx-remix', 'settings': 'migrated'}
        self.assertIn('OUT [nativeloader] reshade: active (ReShade from gmod-rtx-remix 1.0.0), settings migrated in '
                      'native-loader\\reshade', self.run_companion(status, {}))
        status['activation']['reshade'] = {'outcome': 'off', 'reason': 'remix.reshade is "off"', 'package': 'gmod-rtx-remix',
                                           'settings': ''}
        self.assertIn('OUT [nativeloader] reshade: off (remix.reshade is "off")', self.run_companion(status, {}))

    def test_reshade_reports_the_observed_dll_separately_from_the_request(self):
        status = self.status([])
        status['activation']['reshade'] = {'outcome': 'requested', 'package': 'gmod-rtx-remix', 'reason': 'Vulkan'}
        session = {'schema': 1, 'utc': status['utc'], 'process_id': 1}
        for seen, mapped, detail in [(False, False, 'not observed yet'), (True, False, 'seen earlier, now unloaded'),
                                     (True, True, 'mapped (overlay status unknown)')]:
            session['reshade'] = {'layer_dll_seen': seen, 'layer_dll_mapped': mapped}
            for token in (None, '1-42'):
                with self.subTest(detail=detail, token=token):
                    lines = self.run_companion(dict(status, session_token=token), {},
                                               session=dict(session, session_token=token))
                    self.assertIn('OUT [nativeloader] reshade: requested (Vulkan)', lines)
                    self.assertEqual([s for s in lines if 'reshade layer:' in s],
                                     ['OUT [nativeloader] reshade layer: packaged DLL ' + detail])

    def test_only_unseen_layers_get_verified_launch_hints(self):
        status = self.status([])
        status['activation']['reshade'] = {'outcome': 'requested', 'package': 'gmod-rtx-remix',
                                           'high_integrity': True, 'disable_filter': True, 'layer_path_override': True}
        session = {'schema': 1, 'utc': status['utc'], 'process_id': 1,
                   'reshade': {'layer_dll_seen': False, 'layer_dll_mapped': False}}
        hints = ('game is elevated', 'VK_LOADER_LAYERS_DISABLE', 'inherited VK_LAYER_PATH')
        for s, expected in [(session, True), (dict(session, process_id=2), False),
                            (dict(session, reshade={'layer_dll_seen': True, 'layer_dll_mapped': False}), False)]:
            lines = self.run_companion(status, {}, session=s)
            for hint in hints:
                self.assertEqual(any(hint in line for line in lines), expected, lines)
        for key in ('high_integrity', 'disable_filter', 'layer_path_override'):
            status['activation']['reshade'][key] = 'true'
        self.assertFalse(any(hint in line for line in self.run_companion(status, {}, session=session) for hint in hints))

    def test_enhancements_require_active_readers_and_consistent_counts(self):
        status = self.status([])
        counts = {'archives': 48, 'files': 40003, 'bytes': 137721552484}
        status['activation']['enhancements_active'] = True
        for value, active, expected in [(counts, True, '128.26 GiB'), (counts, False, None),
                                        (dict(counts, files=2, archives=1, bytes=1048576), True, '1.00 MiB'),
                                        (dict(counts, files=1), True, None), (dict(counts, bytes='bad'), True, None),
                                        (dict(counts, files=1.5), True, None), (None, True, None)]:
            status['deployment']['enhancements'] = value
            status['activation']['enhancements_active'] = active
            lines = [s for s in self.run_companion(status, {}) if 'Workshop enhancements' in s]
            if expected:
                self.assertEqual(len(lines), 1, lines)
                self.assertIn(expected, lines[0])
            else:
                self.assertEqual(lines, [])

    def test_status_command_reads_a_later_layer_mapping(self):
        status = self.status([])
        status['activation']['reshade'] = {'outcome': 'requested', 'package': 'gmod-rtx-remix'}
        first = {'schema': 1, 'utc': status['utc'], 'process_id': 1,
                 'reshade': {'layer_dll_seen': False, 'layer_dll_mapped': False}}
        later = dict(first, utc='2099-01-01T00:00:05.000Z', reshade={'layer_dll_seen': True, 'layer_dll_mapped': True})
        lines = self.run_companion(status, {}, session=first, later=later)
        self.assertEqual([s for s in lines if 'reshade layer:' in s], [
            'OUT [nativeloader] reshade layer: packaged DLL not observed yet',
            'OUT [nativeloader] reshade layer: packaged DLL mapped (overlay status unknown)'])

    def test_reshade_skips_unrelated_stale_or_inconsistent_observations(self):
        status = self.status([])
        status['session_token'] = '1-42'
        status['activation']['reshade'] = {'outcome': 'requested', 'package': 'gmod-rtx-remix'}
        observation = {'layer_dll_seen': True, 'layer_dll_mapped': True}
        session = {'schema': 1, 'utc': status['utc'], 'process_id': 1, 'session_token': '1-42', 'reshade': observation}
        stale = '2001-02-03T04:05:06.000Z'
        cases = [
            (status, None), (status, dict(session, process_id=2)),
            (status, dict(session, utc=stale)), (dict(status, utc=stale), session),
            (status, dict(session, utc=None)), (dict(status, utc='invalid'), session),
            (status, dict(session, utc='2098-12-31T23:59:59.999Z')),
            (status, dict(session, session_token='1-41')), (status, dict(session, session_token=None)),
            (dict(status, session_token=None), session),
            (dict(status, activation=dict(status['activation'], outcome='failed')), session),
        ]
        for key in ('', 42):
            cases.append((dict(status, session_token=key), dict(session, session_token=key)))
        for pid in (None, 0, '1', 1.5):
            cases.append((dict(status, process_id=pid), dict(session, process_id=pid)))
        for outcome in ('active', 'off', 'failed'):
            cases.append((dict(status, activation={'outcome': 'active', 'reshade': {'outcome': outcome}}), session))
        for layer in (None, 'active', {}, {'layer_dll_seen': True}, dict(observation, layer_dll_seen=False),
                      dict(observation, layer_dll_seen=1), dict(observation, layer_dll_mapped='false')):
            cases.append((status, dict(session, reshade=layer)))
        for start, snapshot in cases:
            with self.subTest(start=start, snapshot=snapshot):
                lines = self.run_companion(start, {}, session=snapshot)
                self.assertFalse([s for s in lines if 'reshade layer:' in s or 'could not print' in s], lines)

    def test_every_companion_lua_file_compiles(self):
        files = sorted((REPO / 'companion' / 'nativeloader' / 'lua').rglob('*.lua'))
        self.assertGreaterEqual(len(files), 6)
        for path in files:
            # loadfile only compiles the file; nothing of it runs (GMod's functions are not there).
            done = subprocess.run([LUAJIT, '-e', 'assert(loadfile([==[' + str(path) + ']==]))'], capture_output=True,
                                  text=True, timeout=30)
            self.assertEqual(done.returncode, 0, f'{path.name}: {done.stderr}')


if __name__ == '__main__':
    unittest.main()
