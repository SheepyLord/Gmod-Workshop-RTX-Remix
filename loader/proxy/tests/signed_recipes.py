"""Run the compiled proxies against fixture DLLs and schema-1 packages in a synthetic Steam library."""
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from busy_computer import PATIENCE, keep_normal_priority  # noqa: E402


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes((json.dumps(value) + '\n').encode())


def run(argv, **kwargs):
    return subprocess.run(list(map(str, argv)), check=True, capture_output=True, timeout=PATIENCE,
                          creationflags=subprocess.CREATE_NO_WINDOW, **kwargs)


def read(path):
    return json.loads(path.read_bytes())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('repo', 'host', 'proxy', 'runtime', 'fixtures', 'nlctl', 'scratch'):
        parser.add_argument('--' + name, type=Path, required=True)
    parser.add_argument('--early-runtime', required=True, type=Path)
    parser.add_argument('--launcher', type=Path)
    args = parser.parse_args()
    keep_normal_priority()
    args.scratch.mkdir(parents=True, exist_ok=True)
    assert args.scratch.resolve().is_relative_to(args.repo / 'out')
    sys.path.insert(0, str(args.repo / 'tools'))
    import package_fixes
    reviewed = package_fixes.patch_sets()[0]
    duplicate, remaining = reviewed['patches']
    marker = {'name': 'fixture_marker', 'find': b'NLM5PATCH:BEFORE'.hex(), 'offset': 10, 'replace': b'AFTER!'.hex()}
    doc = {'schema': 1, 'sequence': 17, 'sets': [
        {'module': 'engine.dll', 'label': 'fixture', 'patches': [
            marker, dict(duplicate, name='same_bytes'), {'name': 'ambiguous', 'find': '0000', 'replace': '00'}]},
        {'module': 'engine.dll', 'label': 'other engine', 'patches': [
            {'name': 'other_build', 'find': b'MISSING_NL_PATTERN'.hex(), 'replace': 'ff'}]}]}
    key = args.repo / 'loader/tests/keys/test-only.json'
    with tempfile.TemporaryDirectory(dir=args.scratch) as tmp:
        scratch = Path(tmp)
        package = scratch / 'package'
        run([sys.executable, '-B', args.repo / 'tools/package_runtime.py', '--runtime', args.runtime, '--out', package,
             '--id', 'gmod-rtx-remix', '--version', '1.0.0', '--no-system-vulkan'])
        base_manifest = read(package / 'native/manifest.json')
        dll_rel = 'native/payload/' + base_manifest['remix']['entry']
        normal_dll = (package / dll_rel).read_bytes()
        case_names = ('signed', 'unsigned', 'tampered', 'missing', 'unknown', 'malformed', 'journal-file', 'journal-sig',
                      'off', 'off-insecure', 'vanilla', 'attach-fails', 'foreign', 'general', 'signed-only', 'large-file', 'large-sig', 'bad-sig', 'early', 'post-commit', 'conditions', 'wrong-folder')
        for case in case_names:
            rel = 'native/payload/recipes/render-recipes.json'
            source = package / rel
            sidecar = Path(str(source) + '.sig')
            variant = dict(doc, unexpected=True) if case == 'malformed' else doc
            if case == 'conditions':
                variant = dict(doc, sets=[dict(doc['sets'][0], when=[{'file':'bin/win64/vstdlib.dll','contains':'004'},
                    {'file':'bin/win64/vstdlib.dll','lacks':'007'}]), doc['sets'][1]])
            write_json(source, variant)
            dll_data = args.early_runtime.read_bytes() if case == 'early' else normal_dll
            (package / dll_rel).write_bytes(dll_data)
            sidecar.unlink(missing_ok=True)
            if case not in ('unsigned', 'missing'):
                run([args.nlctl, 'sign', '--purpose', 'render-recipes', '--key', key, source])
            if case == 'large-file':
                source.write_bytes(source.read_bytes() + b' ' * (256 * 1024))
            if case == 'large-sig':
                sidecar.write_bytes(sidecar.read_bytes() + b' ' * 8192)
            if case == 'bad-sig':
                sidecar.write_bytes(b'{')
            if case == 'tampered':
                source.write_bytes(source.read_bytes().replace(b'"sequence": 17', b'"sequence": 18'))
            if case == 'unknown':
                envelope = read(sidecar)
                envelope['signatures'][0]['key'] = 'unknown'
                write_json(sidecar, envelope)
            if case == 'missing':
                source.unlink()
            manifest = dict(base_manifest, kinds=[*base_manifest['kinds'], 'patch-set'], patch_sets=[reviewed],
                            files=base_manifest['files'].copy())
            manifest['files'][dll_rel] = {'size': len(dll_data), 'sha256': hashlib.sha256(dll_data).hexdigest()}
            if case == 'signed-only':
                manifest['kinds'] = base_manifest['kinds']
                del manifest['patch_sets']
            if case == 'general':
                manifest['patch_sets'] = [{'module': 'engine.dll', 'patches': [dict(marker, name='general_marker')]}]
            if case == 'foreign':
                manifest['id'] = 'other-runtime'
            for path in (source, sidecar):
                if path.is_file():
                    data = path.read_bytes()
                    manifest['files'][path.relative_to(package).as_posix()] = {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
            write_json(package / 'native/manifest.json', manifest)
            run([args.nlctl, 'manifest', package])  # no new manifest keys or kinds
            root = scratch / case / 'steamapps/common/game'
            bin_folder = root / 'bin/win64'
            bin_folder.mkdir(parents=True)
            (root / 'garrysmod').mkdir()
            if args.launcher:
                exe = root / 'gmod_win64.exe'
                shutil.copy2(args.launcher, bin_folder / 'launcher.dll')
                shutil.copy2(args.proxy, bin_folder / 'wsock32.dll')
                # The forwarding wsock32.dll hands the start to the loader's winmm.dll beside it (ADR 0324).
                shutil.copy2(Path(args.proxy).with_name('winmm.dll'), bin_folder / 'winmm.dll')
            else:
                exe = bin_folder / 'gmod.exe'
                shutil.copy2(args.proxy, bin_folder / 'winmm.dll')
            shutil.copy2(args.host, exe)
            shutil.copy2(args.fixtures / 'engine.dll', bin_folder / 'engine.dll')
            cfg = {'schema': 1, 'allow': {'dev_folders': [str(package)]}}
            if case in ('off', 'off-insecure'):
                cfg['patch_sets'] = {'allow_rtx_render_patches': False}
            if case == 'vanilla':
                cfg['remix'] = {'enabled': False}
            write_json(root / 'native-loader/config.json', cfg)
            if case.startswith('journal-'):
                run([args.nlctl, 'apply', root])
                current = read(root / 'native-loader/state.json')['current']
                deployed = root / current['packages'][0]['payload'] / 'recipes' / (sidecar.name if case == 'journal-sig' else source.name)
                stamp = deployed.stat()
                data = bytearray(deployed.read_bytes())
                data[-1] ^= 1
                deployed.write_bytes(data)
                os.utime(deployed, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
            if case == 'conditions':
                (bin_folder / 'vstdlib.dll').write_bytes(b'VEngineCvar007')
            if case == 'post-commit':
                (root / 'garrysmod/data/native-loader/status.json').mkdir(parents=True)
            probe = root / 'probe.json'
            env = {k: v for k, v in os.environ.items() if k not in ('NATIVE_LOADER_DISABLE', 'DXVK_CONFIG_FILE', 'DXVK_RTX_CONFIG_FILE')}
            env['NATIVE_LOADER_EXIT_REPORT'] = 'off'
            env['NL_M5_EXPECT_PATCH_ROWS'] = str({'signed':5, 'general':5, 'signed-only':4, 'early':6, 'wrong-folder':1,
                'off':0, 'vanilla':0, 'foreign':0, 'attach-fails':0, 'post-commit':0}.get(case, 2))
            if case == 'early':
                env['PATH'] = str(bin_folder) + os.pathsep + env.get('PATH', '')
            if case == 'attach-fails':
                env['NL_M4_FAIL_ATTACH'] = '1'
            extra = ['-insecure'] if case in ('off-insecure', 'general') else []
            probe_bin = bin_folder
            if case == 'wrong-folder':
                probe_bin = root / 'other'; probe_bin.mkdir()
                shutil.copy2(args.fixtures / 'engine.dll', probe_bin / 'engine.dll')
            run([exe, '--m5-probe', probe, probe_bin, *extra], env=env, cwd=root)
            observed = read(probe)
            if case == 'post-commit':
                assert observed['engine_at_attach'] == 'NLM5PATCH:AFTER!'
                assert 'runtime stays active' in (root / 'native-loader/logs/loader.log').read_text(encoding='utf-8')
                continue
            report = read(root / 'garrysmod/data/native-loader/status.json')
            assert report['process_id'] == observed['process_id'], case
            assert 'signed-render-recipes' in report.get('capabilities', []), case + ': missing test-build capability'
            active = report['activation']['outcome'] == 'active'
            assert active == (case not in ('off', 'vanilla', 'attach-fails')), (case, report['activation']['reason'])
            expected = 'AFTER!' if case in ('signed', 'general', 'signed-only') else 'BEFORE'
            assert observed['engine_at_attach'] == 'NLM5PATCH:' + expected, (case, observed['engine_at_attach'])
            summary = report['session']
            assert summary['render_recipes_allowed'] == (case not in ('off', 'off-insecure'))
            if case in ('signed', 'unsigned', 'tampered'):
                assert observed['reviewed_lighting_at_attach'] == observed['reviewed_world_at_attach'] == 'b80200000090', (case, observed)
            notes = [n for n in summary['notes'] if n.startswith('Render recipes:')]
            session_path = root / 'garrysmod/data/native-loader/session.json'
            session = read(session_path) if session_path.exists() else {}
            patches = session.get('patches', [])
            if case == 'signed':
                assert len(notes) == 1 and '17' in notes[0] and 'test-only' in notes[0], notes
                assert summary['render_recipes'] == session['render_recipes'] == {'sequence': 17, 'key': 'test-only'}
                indexed = {p['name']: p for p in patches}
                assert len(patches) == len(indexed) == summary['patches'] == 5, patches
                assert indexed['fixture_marker']['result'] == 'applied'
                assert indexed['other_build']['result'] == 'absent' and indexed['other_build']['label'] == 'other engine'
                assert indexed['ambiguous']['result'] == 'skipped' and 'more than once' in indexed['ambiguous']['reason']
                assert indexed['same_bytes']['source'] == 'signed-file' and duplicate['name'] not in indexed
                assert indexed[remaining['name']]['source'] == 'manifest'
                assert indexed[remaining['name']]['result'] == indexed['same_bytes']['result'] == 'applied'
                # Move to a newer signed generation, then let the journal restore the earlier one.
                write_json(source, dict(doc, sequence=18))
                run([args.nlctl, 'sign', '--purpose', 'render-recipes', '--key', key, source])
                manifest['version'] = '1.1.0'
                for path in (source, sidecar):
                    data = path.read_bytes()
                    manifest['files'][path.relative_to(package).as_posix()] = {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
                write_json(package / 'native/manifest.json', manifest)
                for sequence in (18, 17):
                    if sequence == 17:
                        run([args.nlctl, 'rollback', root])
                    run([exe, '--m5-probe', probe, bin_folder], env=env, cwd=root)
                    again = read(root / 'garrysmod/data/native-loader/status.json')
                    assert again['activation']['outcome'] == 'active' and again['session']['render_recipes']['sequence'] == sequence
                    assert read(probe)['engine_at_attach'] == 'NLM5PATCH:AFTER!'
            elif case == 'signed-only':
                assert summary['render_recipes'] == {'sequence': 17, 'key': 'test-only'} and len(patches) == 4
                assert all(p['source'] == 'signed-file' for p in patches)
            elif case == 'early':
                assert summary['render_recipes']['sequence'] == 17
                signed = [p for p in patches if p['source'] == 'signed-file']
                assert len(signed) == 4 and all(p['result'] == 'missed-before-activation' for p in signed), patches
                assert observed['engine_now'] == 'NLM5PATCH:BEFORE'
            elif case == 'wrong-folder':
                assert not any(p['source'] == 'signed-file' for p in patches), patches
            elif case == 'conditions':
                refused = summary['render_recipe_not_applicable']
                assert len(refused) == 1 and refused == session['render_recipe_not_applicable']
                assert refused[0]['condition']['contains'] == '004'
                assert all(p['name'] not in ('fixture_marker','same_bytes','ambiguous') for p in patches)
                assert observed['reviewed_lighting_at_attach'] == 'ff9001020304'
            elif case == 'general':
                rows = [p for p in patches if p['name'] == 'general_marker']
                assert len(rows) == 1 and rows[0]['source'] == 'manifest' and rows[0]['result'] == 'skipped', patches
            elif case == 'off-insecure':
                assert not notes and summary['render_recipes'] is None
                assert [p['name'] for p in patches] == [p['name'] for p in reviewed['patches']]
                assert all(p['source'] == 'manifest' for p in patches)
            elif case in ('off', 'vanilla', 'attach-fails', 'foreign'):
                assert not notes and not patches and summary['render_recipes'] is None, (case, summary)
            else:
                assert summary['render_recipes'] is None and len(notes) == 1, (case, notes)
                assert [p['name'] for p in patches] == [p['name'] for p in reviewed['patches']], (case, patches)
                assert all(p['source'] == 'manifest' for p in patches)
                reason = {'tampered': 'did not verify', 'unsigned': '.sig is missing', 'missing': '.json is missing',
                          'unknown': 'trusted', 'malformed': 'unknown JSON field', 'bad-sig': 'JSON',
                          'large-file': 'exceeds its size limit', 'large-sig': 'exceeds its size limit'}.get(case, 'differs from the journal')
                assert reason in notes[0], (case, notes)
            if notes:
                log = (root / 'native-loader/logs/loader.log').read_text(encoding='utf-8')
                assert sum(notes[0] in line for line in log.splitlines()) == 1, (case, notes)
            print('ok', case, flush=True)


if __name__ == '__main__':
    main()
