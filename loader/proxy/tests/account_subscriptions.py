"""Exercise Workshop account eligibility with generated archives, Steam records and game hosts."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from busy_computer import PATIENCE, keep_normal_priority  # noqa: E402


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def write_json(path, value):
    write(path, json.dumps(value).encode('utf-8'))


def read(path):
    return json.loads(path.read_bytes())


def run(args, **kwargs):
    return subprocess.run(list(map(str, args)), capture_output=True, timeout=PATIENCE,
                          creationflags=subprocess.CREATE_NO_WINDOW, **kwargs)


def command(args, expected=0, **kwargs):
    result = run(args, **kwargs)
    assert result.returncode == expected, (result.returncode, result.stdout[-1500:], result.stderr[-1500:])
    return result.stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('repo', 'host', 'proxy', 'runtime', 'nlctl', 'scratch', 'shipped-cli', 'shipped-winmm', 'shipped-wsock32'):
        parser.add_argument('--' + name, required=True, type=Path)
    parser.add_argument('--launcher', type=Path)
    parser.add_argument('--reference-cli', type=Path, help='locally built v0.16.0 nlctl for a same-fixture plan comparison')
    parser.add_argument('--reference-proxy', type=Path, help='locally built v0.16.0 winmm for the synthetic bin/win64 route')
    args = parser.parse_args()
    keep_normal_priority()
    assert args.scratch.resolve().is_relative_to(args.repo.resolve() / 'out')
    args.scratch.mkdir(parents=True, exist_ok=True)
    hooks = ('NL_TEST_STEAM_FOLDER', 'NL_TEST_STEAM_ACCOUNT', 'NL_TEST_STEAM_ACCOUNT_AFTER', 'NL_TEST_STEAM_REWRITE')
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
            # The forwarding wsock32.dll hands the start to the loader's winmm.dll beside it (ADR 0324).
            shutil.copy2(Path(args.proxy).with_name('winmm.dll'), bin_dir / 'winmm.dll')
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
        cfg = {'schema': 1, 'allow': {'workshop': [item]}}  # no workshop key: "auto", the default
        write_json(config, cfg)
        environment = os.environ.copy()
        for key in (*hooks, 'NATIVE_LOADER_DISABLE', 'NL_M4_FAIL_ATTACH', 'NL_M4_SEH_ATTACH', 'NATIVE_LOADER_CLAIM'):
            environment.pop(key, None)
        environment.update(NL_TEST_STEAM_FOLDER=str(steam), NATIVE_LOADER_EXIT_REPORT='off', NATIVE_LOADER_LOADING_WINDOW='off')

        def setting(mode):
            if mode is None:
                cfg.pop('workshop', None)
            else:
                cfg['workshop'] = {'account': mode}
            write_json(config, cfg)

        def account_file(account):
            return steam / 'userdata' / account / 'ugc/4000_subscriptions.vdf'

        def list_text(entries, extra=''):
            body = ' '.join(f'"{i}" {{ "publishedfileid" "{key}" "disabled_locally" "{int(disabled)}" }}'
                            for i, (key, disabled) in enumerate(entries))
            return f'"subscribedfiles" {{ "appid" "4000" {extra} {body} }}'.encode()

        def subscriptions(account, entries):
            write(account_file(account), list_text(entries))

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
        record = library / 'workshop/appworkshop_4000.acf'

        def shared_record(keys):
            installed = ' '.join(f'"{key}" {{ "manifest" "11" "timeupdated" "99" }}' for key in keys)
            details = ' '.join(f'"{key}" {{ "subscribedby" "77" }}' for key in keys if key != server_id)
            server_details = f'"{server_id}" {{}}' if server_id in keys else ''
            write(record, f'AppWorkshop {{ WorkshopItemsInstalled {{ {installed} }} '
                          f'WorkshopItemDetails {{ {details} {server_details} }} }}'.encode())

        shared_record((item, content_id, server_id, other_id))
        presentation = game / 'native-loader/presentation'

        def menus():
            """The generated menu files so far. They are named by their content's hash, and every start's
            menu holds its own process id and session token, so a start's menu is always a new file."""
            return set(presentation.rglob('*.js')) if presentation.exists() else set()

        def notices(before):
            """The panel's account notices of the menus written after `before = menus()`. No file times: on a
            machine whose clock ticks every 15.6 ms (an idle Windows Server) a menu written just before `before`
            was taken can carry the same time."""
            found = set()
            for path in menus() - before:
                found.update(m.decode() for m in re.findall(rb'"workshop_account_notice":"([^"]*)"', path.read_bytes()))
            return found - {''}

        def launch(account, *, active, capability, after=None, extra=None, no_steam=False):
            env = dict(environment, NL_TEST_STEAM_ACCOUNT=account, **(extra or {}))
            if no_steam:  # no Steam on the machine at all: no Steam folder for the reader (no SteamPath)
                env.pop('NL_TEST_STEAM_FOLDER')
            if after is not None:
                env['NL_TEST_STEAM_ACCOUNT_AFTER'] = after
            command([exe, '--m4-probe', probe], cwd=game, env=env)
            report = read(status)
            assert report['process_id'] == read(probe)['process_id']
            # The capability tells the package that this start applied the account's list (ADR 0313).
            if capability is not None:
                assert ('account-subscriptions' in report['capabilities']) == capability, (report['capabilities'], report['deployment']['notes'])
            assert (report['activation']['outcome'] == 'active') == active, (report['activation']['reason'], report['deployment'])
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

        def summary(report, text):
            assert any(note.startswith('Workshop subscriptions: ' + text) for note in report['deployment']['notes']), report['deployment']

        def previous_ids():
            previous = read(journal)['previous']
            return {p['id'] for p in previous['packages']} if previous else set()

        subscriptions(first, [(item, False), (content_id, False)])
        subscriptions(second, [(item, True), (other_id, False), (server_id, False)])
        # "required", Steam closed, the first ever start: nothing is installed and the panel says why.
        setting('required')
        before_menus = menus()
        fresh = launch('0', active=False, capability=False)
        shows(fresh, item, 'unknown')
        summary(fresh, 'unknown (Steam has no signed-in account')
        assert not (game / ordinary).exists() and not content.exists()
        assert 'unknown' in notices(before_menus), 'no first-install account notice'
        # "auto" (the default), Steam closed: exactly 0.16.0's decisions, no capability, no panel line (I3).
        setting(None)
        before_menus = menus()
        closed = launch('0', active=True, capability=False)
        shows(closed, item, 'unchecked')
        summary(closed, 'not used (Steam has no signed-in account')
        assert (game / ordinary).is_file() and content.is_file() and other.is_file()
        assert not notices(before_menus), notices(before_menus)
        # No Steam on the machine at all (no Steam folder, as on a build server): "auto" is still 0.16.0, says
        # so in the report only, and the panel stays quiet; "required" leaves everything as it is and says why.
        before_menus = menus()
        bare = launch('0', active=True, capability=False, no_steam=True)
        shows(bare, item, 'unchecked')
        summary(bare, "not used (Steam's folder could not be read")
        assert (game / ordinary).is_file() and content.is_file() and other.is_file()
        assert not notices(before_menus), notices(before_menus)
        setting('required')
        before = journal.read_bytes()
        before_menus = menus()
        bare = launch('0', active=False, capability=False, no_steam=True)
        shows(bare, item, 'unknown')
        summary(bare, "unknown (Steam's folder could not be read")
        assert journal.read_bytes() == before and (game / ordinary).is_file()
        assert 'unknown' in notices(before_menus)
        setting(None)
        # The account's list decides: the item no account here... 403 is not listed for the first account.
        on = launch(first, active=True, capability=True)
        shows(on, item, 'enabled')
        shows(on, other_id, 'not listed')
        assert content.is_file() and not other.exists() and (game / ordinary).read_bytes() == b'#usda fixture'
        assert 'content-' + other_id in previous_ids(), 'not listed withdrew without a rollback copy (I2)'
        assert next(p for p in on['packages'] if p['id'] == 'gmod-rtx-remix')['time_updated'] == 99
        before = journal.read_bytes()
        saved = archive(item).with_suffix('.partial')
        archive(item).rename(saved)
        kept = launch(first, active=True, capability=True)
        assert kept['deployment']['outcome'] == 'kept' and journal.read_bytes() == before
        saved.rename(archive(item))
        saved_content = archive(content_id).with_suffix('.partial')
        archive(content_id).rename(saved_content)
        assert launch(first, active=True, capability=True)['deployment']['outcome'] == 'kept'
        assert content.is_file() and journal.read_bytes() == before
        saved_content.rename(archive(content_id))
        # The second account switched RTX off: withdrawn with a rollback copy, the player's edits kept.
        mine = b'player edit\x00with bytes\r\n'
        write(game / edited, mine)
        write(game / texture, b'player texture')
        off = launch(second, active=False, capability=True)
        shows(off, item, 'disabled')
        shows(off, content_id, 'not listed')
        assert other.is_file() and not (game / ordinary).exists() and not content.exists()
        assert (game / edited).read_bytes() == mine and (game / texture).read_bytes() == b'player texture'
        assert previous_ids() == {'gmod-rtx-remix', 'content-' + content_id}, 'not listed must keep a rollback copy too'
        before = journal.read_bytes()
        refusal = cli(second, 'rollback', expected=1)
        assert refusal['outcome'] == 'refused' and 'switched off for this Steam account' in refusal['error']
        # Steam closed: "auto" rolls back as 0.16.0 does, "required" refuses.
        assert cli('0', 'rollback', '--dry-run')['outcome'] == 'planned'
        setting('required')
        assert 'required' in cli('0', 'rollback', '--dry-run', expected=1)['error']
        setting(None)
        subscriptions(second, [])
        assert 'not subscribed with this Steam account' in cli(second, 'rollback', '--dry-run', expected=1)['error']
        subscriptions(second, [(item, True), (other_id, False), (server_id, False)])
        assert cli(first, 'rollback', '--dry-run')['outcome'] == 'planned'
        cfg['allow']['workshop'] = []
        write_json(config, cfg)
        assert 'no longer allowlisted' in cli(first, 'rollback', '--dry-run', expected=1)['error']
        cfg['allow']['workshop'] = [item]
        write_json(config, cfg)
        # M4: an invalid config or journal fails rollback exactly as with workshop.account "off" (0.16.0's code path).
        good_config = config.read_bytes()
        write(config, b'{"schema": 1, "unknown_key": true}')
        assert cli(first, 'rollback', '--dry-run')['outcome'] == 'planned'
        write(config, good_config)
        write(journal, b'{"broken')

        def raw_rollback():
            result = run([args.nlctl, 'rollback', game, '--json', '--dry-run'], env=dict(environment, NL_TEST_STEAM_ACCOUNT=first))
            return result.returncode, result.stdout
        auto_result = raw_rollback()
        setting('off')
        assert raw_rollback() == auto_result, 'an invalid journal must fail rollback as before'
        setting(None)
        write(journal, before)
        assert before == journal.read_bytes()
        back = launch(first, active=True, capability=True)
        assert (game / ordinary).read_bytes() == b'#usda fixture' and (game / edited).read_bytes() == mine
        assert content.read_bytes() == content_id.encode() and not other.exists()
        assert (game / texture).read_bytes() == b'package texture'
        assert (game / 'native-loader/backup/originals' / texture).read_bytes() == b'player texture'
        assert back['activation']['outcome'] == 'active'
        # An unreadable list. "auto": 0.16.0's decisions for this start, so 403 (subscribed in the shared record) returns.
        write(account_file(first), b'subscribedfiles { appid 4000 broken')
        blind = launch(first, active=True, capability=False)
        shows(blind, item, 'unchecked')
        summary(blind, 'not used (the subscriptions file is incomplete or malformed')
        assert (game / ordinary).is_file() and content.is_file() and other.is_file() and (game / edited).read_bytes() == mine
        # "required": nothing is activated, installed, updated or removed; nothing is withdrawn on disk.
        setting('required')
        before = journal.read_bytes()
        before_menus = menus()
        held = launch(first, active=False, capability=False)
        shows(held, item, 'unknown')
        assert journal.read_bytes() == before and (game / ordinary).is_file() and content.is_file()
        assert held['session']['module_dependencies'] == []
        assert 'unknown' in notices(before_menus)
        # A new shared archive during such a start cannot replace the saved generation.
        archive(item).rename(saved)
        runtime_manifest['version'] = '2.0.0'
        write_json(runtime / 'native/manifest.json', runtime_manifest)
        pack(runtime, item)
        launch(first, active=False, capability=False)
        assert journal.read_bytes() == before
        archive(item).unlink()
        saved.rename(archive(item))
        runtime_manifest['version'] = '1.0.0'
        write_json(runtime / 'native/manifest.json', runtime_manifest)
        # "required", Steam closed with a deployed generation: the same.
        launch('0', active=False, capability=False)
        assert journal.read_bytes() == before and (game / ordinary).is_file()
        setting(None)
        subscriptions(first, [(item, False), (content_id, False)])
        launch(first, active=True, capability=True)
        assert not other.exists() and (game / ordinary).read_bytes() == b'#usda fixture'
        # The account changes between the reads: read again; still changing, "auto" falls back, "required" holds.
        changed = launch(first, active=True, capability=False, after=second)
        shows(changed, item, 'unchecked')
        assert any('account changed' in note for note in changed['deployment']['notes'])
        setting('required')
        before = journal.read_bytes()
        assert any('account changed' in note for note in launch(first, active=False, capability=False, after=second)['deployment']['notes'])
        assert journal.read_bytes() == before
        setting(None)
        launch(first, active=True, capability=True)
        # Steam rewrites the list while it is read: the second read decides (I3's bounded retry).
        rewritten = case / 'rewritten.vdf'
        write(rewritten, list_text([(item, False), (content_id, False)], extra='"time_last_updated" "123456789"'))
        retried = launch(first, active=True, capability=True, extra={'NL_TEST_STEAM_REWRITE': str(rewritten)})
        shows(retried, item, 'enabled')
        assert account_file(first).read_bytes() == rewritten.read_bytes(), 'the test hook did not rewrite the list'
        # A value a later Steam adds beside the list or beside appid changes nothing (I5).
        write(account_file(first), b'"stamp" "1" ' + list_text([(item, False), (content_id, False)],
                                                              extra='"sync_cookie" "9" "settings" { "x" "y" }'))
        future = launch(first, active=True, capability=True)
        shows(future, item, 'enabled')
        subscriptions(first, [(item, False), (content_id, False)])
        # userdata moved with a junction (I5): read through it. A junction in place of the list itself is refused.
        moved = case / 'moved-account'
        (steam / 'userdata' / first).rename(moved)
        command(['cmd.exe', '/d', '/c', 'mklink', '/J', steam / 'userdata' / first, moved])
        try:
            shows(launch(first, active=True, capability=True), item, 'enabled')
        finally:
            os.rmdir(steam / 'userdata' / first)
            moved.rename(steam / 'userdata' / first)
        path = account_file(first)
        path.unlink()
        target = case / 'linked-list'
        target.mkdir()
        command(['cmd.exe', '/d', '/c', 'mklink', '/J', path, target])
        try:
            linked = launch(first, active=True, capability=False)
            shows(linked, item, 'unchecked')
        finally:
            os.rmdir(path)
        subscriptions(first, [(item, False), (content_id, False)])
        launch(first, active=True, capability=True)
        # First host keeps running with its files. The next host must not activate its last-good generation.
        ready = case / 'ready'
        held_env = dict(environment, NL_TEST_STEAM_ACCOUNT=first)
        with subprocess.Popen([str(exe), '--m4-hold', str(ready)], cwd=game, env=held_env,
                              creationflags=subprocess.CREATE_NO_WINDOW) as holder:
            try:
                deadline = time.monotonic() + PATIENCE
                while not ready.exists() and time.monotonic() < deadline and holder.poll() is None:
                    time.sleep(.05)
                assert ready.exists()
                before = journal.read_bytes()
                blocked = launch(second, active=False, capability=None)
                assert blocked['deployment']['blocked_by'] == 'running_game' and blocked['deployment']['operations'] == 0
                assert 'running' in blocked['activation']['reason'] and journal.read_bytes() == before and content.is_file()
                pending = read(journal)
                pending['pending'] = {'transaction': pending['next'], 'action': 'apply', 'steps': []}
                pending['next'] += 1
                write_json(journal, pending)
                try:
                    interrupted = launch(second, active=False, capability=None)
                    assert 'pending transaction' in interrupted['activation']['reason']
                    assert interrupted['session']['module_dependencies'] == [] and read(journal) == pending
                finally:
                    write(journal, before)
            finally:
                holder.terminate()
        # Not listed for this account while Steam's shared record still has a subscriber: reversible (I2).
        subscriptions(second, [])
        gone = launch(second, active=False, capability=True)
        shows(gone, item, 'not listed')
        assert 'gmod-rtx-remix' in previous_ids() and not (game / ordinary).exists()
        assert not (game / 'garrysmod/cfg/addonnomount.txt').exists()
        reported = cli(second, 'status')
        assert any(f'{item}: not listed' in note for note in reported['workshop_subscriptions'])
        launch(first, active=True, capability=True)
        # Same installed archives, shared record and private lists. "off" repeats the 0.16.0 decisions.
        setting('off')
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
            legacy = launch(identity, active=True, capability=False)
            assert content.is_file() and other.is_file()
            shows(legacy, item, 'unchecked')
            if args.reference_proxy:
                command([reference_bin / 'gmod.exe', '--m4-probe', case / 'reference-probe.json'], cwd=reference_game, env=environment)
                released = read(reference_game / 'garrysmod/data/native-loader/status.json')
                assert released['activation']['outcome'] == legacy['activation']['outcome']
                assert released['packages'] == legacy['packages']
                assert (reference_game / ordinary).read_bytes() == (game / ordinary).read_bytes()
        setting(None)
        write(game / 'garrysmod/cfg/addonnomount.txt', f'addonnomount {{ 1 "{item}" }}'.encode())
        gmod = launch(first, active=False, capability=True)
        assert any("GMod's addon list" in row['reason'] for row in gmod['deployment']['skipped'])
        assert (game / edited).read_bytes() == mine
        for source in ('local', 'dev_folders'):
            local_archive = case / 'local.gma'
            shutil.copy2(archive(item), local_archive)
            cfg['allow'] = {source: [str(local_archive if source == 'local' else runtime)]}
            write_json(config, cfg)
            explicit = launch('0', active=True, capability=None)
            assert source.removesuffix('s') in {p['source'] for p in explicit['packages']}
            cfg['allow'] = {}
            write_json(config, cfg)
            launch('0', active=False, capability=None)
        (game / 'garrysmod/cfg/addonnomount.txt').unlink()
        cfg['allow'] = {'workshop': [item]}
        write_json(config, cfg)
        # Hand-over case 1: RTX's own item waits for its download while another item is switched off.
        # The withdrawal happens at once; RTX's package is carried forward unchanged and RTX stays on.
        subscriptions(first, [(item, False), (content_id, False)])
        launch(first, active=True, capability=True)
        archive(item).rename(saved)
        subscriptions(first, [(item, False), (content_id, True)])
        carried = launch(first, active=True, capability=True)
        at_once = carried['deployment']['outcome'] == 'deployed' and not content.exists() and (game / ordinary).is_file()
        assert any('carried forward' in note for note in carried['deployment']['notes']), carried['deployment']['notes']
        saved.rename(archive(item))
        launch(first, active=True, capability=True)
        assert not content.exists() and (game / ordinary).is_file()
        # Hand-over case 2: switched off, then unsubscribed by 0.16.0's rule (no record, no folder): the
        # backup in previous is pruned while the current generation stays.
        subscriptions(first, [(item, False)])
        subscriptions(second, [(item, True)])
        launch(first, active=True, capability=True)
        launch(second, active=False, capability=True)
        item_folder = archive(item).parent
        parked = case / 'parked-item'
        item_folder.rename(parked)
        shared_record((content_id, server_id, other_id))
        subscriptions(second, [])
        launch(second, active=False, capability=True)
        pruned = 'gmod-rtx-remix' not in previous_ids()
        parked.rename(item_folder)
        shared_record((item, content_id, server_id, other_id))
        # Hand-over case 3: a rollback hold that matches the filtered plan does not keep a withdrawal waiting.
        launch(first, active=True, capability=True)
        subscriptions(second, [(item, True)])
        launch(second, active=False, capability=True)
        assert cli(first, 'rollback')['outcome'] == 'rolled-back'
        hold = launch(second, active=False, capability=True)
        withdrawn = not (game / ordinary).exists()
        print(f'1. Withdrawal at once while another package downloads, that package kept: {at_once}')
        print(f'2. Confirmed unsubscribe pruned the previous-only Workshop package: {pruned}')
        print(f'3. Withdrawal after a matching rollback hold removed the owned root: {withdrawn} ({hold["deployment"]["outcome"]})')
        assert at_once and pruned and withdrawn, 'a withdrawal by the user must not wait (ADR 0313)'
    print('PASS Workshop account deployment, recovery, two accounts, the three settings, contention, rollback and privacy')


if __name__ == '__main__':
    main()
