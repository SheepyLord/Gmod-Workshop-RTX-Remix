<#
.SYNOPSIS
Runs every check in the repo: documentation conventions, Python tool tests, C++ build and tests.

.DESCRIPTION
Run this before finishing any change. Each tools\**\tests folder is run from its parent
folder with "python -m unittest discover -s tests", so tests import the scripts beside them.

.EXAMPLE
tools\test.ps1
tools\test.ps1 -SkipNative         # Python and convention checks only
tools\test.ps1 -Config Release
tools\test.ps1 -VisibleDesktop     # tests' windows on the screen (NL_TESTS_VISIBLE_DESKTOP=1)
tools\test.ps1 -Config Release -ReleaseTrust   # the gate a v* tag's build runs, with release signing trust (a rehearsal)
#>
[CmdletBinding()]
param(
    [ValidateSet('Debug', 'Release')] [string] $Config = 'Debug',
    [switch] $SkipNative,
    [switch] $VisibleDesktop,
    # Builds with tools\build.ps1 -ReleaseTrust, then runs every check against that build: the gate of a v* tag's
    # GitHub build, rehearsed locally. Its build is never bundled; the next ordinary run builds the development tier.
    [switch] $ReleaseTrust
)
$ErrorActionPreference = 'Stop'
if ($ReleaseTrust -and $SkipNative) { throw '-ReleaseTrust rehearses the release build: it cannot be combined with -SkipNative.' }
$repo = Split-Path -Parent $PSScriptRoot
# Test programs run on a desktop that is never shown (lib\hidden_desktop.py), so no window or console they open
# reaches the screen or takes the keyboard focus. -VisibleDesktop runs them on the screen's desktop instead.
$launcher = Join-Path $PSScriptRoot 'lib\hidden_desktop.py'
$savedVisible = $env:NL_TESTS_VISIBLE_DESKTOP
if ($VisibleDesktop) { $env:NL_TESTS_VISIBLE_DESKTOP = '1' }
$failed = [System.Collections.Generic.List[string]]::new()
# Test scratch stays inside the repo (AGENTS.md rule 9); tempfile and child processes use TEMP/TMP.
$scratch = Join-Path $repo 'out\tmp'
New-Item -ItemType Directory -Force -Path $scratch | Out-Null

function Invoke-Step([string] $Name, [scriptblock] $Body) {
    Write-Host "==> $Name" -ForegroundColor Cyan
    $ErrorActionPreference = 'Continue'   # native tools signal failure through exit codes
    $global:LASTEXITCODE = 0
    $savedTemp, $savedTmp = $env:TEMP, $env:TMP
    $env:TEMP = $scratch
    $env:TMP = $scratch
    try {
        & $Body
        if ($LASTEXITCODE -ne 0) { throw "exit code $LASTEXITCODE" }
    } catch {
        Write-Host "FAILED: $Name ($_)" -ForegroundColor Red
        $failed.Add($Name)
    } finally {
        $env:TEMP = $savedTemp
        $env:TMP = $savedTmp
    }
}

Invoke-Step 'repo conventions (tools\check_repo.py)' { python (Join-Path $repo 'tools\check_repo.py') }

# The native build first: some Python tests cross-check against nlctl and the bootstrap, and skip
# those checks when nothing is built (R1-021).
if (-not $SkipNative) {
    Invoke-Step "C++ build and tests ($Config)" {
        & (Join-Path $PSScriptRoot 'build.ps1') -Config $Config -VisibleDesktop:$VisibleDesktop -ReleaseTrust:$ReleaseTrust
    }
}

$testDirs = Get-ChildItem (Join-Path $repo 'tools') -Recurse -Directory -Filter tests |
    Where-Object { $_.FullName.Substring($repo.Length + 1) -notmatch '(^|\\)(__pycache__|out|build)(\\|$)' } | Sort-Object FullName
foreach ($dir in $testDirs) {
    $group = $dir.Parent.FullName
    Invoke-Step "python tests ($($group.Substring($repo.Length + 1)))" {
        Push-Location $group
        try { python -I -B $launcher -- python -m unittest discover -s tests -q } finally { Pop-Location }
    }
}
$env:NL_TESTS_VISIBLE_DESKTOP = $savedVisible

if ($failed.Count) {
    Write-Host ("{0} step(s) failed: {1}" -f $failed.Count, ($failed -join '; ')) -ForegroundColor Red
    exit 1
}
Write-Host 'All checks passed.' -ForegroundColor Green
