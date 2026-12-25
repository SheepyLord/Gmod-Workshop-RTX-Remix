# loader/client

Native client-payload support for this project's allowlisted RTX package and, since
[ADR 0336](../../docs/decisions/0336-rtx-packages-lua-and-debugging-in-multiplayer.md), the other RTX packages the
loader deployed from subscribed Workshop items. It does not change sv_allowcslua or widen the native source allowlist;
the source it runs is the verified packages' add-on Lua (the companion's own debug probes, ADR 0336, are the
companion's Lua, not the module's).

| File | Purpose |
|---|---|
| `catalog.h`, `catalog.cpp` | Validate the enabled RTX owner/source, bind the bootstrap module to its journaled SHA-256, and snapshot only owned add-on Lua whose exact bytes match the committed generation. ADR 0336: then the add-on Lua of every other package of the generation that is an RTX package (`requires_remix`) deployed from `workshop/content/4000/<item>/` (`allowed_content_source`; local and development sources never), each file checked the same way, up to 8 MiB a file and 128 MiB in all; a package that fails a check, uses one of the RTX package's add-on folders or collides is left out whole (`Catalog::skipped`), the RTX package's payload never; packages without add-on Lua are not reported. Each `Script` names its `package` |
| `module.cpp` | Menu-realm module entry, active-owned-runtime and committed-journal checks, the companion's menu scripts (R24), client-realm lifecycle polling, private catalog callbacks, completion/status and cleanup. `client_root` uses `nl::game::layout_of_image` to match this process to the module's game folder in either layout. From loader 0.10.1 every client-realm access is raw and runs inside one protected call on that realm, the temporary API is raw-set, and the module pins itself while its callbacks stay reachable ([ADR 0056](../../docs/decisions/0056-guard-and-startup-fallbacks.md)) |
| `owned_paths.h`, `owned_paths.cpp` | Remote server-view ownership index built from the checked deployment generation: exact files and payload folders by GMod search path, plus exact Workshop owners. A search path it does not project (`WORKSHOP`, `DOWNLOAD`, a mounted game's folder, an add-on's title) is judged as the game's, and `native/` is hidden in the game's search paths (ADR 0370). |
| `server_view.lua`, `server_view_data.h.in` | The environment classified server Lua runs in; CMake embeds it without evaluating unverified package source. A live proxy on the real `_G` with facades on a few libraries (ADR 0364): writes reach the game, one hook library (a server's ULib, DLib or Srlion takes over as without RTX), real metatables, the render guard in front of server add-ons; it hides the package's names, hook entries, files, convars, commands, modules and functions (which read like C functions), with the user's `gmod.GetGamemode()` exception (ADR 0356). On a key the server's Lua names, the player's own bind gives way unless it is GMod's controls, a setting, a Lua command not the package's or an alias of those (ADR 0368). The module's native `include` preserves GMod's file resolution. Tested by `tools/tests/test_server_view.py`. |
| `packed_compile.lua`, `packed_compile.lua.md`, `packed_compile_data.h.in` | Exact reviewed packed-Lua startup bridge: official stock bytes initialize GMod's real libraries, while later unpacked server code compiles into the filtered CLIENT view. Unknown early code makes the view stand aside for that server (ADR 0363). |
| `server_keys.h`, `server_keys.cpp` | [ADR 0368](../../docs/decisions/0368-keys-a-servers-lua-uses-go-to-the-server.md): `collect` notes the names of GMod's key and mouse-button enums (`KEY_P`, `MOUSE_4`) a server's client Lua names, as whole upper-case tokens, never the enums' bounds, at most 1,024 a realm. The module feeds it what the view compiles (`__NATIVELOADER_VIEW_NOTE_KEYS`) and packed code, and answers the view's `__NATIVELOADER_VIEW_KEY_NAMED` |
| `stock_lua.h`, `stock_lua.cpp`, `stock_lua_data.h` | Package-pinned SHA-256 list of two supported builds' stock `garrysmod/lua` files. An exact checked client Lua build may run either known stock server version before the filtered view; an unlisted path or changed byte enters the view, or before GMod's core libraries makes the view stand aside (ADR 0363). `tools/qa/stock_lua_hashes.py` regenerates the data. |
| `former_rtx.h`, `former_rtx.cpp` | [ADR 0188](../../docs/decisions/0188-unsubscribing-with-the-loader-already-installed.md): the RTX package's former files below `garrysmod/addons/` and `garrysmod/lua/bin/` (an earlier RTX installation) into `native-loader/backup/former-rtx/<UTC stamp>/` with an `index.json`, under the deployer's lock: in a verified RTX start the originals from `native-loader/backup/originals` (`archive_former_rtx`), at the end of the session the adopted files from the game (`release_adopted`). `another_game_running` uses `nl::game` to check for another `gmod.exe` or `gmod_win64.exe` of that folder (`-multirun`) |
| `leftovers.h`, `leftovers.cpp` | [ADR 0206](../../docs/decisions/0206-rtx-a-removed-loader-left-removes-itself.md): RTX a removed loader left in the game. `loader_installed` checks both `nl::game` bootstrap paths. A `winmm.dll` or `wsock32.dll` in `bin/win64`, or still loaded in this process from that exact path, counts as installed. `another_game` checks both game layouts and leaves out this game's own Chromium helpers. `leftovers_refusal` and `remove_leftovers` cover an interrupted deployment, ADR 0188's two moves, `deploy::uninstall` with this process excluded from its game check, files the game holds open moved to `native-loader/backup/in-use/<UTC stamp>/` (`set_aside_in_use` in `former_rtx.cpp`) and a second uninstall, and the console settings to put back, planned as the loader plans them |
| `addon_list.h`, `addon_list.cpp` | [ADR 0189](../../docs/decisions/0189-steams-per-account-switch-turns-rtx-off.md): adds a Workshop item to GMod's list of disabled add-ons, `garrysmod/cfg/addonnomount.txt` (what the installed loaders read), or removes it, keeping every other byte; GMod's layout for a missing file; refuses a file that is not GMod's list, a link, an id that is not digits |
| `steam_switch.h`, `steam_switch.cpp` | ADR 0189: an item's state in the signed-in account's own Steam list, `<Steam>\userdata\<account>\ugc\4000_subscriptions.vdf` (enabled, `disabled_locally`, not listed), Steam's folder and the account from the registry with advapi32 loaded at run time |
| `disk_space.h`, `disk_space.cpp` | [ADR 0260](../../docs/decisions/0260-the-package-says-when-the-disk-is-too-full-for-updates.md): `package_footprints` (per package of a generation, the bytes of its payload folder and of its other files, from the journal; sums saturate) and `drive_space` (the free and total bytes of the volume that holds the game folder, `GetDiskFreeSpaceExW` as the loader measures, and its drive letter), for the companion's menu notice about disk space |
| `system_facts.h`, `system_facts.cpp` | [ADR 0335](../../docs/decisions/0335-the-minimum-specification-and-gmods-warnings-under-rtx.md): `system_facts` reads, when asked, Windows' real version (`RtlGetVersion`), the processor (CPUID brand string, vendor, family and model; physical cores from `GetLogicalProcessorInformationEx`, threads in every group), the installed memory (`GetPhysicallyInstalledSystemMemory`) and the usable memory, and each hardware graphics adapter (`nl::activate::graphics_adapters`, DXGI as the loader reads it), for the companion's check of RTX Remix's minimum specification; `cpuid_family`, `cpuid_model`, `brand_string`, `count_cores` |
| `poll.h` | The polling policy: a client-realm check at most every 250 ms, and at most 480 initializer runs (two minutes) for a realm whose local player never becomes valid |
| `prelude.h`, `prelude.cpp` | [ADR 0246](../../docs/decisions/0246-the-directx-level-servers-see.md): the client prelude hook. `install` puts it into `ILuaInterface::FindAndRunScript`'s slot (97) of the vtable the engine's Lua states share, once per process, only where sure (`confirm_engine_call`: `client.dll` names `includes/init.lua` and calls slot 97 with it, `lea rdx` then `call [reg+0x308]` within 64 bytes, so the slot is the one that starts a realm in this build; the vtable in `lua_shared.dll`'s data, the IsClient, FindAndRunScript and RunStringEx slots in its code); the hook hands a realm to the module's runner right before the engine runs its `includes/init.lua`, then calls the engine's function with the same arguments. `starts_realm`, `is_prelude_script`, `calls_through_slot`, `installed`, `runs` |
| `bootstrap.lua` | Private client initializer: scoped include/require/file helpers, shared/client autoruns, client entity registration and owned initialization-hook replay |
| `bootstrap.lua.md` | Initializer behavior and side effects |
| `bootstrap_data.h.in` | CMake embedding template for the initializer |
| `CMakeLists.txt` | Static catalog library, native module, script embedding and test targets |
| `tests/` | Synthetic catalog policy, polling-policy and module source-contract checks; see [tests/README.md](tests/README.md) |

The server-visibility candidate adds a second checked vtable hook at `ILuaInterface::RunStringEx` (slot 111).
It labels a top-level client call as `verified_package` only while this module runs the catalog's prelude or
bootstrap; other calls on the known client state are `external_client`. The hook passes all arguments and the
return value through unchanged, and `clear_client_state` drops the state pointer on menu close. The label does
not yet follow later hook, timer or net callbacks, and `external_client` can include ordinary local add-ons.
The module's menu-only status reports whether the hook installed and its two counts.

The same candidate's verified bootstrap gives its package scripts a shared private global table in a remote
realm. The server's client Lua no longer lists their ordinary global assignments or the completion record in
`_G`; in the dedicated PoC probe the RTX-related count fell from 18 to 3. A deliberate server script can still
recover that private table with `getfenv` on a registered package callback. Native exports, command and hook
registries and files remain visible. On a single-player or listen host, normal add-on loading
keeps the existing global behavior. See [the branch report](../../docs/handover/server-invisible-report.md).

An experimental scoped command table now keeps the verified scripts' `concommand.Add` callbacks out of
GMod's public command registry on a remote client. Their own `RunConsoleCommand` calls can still invoke those
callbacks. The dedicated probe's package-prefixed public command count fell from 226 to zero on Poolrooms
and from 231 to zero on gm_construct; both remasters kept their lights and menu actions. A deliberate Lua
probe obtained the private callbacks through `getfenv` and `debug.getupvalue`, so the current approach is
not invisible to server-provided client Lua and remains a branch candidate.

The forced remote bootstrap's scoped `net` now suppresses every owned client-to-server send, including
pooled names. It records absent and pooled names separately in its private completion record and leaves
the global `net` used by server-delivered scripts unchanged. A remote server-backed enhancement action
that needs one of these messages will not work through this path; single-player and listen hosts keep
their normal loading and cooperation. The normal-loading route on a remote `sv_allowcslua 1` server is
outside this scoped adapter and remains an open visibility route.

The next candidate also keeps owned `net.Receive` callbacks out of the shared receiver table on a
remote verified client. The dedicated probe's package receiver count fell from 60 to zero on both
tested maps, with Nova verification and remaster lights retained. A deliberate probe still reaches
private globals and commands through hook callback environments, and finds hooks, files and rendering
differences. This registration change is not a general Lua isolation boundary.

The catalog also leaves the optional `rtx_debug` add-on's Lua out of forced remote execution. Its
native debug module, request/result folders, global and shutdown hook therefore do not start through
this path on another player's server. Normal single-player and listen-host loading still supplies
RTXDebug and its rendering configuration API. The add-on's deployed files remain visible to a
client-side file probe. See [ADR 0349](../../docs/decisions/0349-optional-rtx-debug-transport-stays-off-other-servers.md).

R24 ([ADR 0133](../../docs/decisions/0133-the-multiplayer-notice-in-the-companion.md)): once verified, the module runs
the companion's menu scripts, the catalog's `nativeloader/nativeloader/menu/*.lua` (direct children only, in name
order), once in the menu realm, where Workshop add-ons' Lua never runs. While they run,
`__NATIVELOADER_MENU_API.read(name)` returns a verified file of the companion add-on (`nativeloader/...` keys only)
and `identity` the manifest digest, and `disk_space()` the game drive's free space and each deployed package's size
(ADR 0260), and `system()` this computer's Windows build, processor, memory and graphics adapters (ADR 0335); the
global is removed afterwards, and `read` answers only in the menu realm. The
multiplayer notice is one such script, so its text and behaviour change with the package, not the loader. The status
line ends with `menu scripts <n>` (how many ran without an error). ADR 0336: the menu scripts, `read` and the client
prelude take the RTX package's files alone, whatever another package's key; the status line also says `other packages
<n>` (and how many were left out), `NativeLoaderRTXClient.Status()` has `packages` and `skipped`, and the client API's
`packages` reaches the bootstrap's `NATIVELOADER_CLIENT_PAYLOAD.packages`. The module takes the menu's part only in the
engine's own menu Lua state (`lua_shared`'s `GetLuaInterface(MENU)`): any realm's Lua can set `MENU_DLL`, and a
listen server's realm that passed for the menu would have taken over the catalog and ended it when it closed (the R24
review).

