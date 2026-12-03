"""R16 (ADR 0106): the cache key of a binary build in the RTX package's workflow, a SHA-256 of exactly the
sources that build reads, so a cached build is reused only for the same sources.

  python tools/ci/cache_key.py runtime     # runtime/ (patches, base.json, the build script), the NUMOS pin, the collector,
                                           # and which files the runtime part ships
  python tools/ci/cache_key.py modules     # tools/ci/build_modules.ps1, its pins, the fixes' and RTX Water's
                                           # patches, the helper and SDK patches, classic import definitions and
                                           # generator, the client module's property sheet, and the debug module's
                                           # and the bridge's sources in packages/
  python tools/ci/cache_key.py hotloader   # the Model Hotloader's source copy, its build script and policy
  python tools/ci/cache_key.py delirium    # the active ragdolls' module: this repository's crate, its build script,
                                           # and the engine's pin (repository, commit, toolchain)

Prints the key (64 hex digits). Exit codes: 0 printed; 1 a NUMOS pin mismatch; 2 an unknown build name."""
import hashlib
import json
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
PINS = REPO / 'tools' / 'ci' / 'pins.json'


def files_under(*paths: str) -> list[Path]:
    found = []
    for rel in paths:
        path = REPO / rel
        if path.is_file():
            found.append(path)
        elif path.is_dir():
            found.extend(p for p in path.rglob('*') if p.is_file())
    return sorted(set(found))


def digest(paths: list[Path], extra: object = None) -> str:
    h = hashlib.sha256()
    for path in paths:
        h.update(path.relative_to(REPO).as_posix().encode('utf-8') + b'\0')
        # Line endings as git stores them: a checkout's conversion must not change the key.
        h.update(path.read_bytes().replace(b'\r\n', b'\n') + b'\0')
    h.update(json.dumps(extra, sort_keys=True).encode('utf-8'))
    return h.hexdigest()


def runtime() -> str:
    numos = json.loads(PINS.read_text(encoding='utf-8'))['numos']
    base = json.loads((REPO / 'runtime' / 'base.json').read_text(encoding='utf-8'))
    clone = base['clones']['submodules/numos']
    if (numos['repository'], numos['commit']) != (clone['url'], clone['commit']):
        raise SystemExit('cache_key: the NUMOS pin in tools/ci/pins.json differs from the clone in runtime/base.json')
    index = json.loads((REPO / 'packages' / 'runtime' / 'files.json').read_text(encoding='utf-8'))['files']
    # Which files the part ships decides what is collected, not their recorded hashes.
    shipped = sorted(rel for rel in index if rel.startswith('files/') and not rel.startswith('files/atmosphere/'))
    # runtime/'s Markdown documents the build; it is not read by it.
    sources = [p for p in files_under('runtime') if p.suffix.lower() != '.md']
    return digest(sorted(sources + files_under('tools/ci/collect_runtime.py', 'tools/lib/VsDevEnv.psm1')),
                  {'numos': numos, 'shipped': shipped})


def modules() -> str:
    pins = json.loads(PINS.read_text(encoding='utf-8'))
    used = {key: pins[key] for key in ('garrysmod_common', 'garrysmod_common_classic', 'premake', 'fixes',
                                       'rtxdebug', 'advmat_bridge', 'optional_module_lines')}
    classic = used['garrysmod_common_classic']
    sources = ['tools/ci/build_modules.ps1', 'tools/lib/VsDevEnv.psm1', *pins['fixes']['patches'],
               *used['garrysmod_common']['patches'], *classic['patches'], 'tools/ci/classic_exports.py',
               *(p for child in classic['submodule_patches'].values() for p in child['patches']),
               *(item['definition'] for item in classic['import_libraries'].values()),
               *pins['fixes'].get('rtxwater_patches', []),  # R19: RTX Water's own patches
               pins['fixes']['client_build']['props'],  # ADR 0291: the client module's compiler settings
               *pins['rtxdebug']['patches'], pins['rtxdebug']['source'], pins['advmat_bridge']['source']]
    return digest(files_under(*sources), used)


def hotloader() -> str:
    """The Model Hotloader's natives (ADR 0107): its source copy in packages/, the build script, the policy
    the build rewrites, and pins.json's hotloader entry."""
    pins = json.loads(PINS.read_text(encoding='utf-8'))
    sources = ['tools/ci/build_hotloader.ps1', 'tools/lib/VsDevEnv.psm1', 'tools/inputs.py', pins['hotloader']['source'],
               pins['hotloader']['policy']]
    return digest(files_under(*sources), pins['hotloader'])


def delirium() -> str:
    """The active ragdolls' module (ADR 0303): this repository's crate with its lock file, the build script, and
    pins.json's delirium entry, which names the engine's repository and commit, what is built of it and the toolchain."""
    pins = json.loads(PINS.read_text(encoding='utf-8'))
    sources = ['tools/ci/build_delirium.ps1', 'tools/lib/VsDevEnv.psm1', pins['delirium']['crate']]
    # "packaged" records what the module stored in packages/ was built from (this very key): it is no input.
    pin = {key: value for key, value in pins['delirium'].items() if key != 'packaged'}
    # The crate's Markdown documents it; the build does not read it.
    return digest([p for p in files_under(*sources) if p.suffix.lower() != '.md'], pin)


def main(argv=None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    builds = {'runtime': runtime, 'modules': modules, 'hotloader': hotloader, 'delirium': delirium}
    if len(argv) != 1 or argv[0] not in builds:
        print('usage: cache_key.py runtime|modules|hotloader|delirium', file=sys.stderr)
        return 2
    print(builds[argv[0]]())
    return 0


if __name__ == '__main__':
    sys.exit(main())
