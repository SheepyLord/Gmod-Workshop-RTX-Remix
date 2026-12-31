"""Compiles programs of the runtime's patches that need Zstandard, against third_party/zstd (ADR 0750)."""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

import runtime_patch_text as patches

SCRIPT = r'''param([string]$Repo, [string]$Name, [string]$Sources)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Repo 'tools/lib/VsDevEnv.psm1')
if ($env:VSCMD_ARG_TGT_ARCH -ne 'x64' -and -not (Find-VsInstallation)) { exit 77 }
Enter-VsDevEnv | Out-Null
$env:TEMP = $env:TMP = (Get-Location).Path
$zstd = Join-Path $Repo 'third_party\zstd\lib'
$c = Get-ChildItem "$zstd\common\*.c", "$zstd\compress\*.c", "$zstd\decompress\*.c" | ForEach-Object FullName
New-Item -ItemType Directory obj | Out-Null
& cl.exe /nologo /c /O2 /MP4 /DZSTD_LEGACY_SUPPORT=0 /Foobj\ @c | Out-Null
if ($LASTEXITCODE) { exit $LASTEXITCODE }
& cl.exe /nologo /EHsc /std:c++17 /O2 /W4 /WX /UNDEBUG /utf-8 /I $zstd @($Sources -split ';') obj\*.obj "/Fe$Name.exe" /Fo.\
exit $LASTEXITCODE
'''


def build(case: unittest.TestCase, name: str, *files: str) -> Path:
    """The program made of these files of the patches (its C++ sources and headers), in a folder that goes with the test."""
    if os.name != 'nt':
        raise unittest.SkipTest('MSVC x64 Build Tools unavailable')
    scratch = patches.REPO / 'out' / 'tmp'
    scratch.mkdir(parents=True, exist_ok=True)
    folder = tempfile.TemporaryDirectory(prefix=name + '-', dir=scratch)
    case.addCleanup(folder.cleanup)
    root = Path(folder.name)
    for file in files:
        (root / file).parent.mkdir(parents=True, exist_ok=True)
        (root / file).write_text(patches.rebuilt(file), encoding='utf-8')
    (root / 'build.ps1').write_text(SCRIPT, encoding='utf-8')
    done = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(root / 'build.ps1'), '-Repo', str(patches.REPO),
                           '-Name', name, '-Sources', ';'.join(file for file in files if file.endswith('.cpp'))],
                          cwd=root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace', timeout=300)
    if done.returncode == 77:
        raise unittest.SkipTest('MSVC x64 Build Tools unavailable')
    if done.returncode:
        raise AssertionError(f'{name} does not compile\n{done.stdout[-3000:]}')
    return root / f'{name}.exe'