ADR 0246: the client prelude. On a remote server a client realm runs the server's copy of `includes/init.lua`, then the
server's autoruns, so the loader's early view (a local file's view) never reaches it, and the verified client bootstrap
above runs only once that realm has a gamemode and a valid local player, after the server's checks at `InitPostEntity`.
Once verified, after its menu scripts, the module hooks `ILuaInterface::FindAndRunScript` (client.dll starts each
realm with `call [vtable+0x308]` and `"includes/init.lua"`) through the menu state's vtable, which every Lua state
shares, only once it has found that very call in the loaded `client.dll` (a game update that moves the slot leaves the
prelude off, and the render guard's fallback takes over). When the engine is about to run a client realm's `includes/init.lua` (`IsClient()`, in any game of this
verified start, local or remote), the companion's verified `lua/nativeloader/prelude/*.lua` (catalog keys
`nativeloader/nativeloader/prelude/<name>.lua`, direct children, name order) run there first through `RunStringEx`,
chunk `@lua/nativeloader/prelude/<name>.lua`, with the raw global `__NATIVELOADER_CLIENT_PRELUDE` true while they run;
then the engine's call goes on unchanged. Other realms and other files pass straight through. No new Lua API, and no
source but those verified files. The status line ends with `client prelude hooked` (or `not hooked:` and why), and
`NativeLoaderRTXClient.Status()` has `prelude` and `prelude_runs`. The one prelude script is the DirectX level a
server sees ([`dxlevel.lua`](../../companion/nativeloader/lua/nativeloader/prelude/dxlevel.lua.md)).

ADR 0188: the module also takes the RTX package's former files out of the game. When the package was first deployed
over files already at its add-on and `garrysmod/lua/bin` paths (an earlier RTX deployment whose journal was lost, a
classic install), the loader kept the ones that differed as originals to put back when the package goes (ADR 0035) and
adopted the identical ones, which it never deletes; without the runtime their Lua fails (`remixbinary` requiring
`RTXFixesBinary`, the field on 2026-11-11). Once verified, before its menu scripts, the module moves the originals'
kept copies into `native-loader/backup/former-rtx/<UTC stamp>/`; the status line says how many and where. When the
menu state closes with the game, and only if no client realm is left and no other game process of the folder runs, it
moves the adopted ones into `.../<UTC stamp>-adopted/`; the next start installs the package's copies as the loader's
own. Both hold `native-loader/lock` (nothing moves while a deployer holds it), never copy or delete, and never write
the journal: at the uninstall the loader notes that an original is gone, drops the records of adopted files that are
gone, and leaves the paths empty. Files of other packages, and Remix mods or data, stay as the loader keeps them.

ADR 0189: two more functions of the menu API, for the companion's `unsubscribed_notice.lua`, act only on the RTX
package's own Workshop item from the verified journal (never an id or path from Lua) and only in the engine's menu
state: `rtx_steam_state()` reads the signed-in account's switch in Steam ("disabled", "enabled", "not listed"), and
`rtx_addon_list(off)` writes the item into GMod's `garrysmod/cfg/addonnomount.txt` (true) or takes out the entry
this session wrote (false), so a switched-off RTX is removed at the next start by the installed loaders.

ADR 0206: in the engine's server state (a local game; `GetLuaInterface(State::SERVER)`), the module takes no menu part. It only publishes `NativeLoaderLeftovers`, raw: `Check()` (true, or false and why) and `Remove()` (a table: `outcome`, the counts, the archive folders, `notes`, `error`, and `restore`, the console settings `{name, value}` for the caller to set). Both act only for that state, take nothing from Lua and require the module's deployed path and this folder's 64-bit game process (`bin/win64/gmod.exe` or `gmod_win64.exe` at the root). The companion's `autorun/server/nativeloader_leftovers.lua` calls them when both bootstrap files are absent. The loader's own uninstall then runs from inside the game, so a player who removed the loader before the unsubscribe took effect gets a plain game after one local game and a restart.

The module consumes the existing protected native-loader journal and config through nl_core.
Catalog preparation expects a validated committed generation; normal use refuses absent/pending
journals, disabled policy and an active renderer that is not the package's deployed runtime.
Only package gmod-rtx-remix is accepted. Local and development sources must match their own
allowlist entries; Workshop loading is limited to distribution item 3829070317.

R20-A exposes the same `allowed_runtime_source` check to the loader release-record reader, so menu
announcements cannot obtain a broader native source policy than the client bootstrap.

Catalog keys identify an add-on and virtual Lua path. Callback reads are exact map lookups into an
immutable verified snapshot, not arbitrary filesystem reads. Source is limited to 2 MiB per file
and 64 MiB total, with NUL text and case-colliding keys refused. Generic developer automation
rtx_agent and the RTX debug transport are excluded from this multiplayer path, and so are the Model
Hotloader and the Character Motion Importer (`mmd_hotloader`, `mmd_vmd_npc`, ADR 0365). Other community files and
server code remain subject to the original engine APIs.

`secure_render_patch_set` recognizes only the exact SHA-256 fingerprints of the seven reviewed
rendering fixes emitted by tools/package_fixes.py and only for gmod-rtx-remix. Changing a recipe,
adding/removing a patch or using another owner cannot inherit the secure-render exception.
Other memory patches retain their general insecure gate, and config can disable this exception.

The Garry's Mod interface headers are vendored separately under third_party/gmod with their
BSD-3-Clause notice. Build with the normal tools/build.ps1 flow. Development/build/test scratch
belongs under the repository's out directory; no build step installs into a real game.

The module's status table includes `signed_render_recipes`. The catalog reads the capable loader's signed selection from the active owner's status for this process. Missing or stale reports give false. Only the loader authenticates recipes. [ADR 0311](../../docs/decisions/0311-render-recipes-from-a-signed-file.md)

`steam_switch.cpp` maps the core account reader's four states to the existing optional item-state API for the menu. [ADR 0313](../../docs/decisions/0313-workshop-packages-follow-the-signed-in-account.md)

`update_consent.h` and `update_consent.cpp` give, by default, the consent the loader's own update window gives on Install ([ADR 0394](../../docs/decisions/0394-loader-updates-install-by-default.md)): `update_consent.cpp` compiles the loader's own `loader/proxy/update.cpp` with `NL_UPDATE_CONSENT_ONLY` (its review, consent and withdrawal, none of its start-up, helper or window parts) into the library `nl_client_update`, which only this module and its tests link. For a start whose own report is this process's, active and self-updating, from a loader in `kKnownLoaders` (1.0.4, 1.0.5, 1.1.0, 1.1.1), it reviews the update the RTX package delivered and records the consent on a thread of its own, or withdraws a waiting one; it keeps the player's choices (automatic installs, declined versions) in `native-loader/update-choices.json`. Without that file they are the defaults; a file that is there and cannot be read, or holds something else, is no consent (`Choices::Source`, [ADR 0454](../../docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)): nothing installs by itself, and a file that cannot be read is not written over. The menu scripts' API table gives the companion's notice (`lua/nativeloader/menu/loader_update.lua`) `loader_update_state`, `loader_update_install`, `loader_update_withdraw`, `loader_update_choices` and `loader_update_choose`.

`update_request.h` and `update_request.cpp` restrict the menu's ReviewUpdate method to the active process and the participating bootstrap's no-argument review export, and its CheckUpdate method (the player's explicit check, which also asks GitHub's release) to the bootstrap's no-argument `NativeLoaderCheckForUpdate` export ([ADR 0323](../../docs/decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)). A missing `self-update` capability leaves the existing manual reminder available.
