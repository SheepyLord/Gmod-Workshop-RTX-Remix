import json
import os
import sys
import textwrap
import unittest
from pathlib import Path
from unittest import mock

import steam_manifest
import update_branch_copy as ubc
from _fixtures import build_manifest, entry, scratch_folder, write_tree

APPMANIFEST = '''"AppState"
{
	"appid"		"4000"
	"StateFlags"		"4"
	"buildid"		"%(build)s"
	"InstalledDepots"
	{
		"4001"
		{
			"manifest"		"%(m1)s"
			"size"		"100"
		}
		"4002"
		{
			"manifest"		"%(m2)s"
			"size"		"10"
		}
	}
	"UserConfig"
	{
		"BetaKey"		"%(branch)s"
	}
}
'''

CONFIG = '''"InstallConfigStore"
{
	"Software"
	{
		"Valve"
		{
			"Steam"
			{
				"ConnectCache"
				{
					"abc"		"token"
				}
				"Accounts"
				{
					"someone"
					{
						"SteamID"		"1"
					}
				}
			}
		}
	}
}
'''

# A stand-in for steamcmd: writes the app manifest steamcmd would and prints its words. Its behaviour comes from
# STANDIN_MODE: ok, login (no cached credentials), fail.
STANDIN = textwrap.dedent('''
    import os, sys
    args = sys.argv[1:]
    mode = os.environ.get('STANDIN_MODE', 'ok')
    root = args[args.index('+force_install_dir') + 1]
    log = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'calls.txt')
    with open(log, 'a', encoding='utf-8') as stream:
        stream.write(' '.join(args) + chr(10))
    print("Logging in user '" + args[args.index('+login') + 1] + "' to Steam Public...")
    if mode == 'login':
        print('FAILED (No cached credentials and @NoPromptForPassword is set, failing.)')
        sys.exit(5)
    if mode == 'fail':
        print("ERROR! Failed to install app '4000' (No subscription)")
        sys.exit(8)
    os.makedirs(os.path.join(root, 'steamapps'), exist_ok=True)
    with open(os.path.join(root, 'steamapps', 'appmanifest_4000.acf'), 'w', encoding='utf-8') as stream:
        stream.write(os.environ['STANDIN_APPMANIFEST'])
    print("Success! App '4000' fully installed.")
''')


