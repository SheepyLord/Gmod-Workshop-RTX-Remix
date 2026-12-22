# RTXDebug on both engine lines

The two builds start from the same [historical checkout and dependency notices](../Source.md) at
`4fa8ab6d59e3003a8e4b1b7fd15f6373a8656575`. The package builder applies
[rtxdebug-engine-lines.patch](rtxdebug-engine-lines.patch) and checks the source tree
`46144d532c0f10ad29721d76fc5c4b817c7e3920` and both Premake blobs against pins.json.
The four historical patches retain their original identities. A separate patch is already applied to the shipped Python tool and its sidecar.
Since 2026-12-21 the [lua-safety patch](../lua-safety/README.md) follows this one; the delivery in [builds.json](builds.json) has both.

| Complete changed file | Role |
|---|---|
| `premake5.lua` and `premake_project.lua` | Name the classic DLL and compile the same engine_open.cpp as Water. |
| `source/module.cpp` | Verify the engine before Lua or console setup. Resolve the line's command-line export from the loaded tier0. A refused open has no close work. |
| `source/engine/engine.cpp` | Read console flags with the matching SDK and obtain the game directory only behind the native developer gate. |
| `source/private_text.cpp`, `source/private_text.h`, `source/lua_util.h` | Protect host paths and the process account name in diagnostic strings and errors. |
| `source/lua_bridge/lua_bridge.cpp`, `source/lua_bridge/lua_bridge.h` | Filter snapshot keys/values and restrict hook source locations to the developer session. |
| `source/remix/remix_debug.cpp`, `source/detours/detours.cpp` | Restore through the running line's fixes owner and filter forwarded results and command diagnostics. |
| `source/transport/transport.cpp` | Borrow the already-loaded cvar provider. |

The builder's `rtxdebug` and `rtxdebug-classic` targets include the checked [Water source](../../oversized-skinning/rtxwater/engine-lines/README.md).
The checked fixes tree supplies the Remix headers and ADR 0309's engine-line and live-table headers. Classic uses
the generated AMD64 import libraries, with their inputs and hashes in the per-binary provenance. The imports are
KERNEL32 and tier0's Msg, Warning and g_pMemAlloc on both lines. vstdlib and lua_shared are factory lookups.

## ABI audit

The table gives zero-based SDK slots. The offline check reads actual RTTI tables in the older X copy, current X,
public and dev, including secondary bases. MSVC layouts of the two pinned SDKs supplied the field offsets.
Live game sessions on X, public and dev remain pending for integration.

| Object or call | X | Classic |
|---|---|---|
| tier0 command line | CommandLine, FindParm at 11 | CommandLine_Tier0, FindParm at 10 |
| VEngineClient015 | Screen size 5, ClientCmd 7, local player 12, max clients 21, in game 26, connected 27, game directory 35, level name/version 51/52, net channel 72, demo 76, unrestricted command 106 | Same slots |
| INetChannelInfo | IsLoopback 6. The getter uses the channel's remote address at +0xc4 and tests NA_LOOPBACK (1). | Same |
| ICvar | VEngineCvar007. Register/unregister 10/11, FindCommandBase 14/15, FindVar 16/17, iterator factory 42 | VEngineCvar004. Register/unregister 6/7, FindCommandBase 10/11, FindVar 12/13, iterator factory 34 |
| Cvar iterator | Destructor 0, SetFirst/Next/IsValid/Get 1 through 4 | Same. Both factories construct a 40-byte iterator. |
| ConCommandBase / ConVar | IsCommand 1, flag test 2, GetFlags 5, name/help 6/7, virtual integer getter 13 | IsCommand 1, flag test 2, name/help 4/5. A flag query reads each bit through IsFlagSet. |
| ConVar data used by the SDK | Parent +56, default string +64, value string +72, flags +40. Bounds at +96/+100 and +104/+108. Numeric getters account for the encoded value. | Parent, default string, value string and flags at the same offsets. The replicated server string is at +120, integer at +88, bounds at +92/+96 and +100/+104. |
| IConVar / CCommand | String SetValue dispatches through the secondary base at +48. Command argument count at +0 and argument pointer array at +1032. | Same |
| VMaterialSystem080 | FindMaterial, IsMaterialLoaded, FirstMaterial, NextMaterial, InvalidMaterial, GetMaterial, GetNumMaterials at 75 through 81 | 71 through 77 |
| IMaterial | Name/group 0/1, mapping sizes 4/5, flag 30, shader parameter count/array 40/41, error 42, shader name 49, precached 56 | Same for both immediate and queue-friendly materials |
| IMaterialVar / ITexture | Texture 0, name 1, string 6, material 15, defined 17. Type is the low nibble at +36. Texture name/error at 0/15. | Same |
| VFileSystem022 | FileExists at index 10 of its IBaseFileSystem secondary base at +8 | Same |
| Lua | LUASHARED003 GetLuaInterface at 6. lua_State carries the Lua base at +120. ILuaBase SetState at 50 stores the state at +8. ILuaInterface RunStringEx at 111. | Same |

The connection check's slot 27 compares sign-on state against 2, slot 21 reads max clients, slot 72 reads the channel
and slot 76 asks the demo player. Both FindParm implementations iterate exact arguments and return their index or zero.
The command-line export is optional at runtime. If absent it cannot authorize developer rendering. The native check
still requires the game thread, a local connected single-player session, the launch flag and sv_cheats. Renderer
option routing and restoration retain ADR 0237's rules.

The interface-status diagnostic also asks for VModelInfoClient006, VEngineRenderView014, EngineTraceClient003,
VClient017, VClientEntityList003, VStudioRender026, MDLCache004, ShaderApi030 and VGUI_Surface030. These are presence
queries. No method on those returned objects is required for that report. The one predefined diagnostic detour
uses the validated engine ClientCmd slot. RTXDebug has no built-in engine instruction-pattern search. Its Remix
entry point is the runtime's exported remixapi_InitializeLibrary. [Reviewed binaries](builds.json)

Only the opening Lua state owns teardown. Synthetic hosts exercised both native flag outcomes and both close-time
restores. The delivery digest identifies that particular file. The native sources, SDK and build recipe can be
checked independently. Public, dev and X game sessions remain pending for integration.
