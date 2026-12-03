# Build the offline host and its local DLL stand-ins in a caller-owned temporary folder.
param([Parameter(Mandatory)][string] $Source, [Parameter(Mandatory)][string] $Scratch, [switch] $OptionalModules)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
Import-Module (Join-Path $repo 'tools/lib/VsDevEnv.psm1') -Force
$env:TEMP = $env:TMP = (Resolve-Path -LiteralPath $Scratch).Path
Enter-VsDevEnv | Out-Null
$sourceDir = (Resolve-Path -LiteralPath $Source).Path
Push-Location -LiteralPath $Scratch
try {
    $flags = @('/nologo','/std:c++17','/EHsc','/MT','/W4','/WX','/utf-8')
    $extra = @()
    if ($OptionalModules) {
        & ml64 /nologo /c /Fofixture_context.obj (Join-Path $sourceDir 'fixture_context.asm')
        if ($LASTEXITCODE) { exit $LASTEXITCODE }
        $flags += '/DNL_TEST_HOOKS'
        $extra = @((Join-Path $sourceDir 'optional_provider.cpp'),'fixture_context.obj')
    }
    & cl @flags /LD (Join-Path $sourceDir 'provider.cpp') @extra /Fe:materialsystem.dll
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    Copy-Item -LiteralPath materialsystem.dll -Destination vstdlib.dll
    Copy-Item -LiteralPath materialsystem.dll -Destination tier0.dll
    & cl @flags "/I$(Join-Path $repo 'third_party/gmod/include')" (Join-Path $sourceDir 'host.cpp') /Fe:host.exe
    exit $LASTEXITCODE
} finally { Pop-Location }
