<# .SYNOPSIS Tests installer ownership, hashes, Steam protection and uninstall in synthetic roots. #>
[CmdletBinding()]
param([Parameter(Mandatory)] [string] $Repo,
    [ValidateSet('Debug', 'Release')] [string] $Config)
$ErrorActionPreference = 'Stop'
$installer = Join-Path $Repo 'tools\install-loader.ps1'
$sourceDll = Join-Path $Repo "out\build\win64-$($Config.ToLowerInvariant())\loader\proxy\winmm.dll"
$scratchBase = [IO.Path]::GetFullPath((Join-Path $Repo 'out\tmp\installer-tests'))
$scratch = Join-Path $scratchBase ([Guid]::NewGuid().ToString('N'))
$script:checks = 0
function Check([bool] $Value, [string] $Message) {
    if (-not $Value) { throw $Message }
    $script:checks++
}
function Refuses([scriptblock] $Action, [string] $Expected) {
    try { & $Action } catch {
        Check ($_.Exception.Message -like "*$Expected*") "Wrong refusal: $($_.Exception.Message)"
        return
    }
    throw "Expected refusal containing: $Expected"
}
function Make-Game([string] $Path) {
    New-Item -ItemType Directory -Path (Join-Path $Path 'bin\win64') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $Path 'bin\win64\gmod.exe'), 'synthetic root; never executed')
    return $Path
}
function Make-LegacyGame([string] $Name) {
    $root = Make-Game (Join-Path $scratch $Name)
    $bin = Join-Path $root 'bin\win64'
    $stateDir = Join-Path $root 'native-loader'
    New-Item -ItemType Directory -Path $stateDir | Out-Null
    # An identifiable earlier build with different DLL and PDB bytes makes a partial upgrade visible.
    [IO.File]::WriteAllBytes((Join-Path $bin 'winmm.dll'), $changed)
    [IO.File]::WriteAllText((Join-Path $bin 'winmm.pdb'), 'earlier symbols')
    $receipt = [ordered]@{schema=1; version='0.16.0'; dll_sha256=(Get-FileHash (Join-Path $bin 'winmm.dll')).Hash
        pdb_sha256=(Get-FileHash (Join-Path $bin 'winmm.pdb')).Hash; installed_utc='2026-01-01T00:00:00Z'}
    [IO.File]::WriteAllText((Join-Path $stateDir 'bootstrap-install.json'), ($receipt | ConvertTo-Json))
    return $root
}
function Get-GameSnapshot([string] $Root) {
    $rows = foreach ($entry in Get-ChildItem -LiteralPath $Root -Recurse -Force | Sort-Object FullName) {
        $name = $entry.FullName.Substring($Root.Length + 1)
        if ($entry.PSIsContainer) { "dir $name" }
        else { "$name $((Get-FileHash -LiteralPath $entry.FullName).Hash)" }
    }
    return $rows -join [Environment]::NewLine
}
function With-Lock([string] $Path, [scriptblock] $Action, [IO.FileShare] $Sharing = 'ReadWrite') {
    $held = [IO.File]::Open($Path, 'Open', 'Read', $Sharing)
    try { & $Action } finally { $held.Dispose() }
}
function With-LateLock([string] $LockPath, [scriptblock] $Action) {
    # Take a real lock at the first write, after the dry-run checks. Scope the interception to this call.
    $holder = @{ stream = $null }
    function New-Item($ItemType, $Path, [switch] $Force) {
        Microsoft.PowerShell.Management\New-Item @PSBoundParameters
        if (-not $holder.stream) { $holder.stream = [IO.File]::Open($LockPath, 'Open', 'Read', 'Read') }
    }
    try { & $Action } finally { if ($holder.stream) { $holder.stream.Dispose() } }
}
function With-FailedCopy([string] $Root, [string] $FailFile, [scriptblock] $Action) {
    $copied = @{}
    $reader = @{ stream = $null }
    function Copy-Item($LiteralPath, $Destination, [switch] $Force) {
        $file = [IO.Path]::GetFileName($LiteralPath)
        if ($file -eq $FailFile) {
            Check ($copied.ContainsKey('winmm.dll') -and $copied.ContainsKey('winmm.pdb')) 'Copy failure did not follow the first pair.'
            # A reader arriving now must not be able to pin the half-installed version through rollback.
            try { $reader.stream = [IO.File]::Open((Join-Path $Root 'bin\win64\winmm.dll'), 'Open', 'Read', 'Read') }
            catch [IO.IOException] { }
            [IO.File]::WriteAllText($Destination, 'partial copy')
            throw "injected $file copy failure"
        }
        Microsoft.PowerShell.Management\Copy-Item @PSBoundParameters
        $copied[$file] = $true
    }
    try { & $Action } finally { if ($reader.stream) { $reader.stream.Dispose() } }
}
try {
    $game = Make-Game (Join-Path $scratch 'poc')
    $dll = Join-Path $game 'bin\win64\winmm.dll'
    $pdb = Join-Path $game 'bin\win64\winmm.pdb'
    $state = Join-Path $game 'native-loader'
    & $installer -GameRoot $game -Config $Config -WhatIf
    Check (-not (Test-Path -LiteralPath $dll)) 'WhatIf wrote a DLL.'
    Check (-not (Test-Path -LiteralPath $state)) 'WhatIf wrote state.'
    & $installer -GameRoot $game -Config $Config
    Check ((Get-FileHash -LiteralPath $dll).Hash -ceq (Get-FileHash -LiteralPath $sourceDll).Hash) 'Installed bytes differ.'
    Check (Test-Path -LiteralPath $pdb) 'PDB missing.'
    Check (Test-Path -LiteralPath (Join-Path $state 'bootstrap-install.json')) 'Receipt missing.'
    & $installer -GameRoot $game -Config $Config
    [IO.File]::WriteAllText((Join-Path $state 'keep.txt'), 'user state')
    $original = [IO.File]::ReadAllBytes($dll)
    $changed = [byte[]]::new($original.Length + 1)
    [Array]::Copy($original, $changed, $original.Length)
    [IO.File]::WriteAllBytes($dll, $changed)
    Refuses { & $installer -GameRoot $game -Config $Config } 'changed or untracked'
    Refuses { & $installer -GameRoot $game -Config $Config -Uninstall } 'changed or untracked'
    Check ((Get-Item -LiteralPath $dll).Length -eq $changed.Length) 'Changed DLL was modified.'
    [IO.File]::WriteAllBytes($dll, $original)
    & $installer -GameRoot $game -Config $Config -Uninstall
    Check (-not (Test-Path -LiteralPath $dll) -and -not (Test-Path -LiteralPath $pdb)) 'Uninstall left bootstrap files.'
    Check (-not (Test-Path -LiteralPath (Join-Path $state 'bootstrap-install.json'))) 'Default uninstall left its receipt.'
    Check (Test-Path -LiteralPath (Join-Path $state 'keep.txt')) 'Default uninstall deleted state.'
    # -RemoveState deletes the loader's own files only; a file it did not create stays (R1-014).
    & $installer -GameRoot $game -Config $Config -Uninstall -RemoveState 3>$null
    Check (-not (Test-Path -LiteralPath (Join-Path $state 'bootstrap-install.json'))) 'RemoveState left the receipt.'
    Check ([IO.File]::ReadAllText((Join-Path $state 'keep.txt')) -ceq 'user state') 'RemoveState deleted a file the loader did not create.'
    Remove-Item -LiteralPath (Join-Path $state 'keep.txt')
    & $installer -GameRoot $game -Config $Config -Uninstall -RemoveState
    Check (-not (Test-Path -LiteralPath $state)) 'RemoveState left an empty state folder.'
    # A foreign winmm.dll (another mod's DLL loader) is kept with its .pdb and put back by -Uninstall (ADR 0035).
    [IO.File]::WriteAllText($dll, 'foreign DLL')
    [IO.File]::WriteAllText($pdb, 'foreign PDB')
    Refuses { & $installer -GameRoot $game -Config $Config -Uninstall } 'foreign winmm.dll'
    Check ([IO.File]::ReadAllText($dll) -ceq 'foreign DLL') 'A refused uninstall changed the foreign DLL.'
    & $installer -GameRoot $game -Config $Config
    Check ((Get-FileHash -LiteralPath $dll).Hash -ceq (Get-FileHash -LiteralPath $sourceDll).Hash) 'Not installed over a foreign DLL.'
    Check ([IO.File]::ReadAllText((Join-Path $state 'original\winmm.dll')) -ceq 'foreign DLL') 'The foreign DLL was not kept.'
    Check ([IO.File]::ReadAllText((Join-Path $state 'original\winmm.pdb')) -ceq 'foreign PDB') 'The foreign PDB was not kept.'
    & $installer -GameRoot $game -Config $Config  # an update keeps the original and its record
    $kept = ([IO.File]::ReadAllText((Join-Path $state 'bootstrap-install.json')) | ConvertFrom-Json).original
    Check ($kept -and $kept.dll_sha256 -and $kept.pdb_sha256) 'An update dropped the record of the kept original.'
    & $installer -GameRoot $game -Config $Config -Uninstall -RemoveState
    Check ([IO.File]::ReadAllText($dll) -ceq 'foreign DLL') 'Uninstall did not put the foreign DLL back.'
    Check ([IO.File]::ReadAllText($pdb) -ceq 'foreign PDB') 'Uninstall did not put the foreign PDB back.'
    Check (-not (Test-Path -LiteralPath $state)) 'RemoveState left state after putting the original back.'
    Remove-Item -LiteralPath $dll
    Remove-Item -LiteralPath $pdb
    # Only the first one is kept: another foreign DLL in the loader's place is refused, nothing moved.
    $twice = Make-Game (Join-Path $scratch 'twice')
    $twiceDll = Join-Path $twice 'bin\win64\winmm.dll'
    [IO.File]::WriteAllText($twiceDll, 'first loader')
    & $installer -GameRoot $twice -Config $Config
    [IO.File]::WriteAllText($twiceDll, 'second loader')
    Refuses { & $installer -GameRoot $twice -Config $Config } 'already keeps'
    Check ([IO.File]::ReadAllText($twiceDll) -ceq 'second loader') 'A refused install changed the DLL.'
    Check ([IO.File]::ReadAllText((Join-Path $twice 'native-loader\original\winmm.dll')) -ceq 'first loader') 'The kept original changed.'
    # A DLL put over the installed loader is kept by the next install; the loader's own .pdb left beside
    # it is not part of it.
    $over = Make-Game (Join-Path $scratch 'over')
    $overDll = Join-Path $over 'bin\win64\winmm.dll'
    & $installer -GameRoot $over -Config $Config
    [IO.File]::WriteAllText($overDll, 'later loader')
    & $installer -GameRoot $over -Config $Config
    Check ([IO.File]::ReadAllText((Join-Path $over 'native-loader\original\winmm.dll')) -ceq 'later loader') 'A DLL put over the loader was not kept.'
    Check (-not (Test-Path -LiteralPath (Join-Path $over 'native-loader\original\winmm.pdb'))) 'The loader''s own PDB was kept as the original''s.'
    & $installer -GameRoot $over -Config $Config -Uninstall
    Check ([IO.File]::ReadAllText($overDll) -ceq 'later loader') 'Uninstall did not put the later DLL back.'
    Check (-not (Test-Path -LiteralPath (Join-Path $over 'bin\win64\winmm.pdb'))) 'Uninstall left the loader''s PDB.'
    & $installer -GameRoot $over -Config $Config  # the restored original is kept and recorded again
    $again = ([IO.File]::ReadAllText((Join-Path $over 'native-loader\bootstrap-install.json')) | ConvertFrom-Json).original
    Check ($again.dll_sha256 -and -not $again.pdb_sha256) 'A second install over a restored original recorded it wrongly.'
    [IO.File]::WriteAllText($pdb, 'foreign PDB')
    Refuses { & $installer -GameRoot $game -Config $Config } 'changed or untracked'
    Check ([IO.File]::ReadAllText($pdb) -ceq 'foreign PDB') 'Foreign PDB changed.'
    $invalidState = Make-Game (Join-Path $scratch 'invalid-state')
    [IO.File]::WriteAllText((Join-Path $invalidState 'native-loader'), 'user file')
    Refuses { & $installer -GameRoot $invalidState -Config $Config -WhatIf } 'state path is not a directory'
    Check ([IO.File]::ReadAllText((Join-Path $invalidState 'native-loader')) -ceq 'user file') 'Invalid state path changed.'
    $managed = Make-Game (Join-Path $scratch 'steamapps\common\Managed')
    [IO.File]::WriteAllText((Join-Path $scratch 'steamapps\appmanifest_4000.acf'), '"AppState" { "installdir" "mAnAgEd" }')
    Refuses { & $installer -GameRoot $managed -Config $Config } 'Steam manages'
    Refuses { & $installer -GameRoot $managed -Config $Config -Uninstall } 'Steam manages'
    & $installer -GameRoot $managed -Config $Config -AllowSteamManaged
    Check (Test-Path -LiteralPath (Join-Path $managed 'bin\win64\winmm.dll')) 'Explicit managed install failed.'
    & $installer -GameRoot $managed -Config $Config -AllowSteamManaged -Uninstall -RemoveState
    Check (-not (Test-Path -LiteralPath (Join-Path $managed 'native-loader'))) 'Managed cleanup failed.'
    Refuses { & $installer -GameRoot $game -RemoveState } 'requires -Uninstall'
    # -DefaultConfig writes the release bundle's config.json, never over an existing one (ADR 0017).
    $configured = Make-Game (Join-Path $scratch 'configured')
    & $installer -GameRoot $configured -Config $Config -DefaultConfig
    $shipped = [IO.File]::ReadAllText((Join-Path $Repo 'dist\native-loader\config.json'))
    $configFile = Join-Path $configured 'native-loader\config.json'
    Check ([IO.File]::ReadAllText($configFile) -ceq $shipped) 'DefaultConfig did not write the shipped config.json.'
    [IO.File]::WriteAllText($configFile, '{"schema": 1, "allow": {"local": ["mine.gma"]}}')
    & $installer -GameRoot $configured -Config $Config -DefaultConfig
    Check ([IO.File]::ReadAllText($configFile) -ceq '{"schema": 1, "allow": {"local": ["mine.gma"]}}') 'DefaultConfig replaced the user''s config.json.'
    Refuses { & $installer -GameRoot $configured -Config $Config -Uninstall -DefaultConfig } 'does not go with -Uninstall'
    # -ReplaceUntracked replaces a loader no receipt records (a bundle extracted by hand), keeping a copy.
    $byHand = Make-Game (Join-Path $scratch 'by-hand')
    $handDll = Join-Path $byHand 'bin\win64\winmm.dll'
    [IO.File]::WriteAllBytes($handDll, $changed)  # the loader's identity, not this build's bytes
    Refuses { & $installer -GameRoot $byHand -Config $Config } 'changed or untracked'
    & $installer -GameRoot $byHand -Config $Config -ReplaceUntracked
    Check ((Get-FileHash -LiteralPath $handDll).Hash -ceq (Get-FileHash -LiteralPath $sourceDll).Hash) 'ReplaceUntracked did not install the build.'
    Check ((Get-Item -LiteralPath (Join-Path $byHand 'native-loader\replaced\winmm.dll')).Length -eq $changed.Length) 'ReplaceUntracked kept no copy.'
    [IO.File]::WriteAllBytes($handDll, $changed)  # now a receipt records the build: a changed DLL stays refused
    Refuses { & $installer -GameRoot $byHand -Config $Config -ReplaceUntracked } 'changed or untracked'
    Check ((Get-Item -LiteralPath $handDll).Length -eq $changed.Length) 'ReplaceUntracked overwrote a changed tracked DLL.'
    # The refusal names the way out for a loader build the receipt does not record (a bundle extracted
    # over an installed loader, as the field install had on 2026-10-31).
    Refuses { & $installer -GameRoot $byHand -Config $Config } 'receipt does not record'
    $receiptFile = Join-Path $byHand 'native-loader\bootstrap-install.json'
    Move-Item -LiteralPath $receiptFile -Destination "$receiptFile.aside"
    & $installer -GameRoot $byHand -Config $Config -ReplaceUntracked
    Check ((Get-FileHash -LiteralPath $handDll).Hash -ceq (Get-FileHash -LiteralPath $sourceDll).Hash) 'The way out did not install the build.'
    Remove-Item -LiteralPath "$receiptFile.aside"
    [IO.File]::WriteAllBytes($handDll, $changed)
    Refuses { & $installer -GameRoot $byHand -Config $Config -Uninstall -ReplaceUntracked } 'does not go with -Uninstall'
    [IO.File]::WriteAllText($handDll, 'foreign DLL')  # foreign is foreign, whatever the switch: kept as the original
    & $installer -GameRoot $byHand -Config $Config -ReplaceUntracked
    Check ([IO.File]::ReadAllText((Join-Path $byHand 'native-loader\original\winmm.dll')) -ceq 'foreign DLL') 'ReplaceUntracked did not keep a foreign DLL.'
    # --- The second file, wsock32.dll, and the main branches' layout (ADR 0308) ---
    $sourceSock = Join-Path $Repo "out\build\win64-$($Config.ToLowerInvariant())\loader\proxy\wsock32.dll"
    $both = Make-Game (Join-Path $scratch 'both')
    $bothBin = Join-Path $both 'bin\win64'
    $bothReceipt = Join-Path $both 'native-loader\bootstrap-install.json'
    & $installer -GameRoot $both -Config $Config
    Check ((Get-FileHash -LiteralPath (Join-Path $bothBin 'wsock32.dll')).Hash -ceq (Get-FileHash -LiteralPath $sourceSock).Hash) 'wsock32.dll was not installed.'
    Check ((Get-FileHash -LiteralPath (Join-Path $bothBin 'winmm.dll')).Hash -ceq (Get-FileHash -LiteralPath $sourceDll).Hash) 'winmm.dll was not installed beside wsock32.dll.'
    Check (Test-Path -LiteralPath (Join-Path $bothBin 'wsock32.pdb')) 'wsock32.pdb missing.'
    $recorded = [IO.File]::ReadAllText($bothReceipt) | ConvertFrom-Json
    Check ($recorded.dll_sha256 -ceq (Get-FileHash -LiteralPath $sourceDll).Hash) 'The receipt lost winmm.dll''s hash.'
    Check ($recorded.wsock32.dll_sha256 -ceq (Get-FileHash -LiteralPath $sourceSock).Hash -and $recorded.wsock32.pdb_sha256) 'The receipt does not record wsock32.dll.'
    # A changed wsock32.dll is refused like a changed winmm.dll, and nothing is touched.
    $sockBytes = [IO.File]::ReadAllBytes((Join-Path $bothBin 'wsock32.dll'))
    $sockChanged = [byte[]]::new($sockBytes.Length + 1)
    [Array]::Copy($sockBytes, $sockChanged, $sockBytes.Length)
    [IO.File]::WriteAllBytes((Join-Path $bothBin 'wsock32.dll'), $sockChanged)
    Refuses { & $installer -GameRoot $both -Config $Config -Uninstall } 'changed or untracked'
    Check (Test-Path -LiteralPath (Join-Path $bothBin 'winmm.dll')) 'A refused uninstall removed winmm.dll.'
    [IO.File]::WriteAllBytes((Join-Path $bothBin 'wsock32.dll'), $sockBytes)
    # A receipt written before wsock32.dll existed (an install made by an earlier installer): the next install adds it.
    Remove-Item -LiteralPath (Join-Path $bothBin 'wsock32.dll'), (Join-Path $bothBin 'wsock32.pdb')
    $earlier = [ordered]@{schema=1; version=$recorded.version; dll_sha256=$recorded.dll_sha256; pdb_sha256=$recorded.pdb_sha256; installed_utc=$recorded.installed_utc}
    [IO.File]::WriteAllText($bothReceipt, ($earlier | ConvertTo-Json) + "`n", [Text.UTF8Encoding]::new($false))
    & $installer -GameRoot $both -Config $Config
    Check (Test-Path -LiteralPath (Join-Path $bothBin 'wsock32.dll')) 'An install over an earlier receipt did not add wsock32.dll.'
    Check ([bool] ([IO.File]::ReadAllText($bothReceipt) | ConvertFrom-Json).wsock32.dll_sha256) 'The receipt was not brought up to date.'
    & $installer -GameRoot $both -Config $Config -Uninstall -RemoveState
    Check (-not (Test-Path -LiteralPath (Join-Path $bothBin 'winmm.dll')) -and -not (Test-Path -LiteralPath (Join-Path $bothBin 'wsock32.dll'))) 'Uninstall left a bootstrap file.'
    Check (-not (Test-Path -LiteralPath (Join-Path $bothBin 'wsock32.pdb'))) 'Uninstall left wsock32.pdb.'
    Check (-not (Test-Path -LiteralPath (Join-Path $both 'native-loader'))) 'RemoveState left state after both files went.'
    # A foreign wsock32.dll is kept and put back like a foreign winmm.dll, each on its own.
    [IO.File]::WriteAllText((Join-Path $bothBin 'wsock32.dll'), 'foreign socket DLL')
    Refuses { & $installer -GameRoot $both -Config $Config -Uninstall } 'foreign wsock32.dll'
    & $installer -GameRoot $both -Config $Config
    Check ([IO.File]::ReadAllText((Join-Path $both 'native-loader\original\wsock32.dll')) -ceq 'foreign socket DLL') 'The foreign wsock32.dll was not kept.'
    Check (-not (Test-Path -LiteralPath (Join-Path $both 'native-loader\original\winmm.dll'))) 'A winmm.dll was kept that was never there.'
    $keptSock = ([IO.File]::ReadAllText($bothReceipt) | ConvertFrom-Json).original
    Check ($keptSock.wsock32.dll_sha256 -and -not $keptSock.dll_sha256) 'The kept wsock32.dll was recorded wrongly.'
    & $installer -GameRoot $both -Config $Config  # an update keeps the original and its record
    Check ([bool] ([IO.File]::ReadAllText($bothReceipt) | ConvertFrom-Json).original.wsock32.dll_sha256) 'An update dropped the record of the kept wsock32.dll.'
    & $installer -GameRoot $both -Config $Config -Uninstall -RemoveState
    Check ([IO.File]::ReadAllText((Join-Path $bothBin 'wsock32.dll')) -ceq 'foreign socket DLL') 'Uninstall did not put the foreign wsock32.dll back.'
    Check (-not (Test-Path -LiteralPath (Join-Path $bothBin 'winmm.dll'))) 'Uninstall left winmm.dll beside the restored wsock32.dll.'
    # A winmm-only receipt owns neither a foreign socket DLL nor a PDB left there on its own.
    foreach ($case in 'absent', 'foreign', 'pdb-only') {
        $legacy = Make-LegacyGame "legacy-$case"
        $bin = Join-Path $legacy 'bin\win64'
        $sock = Join-Path $bin 'wsock32.dll'
        $symbols = Join-Path $bin 'wsock32.pdb'
        if ($case -ne 'absent') { [IO.File]::WriteAllText($symbols, 'other symbols') }
        if ($case -eq 'foreign') {
            [IO.File]::WriteAllText($sock, 'other mod')
            With-Lock $sock { & $installer -GameRoot $legacy -Config $Config -Uninstall } None
            Check ([IO.File]::ReadAllText($sock) -ceq 'other mod') 'Legacy uninstall changed the foreign socket DLL.'
        } else {
            & $installer -GameRoot $legacy -Config $Config -Uninstall
            Check (-not (Test-Path -LiteralPath $sock)) 'Legacy uninstall added a socket DLL.'
        }
        if ($case -ne 'absent') { Check ([IO.File]::ReadAllText($symbols) -ceq 'other symbols') 'Legacy uninstall changed unrelated symbols.' }
        foreach ($name in 'bin\win64\winmm.dll', 'bin\win64\winmm.pdb', 'native-loader\bootstrap-install.json') {
            Check (-not (Test-Path -LiteralPath (Join-Path $legacy $name))) "$case uninstall kept $name."
        }
    }
    # An identifiable socket loader beside an earlier receipt still has to match the selected build.
    $legacy = Make-LegacyGame 'legacy-by-hand'
    $sock = Join-Path $legacy 'bin\win64\wsock32.dll'
    [IO.File]::WriteAllBytes($sock, $sockChanged)
    $before = Get-GameSnapshot $legacy
    Refuses { & $installer -GameRoot $legacy -Config $Config -Uninstall } 'changed or untracked'
    Check ((Get-GameSnapshot $legacy) -ceq $before) 'Legacy uninstall changed an unverified manual install.'
    Copy-Item -LiteralPath $sourceSock -Destination $sock -Force
    & $installer -GameRoot $legacy -Config $Config -Uninstall
    Check (-not (Test-Path -LiteralPath $sock)) 'Legacy uninstall left a verified manual socket loader.'

    $atomic = Make-Game (Join-Path $scratch 'atomic')
    $bin = Join-Path $atomic 'bin\win64'
    $stateDir = Join-Path $atomic 'native-loader'
    foreach ($name in 'winmm.dll', 'winmm.pdb', 'wsock32.dll', 'wsock32.pdb') {
        [IO.File]::WriteAllText((Join-Path $bin $name), "original $name")
    }
    & $installer -GameRoot $atomic -Config $Config -DefaultConfig
    # A foreign replacement for either recorded DLL refuses the whole uninstall.
    foreach ($name in 'winmm.dll', 'wsock32.dll') {
        $path = Join-Path $bin $name
        $installed = [IO.File]::ReadAllBytes($path)
        [IO.File]::WriteAllText($path, 'later mod')
        $before = Get-GameSnapshot $atomic
        Refuses { & $installer -GameRoot $atomic -Config $Config -Uninstall } "foreign $name"
        Check ((Get-GameSnapshot $atomic) -ceq $before) "Uninstall changed the install with a foreign replacement for $name."
        [IO.File]::WriteAllBytes($path, $installed)
    }
    $before = Get-GameSnapshot $atomic
    foreach ($name in 'bin\win64\wsock32.dll', 'native-loader\original\wsock32.pdb', 'native-loader\bootstrap-install.json', 'native-loader\config.json') {
        $path = Join-Path $atomic $name
        With-Lock $path {
            Refuses { & $installer -GameRoot $atomic -Config $Config -Uninstall -RemoveState -WhatIf } "Cannot move or remove $path"
            Refuses { & $installer -GameRoot $atomic -Config $Config -Uninstall -RemoveState } "Cannot move or remove $path"
        }
        Check ((Get-GameSnapshot $atomic) -ceq $before) "Preflight failure changed the install with $name locked."
    }
    # Deletion and restoring a name are separate Windows permissions. Deny only the latter in this
    # scratch bin, for this account, leaving the DLLs readable and removable.
    $acl = Get-Acl -LiteralPath $bin
    $savedAcl = $acl.Sddl
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid, 'CreateFiles', 'Deny'))
    try {
        Set-Acl -LiteralPath $bin -AclObject $acl
        Refuses { & $installer -GameRoot $atomic -Config $Config -Uninstall -WhatIf } "Cannot create a file in $bin"
        Refuses { & $installer -GameRoot $atomic -Config $Config -Uninstall } "Cannot create a file in $bin"
        Check ((Get-GameSnapshot $atomic) -ceq $before) 'Uninstall changed files in a directory that would refuse the original.'
    } finally {
        $acl.SetSecurityDescriptorSddlForm($savedAcl)
        Set-Acl -LiteralPath $bin -AclObject $acl
    }
    $keptSock = Join-Path $stateDir 'original\wsock32.dll'
    [IO.File]::WriteAllText($keptSock, 'user-edited original')
    $edited = Get-GameSnapshot $atomic
    Refuses { & $installer -GameRoot $atomic -Config $Config -Uninstall } 'changed original'
    Check ((Get-GameSnapshot $atomic) -ceq $edited) 'Uninstall changed the install with an edited original.'
    Remove-Item -LiteralPath $keptSock
    $missing = Get-GameSnapshot $atomic
    Refuses { & $installer -GameRoot $atomic -Config $Config -Uninstall } 'missing original'
    Check ((Get-GameSnapshot $atomic) -ceq $missing) 'Uninstall discarded the receipt for a missing original.'
    [IO.File]::WriteAllText($keptSock, 'original wsock32.dll')
    # These locks arrive after preflight. Earlier removals and restores must be undone in reverse order.
    foreach ($name in 'bin\win64\wsock32.dll', 'native-loader\original\wsock32.pdb') {
        $path = Join-Path $atomic $name
        With-LateLock $path { Refuses { & $installer -GameRoot $atomic -Config $Config -Uninstall } "Cannot move $path to" }
        Check ((Get-GameSnapshot $atomic) -ceq $before) "Late sharing failure on $name left a partial uninstall."
    }
    & $installer -GameRoot $atomic -Config $Config -Uninstall -RemoveState
    foreach ($name in 'winmm.dll', 'winmm.pdb', 'wsock32.dll', 'wsock32.pdb') {
        Check ([IO.File]::ReadAllText((Join-Path $bin $name)) -ceq "original $name") "Retry did not restore $name."
    }
    Check (-not (Test-Path -LiteralPath $stateDir)) 'Uninstall retry left state.'

    $fresh = Make-Game (Join-Path $scratch 'fresh-copy-failure')
    $before = Get-GameSnapshot $fresh
    foreach ($file in 'wsock32.dll', 'config.json') {
        With-FailedCopy $fresh $file { Refuses { & $installer -GameRoot $fresh -Config $Config -DefaultConfig } "injected $file copy failure" }
        Check ((Get-GameSnapshot $fresh) -ceq $before) "Failed first install left files or directories after the partial $file copy."
    }

    $upgrade = Make-LegacyGame 'upgrade-foreign'
    $sock = Join-Path $upgrade 'bin\win64\wsock32.dll'
    $symbols = Join-Path $upgrade 'bin\win64\wsock32.pdb'
    $keptDir = Join-Path $upgrade 'native-loader\original'
    $receiptFile = Join-Path $upgrade 'native-loader\bootstrap-install.json'
    [IO.File]::WriteAllText($sock, 'foreign socket')
    [IO.File]::WriteAllText($symbols, 'foreign symbols')
    $before = Get-GameSnapshot $upgrade
    foreach ($path in $sock, $symbols) {
        With-Lock $path { Refuses { & $installer -GameRoot $upgrade -Config $Config } "Cannot move or remove $path" } Read
        Check ((Get-GameSnapshot $upgrade) -ceq $before) 'A locked foreign pair changed the legacy installation.'
    }
    With-FailedCopy $upgrade 'wsock32.dll' { Refuses { & $installer -GameRoot $upgrade -Config $Config -DefaultConfig } 'injected wsock32.dll copy failure' }
    Check ((Get-GameSnapshot $upgrade) -ceq $before) 'A partial socket copy changed the legacy receipt, files or directories.'
    & $installer -GameRoot $upgrade -Config $Config
    $recorded = [IO.File]::ReadAllText($receiptFile) | ConvertFrom-Json
    Check ($recorded.wsock32.dll_sha256 -ceq (Get-FileHash -LiteralPath $sourceSock).Hash) 'Upgrade did not record the new socket DLL.'
    foreach ($ext in 'dll', 'pdb') {
        Check ($recorded.original.wsock32."$($ext)_sha256" -ceq (Get-FileHash -LiteralPath (Join-Path $keptDir "wsock32.$ext")).Hash) "Upgrade lost the original socket $ext hash."
    }
    & $installer -GameRoot $upgrade -Config $Config -Uninstall
    Check ([IO.File]::ReadAllText($sock) -ceq 'foreign socket' -and [IO.File]::ReadAllText($symbols) -ceq 'foreign symbols') 'Upgrade/uninstall did not round-trip the foreign socket pair.'
    Check (-not (Test-Path -LiteralPath $receiptFile)) 'Upgrade/uninstall left its receipt.'

    # -ReplaceUntracked may replace an earlier archive. A failed upgrade must keep that archive too.
    $upgrade = Make-LegacyGame 'upgrade-by-hand'
    [IO.File]::WriteAllBytes((Join-Path $upgrade 'bin\win64\wsock32.dll'), $sockChanged)
    [IO.File]::WriteAllText((Join-Path $upgrade 'bin\win64\wsock32.pdb'), 'manual symbols')
    $archive = Join-Path $upgrade 'native-loader\replaced'
    New-Item -ItemType Directory -Path $archive | Out-Null
    [IO.File]::WriteAllText((Join-Path $archive 'wsock32.dll'), 'archived DLL')
    [IO.File]::WriteAllText((Join-Path $archive 'wsock32.pdb'), 'archived PDB')
    $before = Get-GameSnapshot $upgrade
    With-FailedCopy $upgrade 'wsock32.dll' { Refuses { & $installer -GameRoot $upgrade -Config $Config -ReplaceUntracked } 'injected wsock32.dll copy failure' }
    Check ((Get-GameSnapshot $upgrade) -ceq $before) 'A failed upgrade changed the archived or hand-installed socket files.'
    & $installer -GameRoot $upgrade -Config $Config -ReplaceUntracked
    Check ((Get-Item -LiteralPath (Join-Path $archive 'wsock32.dll')).Length -eq $sockChanged.Length) 'Retry did not keep the manual socket DLL.'
    Check ([IO.File]::ReadAllText((Join-Path $archive 'wsock32.pdb')) -ceq 'manual symbols') 'Retry did not keep the manual socket PDB.'
    # The main branches keep the 64-bit game in the game folder: such a root takes both files too.
    $mainGame = Join-Path $scratch 'main'
    New-Item -ItemType Directory -Path (Join-Path $mainGame 'bin\win64') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $mainGame 'gmod_win64.exe'), 'synthetic root; never executed')
    & $installer -GameRoot $mainGame -Config $Config
    Check ((Test-Path -LiteralPath (Join-Path $mainGame 'bin\win64\wsock32.dll')) -and (Test-Path -LiteralPath (Join-Path $mainGame 'bin\win64\winmm.dll'))) 'A main-branch root did not get both files.'
    & $installer -GameRoot $mainGame -Config $Config -Uninstall -RemoveState
    Check (-not (Test-Path -LiteralPath (Join-Path $mainGame 'bin\win64\wsock32.dll'))) 'Uninstall left wsock32.dll in a main-branch root.'
    # A folder with neither game is refused: the 32-bit game alone (the main branches' gmod.exe) is not an x64 install.
    $neither = Join-Path $scratch 'neither'
    New-Item -ItemType Directory -Path (Join-Path $neither 'bin\win64') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $neither 'gmod.exe'), 'synthetic root; never executed')
    Refuses { & $installer -GameRoot $neither -Config $Config } 'Not an x64 GMod install'
    Write-Host "Installer OK: $script:checks checks (synthetic roots only)."
} finally {
    $deleteTarget = [IO.Path]::GetFullPath($scratch)
    if (-not $deleteTarget.StartsWith($scratchBase + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Unsafe scratch cleanup target.' }
    if (Test-Path -LiteralPath $deleteTarget) { Remove-Item -LiteralPath $deleteTarget -Recurse -Force }
}
