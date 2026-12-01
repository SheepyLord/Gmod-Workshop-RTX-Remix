"""Compile and run a standalone C++ unit test from the runtime patch series with MSVC."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

import runtime_patch_text as patches


SCRIPT = r'''param([string]$Repo, [string]$Source, [string]$IncludeDir)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Repo 'tools/lib/VsDevEnv.psm1')
if ($env:VSCMD_ARG_TGT_ARCH -ne 'x64' -and -not (Find-VsInstallation)) { exit 77 }
Enter-VsDevEnv | Out-Null
$env:TEMP = $env:TMP = (Get-Location).Path
$includeArgs = @()
if ($IncludeDir) { $includeArgs = @('/I', $IncludeDir) }
& cl.exe /nologo /EHsc /std:c++17 /O2 /W4 /WX /UNDEBUG /utf-8 @includeArgs $Source /Feunit.exe /Founit.obj
if ($LASTEXITCODE) { exit $LASTEXITCODE }
& .\unit.exe
exit $LASTEXITCODE
'''


def run_unit(source: str, *headers: str, include_dir: Path | None = None) -> str:
    """Rebuild the test and its headers from the patches, compile them together and return their output."""
    if os.name != 'nt':
        raise unittest.SkipTest('MSVC x64 Build Tools unavailable')
    scratch = patches.REPO / 'out' / 'tmp'
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=Path(source).stem + '-', dir=scratch) as directory:
        root = Path(directory)
        for name in (source, *headers):
            file = root / name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(patches.rebuilt(name), encoding='utf-8')
        script = root / 'run.ps1'
        script.write_text(SCRIPT, encoding='utf-8')
        command = ['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(script),
                   '-Repo', str(patches.REPO), '-Source', source]
        if include_dir is not None:
            command.extend(['-IncludeDir', str(include_dir.resolve())])
        result = subprocess.run(command, cwd=root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                text=True, errors='replace', timeout=300)
        if result.returncode == 77:
            raise unittest.SkipTest('MSVC x64 Build Tools unavailable')
        if result.returncode:
            raise AssertionError(f'{source} exited with {result.returncode}\n{result.stdout}')
        return result.stdout
