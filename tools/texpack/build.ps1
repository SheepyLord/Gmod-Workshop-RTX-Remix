<#
.SYNOPSIS
Builds texpack.exe, the packer of the RTX package's textures (ADR 0750), into out\build\texpack.

.EXAMPLE
tools\texpack\build.ps1            # tools\build.ps1 -Config Release and tools\pack_textures.py run it by themselves
#>
[CmdletBinding()]
param([ValidateRange(1, 64)] [int] $Jobs = 6)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$build = Join-Path $repo 'out\build\texpack'
$scratch = Join-Path $repo 'out\tmp'
New-Item -ItemType Directory -Force -Path $scratch | Out-Null
$saved = $env:TEMP, $env:TMP
Import-Module (Join-Path $repo 'tools\lib\VsDevEnv.psm1')
if ($env:VSCMD_ARG_TGT_ARCH -ne 'x64') { Enter-VsDevEnv | Out-Null }
try {
    $env:TEMP = $env:TMP = $scratch
    $ErrorActionPreference = 'Continue'     # a native tool reports failure by its exit code
    & cmake -S $PSScriptRoot -B $build -G Ninja '-DCMAKE_BUILD_TYPE=Release' '-DCMAKE_C_COMPILER=cl.exe' '-DCMAKE_CXX_COMPILER=cl.exe'
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & cmake --build $build --parallel $Jobs
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
} finally {
    $env:TEMP, $env:TMP = $saved
}
Write-Host "Built $build\texpack.exe"
