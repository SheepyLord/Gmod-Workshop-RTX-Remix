# RTXDebug 0.2.2 source and build provenance

This directory is documentation/corresponding source, not a second package input. The runtime
inputs remain packages/fixes/modules/gmcl_rtxdebug_win64.dll and source/debug/addon. The native
module source, public external RPC client and tests are all included in checkout/ as plain text.

## Source identity

- Origin: https://github.com/SheepyLord/garrys-mod-rtx-debug-module.git
- Base: ff009d71a5c3d22cd5c400941fb09e7e905b8a73 (the origin's main).
- Patched source: 4fa8ab6d59e3003a8e4b1b7fd15f6373a8656575, on top of
  359b51bcd15eef18dfdb45482367ef43ffcf71c7, bc0c698c1b55f3ceb3ec4d2d573a81d100f52fea and
  6105f0b545145dc7781f7ae94af76619c2a6e3d4. None of the patched commits is on the origin; the four
  patches below reproduce them from the base.
- checkout/ contains the native files at the historical commit. The Python client and its sidecar also carry the client-layout patch.
  Its .gitattributes is stored byte-for-byte as gitattributes.upstream so that its rules cannot
  override this repository's no-conversion package policy. provenance.json records that path alias.
- Apply the patches in order to the base, for review or rebuilding from the originating repository:
  - 0001-Support-multiplayer-client-rendering-diagnostics-wit.patch (base to 6105f0b): the
    multiplayer rendering boundary, and the CLI, protocol and test changes.
  - 0002-Decide-single-player-natively-for-the-developer-muta.patch (6105f0b to bc0c698): the
    native single-player decision for the developer mutation gate (see below), version 0.2.1.
  - 0003-Restrict-read-only-diagnostics-to-local-single-playe.patch (bc0c698 to 359b51b): gate the
    information-disclosure read-only queries on local single-player (see below).
  - 0004-Write-Remix-options-through-the-Remix-API-behind-the.patch (359b51b to 4fa8ab6): behind
    the developer gate, Remix option writes go through the Remix API instead of RemixConfig, whose
    list refuses debug views since the native loader's ADR 0234 (see below), version 0.2.2.
  The four patches reconstruct the historical sources. Reversing the client-layout patch in scratch recovers the two historical client files.
  (`tools/tests/test_rtxdebug.py` checks it in the Release gate).
- provenance.json lists the SHA-256 and size of every source file, all four patches, dependency
  pins, the tested DLL and the engine vtable slots the gate calls. No binaries, generated projects,
  PDBs or intermediate files are stored here.

The recorded RTXDebug repository commits contain no separate LICENSE file. This source copy retains
their existing notices and does not assert or grant a new module license. The dependency notices
under dependencies/ are copied from the pinned common SDK; their terms remain their own. Source
availability and this provenance notice do not replace the originating rights or license terms.

## Build inputs

- garrysmod_common: https://github.com/danielga/garrysmod_common at
  a854f237b79087826aa9a98a05de5e0d2b4502b6, with the recursive submodule commits in provenance.json.
- Remix headers: public/include from https://github.com/SheepyLord/garrys-mod-rtx-remixed.git at
  fc478c06ec5ae0a94f64aec19df8610a46c51c35, Remix API 0.1000.1.
- Premake 5.0.0-beta2, official Windows archive:
  https://github.com/premake/premake-core/releases/download/v5.0.0-beta2/premake-5.0.0-beta2-windows.zip
  SHA-256 87cfa10ed52fd1f4e835f738ac1033ff302035758671400fec078b700c622c54.
  Premake 5.0.0 is incompatible with this pinned common generator's removed flags API.
- Tested toolchain: Visual Studio 2022 Build Tools, MSVC 14.44.35207, Windows SDK 10.0.26100.0;
  Release/x64, C++17. Generated project references build the pinned SDK helper libraries.

From checkout/, substitute actual dependency/tool paths:

```powershell
& '<premake-beta2>/premake5.exe' --os=windows '--gmcommon=<garrysmod_common>' '--remixinclude=<fixes-fork>/public/include' vs2022
& '<VS2022>/MSBuild/Current/Bin/amd64/MSBuild.exe' RTXDebugModule.sln -t:gmcl_rtxdebug -p:Configuration=Release -p:Platform=x64 -m:2
```

If the workspace path contains an exclamation mark, the pinned generator can emit an incorrect
absolute IntDir. Once the SDK helper libraries are built, build the module project itself with
`-p:BuildProjectReferences=false` and the explicit relative override `-p:IntDir=obj\Release\`.
This is the invocation used for the tested module. Keep worktrees, dependencies and build output
under this project's out directory during agent work. Link/PDB stamps and build paths can change
the resulting binary hash; source reproducibility does not claim byte-identical PE output.

Tested artifact: gmcl_rtxdebug_win64.dll 0.2.2, 430592 bytes, SHA-256
29b1168932dcbe54210f19c36e329043f4aaef743e6ba3546f2e4fce8914abc3, built by
`tools\ci\build_modules.ps1 -Only rtxdebug` from checkout/ under a `subst` drive alias of the work
folder (no exclamation mark, so the solution build; the fixes' public/include at the pinned base,
garrysmod_common a854f23, premake 5.0.0-beta2, MSVC 14.44.35207, SDK 10.0.26100.0). The 0.2.1
artifact was 428032 bytes, SHA-256 73edd9156bd155e4d9cb70cd75f07da798364b89ea146326f983927218f58e91.

## Offline checks

Python 3.12 and lupa 2.8 ran `python -m unittest discover -s tests -v`: 20 cases passed. Compile
tests/render_policy_test.cpp and tests/session_policy_test.cpp with a C++17 compiler (MSVC
`/std:c++17 /EHsc /W4 /WX`) and execute them: the renderer policy checks (including the
IsRenderingConVar allowlist and, since 0.2.2, the Remix write route composed with the session gate)
and the mutation gate checks pass. A copy of the session policy that ignores the loopback condition
fails the remote-server cases; a copy of the route that sends every write to RemixConfig (0.2.1's
behaviour) fails the developer-gate cases, and one that sends every write to the Remix API fails
the RemixConfig cases. The Release gate compiles and runs both (`tools/tests/test_rtxdebug.py`). The protocol tests cover PID-bound
requests and the target-selection tests refuse ambiguous clients without controlling any game
windows. Run scratch under out/tmp via TEMP/TMP.

The gate's virtual calls were checked offline against the vanilla GMod x64 engine.dll (5707088
bytes, SHA-256 d8f74db72412ffa91c1f01a633d108331145d0a7dff6cffabe1b67ed5abe4fcb), with the
vtables found through RTTI: CEngineClient slot 21 GetMaxClients and 27 IsConnected read the
client state, 72 GetNetChannelInfo returns its channel pointer, 76 IsPlayingDemo asks the demo
player; CNetChan slot 6 IsLoopback tests its remote address for type NA_LOOPBACK. The built DLL
calls exactly those slots (vtable offsets 0xA8, 0xD8, 0x240, 0x260 and 0x30). A game session with
this DLL has not been run yet.

## Multiplayer boundary and external client

Read-only client diagnostics remain available after the verified RTX client payload loads.
Remix.SetConfig and SetDebugView accept local rtx.* renderer options in the module's current client
realm, on its game thread, with a live RemixConfig API, and forward them to
RemixConfig.SetConfigVariable. These do not require single-player, sv_cheats or -insecure; since the
native loader's ADR 0234 RemixConfig takes only the options the RTX package's own Lua sets, so
without the developer gate that list decides. They retain explicit restore values and the owned
override ledger.

Lua.Eval, engine/gameplay mutations, memory access and detours retain the original developer gate:
local single-player, sv_cheats 1 and -insecure. The remote server realm is not exposed locally.
The module does not enable sv_allowcslua or load unrelated client code.

Patch 0004 (0.2.2, the native loader's ADR 0237): behind that developer gate, Remix.SetConfig and
SetDebugView write rtx.* options through the Remix API itself (remixapi_InitializeLibrary from the
runtime's d3d9.dll, asked once at the first such write, with the headers RTXFixesBinary and RTX
Water use, 0.1000.1; never Startup or Shutdown), so debug views and the replacement switches, which
RemixConfig refuses to every Lua, are a developer's again. Policy::RouteConfig in render_policy.h
decides the route; a restore goes back the way its value went in, even after the gate has closed
(Policy::RestoreThroughApi); Overrides and SessionConfig name each override's route. A remote
server cannot open the gate (the loopback check above), and an ordinary game has no -insecure.

0.2.2 was checked in the PoC on 2026-11-16 (gm_construct, single-player, a pinned camera, a package
built from this repository with this DLL, loader 0.16.0). Started with -insecure: Status reported
can_mutate true and sv_cheats true; RemixConfig.SetConfigVariable still refused
rtx.debugView.debugViewIdx; SetDebugView(23, 0) returned true on the remix_api route, and the Source
jpeg of the albedo view differed from view 0 by 56.7/255 per pixel (55.3 over 32-pixel blocks);
RestoreConfig returned true and the next capture was within 1.0/255 of the first (capture noise).
Started without -insecure: can_mutate false, SetDebugView returned nil and the message naming the
developer gate, and the three captures stayed within 1.0/255 of each other. Both games quit
normally.

Since 0.2.1 the gate reads nothing from Lua. 0.2.0 asked the client realm's game.SinglePlayer,
which a remote server's client scripts can replace, and the server replicates sv_cheats: for a
player launched with -insecure, a malicious insecure server could open the gate and reach the
memory, detour and Lua.Eval functions. Single-player now means the engine client is connected
through the in-process loopback channel to the server this game runs, with one player slot and no
demo playing (IVEngineClient IsConnected, GetNetChannelInfo()->IsLoopback(), GetMaxClients and
IsPlayingDemo). A remote server cannot make the client's channel loopback. -insecure still comes
from the process command line and sv_cheats from the cvar system. The rendering gate's client-realm
check likewise compares the module's state with lua_shared's client state instead of reading the
CLIENT_DLL/SERVER/MENU_DLL globals. The read-only and rtx.* rendering surface is unchanged.

Patch 0003 then closes the read-only information leaks reachable by server-sent client Lua in
multiplayer. Outside local single-player (the same native decision): Interfaces.Resolve (module and
vtable addresses), Interfaces.FileExists and Engine.ListConsole are refused; Engine.GetConVar reads
only rendering convars, by the short case-insensitive allowlist Policy::IsRenderingConVar in
render_policy.h (rtx*, r_*, mat_*, cl_draw*); and Lua.Global/Lua.Hooks read only the module's own
client state, not the menu or server realm. Read-only client diagnostics and the rtx.* rendering
query/config calls a multiplayer RTX session uses stay available.

Use checkout/tools/rtxdebug_client.py with --pid or --root. It refuses multiple matching processes,
uses pointer-sized Windows handle signatures and binds each request/reply to its selected PID and
request ID. The updated DLL and companion are required for PID binding. The transport reads no
console logs and removes its own request/response files when finished.

This directory can be shipped at rtx_debug/source using the packager's add-to-addon mapping.
The checkout's Lua/test files are inside source/checkout, outside the add-on's executable lua root.

The engine-line builds retain the checkout and four-patch history above as their starting point. Each uses the additional patch, complete changed files and matching SDK described in the [engine-line build record](engine-lines/README.md), and since 2026-12-21 the [lua-safety patch](lua-safety/README.md) after it, which makes the shipped module 0.2.3.

The shipped client in checkout/tools discovers both executable layouts and binds the request and reply to the
selected PID and installation. Its [source patch](client-layout/README.md) records the change. A per-build
SHA-256 identifies the particular delivery. Independent links can produce different code-section and file hashes.
