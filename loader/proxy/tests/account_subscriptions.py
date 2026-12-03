"""Exercise Workshop account eligibility with generated archives, Steam records and game hosts."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def write_json(path, value):
    write(path, json.dumps(value).encode('utf-8'))


def read(path):
    return json.loads(path.read_bytes())


def command(args, expected=0, **kwargs):
    result = subprocess.run(list(map(str, args)), capture_output=True, timeout=45,
                            creationflags=subprocess.CREATE_NO_WINDOW, **kwargs)
    assert result.returncode == expected, (result.returncode, result.stdout[-1500:], result.stderr[-1500:])
    return result.stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('repo', 'host', 'proxy', 'runtime', 'nlctl', 'scratch', 'shipped-cli', 'shipped-winmm', 'shipped-wsock32'):
        parser.add_argument('--' + name, required=True, type=Path)
    parser.add_argument('--launcher', type=Path)
    parser.add_argument('--reference-cli', type=Path, help='locally built v0.16.0 nlctl for a same-fixture plan comparison')
    parser.add_argument('--reference-proxy', type=Path, help='locally built v0.16.0 winmm for the synthetic bin/win64 route')
    parser.add_argument('--check-combined-transactions', action='store_true', help='check the cross-worker deployer integration cases')
    args = parser.parse_args()
    assert args.scratch.resolve().is_relative_to(args.repo.resolve() / 'out')
    args.scratch.mkdir(parents=True, exist_ok=True)
    hooks = ('NL_TEST_STEAM_FOLDER', 'NL_TEST_STEAM_ACCOUNT', 'NL_TEST_STEAM_ACCOUNT_AFTER')
    for image in (args.shipped_cli, args.shipped_winmm, args.shipped_wsock32):
        binary = image.read_bytes()
        for name in hooks:
            assert name.encode('utf-16-le') not in binary and name.encode() not in binary, (image.name, name)
    with tempfile.TemporaryDirectory(dir=args.scratch) as tmp:
        case = Path(tmp)
        steam = case / 'private-steam-fixture'
        library = case / 'lib/steamapps'
        game = library / 'common/game'
        bin_dir = game / 'bin/win64'
        bin_dir.mkdir(parents=True)
        exe = game / 'gmod_win64.exe' if args.launcher else bin_dir / 'gmod.exe'
        shutil.copy2(args.host, exe)
        shutil.copy2(args.proxy, bin_dir / ('wsock32.dll' if args.launcher else 'winmm.dll'))
        if args.launcher:
            shutil.copy2(args.launcher, bin_dir / 'launcher.dll')
        config = game / 'native-loader/config.json'
        journal = game / 'native-loader/state.json'
        status = game / 'garrysmod/data/native-loader/status.json'
        probe = case / 'probe.json'
        log = game / 'native-loader/logs/loader.log'
        menu = game / 'garrysmod/html/js/menu/control.Menu.js'
        write(menu, b'function MenuController( $scope, $rootScope ) {}\n')
        item = '3829070317'
        content_id, server_id, other_id = '401', '402', '403'
        first, second = '1876543211', '1876543222'  # synthetic DWORDs, never emitted by the loader
        cfg = {'schema': 1, 'allow': {'workshop': [item]}}
        write_json(config, cfg)
        environment = os.environ.copy()
        for key in (*hooks, 'NATIVE_LOADER_DISABLE', 'NL_M4_FAIL_ATTACH', 'NL_M4_SEH_ATTACH', 'NATIVE_LOADER_CLAIM'):
            environment.pop(key, None)
        environment.update(NL_TEST_STEAM_FOLDER=str(steam), NATIVE_LOADER_EXIT_REPORT='off', NATIVE_LOADER_LOADING_WINDOW='off')

        def account_file(account):
            return steam / 'userdata' / account / 'ugc/4000_subscriptions.vdf'

        def subscriptions(account, entries):
            body = ' '.join(f'"{i}" {{ "publishedfileid" "{key}" "disabled_locally" "{int(disabled)}" }}'
                            for i, (key, disabled) in enumerate(entries))
            write(account_file(account), f'"subscribedfiles" {{ "appid" "4000" {body} }}'.encode())

        def archive(key):
            return library / 'workshop/content/4000' / key / 'package.gma'

        def pack(folder, key):
            archive(key).parent.mkdir(parents=True, exist_ok=True)
            command([sys.executable, '-B', args.repo / 'tools/gmapack/gmapack.py', 'create', '--folder', folder,
                     '--out', archive(key), '--preserve-case', '--quiet'])

        runtime = case / 'runtime'
        command([sys.executable, '-B', args.repo / 'tools/package_runtime.py', '--runtime', args.runtime, '--out', runtime,
                 '--id', 'gmod-rtx-remix', '--version', '1.0.0', '--no-system-vulkan'])
        runtime_manifest = read(runtime / 'native/manifest.json')
        runtime_manifest['kinds'].append('root-files')
        ordinary = 'rtx-remix/mods/account_fixture/mod.usda'
        texture = 'rtx-remix/mods/account_fixture/surface.dds'
        edited = 'garrysmod/data/nl_seed/account.txt'
        runtime_manifest['root_files'] = [{'path': 'rtx-remix/mods/account_fixture'}, {'path': edited, 'policy': 'create-only'}]
        for rel, data in ((ordinary, b'#usda fixture'), (texture, b'package texture'), (edited, b'seed')):
            path = 'native/root/' + rel
            write(runtime / path, data)
            runtime_manifest['files'][path] = {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
        write_json(runtime / 'native/manifest.json', runtime_manifest)
        pack(runtime, item)
        def make_content(key):
            folder = case / ('package-' + key)
            target = 'rtx-remix/mods/content_' + key
            path = 'native/root/' + target + '/mod.usda'
            data = key.encode()
            write(folder / path, data)
            write_json(folder / 'native/manifest.json', {'schema': 1, 'id': 'content-' + key, 'version': '1.0.0',
                       'kinds': ['root-files'], 'root_files': [{'path': target}],
                       'files': {path: {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}}})
            pack(folder, key)
            return game / target / 'mod.usda'

        content, server, other = (make_content(key) for key in (content_id, server_id, other_id))
        installed = ' '.join(f'"{key}" {{ "manifest" "11" "timeupdated" "99" }}' for key in (item, content_id, server_id, other_id))
        details = ' '.join(f'"{key}" {{ "subscribedby" "77" }}' for key in (item, content_id, other_id))
        write(library / 'workshop/appworkshop_4000.acf',
              f'AppWorkshop {{ WorkshopItemsInstalled {{ {installed} }} WorkshopItemDetails {{ {details} "{server_id}" {{}} }} }}'.encode())
        def launch(account, *, active, after=None):
            env = dict(environment, NL_TEST_STEAM_ACCOUNT=account)
            if after is not None:
                env['NL_TEST_STEAM_ACCOUNT_AFTER'] = after
            command([exe, '--m4-probe', probe], cwd=game, env=env)
            report = read(status)
            assert report['process_id'] == read(probe)['process_id']
            assert 'account-subscriptions' in report['capabilities']
            assert (report['activation']['outcome'] == 'active') == active, report['activation']['reason']
            assert read(probe)['preloaded'] == active
            assert not server.exists(), 'a server-only download was deployed'
            for output in (status, log):
                text = output.read_text(encoding='utf-8')
                assert all(secret not in text for secret in (first, second, steam.name)), 'account detail in report'
            return report

        def cli(account, *args_, expected=0):
            return json.loads(command([args.nlctl, *args_, game, '--json'], expected=expected,
                                      env=dict(environment, NL_TEST_STEAM_ACCOUNT=account)))

        def shows(report, key, state):
            assert any(note.startswith(f'Workshop item {key}: {state} (') for note in report['deployment']['notes']), report['deployment']

        subscriptions(first, [(item, False), (content_id, False)])
        subscriptions(second, [(item, True), (other_id, False), (server_id, False)])
        # The first ever start may have no committed generation to supply the menu.
        fresh = launch('0', active=False)
        shows(fresh, item, 'unknown')
        assert any(b'"workshop_account_notice":"unknown"' in path.read_bytes()
                   for path in (game / 'native-loader/presentation').rglob('*.js')), 'no first-install account notice'
        on = launch(first, active=True)
        shows(on, item, 'enabled')
        assert content.is_file() and not other.exists() and (game / ordinary).read_bytes() == b'#usda fixture'
        assert next(p for p in on['packages'] if p['id'] == 'gmod-rtx-remix')['time_updated'] == 99
        before = journal.read_bytes()
        saved = archive(item).with_suffix('.partial')
        archive(item).rename(saved)
        kept = launch(first, active=True)
        assert kept['deployment']['outcome'] == 'kept' and journal.read_bytes() == before
        saved.rename(archive(item))
        saved_content = archive(content_id).with_suffix('.partial')
        archive(content_id).rename(saved_content)
        assert launch(first, active=True)['deployment']['outcome'] == 'kept'
        assert content.is_file() and journal.read_bytes() == before
        saved_content.rename(archive(content_id))
        off = launch(second, active=False)
        shows(off, item, 'disabled')
        assert other.is_file() and not (game / ordinary).exists() and not content.exists()
        previous = read(journal)['previous']
        assert [p['id'] for p in previous['packages']] == ['gmod-rtx-remix'], 'disable and unsubscribe used the same recovery policy'
        before = journal.read_bytes()
        refusal = cli(second, 'rollback', expected=1)
        assert refusal['outcome'] == 'refused' and 'switched off for this Steam account' in refusal['error']
        assert 'could not be read' in cli('0', 'rollback', '--dry-run', expected=1)['error']
        subscriptions(second, [])
        assert 'not subscribed with this Steam account' in cli(second, 'rollback', '--dry-run', expected=1)['error']
        subscriptions(second, [(item, True), (other_id, False), (server_id, False)])
        assert cli(first, 'rollback', '--dry-run')['outcome'] == 'planned'
        cfg['allow']['workshop'] = []
        write_json(config, cfg)
        assert 'no longer allowlisted' in cli(first, 'rollback', '--dry-run', expected=1)['error']
        cfg['allow']['workshop'] = [item]
        write_json(config, cfg)
        assert before == journal.read_bytes()
        launch(first, active=True)
        mine = b'player edit\x00with bytes\r\n'
        write(game / edited, mine)
        write(game / texture, b'player texture')
        write(account_file(first), b'subscribedfiles { appid 4000 broken')
        blind = launch(first, active=False)
        shows(blind, item, 'unknown')
        assert not (game / ordinary).exists() and not content.exists() and (game / edited).read_bytes() == mine
        assert (game / texture).read_bytes() == b'player texture'
        backup_ids = {p['id'] for p in read(journal)['previous']['packages']}
        assert backup_ids == {'gmod-rtx-remix', 'content-' + content_id}
        # A new shared archive during the unknown start cannot replace the saved generation.
        before = journal.read_bytes()
        archive(item).rename(saved)
        runtime_manifest['version'] = '2.0.0'
        write_json(runtime / 'native/manifest.json', runtime_manifest)
        pack(runtime, item)
        launch(first, active=False)
        assert journal.read_bytes() == before and not (game / ordinary).exists()
        archive(item).unlink()
        saved.rename(archive(item))
        runtime_manifest['version'] = '1.0.0'
        write_json(runtime / 'native/manifest.json', runtime_manifest)
        subscriptions(first, [(item, False), (content_id, False)])
        launch(first, active=True)
        assert (game / ordinary).read_bytes() == b'#usda fixture' and (game / edited).read_bytes() == mine and content.read_bytes() == content_id.encode()
        assert (game / texture).read_bytes() == b'package texture'
        assert (game / 'native-loader/backup/originals' / texture).read_bytes() == b'player texture'
        changed = launch(first, active=False, after=second)
        shows(changed, item, 'unknown')
        assert any('account changed' in note for note in changed['deployment']['notes'])
        path = account_file(first)
        path.unlink()
        # A directory junction needs no symlink privilege and exercises the reparse-point check.
        target = case / 'linked-list'
        target.mkdir()
        command(['cmd.exe', '/d', '/c', 'mklink', '/J', path, target])
        try:
            linked = launch(first, active=False)
            shows(linked, item, 'unknown')
        finally:
            os.rmdir(path)
        subscriptions(first, [(item, False), (content_id, False)])
        launch(first, active=True)
        # First host keeps running with its files. The next host must not activate its last-good generation.
        ready = case / 'ready'
        held_env = dict(environment, NL_TEST_STEAM_ACCOUNT=first)
        with subprocess.Popen([str(exe), '--m4-hold', str(ready)], cwd=game, env=held_env,
                              creationflags=subprocess.CREATE_NO_WINDOW) as held:
            try:
                deadline = time.monotonic() + 30
                while not ready.exists() and time.monotonic() < deadline and held.poll() is None:
                    time.sleep(.05)
                assert ready.exists()
                before = journal.read_bytes()
                blocked = launch(second, active=False)
                assert blocked['deployment']['blocked_by'] == 'running_game' and blocked['deployment']['operations'] == 0
                assert 'running' in blocked['activation']['reason'] and journal.read_bytes() == before and content.is_file()
                pending = read(journal)
                pending['pending'] = {'transaction': pending['next'], 'action': 'apply', 'steps': []}
                pending['next'] += 1
                write_json(journal, pending)
                try:
                    interrupted = launch(second, active=False)
                    assert 'pending transaction' in interrupted['activation']['reason']
                    assert interrupted['session']['module_dependencies'] == [] and read(journal) == pending
                finally:
                    write(journal, before)
            finally:
                held.terminate()
        subscriptions(second, [])
        gone = launch(second, active=False)
        shows(gone, item, 'not listed')
        assert read(journal)['previous'] is None and not (game / ordinary).exists()
        assert not (game / 'garrysmod/cfg/addonnomount.txt').exists()
        reported = cli(second, 'status')
        assert any(f'{item}: not listed' in note for note in reported['workshop_subscriptions'])
        # Same installed archives, shared record and private lists. Escape repeats the 0.16.0 decisions.
        cfg['workshop'] = {'account': 'off'}
        write_json(config, cfg)
        reference_game = library / 'common/released'
        if args.reference_proxy:
            assert not args.launcher
            reference_bin = reference_game / 'bin/win64'
            reference_bin.mkdir(parents=True)
            shutil.copy2(args.host, reference_bin / 'gmod.exe')
            shutil.copy2(args.reference_proxy, reference_bin / 'winmm.dll')
            write_json(reference_game / 'native-loader/config.json', {key: val for key, val in cfg.items() if key != 'workshop'})
        if args.reference_cli:
            # Same files and journal. 0.16.0's strict parser gets the config without the new key.
            current = cli(second, 'plan')
            write_json(config, {key: val for key, val in cfg.items() if key != 'workshop'})
            released = json.loads(command([args.reference_cli, 'plan', game, '--json']))
            write_json(config, cfg)
            assert current['runtime'] == released['runtime']
            assert [{k: v for k, v in row.items() if k != 'account_state'} for row in current['decisions']] == released['decisions']
        for identity in (first, second, '0'):
            legacy = launch(identity, active=True)
            assert content.is_file() and other.is_file()
            shows(legacy, item, 'unchecked')
            if args.reference_proxy:
                command([reference_bin / 'gmod.exe', '--m4-probe', case / 'reference-probe.json'], cwd=reference_game, env=environment)
                released = read(reference_game / 'garrysmod/data/native-loader/status.json')
                assert released['activation']['outcome'] == legacy['activation']['outcome']
                assert released['packages'] == legacy['packages']
                assert (reference_game / ordinary).read_bytes() == (game / ordinary).read_bytes()
        cfg.pop('workshop')
        write_json(config, cfg)
        write(game / 'garrysmod/cfg/addonnomount.txt', f'addonnomount {{ 1 "{item}" }}'.encode())
        gmod = launch(first, active=False)
        assert any("GMod's addon list" in row['reason'] for row in gmod['deployment']['skipped'])
        assert (game / edited).read_bytes() == mine
        for source in ('local', 'dev_folders'):
            local_archive = case / 'local.gma'
            shutil.copy2(archive(item), local_archive)
            cfg['allow'] = {source: [str(local_archive if source == 'local' else runtime)]}
            write_json(config, cfg)
            explicit = launch('0', active=True)
            assert {p['source'] for p in explicit['packages']} == {source.removesuffix('s')}
            cfg['allow'] = {}
            write_json(config, cfg)
            launch('0', active=False)
        if args.check_combined_transactions:
            (game / 'garrysmod/cfg/addonnomount.txt').unlink()
            cfg['allow'] = {'workshop': [item]}
            write_json(config, cfg)
            subscriptions(first, [(item, False), (content_id, False)])
            launch(first, active=True)
            archive(content_id).rename(saved_content)
            subscriptions(second, [(item, True), (content_id, False)])
            launch(second, active=False)
            mixed = content.exists() and not (game / ordinary).exists()
            saved_content.rename(archive(content_id))

            subscriptions(first, [(item, False)])
            subscriptions(second, [(item, True)])
            launch(first, active=True)
            launch(second, active=False)
            subscriptions(second, [])
            launch(second, active=False)
            previous = read(journal)['previous']
            pruned = not previous or all(p['id'] != 'gmod-rtx-remix' for p in previous['packages'])

            launch(first, active=True)
            subscriptions(second, [(item, True)])
            launch(second, active=False)
            assert cli(first, 'rollback')['outcome'] == 'rolled-back'
            held = launch(second, active=False)
            withdrawn = not (game / ordinary).exists()
            print(f'Withdrawal with an enabled incomplete download kept the incomplete package: {mixed}')
            print(f'Confirmed absence pruned the previous-only Workshop package: {pruned}')
            print(f'Withdrawal after a matching rollback hold removed the owned root: {withdrawn} ({held["deployment"]["outcome"]})')
            assert mixed and pruned and withdrawn, 'combined transactions need the locked deployer changes in worker A notes'
    print('PASS Workshop account deployment, recovery, two accounts, contention, rollback and privacy')


if __name__ == '__main__':
    main()
