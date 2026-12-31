<#
.SYNOPSIS
Configures, builds and tests the C++ loader with MSVC x64, CMake presets and Ninja.

.EXAMPLE
tools\build.ps1                          # Debug build, then CTest
tools\build.ps1 -Config Release -NoTests
tools\build.ps1 -Clean                   # delete out\build\<preset> first
tools\build.ps1 -VisibleDesktop          # tests' windows on the screen (NL_TESTS_VISIBLE_DESKTOP=1)
tools\build.ps1 -Config Release -ReleaseTrust   # rehearsal of a v* tag's build: release signing trust, never bundled
#>
[CmdletBinding()]
param(
    [ValidateSet('Debug', 'Release')] [string] $Config = 'Debug',
    [switch] $Clean,
    [switch] $NoTests,
    [switch] $VisibleDesktop,
    # Builds with the release trust tier a v* tag's GitHub build gets (only release keys in the loader and nlctl),
    # without pretending to be GitHub. The build folder is marked as a rehearsal; package_loader.py refuses to bundle
    # it, and the next build without this switch builds the development tier again and removes the mark.
    [switch] $ReleaseTrust,
    # How many compilers and tests at once (default: tools\lib\courtesy.py, 4 while somebody is at the computer, else 12).
    [ValidateRange(0, 64)] [int] $Jobs = 0
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$preset = "win64-$($Config.ToLowerInvariant())"

Import-Module (Join-Path $PSScriptRoot 'lib\VsDevEnv.psm1') -Force

# The MSVC environment and the scratch TEMP are for this build only: every process variable is put
# back as it was when the script ends, however it ends (R1-018). PowerShell hashtables compare names
# case-insensitively, as Windows does.
$savedEnvironment = @{}
foreach ($entry in [Environment]::GetEnvironmentVariables('Process').GetEnumerator()) { $savedEnvironment[$entry.Key] = $entry.Value }
function Restore-Environment {
    foreach ($entry in @([Environment]::GetEnvironmentVariables('Process').GetEnumerator())) {
        if (-not $savedEnvironment.ContainsKey($entry.Key)) { [Environment]::SetEnvironmentVariable($entry.Key, $null, 'Process') }
    }
    foreach ($entry in $savedEnvironment.GetEnumerator()) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value, 'Process') }
}

# A person at the computer comes first: idle priority, which every compiler inherits, and few of them. A build server
# has nobody to wait for.
if (-not $Jobs) {
    # (-E -s, not -I: courtesy.py imports its neighbour. Without a number CMake would take every processor.)
    $Jobs = [int](python -E -s -B (Join-Path $PSScriptRoot 'lib\courtesy.py') --number)
    if ($LASTEXITCODE -ne 0 -or $Jobs -lt 1) { $Jobs = 4 }
}
$self = Get-Process -Id $PID
$savedPriority = $self.PriorityClass
if ($env:GITHUB_ACTIONS -ne 'true') { $self.PriorityClass = 'Idle' }

function Invoke-Tool([string] $Description, [string] $Exe, [string[]] $Arguments) {
    # Native tools report failure through the exit code; their stderr is not an error by itself.
    $ErrorActionPreference = 'Continue'
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Description failed (exit code $LASTEXITCODE)" }
}

if ($Clean) {
    $buildDir = Join-Path $repo "out\build\$preset"
    if (Test-Path $buildDir) { Remove-Item -Recurse -Force $buildDir }
}

# Compiler and test scratch stays inside the repo (AGENTS.md rule 9).
$scratch = Join-Path $repo 'out\tmp'
New-Item -ItemType Directory -Force -Path $scratch | Out-Null

Push-Location $repo
try {
    Enter-VsDevEnv
    $env:TEMP = $scratch
    $env:TMP = $scratch
    # Release optimisation is independent of the signing trust tier. Reset a cached option on every run.
    $trustOption = if ($ReleaseTrust -or ($env:NL_RELEASE_BUILD -eq '1' -and $env:GITHUB_ACTIONS -eq 'true' -and
                        $env:GITHUB_EVENT_NAME -eq 'push' -and $env:GITHUB_REF -clike 'refs/tags/v*')) { 'ON' } else { 'OFF' }
    # The rehearsal's mark goes in before anything is built, so a rehearsal that fails half way is still marked; an
    # ordinary build removes it only once it has built the development tier over it (package_loader.py.md).
    $buildDir = Join-Path $repo "out\build\$preset"
    $rehearsalMark = Join-Path $buildDir 'release-trust-rehearsal.txt'
    if ($ReleaseTrust) {
        New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
        Set-Content -LiteralPath $rehearsalMark -Encoding ascii -Value @(
            'Built by tools\build.ps1 -ReleaseTrust: a local rehearsal of a v* tag''s release-trust build.',
            'tools\package_loader.py refuses to bundle it. Build without -ReleaseTrust to return to the development tier.')
        Write-Host 'Release-trust rehearsal: this build trusts only the release keys and is never bundled.' -ForegroundColor Yellow
    }
    # Every registered test runs through lib\hidden_desktop.py, also under a plain `ctest` (lib\hidden_desktop_tests.cmake,
    # read at the end of the root project() call; the root CMakeLists.txt is a source of the packaged modules' records).
    $testLauncher = (Join-Path $PSScriptRoot 'lib\hidden_desktop_tests.cmake').Replace('\', '/')
    Invoke-Tool 'CMake configure' cmake @('--preset', $preset, "-DNL_RELEASE_BUILD=$trustOption",
                                          "-DCMAKE_PROJECT_native_loader_INCLUDE=$testLauncher")
    Invoke-Tool 'Build' cmake @('--build', '--preset', $preset, '--parallel', "$Jobs")
    # The package's texture packer, a project of its own (ADR 0750).
    if ($Config -eq 'Release') {
        Invoke-Tool 'Build of texpack' powershell @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'texpack\build.ps1'), '-Jobs', "$Jobs")
    }
    if (-not $ReleaseTrust -and (Test-Path -LiteralPath $rehearsalMark)) { Remove-Item -LiteralPath $rehearsalMark -Force }
    if (-not $NoTests) {
        # CTest and every test it starts run on a desktop that is never shown (lib\hidden_desktop.py): no test
        # window or console reaches the screen or takes the keyboard focus. -VisibleDesktop shows them.
        if ($VisibleDesktop) { $env:NL_TESTS_VISIBLE_DESKTOP = '1' }
        $launcher = Join-Path $PSScriptRoot 'lib\hidden_desktop.py'
        Invoke-Tool 'Tests' python @('-I', '-B', $launcher, '--', 'ctest', '--preset', $preset, '--parallel', "$([Math]::Max(2, $Jobs))")
    }
} finally {
    Pop-Location
    Restore-Environment
    $self.PriorityClass = $savedPriority
}
Write-Host "Build $preset OK: $(Join-Path $repo "out\build\$preset")"