class PartsTests(unittest.TestCase):
    def test_command_logs_in_after_choosing_the_folder_and_validates(self):
        command = ubc.steamcmd_command(Path('C:/s/steamcmd.exe'), Path('K:/copy'), 'someone', 'dev')
        self.assertEqual(command[0], str(Path('C:/s/steamcmd.exe')))
        self.assertLess(command.index('+force_install_dir'), command.index('+login'))
        self.assertEqual(command[command.index('+app_update') + 1:], ['4000', '-beta', 'dev', 'validate', '+quit'])
        self.assertIn('+@NoPromptForPassword', command)
        # Always named: without -beta steamcmd installs the branch it last used for the app, not the public one.
        public = ubc.steamcmd_command(Path('C:/s/steamcmd.exe'), Path('K:/copy'), 'someone', 'public', validate=False)
        self.assertEqual(public[public.index('+app_update') + 1:], ['4000', '-beta', 'public', '+quit'])
        standin = ubc.steamcmd_command(Path('C:/s/fake.py'), Path('K:/copy'), 'someone', 'dev')
        self.assertEqual(standin[:2], [sys.executable, str(Path('C:/s/fake.py'))])

    def test_outcomes(self):
        self.assertEqual(ubc.steamcmd_outcome("Success! App '4000' already up to date."), 'ok')
        self.assertEqual(ubc.steamcmd_outcome('FAILED (No cached credentials and @NoPromptForPassword is set)'),
                         'login')
        self.assertEqual(ubc.steamcmd_outcome("ERROR! Failed to install app '4000' (No subscription)"), 'failed')

    def test_cached_account_from_steamcmds_config(self):
        with scratch_folder('ubc-config-') as tmp:
            folder = Path(tmp)
            self.assertEqual(ubc.cached_accounts(folder), [])
            (folder / 'config').mkdir()
            (folder / 'config' / 'config.vdf').write_text(CONFIG, encoding='utf-8')
            self.assertEqual(ubc.cached_accounts(folder), ['someone'])

    def test_app_state(self):
        with scratch_folder('ubc-acf-') as tmp:
            root = Path(tmp)
            self.assertIsNone(ubc.app_state(root))
            (root / 'steamapps').mkdir()
            (root / 'steamapps' / 'appmanifest_4000.acf').write_text(
                APPMANIFEST % {'build': '77', 'm1': '11', 'm2': '22', 'branch': 'dev'}, encoding='utf-8')
            state = ubc.app_state(root)
            self.assertEqual((state['buildid'], state['branch'], state['depots']), ('77', 'dev', {'4001': '11', '4002': '22'}))

    def test_lock_has_the_shared_format_and_waits_for_its_owner(self):
        with scratch_folder('ubc-lock-') as tmp:
            path = Path(tmp) / 'r10' / 'poc.lock'
            with ubc.Lock(path, 'branch-copy-dev', 0) as lock:
                owner = json.loads(path.read_text(encoding='utf-8'))
                self.assertEqual(owner['task'], 'branch-copy-dev')
                self.assertEqual(owner['pid'], os.getpid())
                with self.assertRaises(TimeoutError):
                    with ubc.Lock(path, 'other', 0):
                        pass
                self.assertTrue(path.exists())
            self.assertFalse(path.exists())
            path.write_text('{"task": "someone else"}', encoding='utf-8')
            with self.assertRaises(TimeoutError):
                with ubc.Lock(path, 'branch-copy-dev', 0):
                    pass
            self.assertEqual(path.read_text(encoding='utf-8'), '{"task": "someone else"}')

    def test_obsolete_files_only_while_their_bytes_are_the_old_builds(self):
        with scratch_folder('ubc-obsolete-') as tmp:
            base = Path(tmp)
            root = base / 'copy'
            write_tree(root, {'bin/old.dll': b'old', 'bin/edited.dll': b'edited by hand', 'bin/kept.dll': b'kept',
                              'garrysmod/cfg/autoexec.cfg': b'mine'})
            old = base / '4001_1.manifest'
            new = base / '4001_2.manifest'
            old.write_bytes(build_manifest([entry('bin/old.dll', b'old'), entry('bin/edited.dll', b'shipped'),
                                            entry('bin/kept.dll', b'kept'), entry('bin', None)], 4001, 1))
            new.write_bytes(build_manifest([entry('bin/kept.dll', b'kept'), entry('bin/new.dll', b'new')], 4001, 2))
            removed, changed = ubc.remove_obsolete(root, [steam_manifest.parse_manifest(old)],
                                                   [steam_manifest.parse_manifest(new)])
            self.assertEqual(removed, ['bin/old.dll'])
            self.assertEqual(changed, ['bin/edited.dll'])
            self.assertFalse((root / 'bin/old.dll').exists())
            self.assertTrue((root / 'bin/edited.dll').exists())
            self.assertTrue((root / 'bin/kept.dll').exists())

    def test_task_script_quotes_and_settings(self):
        script = ubc.task_script("GMod's task", Path('C:/py/pythonw.exe'), '-E -s "K:\\t\\u.py" update', Path('K:/t'),
                                 '06:00', 'desc')
        self.assertIn("-TaskName 'GMod''s task'", script)
        self.assertIn('-StartWhenAvailable', script)
        self.assertIn('-MultipleInstances IgnoreNew', script)
        self.assertIn("-Daily -At '06:00'", script)


