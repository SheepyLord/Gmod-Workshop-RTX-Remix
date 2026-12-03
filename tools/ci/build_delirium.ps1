<#
.SYNOPSIS
Builds gmsv_nldelirium_win64.dll: this repository's module (delirium/native) linked with Delirium Physics at the
commit pins.json names (ADR 0303). See build_delirium.ps1.md.

.EXAMPLE
tools\ci\build_delirium.ps1 -RunUrl <run>
tools\ci\build_delirium.ps1 -Source out\ref\delirium-physics-no-game -RustRoot <main checkout>\out\rust -Test
#>
param(
    # Where the built file goes, as <part>\<path in the part> (default out\ci\built).
    [string] $Out,
    # Scratch for the engine's source, the crate's copy and the build (default out\ci\work-delirium).
    [string] $Work,
    # A clone of the engine at the pinned commit, instead of fetching it.
    [string] $Source,
    # A folder holding a Rust install as rustup\ and cargo\ (RUSTUP_HOME, CARGO_HOME), instead of the one on PATH.
    [string] $RustRoot,
    # The workflow run that builds it (recorded with the file).
    [string] $RunUrl,
    # Also run the crate's tests (the engine with no game: a body stands, is shot, falls).
    [switch] $Test,
    # Resolve the crates again and put the new Cargo.lock back into delirium\native (a dependency changed).
    [switch] $UpdateLock,
    [ValidateRange(1, 64)] [int] $Jobs = 4
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module (Join-Path $repo 'tools\lib\VsDevEnv.psm1') -Force
$pins = (Get-Content (Join-Path $PSScriptRoot 'pins.json') -Raw | ConvertFrom-Json).delirium
if (-not $Out) { $Out = Join-Path $repo 'out\ci\built' }
if (-not $Work) { $Work = Join-Path $repo 'out\ci\work-delirium' }
$here = (Get-Location).ProviderPath
$Out = [IO.Path]::GetFullPath([IO.Path]::Combine($here, $Out))
$Work = [IO.Path]::GetFullPath([IO.Path]::Combine($here, $Work))
if ($Source) { $Source = [IO.Path]::GetFullPath([IO.Path]::Combine($here, $Source)) }
if ($RustRoot) { $RustRoot = [IO.Path]::GetFullPath([IO.Path]::Combine($here, $RustRoot)) }
New-Item -ItemType Directory -Force $Out, $Work, (Join-Path $Work 'tmp') | Out-Null
# Compiler and tool scratch stays inside the work folder (AGENTS.md rule 9).
$env:TEMP = $env:TMP = Join-Path $Work 'tmp'

function Invoke-Native([string] $What, [scriptblock] $Body) {
    # The exit code decides; a tool's stderr is passed on as text (Windows PowerShell would stop at it).
    $ErrorActionPreference = 'Continue'
    & $Body 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE) { throw "$What failed (exit $LASTEXITCODE)" }
}
function Get-Sha256([string] $Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLower() }
function Copy-Tree([string] $From, [string] $To, [string[]] $ExcludeDirs = @()) {
    $extra = @(); if ($ExcludeDirs.Count) { $extra = @('/XD') + $ExcludeDirs }
    robocopy $From $To /MIR /NFL /NDL /NJH /NJS /NP /R:1 /W:1 @extra | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "copying $From failed (robocopy exit $LASTEXITCODE)" }
    $global:LASTEXITCODE = 0
}

