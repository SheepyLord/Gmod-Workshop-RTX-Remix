<#
.SYNOPSIS
Builds the RTX package's native modules that come from other repositories (R16, ADR 0106): the RTX fixes'
two variants each of gmcl_RTXFixesBinary, gmcl_rtxwater and gmcl_rtxdebug, and the Advanced Material Editor's RTX bridge, from
the sources and commits in tools\ci\pins.json. See build_modules.ps1.md.

.EXAMPLE
tools\ci\build_modules.ps1
tools\ci\build_modules.ps1 -Only fixes,fixes-classic
#>
param(
    # Where the built modules go, as <part>\<path in the part> (default out\ci\built).
    [string] $Out,
    # Scratch for checkouts and builds (default out\ci\work).
    [string] $Work,
    # An existing clone of the fixes fork with the pinned commits; default: cloned from GitHub.
    [string] $FixesClone,
    # An existing garrysmod_common checkout at the pinned commit with its submodules; default: cloned.
    [string] $GmodCommon,
    # An existing premake5.exe 5.0.0-beta2; default: the pinned official archive, downloaded and checked.
    [string] $Premake,
    # The workflow run that builds them (recorded with each module).
    [string] $RunUrl,
    [ValidateSet('fixes','fixes-classic','rtxwater','rtxwater-classic','rtxdebug','rtxdebug-classic','advmat')]
    [string[]] $Only = @('fixes', 'fixes-classic', 'rtxwater', 'rtxwater-classic', 'rtxdebug', 'rtxdebug-classic', 'advmat'),
    # MSVC toolset and Windows SDK the recorded builds used (garrysmod_common projects).
    [string] $VCToolsVersion = '14.44.35207',
    [string] $WindowsSdk = '10.0.26100.0',
    # Optional local classic helper checkout with its submodule repositories.
    [string] $GmodCommonClassic
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module (Join-Path $repo 'tools\lib\VsDevEnv.psm1') -Force
$pins = Get-Content (Join-Path $PSScriptRoot 'pins.json') -Raw | ConvertFrom-Json
if (-not $Out) { $Out = Join-Path $repo 'out\ci\built' }
if (-not $Work) { $Work = Join-Path $repo 'out\ci\work' }
New-Item -ItemType Directory -Force $Out, $Work, (Join-Path $Work 'tmp') | Out-Null
$Out = (Resolve-Path -LiteralPath $Out).Path
$Work = (Resolve-Path -LiteralPath $Work).Path
if ($Premake) { $Premake = (Resolve-Path -LiteralPath $Premake).Path }
# Compiler and tool scratch stays inside the work folder (AGENTS.md rule 9).
$env:TEMP = $env:TMP = Join-Path $Work 'tmp'
$provenance = [ordered]@{}

function Invoke-Native([string] $What, [scriptblock] $Body) {
    # The exit code decides. What a tool writes to stderr (git's warnings) is passed on as text: Windows
    # PowerShell would otherwise stop at its first line.
    $ErrorActionPreference = 'Continue'
    & $Body 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE) { throw "$What failed (exit $LASTEXITCODE)" }
}
function Get-Native([scriptblock] $Body, [switch] $Required) {
    # A query's output lines; when it fails, nothing (or an error with -Required).
    $ErrorActionPreference = 'Continue'
    $lines = @(& $Body 2>$null | ForEach-Object { "$_".Trim() })
    if ($LASTEXITCODE) {
        if ($Required) { throw "$Body failed (exit $LASTEXITCODE)" }
        return @()
    }
    $lines
}
function Get-Sha256([string] $Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLower() }
function Add-Built([string] $File, [string] $Part, [string] $Rel, [hashtable] $Source) {
    $target = Join-Path $Out (Join-Path $Part $Rel)
    New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
    Copy-Item -LiteralPath $File -Destination $target -Force
    $sha = Get-Sha256 $target
    $provenance[$sha] = [ordered]@{ part = $Part; path = $Rel.Replace('\', '/') } + $Source + @{ run = $RunUrl }
    "built $Part/$Rel ($((Get-Item $target).Length) bytes, SHA-256 $sha)"
}
function Find-One([string] $Root, [string] $Name) {
    $found = @(Get-ChildItem -LiteralPath $Root -Recurse -Filter $Name -File | Sort-Object LastWriteTime -Descending)
    if (-not $found) { throw "no $Name under $Root" }
    $found[0].FullName
}
function Assert-Tree([string] $Checkout, $Recorded, [string] $What) {
    # The index as a tree (git write-tree stores its objects in this checkout only), then each recorded
    # path's object id in it: the check needs no pushed commit (R19).
    $tree = @(Get-Native -Required { git -C $Checkout write-tree })[-1]
    $wrong = @(foreach ($entry in $Recorded.PSObject.Properties) {
        $id = @(Get-Native { git -C $Checkout rev-parse "${tree}:$($entry.Name)" })[-1]
        if ("$id" -ne $entry.Value) { "$($entry.Name) is $id, recorded $($entry.Value)" }
    })
    if ($wrong) { throw "$What differ from the recorded tree:`n$($wrong -join "`n")" }
    "${What}: the recorded tree ($(@($Recorded.PSObject.Properties | ForEach-Object { "$($_.Name) $($_.Value.Substring(0, 12))" }) -join ', '))"
}
function Format-Tree($Recorded) { @($Recorded.PSObject.Properties | ForEach-Object { "$($_.Name) $($_.Value)" }) -join ', ' }

# --- premake 5.0.0-beta2 ---------------------------------------------------------------------------
if (-not $Premake) {
    $zip = Join-Path $Work 'premake.zip'
    Invoke-WebRequest -Uri $pins.premake.url -OutFile $zip -UseBasicParsing
    if ((Get-Sha256 $zip) -ne $pins.premake.archive_sha256) { throw "premake archive does not match its pin" }
    Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $Work 'premake') -Force
    $Premake = Find-One (Join-Path $Work 'premake') 'premake5.exe'
}
$version = (& $Premake --version) -join ' '
if ($version -notmatch [regex]::Escape($pins.premake.version)) { throw "premake is '$version', not $($pins.premake.version)" }

# A fresh checkout of each library matters to MSBuild. It can retain objects compiled against
# earlier external headers even after the module itself has been rebuilt.
$stage = (New-Item -ItemType Directory -Path (Join-Path $Work ("m-" + [IO.Path]::GetRandomFileName()))).FullName
function New-PinnedCheckout($Destination, $Repository, $Commit, $Local, [switch]$FixesSources) {
    if ($Local) {
        if (-not (Test-Path -LiteralPath (Join-Path $Local '.git'))) { throw "missing source checkout: $Local" }
        Invoke-Native 'clone local sources' { git clone --quiet --shared --no-checkout -- $Local $Destination }
    } else {
        Invoke-Native 'initialise source checkout' { git init --quiet $Destination }
        Invoke-Native 'set source remote' { git -C $Destination remote add origin $Repository }
    }
    if (-not (Get-Native { git -C $Destination cat-file -t $Commit })) {
        Invoke-Native 'fetch pinned source' { git -C $Destination fetch --quiet --depth=1 --no-tags $Repository $Commit }
    }
    if ($FixesSources) {
        Invoke-Native 'select native sources' { git -C $Destination sparse-checkout set --no-cone /.gitattributes /premake5.lua /public/ /source/ }
    }
    Invoke-Native 'checkout pin' { git -C $Destination checkout --quiet --detach $Commit }
    $have = Get-Native -Required { git -C $Destination rev-parse HEAD }
    if ($have -ne $Commit) { throw "expected $Commit, checked out $have" }
}
function Set-RecordedTree($Checkout, $Pin, [string]$What, [string[]]$IncludePaths = @()) {
    $filters = @($IncludePaths | ForEach-Object { "--include=$_" })
    foreach ($patch in $Pin.patches) {
        Invoke-Native "apply $patch" { git -C $Checkout apply --cached @filters (Join-Path $repo $patch) }
    }
    Assert-Tree $Checkout $Pin.patched_tree $What
    Invoke-Native "materialise $What" { git -C $Checkout checkout -- . }
}
function New-Common($Destination, $Pin, $Local) {
    New-PinnedCheckout $Destination $Pin.repository $Pin.commit $Local
    Set-RecordedTree $Destination $Pin 'patched helper'
    # Materialise gitlinks from the parent's recorded URL, including the nested MinHook checkout.
    $paths = @($Pin.submodules.PSObject.Properties.Name | Sort-Object Length)
    foreach ($path in $paths) {
        $parent = $Destination
        $rel = $path
        foreach ($ancestor in $paths) {
            if ($path.StartsWith($ancestor + '/')) {
                $parent = Join-Path $Destination $ancestor
                $rel = $path.Substring($ancestor.Length + 1)
            }
        }
        $wanted = $Pin.submodules.$path
        $link = Get-Native -Required { git -C $parent rev-parse "HEAD:$rel" }
        $expectedLink = if ($path -eq 'sourcesdk-minimal' -and $Pin.sdk_gitlink) { $Pin.sdk_gitlink } else { $wanted }
        if ($link -ne $expectedLink) { throw "unexpected gitlink for $path ($link, expected $expectedLink)" }
        $url = Get-Native -Required { git -C $parent config -f .gitmodules --get "submodule.$rel.url" }
        $localChild = if ($Local) { Join-Path $Local $path }
        $child = Join-Path $Destination $path
        New-PinnedCheckout $child $url $wanted $localChild
        if ($Pin.submodule_patches -and $Pin.submodule_patches.$path) {
            Set-RecordedTree $child $Pin.submodule_patches.$path "patched $path"
        }
    }
}
function New-ClassicImports($Common, $Pin, $LibExe, $Record) {
    $libdir = New-Item -ItemType Directory -Force (Join-Path $Common 'sourcesdk-minimal/lib/public/win64')
    Push-Location -LiteralPath $libdir.FullName
    try {
        foreach ($item in $Pin.import_libraries.PSObject.Properties) {
            $name = $item.Name
            $def = Join-Path $repo $item.Value.definition
            $sha = Get-Sha256 $def
            if ($sha -ne $item.Value.sha256) { throw "$name export definition differs from its pin" }
            Invoke-Native "make AMD64 $name import library" { & $LibExe /nologo /machine:x64 /Brepro "/def:$def" "/out:$name.lib" }
            $Record[$name] = @{ definition = $item.Value.definition; definition_sha256 = $sha; library_sha256 = (Get-Sha256 "$name.lib") }
        }
    } finally { Pop-Location }
}
Enter-VsDevEnv | Out-Null
$msbuildProps = @("/p:Platform=x64", "/p:VCToolsVersion=$VCToolsVersion", "/p:WindowsTargetPlatformVersion=$WindowsSdk")
$toolsUsed = @{ premake = $version; premake_sha256 = (Get-Sha256 $Premake); vc_tools = $VCToolsVersion; windows_sdk = $WindowsSdk }
$client = $pins.fixes.client_build
$clientProps = Join-Path $repo $client.props
$xSource = $GmodCommon
$fixes = $null
$fixesSource = @{ repository = $pins.fixes.repository; commit = $pins.fixes.base
                  patches = ($pins.fixes.patches -join ', '); patched_native_tree = (Format-Tree $pins.fixes.patched_tree) }

# Water and debug compile the same open check against the same patched SDK as their fixes client.
function Set-WaterSources([string] $checkout) {
    if (-not (Get-Native { git -C $checkout cat-file -t $pins.fixes.rtxwater_commit })) {
        Invoke-Native 'fetch RTX Water at its pin' { git -C $checkout fetch --quiet --depth=1 --no-tags $pins.fixes.repository $pins.fixes.rtxwater_commit }
    }
    Invoke-Native 'rtx_water at its pin' { git -C $checkout restore "--source=$($pins.fixes.rtxwater_commit)" --staged --worktree -- source/rtx_water }
    foreach ($patch in @($pins.fixes.rtxwater_patches)) {
        Invoke-Native "apply $patch" { git -C $checkout apply --cached '--include=source/rtx_water/*' (Join-Path $repo $patch) }
    }
    Invoke-Native 'write the patched rtx_water' { git -C $checkout checkout -- source/rtx_water }
    Assert-Tree $checkout $pins.fixes.rtxwater_tree 'RTX Water'
}

function Build-FixesClient {
    Push-Location -LiteralPath $checkout
    try {
        Invoke-Native "premake ($line fixes)" { & $Premake --os=windows "--gmcommon=$common" @rename vs2022 }
        $project = Join-Path $checkout "$moduleName.vcxproj"
        Invoke-Native "msbuild $moduleName" { msbuild $project /nologo /m:2 /v:minimal "/p:Configuration=$($client.configuration)" "/p:ForceImportAfterCppTargets=$clientProps" @msbuildProps }
        $dll = Join-Path $checkout "x86_64/$($client.configuration)/$($moduleName)_win64.dll"
        $recipe = $fixesSource + $lineRecipe + @{ configuration = $client.configuration; property_sheet = $client.props
            how = "compiled: premake $($pins.premake.version) + MSBuild $($client.configuration) x64 with $($client.props)" }
        Add-Built $dll 'fixes' "modules\$($moduleName)_win64.dll" $recipe
        $symbols = Join-Path $Work 'symbols'
        New-Item -ItemType Directory -Force $symbols | Out-Null
        $pdb = [IO.Path]::ChangeExtension($dll, '.pdb')
        Copy-Item -LiteralPath $pdb -Destination $symbols -Force
    } finally { Pop-Location }
}

function Build-Water {
    Push-Location -LiteralPath $checkout
    try {
        Invoke-Native "premake ($line Water)" { & $Premake --os=windows "--gmcommon=$common" @rename vs2022 }
        $project = Join-Path $checkout "$waterName.vcxproj"
        Invoke-Native "msbuild $waterName" { msbuild $project /nologo /m:2 /v:minimal /p:Configuration=Release @msbuildProps }
        $file = "$($waterName)_win64.dll"
        Add-Built (Join-Path $checkout "x86_64/Release/$file") 'fixes' "modules\$file" ($optionalRecipe + @{
            repository = $pins.fixes.repository; commit = $pins.fixes.rtxwater_commit
            patches = ($pins.fixes.rtxwater_patches -join ', '); patched_native_tree = (Format-Tree $pins.fixes.rtxwater_tree)
            how = "compiled: Version 4 Water with its patches, premake + MSBuild Release x64" })
    } finally { Pop-Location }
}

function Build-DebugModule {
    $debug = Join-Path $lineDir 'debug'
    Copy-Item -Recurse (Join-Path $repo $pins.rtxdebug.source) $debug
    Invoke-Native 'prepare the recorded debug source' { git -C $debug init --quiet }
    # The corresponding-source checkout contains the originating blob bytes, including line endings.
    [IO.File]::WriteAllText((Join-Path $debug '.git/info/attributes'), ("* -text" + [Environment]::NewLine))
    Invoke-Native 'stage the debug source' { git -C $debug add --all }
    Set-RecordedTree $debug $pins.rtxdebug 'patched debug'
    $remix = Join-Path $checkout 'public/include'
    Push-Location -LiteralPath $debug
    try {
        Invoke-Native "premake ($line debug)" { & $Premake --os=windows "--gmcommon=$common" "--remixinclude=$remix" @rename vs2022 }
        $solution = Find-One $debug 'RTXDebugModule.sln'
        if ($debug.Contains('!')) {
            # Under a path with "!" (this machine's repository path) the pinned generator writes a wrong
            # absolute IntDir (packages/fixes/licenses/rtxdebug/Source.md): the helper libraries first,
            # then the module itself with a relative IntDir.
            $project = Find-One $debug "$debugName.vcxproj"
            $references = @(([xml](Get-Content -LiteralPath $project -Raw)).Project.ItemGroup.ProjectReference.Include | Where-Object { $_ })
            foreach ($reference in $references) {
                $path = Join-Path (Split-Path $project) $reference
                Invoke-Native "msbuild $reference" { msbuild $path /nologo /m:2 /v:minimal /p:Configuration=Release @msbuildProps }
            }
            Invoke-Native "msbuild $debugName" { msbuild $project /nologo /m:2 /v:minimal /p:Configuration=Release /p:BuildProjectReferences=false '/p:IntDir=obj\Release\' @msbuildProps }
        } else {
            Invoke-Native "msbuild $debugName" { msbuild $solution /nologo /m:2 /v:minimal "-t:$debugName" /p:Configuration=Release @msbuildProps }
        }
        $file = "$($debugName)_win64.dll"
        Add-Built (Find-One $debug $file) 'fixes' "modules\$file" ($optionalRecipe + @{
            repository = $pins.rtxdebug.repository; commit = $pins.rtxdebug.commit
            patches = ($pins.rtxdebug.patches -join ', '); patched_native_tree = (Format-Tree $pins.rtxdebug.patched_tree)
            how = "compiled: recorded debug checkout with its engine-line patch, premake + MSBuild Release x64" })
    } finally { Pop-Location }
}

foreach ($line in 'x86-64','classic') {
    $classic = $line -eq 'classic'
    $suffix = if ($classic) { '-classic' } else { '' }
    $buildFixes = $Only -contains ("fixes" + $suffix)
    $buildWater = $Only -contains ("rtxwater" + $suffix)
    $buildDebug = $Only -contains ("rtxdebug" + $suffix)
    if (-not ($buildFixes -or $buildWater -or $buildDebug -or (-not $classic -and $Only -contains 'advmat'))) { continue }
    $lineDir = (New-Item -ItemType Directory (Join-Path $stage $line)).FullName
    $checkout = Join-Path $lineDir 'fixes'
    $common = Join-Path $lineDir 'common'
    $definitions = [ordered]@{}
    $targets = $pins.optional_module_lines.$line
    $pin = $pins.($targets.sdk_pin)
    $waterName = $targets.rtxwater
    $debugName = $targets.rtxdebug
    if ($classic) {
        New-Common $common $pin $GmodCommonClassic
        $lib = Join-Path (Find-VsInstallation) "VC/Tools/MSVC/$VCToolsVersion/bin/Hostx64/x64/lib.exe"
        New-ClassicImports $common $pin $lib $definitions
        $moduleName = 'gmcl_RTXFixesBinaryMain'
        $rename = @('--classic-fixes')
    } else {
        New-Common $common $pin $xSource
        $fixes = $checkout
        $GmodCommon = $common
        $moduleName = 'gmcl_RTXFixesBinary'
        $rename = @()
    }
    $donor = $FixesClone
    if ($classic -and $fixes -and -not $donor) { $donor = $fixes }
    New-PinnedCheckout $checkout $pins.fixes.repository $pins.fixes.base $donor -FixesSources
    Set-RecordedTree $checkout $pins.fixes 'patched fixes' $pins.fixes.patch_paths
    $lineRecipe = @{ engine_line = $line; garrysmod_common = $pin; toolchain = $toolsUsed
                     import_libraries = $definitions }
    if ($buildFixes) { Build-FixesClient }
    if ($buildWater -or $buildDebug) {
        Set-WaterSources $checkout
        $optionalRecipe = $lineRecipe + @{ configuration = 'Release'; sdk_pin = $targets.sdk_pin; fixes_base = $pins.fixes.base; fixes_tree = $pins.fixes.patched_tree
            open_check_tree = $pins.fixes.rtxwater_tree; open_check_patches = $pins.fixes.rtxwater_patches }
        if ($buildWater) { Build-Water }
        if ($buildDebug) { Build-DebugModule }
    }
}
# --- the Advanced Material Editor's RTX bridge, from this repository's copy of its source -----------
if ($Only -contains 'advmat') {
    $build = Join-Path $stage 'advmat'
    $source = Join-Path $repo $pins.advmat_bridge.source
    Invoke-Native 'cmake configure (advmat)' { cmake -S $source -B $build -G 'Visual Studio 17 2022' -A x64 -DADVMAT_RTX_BUILD_GMOD_MODULE=ON -DADVMAT_RTX_BUILD_TESTS=ON "-DGARRYSMOD_COMMON_INCLUDE_DIR=$GmodCommon/include" }
    Invoke-Native 'cmake build (advmat)' { cmake --build $build --config Release }
    # Its writer test builds a game root under %TEMP% and fails once that folder's path is longer than
    # about 75 characters (a material with every texture role passes MAX_PATH; RESEARCH.md, R16): the
    # runner's own temporary folder, or the shortest folder this repository's out\ offers, is short enough.
    $testTemp = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { Join-Path $repo 'out\t' }
    New-Item -ItemType Directory -Force $testTemp | Out-Null
    $env:TEMP = $env:TMP = $testTemp
    try { Invoke-Native 'ctest (advmat)' { ctest --test-dir $build -C Release --output-on-failure } }
    finally { $env:TEMP = $env:TMP = Join-Path $Work 'tmp' }
    $dll = Find-One $build 'gmcl_advmat_rtx_bridge_win64.dll'
    Add-Built $dll 'advanced-material-editor' 'bin\gmcl_advmat_rtx_bridge_win64.dll' @{ repository = $pins.advmat_bridge.repository; commit = $pins.advmat_bridge.commit
        how = "compiled: this repository's copy of native/rtx_bridge ($($pins.advmat_bridge.source)), CMake Visual Studio 17 2022 x64 Release, its tests run" }
}

$path = Join-Path $Out 'provenance-modules.json'
$builtCount = $provenance.Count
# Separate -Only invocations can populate the same output. Keep a previous record only when its
# binary still exists with that hash. Read paths from the output, never from the old JSON.
if (Test-Path -LiteralPath $path) {
    $previous = (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json).binaries
    foreach ($part in 'fixes','advanced-material-editor') {
        $folder = Join-Path $Out $part
        if (-not (Test-Path -LiteralPath $folder)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $folder -File -Recurse -Filter '*.dll') {
            $hash = Get-Sha256 $file.FullName
            if (-not $provenance.Contains($hash) -and $previous.$hash) { $provenance[$hash] = $previous.$hash }
        }
    }
}
$record = [ordered]@{ binaries = $provenance; premake = $version; garrysmod_common = $pins.garrysmod_common.commit
                      garrysmod_common_patches = ($pins.garrysmod_common.patches -join ', ') }
[IO.File]::WriteAllText($path, ($record | ConvertTo-Json -Depth 12), [Text.UTF8Encoding]::new($false))
"modules: $builtCount built; $path"