class UpdateTests(unittest.TestCase):
    def setUp(self):
        self.tmp = scratch_folder('ubc-update-')
        base = Path(self.tmp.name)
        self.base = base
        self.root = base / 'copy'
        self.steamcmd_dir = base / 'steamcmd'
        (self.steamcmd_dir / 'depotcache').mkdir(parents=True)
        (self.steamcmd_dir / 'config').mkdir()
        (self.steamcmd_dir / 'config' / 'config.vdf').write_text(CONFIG, encoding='utf-8')
        self.steamcmd = self.steamcmd_dir / 'steamcmd.py'
        self.steamcmd.write_text(STANDIN, encoding='utf-8')
        write_tree(self.root, {'gmod_win64.exe': b'exe', 'bin/old.dll': b'old', 'bin/same.dll': b'same'})
        self.old = base / 'old' / '4001_10.manifest'
        self.old.parent.mkdir()
        self.old.write_bytes(build_manifest([entry('gmod_win64.exe', b'exe'), entry('bin/old.dll', b'old'),
                                             entry('bin/same.dll', b'same')], 4001, 10))
        (self.steamcmd_dir / 'depotcache' / '4001_11.manifest').write_bytes(
            build_manifest([entry('gmod_win64.exe', b'exe'), entry('bin/same.dll', b'same')], 4001, 11))
        (self.steamcmd_dir / 'depotcache' / '4002_22.manifest').write_bytes(build_manifest([], 4002, 22))
        self.lock = base / 'r10' / 'poc.lock'
        self.env = mock.patch.dict(os.environ, {
            'STANDIN_MODE': 'ok',
            'STANDIN_APPMANIFEST': APPMANIFEST % {'build': '200', 'm1': '11', 'm2': '22', 'branch': 'dev'}})
        self.env.start()
        self.games = mock.patch.object(ubc, 'running_games', return_value=[])
        self.games.start()

    def tearDown(self):
        self.games.stop()
        self.env.stop()
        self.tmp.cleanup()

    def run_update(self, *extra):
        args = ['update', '--root', str(self.root), '--branch', 'dev', '--steamcmd', str(self.steamcmd),
                '--lock', str(self.lock), '--lock-wait', '0', *extra]
        return ubc.main(args)

    def calls(self):
        path = self.steamcmd_dir / 'calls.txt'
        return path.read_text(encoding='utf-8').splitlines() if path.exists() else []

    def test_first_refresh_keeps_the_manifests_and_drops_the_old_builds_files(self):
        self.assertEqual(self.run_update('--previous-manifest', str(self.old)), ubc.EXIT_OK)
        record = json.loads((self.root / 'steamapps' / 'branch-copy.json').read_text(encoding='utf-8'))
        self.assertEqual(record['buildid'], '200')
        self.assertEqual(record['depots'], {'4001': '11', '4002': '22'})
        self.assertEqual(record['removed_obsolete'], 1)
        self.assertEqual(sorted(Path(p).name for p in record['manifests']), ['4001_11.manifest', '4002_22.manifest'])
        self.assertFalse((self.root / 'bin/old.dll').exists())
        self.assertTrue((self.root / 'bin/same.dll').exists())
        self.assertFalse(self.lock.exists())
        self.assertIn('+login someone', self.calls()[0])
        log = (self.root / 'steamapps' / 'branch-copy-steamcmd.log').read_text(encoding='utf-8')
        self.assertNotIn('someone', log)
        # The next refresh of the same build changes nothing and removes nothing.
        self.assertEqual(self.run_update(), ubc.EXIT_OK)
        record = json.loads((self.root / 'steamapps' / 'branch-copy.json').read_text(encoding='utf-8'))
        self.assertEqual(record['removed_obsolete'], 0)

    def test_a_running_game_or_a_held_lock_skips_without_steamcmd(self):
        with mock.patch.object(ubc, 'running_games', return_value=[str(self.root / 'gmod_win64.exe')]):
            self.assertEqual(self.run_update(), ubc.EXIT_BUSY)
        self.lock.parent.mkdir(parents=True)
        self.lock.write_text('{"task": "a test"}', encoding='utf-8')
        self.assertEqual(self.run_update(), ubc.EXIT_BUSY)
        self.assertEqual(self.calls(), [])
        self.assertTrue(self.lock.exists())

    def test_a_lost_login_and_a_failed_install(self):
        os.environ['STANDIN_MODE'] = 'login'
        self.assertEqual(self.run_update(), ubc.EXIT_LOGIN)
        os.environ['STANDIN_MODE'] = 'fail'
        self.assertEqual(self.run_update(), ubc.EXIT_FAILED)
        self.assertFalse((self.root / 'steamapps' / 'branch-copy.json').exists())
        (self.steamcmd_dir / 'config' / 'config.vdf').unlink()
        os.environ['STANDIN_MODE'] = 'ok'
        self.assertEqual(self.run_update(), ubc.EXIT_LOGIN)

    def test_a_copy_on_another_branch_is_refused(self):
        os.environ['STANDIN_APPMANIFEST'] = APPMANIFEST % {'build': '200', 'm1': '11', 'm2': '22', 'branch': 'x86-64'}
        self.assertEqual(self.run_update(), ubc.EXIT_FAILED)


if __name__ == '__main__':
    unittest.main()