# --- the engine's source at the pinned commit ----------------------------------------------------
if ($Source) {
    $head = (git -C $Source rev-parse HEAD).Trim()
    if ($head -ne $pins.commit) { throw "the clone at -Source is at $head, the pin is $($pins.commit)" }
    $dirty = @(git -C $Source status --porcelain -- $pins.paths)
    if ($dirty.Count) { throw "the clone at -Source has changes in the pinned paths: $($dirty -join '; ')" }
    $clone = $Source
} else {
    $clone = Join-Path $Work 'clone'
    if (-not (Test-Path (Join-Path $clone '.git'))) {
        New-Item -ItemType Directory -Force $clone | Out-Null
        Invoke-Native 'git init' { git -C $clone init --quiet }
        Invoke-Native 'git remote' { git -C $clone remote add origin $pins.repository }
    }
    Invoke-Native 'fetch the pinned commit' { git -C $clone fetch --quiet --depth 1 origin $pins.commit }
    Invoke-Native 'check it out' { git -C $clone checkout --quiet --detach --force FETCH_HEAD }
    $head = (git -C $clone rev-parse HEAD).Trim()
    if ($head -ne $pins.commit) { throw "fetched $head, the pin is $($pins.commit)" }
}
# Only what the module is built from: the engine, its data readers, its C interface, and the two stand-in data
# files the interface embeds. The playroom, its assets and the plugins stay out.
$upstream = Join-Path $Work 'upstream'
if (Test-Path $upstream) { Remove-Item -Recurse -Force $upstream }
foreach ($rel in $pins.paths) {
    $from = Join-Path $clone $rel
    $to = Join-Path $upstream $rel
    if (Test-Path -LiteralPath $from -PathType Container) { Copy-Tree $from $to }
    elseif (Test-Path -LiteralPath $from -PathType Leaf) {
        New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null
        Copy-Item -LiteralPath $from -Destination $to -Force
    } else { throw "the pinned commit has no $rel" }
}
# The engine's crates take their version, edition and licence from their workspace: the same values, with only the
# crates copied here as its members (the playroom's dependencies and its patched renderer crates are not needed).
$rootToml = [IO.File]::ReadAllText((Join-Path $clone 'Cargo.toml'))
$package = [regex]::Match($rootToml, '(?ms)^\[workspace\.package\]\r?\n.*?(?=^\[|\z)').Value.Trim()
if (-not $package) { throw 'the engine''s Cargo.toml has no [workspace.package]' }
$members = @($pins.paths | Where-Object { $_ -match '^crates/[^/]+$' } | ForEach-Object { '"' + $_ + '"' }) -join ', '
[IO.File]::WriteAllText((Join-Path $upstream 'Cargo.toml'),
    "# Written by tools/ci/build_delirium.ps1: the engine's workspace, cut to the crates the module is built from.`n[workspace]`nmembers = [$members]`nresolver = `"3`"`n`n$package`n",
    [Text.UTF8Encoding]::new($false))
