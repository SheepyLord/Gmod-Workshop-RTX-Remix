<#
.SYNOPSIS
Installs or removes the identified bootstrap (bin\win64\winmm.dll and bin\win64\wsock32.dll), defaulting to the PoC install.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $GameRoot = 'H:\SteamLibrary\steamapps\common\GarrysMod_PoC',
    [ValidateSet('Debug', 'Release')] [string] $Config = 'Release',
    [switch] $Uninstall,
    [switch] $RemoveState,
    [switch] $AllowSteamManaged,
    [switch] $DefaultConfig,
    [switch] $ReplaceUntracked
)
$ErrorActionPreference = 'Stop'
if ($RemoveState -and -not $Uninstall) { throw '-RemoveState requires -Uninstall.' }
if ($DefaultConfig -and $Uninstall) { throw '-DefaultConfig installs; it does not go with -Uninstall.' }
if ($ReplaceUntracked -and $Uninstall) { throw '-ReplaceUntracked installs; it does not go with -Uninstall.' }
$repo = Split-Path -Parent $PSScriptRoot
$resolvedRoot = (Resolve-Path -LiteralPath $GameRoot).ProviderPath.TrimEnd('\', '/')
# The 64-bit game is bin\win64\gmod.exe on the x86-64 branch and gmod_win64.exe in the game folder on the main,
# prerelease and dev branches (ADR 0308). Both of the loader's files go into bin\win64 in either layout.
if (-not (Test-Path -LiteralPath (Join-Path $resolvedRoot 'bin\win64\gmod.exe') -PathType Leaf) -and
    -not (Test-Path -LiteralPath (Join-Path $resolvedRoot 'gmod_win64.exe') -PathType Leaf)) {
    throw "Not an x64 GMod install: $resolvedRoot"
}
$targetDir = Join-Path $resolvedRoot 'bin\win64'
$stateDir = Join-Path $resolvedRoot 'native-loader'
$receiptPath = Join-Path $stateDir 'bootstrap-install.json'
$replacedDir = Join-Path $stateDir 'replaced'
$originalDir = Join-Path $stateDir 'original'
$sourceDir = Join-Path $repo "out\build\win64-$($Config.ToLowerInvariant())\loader\proxy"

# winmm.dll starts the loader on the x86-64 branch and wsock32.dll on the others. A schema 1 receipt
# records the winmm pair at the top level (dll_sha256, pdb_sha256) and the optional wsock32 pair under "wsock32".
$units = foreach ($name in 'winmm', 'wsock32') {
    [pscustomobject]@{
        Name = $name
        Identity = "nl_$name.dll"
        Dll = Join-Path $targetDir "$name.dll"
        Pdb = Join-Path $targetDir "$name.pdb"
        SourceDll = Join-Path $sourceDir "$name.dll"
        SourcePdb = Join-Path $sourceDir "$name.pdb"
        OriginalDll = Join-Path $originalDir "$name.dll"
        OriginalPdb = Join-Path $originalDir "$name.pdb"
        ReplacedDll = Join-Path $replacedDir "$name.dll"
        ReplacedPdb = Join-Path $replacedDir "$name.pdb"
        Foreign = $false; ForeignPdb = $false; ReplaceUntracked = $false
        KnownDllHash = $null; KnownPdbHash = $null; Recorded = $false
    }
}

function Assert-OrdinaryPath([string] $Path) {
    if ((Test-Path -LiteralPath $Path) -and ((Get-Item -LiteralPath $Path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Refusing a reparse point: $Path"
    }
}
foreach ($path in @($resolvedRoot, (Join-Path $resolvedRoot 'bin'), $targetDir, $stateDir, $receiptPath, $replacedDir, $originalDir) +
                  @($units | ForEach-Object { $_.Dll, $_.Pdb, $_.ReplacedDll, $_.ReplacedPdb, $_.OriginalDll, $_.OriginalPdb })) {
    Assert-OrdinaryPath $path
}
if ((Test-Path -LiteralPath $stateDir) -and -not (Test-Path -LiteralPath $stateDir -PathType Container)) {
    throw "Loader state path is not a directory: $stateDir"
}

# Only the manifests of this library are consulted; no Steam files are changed.
$rootInfo = Get-Item -LiteralPath $resolvedRoot
if ($rootInfo.Parent.Name -ieq 'common' -and $rootInfo.Parent.Parent.Name -ieq 'steamapps') {
    foreach ($manifest in Get-ChildItem -LiteralPath $rootInfo.Parent.Parent.FullName -Filter 'appmanifest_*.acf' -File) {
        $text = [IO.File]::ReadAllText($manifest.FullName)
        if ($text -match '"installdir"\s+"([^"\r\n]+)"' -and $Matches[1] -ieq $rootInfo.Name -and -not $AllowSteamManaged) {
            throw "Steam manages '$resolvedRoot' ($($manifest.Name)); explicit -AllowSteamManaged is required."
        }
    }
}

function Test-LoaderIdentity([string] $Path, [string] $Identity) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
    return $version.OriginalFilename -ceq $Identity -and
        $version.InternalName -ceq $Identity -and $version.ProductName -ceq 'GMod Native Loader'
}
function Get-HashOrNull([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    # Also read files whose delete-access handle we hold until commit or rollback.
    $stream = [IO.File]::Open($Path, 'Open', 'Read', [IO.FileShare]::Read -bor [IO.FileShare]::Delete)
    try { return (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash } finally { $stream.Dispose() }
}
# What a receipt (or its "original" record) holds for one file of the bootstrap: winmm.dll's hashes are the
# record's own dll_sha256 and pdb_sha256, wsock32.dll's are those of its "wsock32" member.
function Get-Recorded($Record, [string] $Name) {
    if (-not $Record) { return $null }
    if ($Name -eq 'winmm') { return $Record }
    if ($Record.PSObject.Properties[$Name]) { return $Record.$Name }
    return $null
}
function Get-Field($Record, [string] $Field) {
    if ($Record -and $Record.PSObject.Properties[$Field]) { return $Record.$Field }
    return $null
}
$receipt = $null
if (Test-Path -LiteralPath $receiptPath) {
    $receipt = [IO.File]::ReadAllText($receiptPath) | ConvertFrom-Json
    if ($receipt.schema -ne 1) { throw 'Unsupported bootstrap install receipt.' }
}
$receiptOriginal = Get-Field $receipt 'original'
# A winmm.dll or wsock32.dll that is not the loader (another mod's DLL loader, say) is moved to
# native-loader\original with its .pdb, recorded in the receipt, and put back by -Uninstall (ADR 0035). Only one
# of each is kept: the one that was there first.
$units = foreach ($unit in $units) {
    $recorded = Get-Recorded $receipt $unit.Name
    $unit.KnownDllHash = Get-Field $recorded 'dll_sha256'
    $unit.KnownPdbHash = Get-Field $recorded 'pdb_sha256'
    $unit.Recorded = [bool] $unit.KnownDllHash
    $isLoader = Test-LoaderIdentity $unit.Dll $unit.Identity
    # The earlier installer never owned a socket DLL or its symbols. Only a positively identified
    # loader beside that receipt can be removed using the matching build's hashes.
    if ($Uninstall -and $receipt -and -not $unit.Recorded -and -not $isLoader) { continue }
    $unit.Foreign = (Test-Path -LiteralPath $unit.Dll) -and -not $isLoader
    if ($unit.Foreign) {
        # GetVersionInfo also returns empty fields when a sharing lock prevents reading the resource.
        [IO.File]::Open($unit.Dll, 'Open', 'Read', [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete).Dispose()
        if ($Uninstall) { throw "Refusing foreign $($unit.Name).dll: $($unit.Dll) (the loader is not installed there)" }
        if ((Test-Path -LiteralPath $unit.OriginalDll) -or (Test-Path -LiteralPath $unit.OriginalPdb)) {
            throw "Refusing foreign $($unit.Name).dll: $($unit.Dll); $originalDir already keeps the $($unit.Name).dll that was there first. Move one of the two away."
        }
    }
    $unit
}
function Assert-Unedited([string] $Path, [string] $RecordedHash, [string] $BuildPath, [string] $LoaderDll, [string] $Identity) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $actual = Get-HashOrNull $Path
    $expected = if ($RecordedHash) { $RecordedHash } else { Get-HashOrNull $BuildPath }
    if (-not $actual -or -not $expected -or $actual -cne $expected) {
        $hint = ''
        if ($RecordedHash -and $Path -eq $LoaderDll -and (Test-LoaderIdentity $Path $Identity)) {
            # A loader build the receipt does not record: typically a release bundle extracted over an
            # installed loader. The receipt then describes a DLL that is gone.
            $hint = " It is a loader build the receipt does not record (a bundle extracted over an installed loader?):" +
                " move $receiptPath aside, then install with -ReplaceUntracked, which keeps it in $replacedDir."
        }
        throw "Refusing to overwrite/remove a changed or untracked file: $Path (no matching recorded/build SHA-256).$hint"
    }
}
foreach ($unit in $units) {
    # The .pdb beside a foreign DLL goes with it, unless it is the loader's own: a DLL put over the
    # installed loader leaves the loader's .pdb behind, which the install then replaces as usual.
    $unit.ForeignPdb = $unit.Foreign -and (Test-Path -LiteralPath $unit.Pdb) -and
        (Get-HashOrNull $unit.Pdb) -cnotin @($unit.KnownPdbHash, (Get-HashOrNull $unit.SourcePdb))
    # -ReplaceUntracked: a loader no receipt records, such as a release bundle extracted by hand. Its DLL
    # passed the identity check above. Keep both files in native-loader\replaced during the install.
    # A receipt written before wsock32.dll existed records winmm.dll only: a wsock32.dll beside it is as
    # untracked as one without any receipt.
    $unit.ReplaceUntracked = $ReplaceUntracked -and -not $unit.Foreign -and -not $unit.Recorded -and
        ((Test-Path -LiteralPath $unit.Dll) -or (Test-Path -LiteralPath $unit.Pdb))
    if (-not $unit.ReplaceUntracked -and -not $unit.Foreign) {
        Assert-Unedited $unit.Dll $unit.KnownDllHash $unit.SourceDll $unit.Dll $unit.Identity
        Assert-Unedited $unit.Pdb $unit.KnownPdbHash $unit.SourcePdb $unit.Dll $unit.Identity
    }
}

# Plan every move before changing the game. A move without a destination keeps the file on the same
# volume until the operation commits. The delete-access probe also runs for the wrapper's -WhatIf.
$workDir = Join-Path $resolvedRoot ('.native-loader-' + [Guid]::NewGuid().ToString('N'))
$moves = [Collections.Generic.List[object]]::new()
# Open existing files and directories with the exact Windows right needed. A readable DLL can deny
# delete sharing, and a directory can allow removal while denying creation of the name during undo.
if (-not ('NativeLoader.BootstrapAccess' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using Microsoft.Win32.SafeHandles;

namespace NativeLoader {
    public static class BootstrapAccess {
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFile(string path, FileSystemRights access, FileShare share,
            IntPtr security, FileMode disposition, uint flags, IntPtr template);

        public static SafeFileHandle Open(string path, FileSystemRights access) {
            const uint BackupSemantics = 0x02000000; // lets OPEN_EXISTING open a directory
            var handle = CreateFile(path, access, FileShare.ReadWrite | FileShare.Delete,
                IntPtr.Zero, FileMode.Open, BackupSemantics, IntPtr.Zero);
            if (!handle.IsInvalid) return handle;
            var error = Marshal.GetLastWin32Error();
            handle.Dispose();
            throw new Win32Exception(error);
        }
    }
}
'@
}
$checkedParents = @{}
function Assert-CanPlace([string] $Path, [Security.AccessControl.FileSystemRights] $Right = 'CreateFiles') {
    $parent = [IO.Path]::GetDirectoryName($Path)
    if (-not (Test-Path -LiteralPath $parent)) {
        Assert-CanPlace $parent CreateDirectories
        return
    }
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) { throw "Expected a directory at $parent" }
    $key = "$Right|$parent"
    if ($checkedParents.ContainsKey($key)) { return }
    try { [NativeLoader.BootstrapAccess]::Open($parent, $Right).Dispose() }
    catch {
        $item = if ($Right -eq 'CreateDirectories') { 'a directory' } else { 'a file' }
        throw "Cannot create $item in $parent. $($_.Exception.GetBaseException().Message)"
    }
    $checkedParents[$key] = $true
}
function Add-FileMove([string] $From, [string] $To) {
    if (-not (Test-Path -LiteralPath $From)) { return }
    if (-not (Test-Path -LiteralPath $From -PathType Leaf)) { throw "Expected a file at $From" }
    try { [NativeLoader.BootstrapAccess]::Open($From, 'Delete').Dispose() }
    catch { throw "Cannot move or remove $From. $($_.Exception.GetBaseException().Message)" }
    Assert-CanPlace $From  # rollback may have to put this file back
    if ($To) { Assert-CanPlace $To } else { $To = Join-Path $workDir "old-$($moves.Count)" }
    $moves.Add(@($From, $To))
}

$copies = [ordered]@{}
$restored = [Collections.Generic.List[string]]::new()
$configPath = Join-Path $stateDir 'config.json'
$writeConfig = $false
$deleteTarget = $null
if ($Uninstall) {
    foreach ($unit in $units) {
        Add-FileMove $unit.Dll
        Add-FileMove $unit.Pdb
        $recorded = Get-Recorded $receiptOriginal $unit.Name
        foreach ($pair in @(@($unit.OriginalDll, $unit.Dll, 'dll_sha256'), @($unit.OriginalPdb, $unit.Pdb, 'pdb_sha256'))) {
            $kept, $target, $field = $pair
            $expected = Get-Field $recorded $field
            if (-not (Test-Path -LiteralPath $kept)) {
                if ($expected) { throw "Cannot put back missing original: $kept" }
                continue
            }
            if (-not $expected) { Write-Warning "Kept unrecorded file in place: $kept"; continue }
            if ((Get-HashOrNull $kept) -cne $expected) { throw "Cannot put back changed original: $kept" }
            Add-FileMove $kept $target
            $restored.Add($target)
        }
    }
    Add-FileMove $receiptPath
    if ($RemoveState -and (Test-Path -LiteralPath $stateDir)) {
        $deleteTarget = [IO.Path]::GetFullPath($stateDir)
        $expectedTarget = $resolvedRoot + [IO.Path]::DirectorySeparatorChar + 'native-loader'
        if (-not [string]::Equals($deleteTarget, $expectedTarget, [StringComparison]::OrdinalIgnoreCase)) { throw 'Unsafe state removal target.' }
        foreach ($entry in Get-ChildItem -LiteralPath $deleteTarget -Recurse -Force) { Assert-OrdinaryPath $entry.FullName }
        # R1-014: leave any user files and any journal nlctl still needs.
        $own = @('config.json', 'disable', 'session_cvars.json', 'logs\loader.log', 'remix\non-nvidia.conf') +
               @($units | ForEach-Object { "replaced\$($_.Name).dll", "replaced\$($_.Name).pdb" }) +
               @(1..5 | ForEach-Object { "logs\loader.log.$_" })
        foreach ($name in $own) {
            $path = Join-Path $deleteTarget $name
            if (Test-Path -LiteralPath $path -PathType Leaf) { Add-FileMove $path }
        }
        $remixDir = Join-Path $deleteTarget 'remix'
        if (Test-Path -LiteralPath $remixDir -PathType Container) {
            Get-ChildItem -LiteralPath $remixDir -File -Force | Where-Object { $_.Name -match '^(dxvk|rtx)-[0-9]+\.conf$' } |
                ForEach-Object { Add-FileMove $_.FullName }
        }
    }
    $action = 'Uninstall verified native loader bootstrap'
} else {
    foreach ($unit in $units) {
        if (-not (Test-LoaderIdentity $unit.SourceDll $unit.Identity) -or -not (Test-Path -LiteralPath $unit.SourcePdb -PathType Leaf)) {
            throw "Build the $Config bootstrap first: tools\build.ps1 -Config $Config"
        }
        foreach ($ext in 'Dll', 'Pdb') {
            $target = $unit.$ext
            $saveAs = $null
            if (($ext -eq 'Dll' -and $unit.Foreign) -or ($ext -eq 'Pdb' -and $unit.ForeignPdb)) {
                $saveAs = $unit."Original$ext"
            } elseif ($unit.ReplaceUntracked -and (Test-Path -LiteralPath $target)) {
                $saveAs = $unit."Replaced$ext"
                Add-FileMove $saveAs  # an earlier archived copy must also survive a failed install
            }
            Add-FileMove $target $saveAs
            $copies[$target] = $unit."Source$ext"
        }
    }
    Add-FileMove $receiptPath
    if ($DefaultConfig) {
        Assert-OrdinaryPath $configPath
        if (Test-Path -LiteralPath $configPath) {
            Write-Host "Kept the existing $configPath"
        } else {
            $configSource = Join-Path $repo 'dist\native-loader\config.json'
            if (-not (Test-Path -LiteralPath $configSource -PathType Leaf)) { throw "The default settings are missing: $configSource" }
            $null = [IO.File]::ReadAllText($configSource) | ConvertFrom-Json
            $copies[$configPath] = $configSource
            $writeConfig = $true
        }
    }
    $action = "Install $Config native loader bootstrap"
    foreach ($path in $copies.Keys) { Assert-CanPlace $path }
    Assert-CanPlace $receiptPath
}
Assert-CanPlace $workDir CreateDirectories
if (-not $PSCmdlet.ShouldProcess($resolvedRoot, $action)) { return }

function New-Receipt {
    $winmm = $units | Where-Object Name -eq 'winmm'
    $newReceipt = [ordered]@{schema=1; version=([Diagnostics.FileVersionInfo]::GetVersionInfo($winmm.SourceDll)).FileVersion;
        dll_sha256=(Get-HashOrNull $winmm.Dll); pdb_sha256=(Get-HashOrNull $winmm.Pdb)}
    foreach ($unit in $units | Where-Object Name -ne 'winmm') {
        $newReceipt[$unit.Name] = [ordered]@{dll_sha256=(Get-HashOrNull $unit.Dll); pdb_sha256=(Get-HashOrNull $unit.Pdb)}
    }
    $newReceipt.installed_utc = [DateTime]::UtcNow.ToString('o')
    # The kept originals, recorded now or by an earlier install while they are still kept, so -Uninstall
    # puts back those files only.
    $original = [ordered]@{}
    foreach ($unit in $units) {
        $record = $null
        if ($unit.Foreign) {
            $record = [ordered]@{dll_sha256=(Get-HashOrNull $unit.OriginalDll); pdb_sha256=(Get-HashOrNull $unit.OriginalPdb)}
        } elseif ((Test-Path -LiteralPath $unit.OriginalDll) -or (Test-Path -LiteralPath $unit.OriginalPdb)) {
            $earlier = Get-Recorded $receiptOriginal $unit.Name
            if ($earlier) { $record = [ordered]@{dll_sha256=(Get-Field $earlier 'dll_sha256'); pdb_sha256=(Get-Field $earlier 'pdb_sha256')} }
        }
        if (-not $record) { continue }
        if ($unit.Name -eq 'winmm') { $original.dll_sha256 = $record.dll_sha256; $original.pdb_sha256 = $record.pdb_sha256 }
        else { $original[$unit.Name] = $record }
    }
    if ($original.Count) { $newReceipt.original = $original }
    return $newReceipt
}

# File.Move and Directory.Move never overwrite an occupied name. Record the inverse only after the
# rename succeeds. A failed copy is confined to the work directory, so it needs no undo entry.
$undo = [Collections.Stack]::new()
$handles = [Collections.Generic.List[IDisposable]]::new()
function Move-InstallPath([string] $From, [string] $To, [type] $Kind = [IO.File]) {
    try {
        # A new reader must share deletion while we might still need to undo this move.
        $handles.Add([NativeLoader.BootstrapAccess]::Open($From, 'Delete'))
        $Kind::Move($From, $To)
    }
    catch { throw "Cannot move $From to $To. $($_.Exception.GetBaseException().Message)" }
    $undo.Push(@($Kind, $To, $From))
}
function New-InstallDirectory([string] $Path) {
    if (Test-Path -LiteralPath $Path -PathType Container) { return }
    New-Item -ItemType Directory -Path $Path | Out-Null
    $undo.Push(@([IO.Directory], $Path, $null))
}
function Remove-EmptyDirectory([string] $Path) {
    if ((Test-Path -LiteralPath $Path -PathType Container) -and -not (Get-ChildItem -LiteralPath $Path -Force)) {
        Assert-CanPlace $Path CreateDirectories
        $empty = Join-Path $workDir "dir-$($undo.Count)"
        Move-InstallPath $Path $empty ([IO.Directory])
        if (Get-ChildItem -LiteralPath $empty -Force) { throw "A file appeared in $Path during uninstall." }
    }
}

New-Item -ItemType Directory -Path $workDir | Out-Null
$cleanWork = $true
try {
    if (-not $Uninstall) {
        New-InstallDirectory $stateDir
        if ($units | Where-Object Foreign) { New-InstallDirectory $originalDir }
        if ($units | Where-Object ReplaceUntracked) { New-InstallDirectory $replacedDir }
    }
    foreach ($move in $moves) { Move-InstallPath $move[0] $move[1] }
    if ($Uninstall) {
        if ($deleteTarget) {
            $dirs = Get-ChildItem -LiteralPath $deleteTarget -Recurse -Force -Directory | Sort-Object { $_.FullName.Length } -Descending
            foreach ($dir in $dirs) { Remove-EmptyDirectory $dir.FullName }
            Remove-EmptyDirectory $deleteTarget
            if (Test-Path -LiteralPath $deleteTarget) {
                $kept = Get-ChildItem -LiteralPath $deleteTarget -Recurse -Force -File
                Write-Warning ("Kept in " + $deleteTarget + [Environment]::NewLine +
                               (($kept | ForEach-Object { $_.FullName.Substring($deleteTarget.Length + 1) }) -join [Environment]::NewLine))
            }
        } else {
            Remove-EmptyDirectory $originalDir
        }
    } else {
        foreach ($copy in $copies.GetEnumerator()) {
            $staged = Join-Path $workDir "new-$($undo.Count)"
            Copy-Item -LiteralPath $copy.Value -Destination $staged
            Move-InstallPath $staged $copy.Key
        }
        $staged = Join-Path $workDir 'receipt'
        [IO.File]::WriteAllText($staged, ((New-Receipt) | ConvertTo-Json -Depth 4) + "`n", [Text.UTF8Encoding]::new($false))
        Move-InstallPath $staged $receiptPath
    }
} catch {
    $failure = $_
    $rollbackErrors = foreach ($entry in $undo) {  # Stack enumerates in reverse order
        $kind, $path, $back = $entry
        try {
            if ($back) { $kind::Move($path, $back) }
            else { [IO.Directory]::Delete($path) }  # only an empty directory created by this install
        } catch {
            "$path -> $back : $($_.Exception.GetBaseException().Message)"
        }
    }
    if ($rollbackErrors) {
        $cleanWork = $false
        throw "$($failure.Exception.Message) Rollback could not finish. Files kept in $workDir. $($rollbackErrors -join [Environment]::NewLine)"
    }
    throw
} finally {
    foreach ($handle in $handles) { $handle.Dispose() }
    if ($cleanWork) {
        try {
            foreach ($entry in Get-ChildItem -LiteralPath $workDir -Force) {
                if ($entry.PSIsContainer) { [IO.Directory]::Delete($entry.FullName) }
                else { Remove-Item -LiteralPath $entry.FullName -Force }
            }
            [IO.Directory]::Delete($workDir)
        } catch {
            Write-Warning "Could not clean $workDir. $($_.Exception.GetBaseException().Message)"
        }
    }
}
# An update journal belongs to the loader just replaced or removed: retired, it is never consulted again and the
# next approval starts clean (ADR 0317). With -RemoveState the whole state folder is already gone.
$updateJournal = Join-Path $stateDir 'updates\journal.json'
if (Test-Path -LiteralPath $updateJournal -PathType Leaf) {
    Move-Item -LiteralPath $updateJournal -Destination (Join-Path $stateDir 'updates\last-journal.json') -Force
    Write-Host "Retired the loader update journal: $updateJournal"
}
if ($Uninstall) {
    foreach ($path in $restored) { Write-Host "Put back the original $path" }
    Write-Host "Bootstrap uninstalled: $resolvedRoot (state retained: $(-not $RemoveState))"
} else {
    foreach ($unit in $units) {
        if ($unit.Foreign) { Write-Host "Kept the $($unit.Name).dll that was there in $originalDir; -Uninstall puts it back" }
        if ($unit.ReplaceUntracked) { Write-Host "Kept the untracked $($unit.Name) files in $replacedDir" }
    }
    Write-Host "Bootstrap installed ($Config): $(($units | ForEach-Object { $_.Dll }) -join ', ')"
    if ($writeConfig) { Write-Host "Default settings written: $configPath (allows Workshop item 3829070317)" }
}