# A change to the engine's source first (ADR 0325; GPL-3.0 section 5: a modified version, said so in the part's
# NOTICE): two functions put into its C interface, which read and set the zero pose of an agent's joints (the angles
# its behaviours bring a joint back to when they have nothing else for it), the second from a pose the agent is
# given. The engine takes the zero pose from the pose its agent is made in, which is a carrier's bind pose, and has
# no other way to set it. Put before one function of the interface (pins.delirium.zero: one place, or the build
# stops), and before the unwind below, which they get too.
$zero = $pins.zero
$zeroFile = Join-Path $upstream ($zero.file -replace '/', '\')
$zeroText = [IO.File]::ReadAllText($zeroFile).Replace("`r`n", "`n")
if (([regex]::Matches($zeroText, [regex]::Escape($zero.before))).Count -ne 1) { throw "the C interface has not the one place its zero pose's functions go ($($zero.file))" }
[IO.File]::WriteAllText($zeroFile, $zeroText.Replace($zero.before, $zero.insert + $zero.before), [Text.UTF8Encoding]::new($false))
"engine: its C interface reads and sets an agent's zero pose ($($zero.file))"
# And exact edits of its source after that (ADR 0329; said so in the part's NOTICE too), before the unwind below,
# which the functions they add get too: an agent's elbows aimed no straighter than a floor it is given, its joints
# recentred at a pose it is given (its neck at the carrier's bind pose), and a shot's reaction that knows the attacker
# the agent was given (pins.delirium.edits: each text as many times as its count says, or the build stops).
foreach ($e in @($pins.edits)) {
    $editFile = Join-Path $upstream ($e.file -replace '/', '\')
    $editText = [IO.File]::ReadAllText($editFile).Replace("`r`n", "`n")
    $found = ([regex]::Matches($editText, [regex]::Escape($e.from))).Count
    if ($found -ne $e.count) { throw "the engine's source has $found places for the edit $($e.name), $($e.count) expected ($($e.file))" }
    [IO.File]::WriteAllText($editFile, $editText.Replace($e.from, $e.to), [Text.UTF8Encoding]::new($false))
    "engine: $($e.name) ($($e.file), $found)"
}
# And the build's first change (GPL-3.0 section 5, as above): its C entry points unwind instead of aborting the
# process, so that a fault inside the engine ends one body and not the game. The module catches it
# (delirium/native/src/lib.rs, bridge.rs).
$changed = 0
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $upstream $pins.unwind.folder) -Filter *.rs -File) {
    $text = [IO.File]::ReadAllText($file.FullName)
    $count = ([regex]::Matches($text, [regex]::Escape($pins.unwind.from))).Count
    if ($count) {
        [IO.File]::WriteAllText($file.FullName, $text.Replace($pins.unwind.from, $pins.unwind.to), [Text.UTF8Encoding]::new($false))
        $changed += $count
    }
}
if ($changed -lt $pins.unwind.least) { throw "only $changed entry points were made to unwind, at least $($pins.unwind.least) expected" }
"engine: $($pins.repository) at $($pins.commit); $changed entry points unwind"
# And a second change (ADR 0310; said so in the part's NOTICE too): the engine's extra behaviours (injured on the
# ground, the crawl, a body that hangs or is dragged, the smart fall) ask for other behaviours by lines they leave in
# an outbox, which only the engine's playroom reads. Its C interface now sends them on at the next step, the way the
# playroom does, with the engine's own function for it (pins.delirium.relay: one place, or the build stops).
$relay = $pins.relay
$relayFile = Join-Path $upstream ($relay.file -replace '/', '\')
$relayText = [IO.File]::ReadAllText($relayFile).Replace("`r`n", "`n")
if (([regex]::Matches($relayText, [regex]::Escape($relay.from))).Count -ne 1) { throw "the engine's step has not the one place the relay goes ($($relay.file))" }
[IO.File]::WriteAllText($relayFile, $relayText.Replace($relay.from, $relay.to), [Text.UTF8Encoding]::new($false))
"engine: its extras' follow-up lines are sent on at the next step ($($relay.file))"
# The playroom's stand-in get-up clips and the way it plays them (ADR 0305), cut out of its getup.rs as they are into
# one file the module includes (delirium/native/src/getup.rs says what it puts round them). Nothing else of the
# playroom is built: the rest of that file reads a game's archives and draws a window.
$g = $pins.getup
$room = [IO.File]::ReadAllText((Join-Path $upstream $g.file)).Replace("`r`n", "`n")
function Get-Between([string] $Text, [string] $From, [string] $To, [string] $What) {
    $a = $Text.IndexOf($From, [StringComparison]::Ordinal)
    if ($a -lt 0 -or $Text.IndexOf($From, $a + 1, [StringComparison]::Ordinal) -ge 0) { throw "the engine's get-up source has not exactly one start of its $What" }
    $b = $Text.IndexOf($To, $a, [StringComparison]::Ordinal)
    if ($b -lt 0) { throw "the engine's get-up source has no end of its $What" }
    $Text.Substring($a, $b - $a)
}
$clips = Get-Between $room $g.clips_from ("`n" + $g.clips_to) 'clips'
$keys = Get-Between $room $g.keys_from ("`n" + $g.keys_to) 'key poses'
$methods = foreach ($name in $g.methods) {
    $found = [regex]::Matches($room, "(?ms)^    pub fn $([regex]::Escape($name))\(&self.*?^    }\n")
    if ($found.Count -ne 1) { throw "the engine's get-up source has $($found.Count) methods named $name" }
    $found[0].Value
}
$getup = "// Written by tools/ci/build_delirium.ps1 from $($g.file) of $($pins.repository) at $($pins.commit)`n" +
    "// (GPL-3.0-only): its stand-in get-up clips and its playroom's way of playing them, as they are there.`n`n" +
    $clips + "`n`nfn own_keys() -> (Vec<Key>, Vec<Key>) {`n" + $keys + "`n    (front.to_vec(), back.to_vec())`n}`n`nimpl Clips {`n" + ($methods -join "`n") + "}`n"
[IO.File]::WriteAllText((Join-Path $upstream $g.out), $getup, [Text.UTF8Encoding]::new($false))
"engine: its get-up clips and $(@($g.methods).Count) of its playroom's methods for them ($(($getup -split "`n").Count) lines)"

# --- this repository's crate beside it -----------------------------------------------------------
$native = Join-Path $Work 'native'
Copy-Tree (Join-Path $repo $pins.crate) $native @('target')
$lock = Join-Path $repo "$($pins.crate)\Cargo.lock"
if (-not (Test-Path -LiteralPath $lock)) {
    if (-not $UpdateLock) { throw "$($pins.crate)\Cargo.lock is missing: run once with -UpdateLock" }
    # The first lock starts from the engine's own: its crates stay at the versions the engine was made with, and
    # cargo drops the entries of what is not built here.
    Copy-Item -LiteralPath (Join-Path $clone 'Cargo.lock') -Destination (Join-Path $native 'Cargo.lock') -Force
}

# --- the toolchain -------------------------------------------------------------------------------
if ($RustRoot) {
    $env:RUSTUP_HOME = Join-Path $RustRoot 'rustup'
    $env:CARGO_HOME = Join-Path $RustRoot 'cargo'
    $env:PATH = (Join-Path $env:CARGO_HOME 'bin') + ';' + $env:PATH
}
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) { throw 'no cargo on PATH (install Rust, or give -RustRoot)' }
$have = (& rustc --version) -join ' '
if ($have -notmatch [regex]::Escape(" $($pins.toolchain) ")) {
    if (-not (Get-Command rustup -ErrorAction SilentlyContinue)) { throw "rustc is '$have', the pin is $($pins.toolchain), and there is no rustup to install it" }
    Invoke-Native 'install the pinned toolchain' { rustup toolchain install $pins.toolchain --profile minimal --no-self-update }
    $env:RUSTUP_TOOLCHAIN = $pins.toolchain
    $have = (& rustc --version) -join ' '
    if ($have -notmatch [regex]::Escape(" $($pins.toolchain) ")) { throw "rustc is '$have' after installing $($pins.toolchain)" }
}
"toolchain: $have"
Enter-VsDevEnv | Out-Null
$cargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
$rustupHome = if ($env:RUSTUP_HOME) { $env:RUSTUP_HOME } else { Join-Path $env:USERPROFILE '.rustup' }
# No folder of this machine in the module: source paths in its messages start at the work folder and the homes.
# The C runtime is linked in, so the module needs no redistributable; no instruction set beyond x86-64's own, so
# it runs on every processor the game does.
$flags = @('-Ctarget-feature=+crt-static', "--remap-path-prefix=$Work=.", "--remap-path-prefix=$cargoHome=cargo", "--remap-path-prefix=$rustupHome=rustup")
$env:CARGO_ENCODED_RUSTFLAGS = $flags -join [char]0x1f
$env:CARGO_TARGET_DIR = Join-Path $Work 'target'
# (An array even with one entry: a lone text would be splatted letter by letter.)
[string[]] $locked = @(if (-not $UpdateLock) { '--locked' })
$manifest = Join-Path $native 'Cargo.toml'

Invoke-Native 'cargo build' { cargo build --release @locked --manifest-path $manifest -j $Jobs }
if ($UpdateLock) {
    Copy-Item -LiteralPath (Join-Path $native 'Cargo.lock') -Destination $lock -Force
    "wrote $($pins.crate)\Cargo.lock"
}
if ($Test) { Invoke-Native 'cargo test' { cargo test --release @locked --manifest-path $manifest -j $Jobs } }

# --- what was built ------------------------------------------------------------------------------
$built = Join-Path $env:CARGO_TARGET_DIR 'release\nldelirium.dll'
$exports = (& dumpbin /nologo /exports $built) -join "`n"
foreach ($name in 'gmod13_open', 'gmod13_close') { if ($exports -notmatch "\b$name\b") { throw "the module does not export $name" } }
$dependents = @((& dumpbin /nologo /dependents $built) | Where-Object { $_ -match '^\s+\S+\.dll\s*$' } | ForEach-Object { $_.Trim().ToLower() })
$runtime = @($dependents | Where-Object { $_ -match '^(vcruntime|msvcp|ucrtbase)' })
if ($runtime.Count) { throw "the module needs a C runtime redistributable: $($runtime -join ', ')" }
$leak = Select-String -LiteralPath $built -Pattern ([regex]::Escape($Work)), ([regex]::Escape($cargoHome)) -Encoding Default -List
if ($leak) { throw 'the module holds a folder of this machine' }

$provenance = [ordered]@{}
$target = Join-Path $Out "$($pins.part)\$($pins.file -replace '/', '\')"
New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
Copy-Item -LiteralPath $built -Destination $target -Force
$provenance[(Get-Sha256 $target)] = [ordered]@{
    part = $pins.part; path = $pins.file; repository = $pins.repository; commit = $pins.commit
    patches = "$($pins.crate) of this repository (the module's own source), the engine's C entry points made to unwind ($changed of them), its extras' follow-up lines sent on at the next step ($($relay.file)), two functions that read and set an agent's zero pose put into its C interface ($($zero.file)), the edits $(@($pins.edits | ForEach-Object { $_.name }) -join ', ') of its source, and its playroom's stand-in get-up clips with the methods that play them, cut out of $($g.file) as they are"
    how = "compiled: cargo build --release --locked with $have, the C runtime linked in"; run = $RunUrl }
"built $($pins.part)/$($pins.file) ($((Get-Item $target).Length) bytes); depends on $($dependents -join ', ')"
$path = Join-Path $Out 'provenance-delirium.json'
[IO.File]::WriteAllText($path, ([ordered]@{ binaries = $provenance; toolchain = $have; engine = $pins.commit } | ConvertTo-Json -Depth 6),
    [Text.UTF8Encoding]::new($false))
"delirium: 1 file built; $path"
