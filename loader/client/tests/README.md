# loader/client/tests

`nl_client_running_game` runs the process-family case in `test_leftovers.cpp`. It exercises both
`another_game` and `another_game_running` against live copies of `running_game_host.cpp` under scratch
game names. A root `gmod.exe` counts when it is the asker's sibling and is excluded when it launches the
asker in `bin\win64`. A sibling in `bin\win64` counts and one in another installation is excluded.
The host reports the two results in its exit code. The test holds the fixture processes' handles and
bounds each wait. CTest runs it separately so a fixture ending in another test cannot disappear during
its process snapshot.

`test_owned_paths.cpp` checks the diagnostic server view's journal-owned files,
virtual Lua paths, Workshop IDs, and search-path normalization. `test_stock_lua.cpp`
checks that only the pinned stock Lua path and build column can qualify for the
early exception. `test_server_keys.cpp` (ADR 0368) checks the key and mouse-button enum names noted in server Lua:
whole upper-case tokens only, never `KEY_NONE`, `KEY_COUNT` and the other bounds, and the set's limit. The generator's `--check` mode validates all 276 digests
against the two existing game copies, with the field column depot-verified.

`test_module.cpp` checks the `poll.h` throttle and attempt bound, and reads `module.cpp` (its path is
a compile definition) for the contracts a unit test cannot reach without a game: no field access
on the client realm, the temporary API raw-set inside the protected initializing step, Poll only
pushing and protect-calling that step, and the self-pin before the Think hook hands out callbacks. R24: the menu
scripts' read API answers only in the menu realm and only for the companion's catalog entries, only direct
children of `nativeloader/menu/` run, the API is removed after them, and they run once after the pin, never from Poll;
and the module takes the menu's part only in the engine's own menu state (`GetLuaInterface(State::MENU)`), checked
before `menu` is set (the R24 review: `MENU_DLL` alone can be set by any realm's Lua).

`test_former_rtx.cpp` (ADR 0188) checks which files count as the RTX package's former files; that originals' kept
copies move into `native-loader/backup/former-rtx/<stamp>/` with an `index.json` while the rest stays; that adopted
files move from the game only when unchanged, never mid-transaction and once; that nothing moves while
`native-loader/lock` is held by a deployer of either kind (one that shares nothing, as the released loaders, and one
that shares reading, as this module), while a program that only reads the file is none; and, through the real deployer
(`nl::deploy::apply`, `nl::deploy::uninstall`), that after the archive the uninstall leaves the add-on and `lua/bin`
paths empty, puts a Remix mod's original back and keeps the archived files, and that an earlier copy which was partly
adopted, partly an original is gone after archive, release, a second deployment (the package's own copy, no longer
adopted) and the uninstall. `test_module.cpp` adds that the originals move only after the catalog is verified and
before the callbacks, and the adopted files only from `GMOD_MODULE_CLOSE`, without a client realm or another game.

`test_leftovers.cpp` (ADR 0206) checks, through the real deployer, that the loader counts as installed while `bin/win64/winmm.dll` is in the folder; that nothing happens without the loader's journal or without the RTX package in it (another package's journal stays); that with the loader gone `remove_leftovers` leaves no file of the package at its paths and removes the journal and the lock, puts the player's own Remix mod back, archives an earlier RTX installation's original and adopted files in `former-rtx`, moves the binary module the test holds mapped as an image (Windows refuses to delete it) to `native-loader/backup/in-use/<stamp>/` with an index and finishes the uninstall, returns the console setting the player had not changed since and marks the record; and that another deployment's lock leaves everything as it was, until it is free. It also checks `another_game`: a copy of Windows' `ping.exe` named the fixture's `gmod.exe` and started by the test
(as the game starts its Chromium helpers) is not another game; one started through a `cmd.exe` that ends at once, so
that it does not descend from the test, is. It gives both checks process lists of its own, so nothing that other programs start
or end decides: a listed game that has ended since counts for neither (before 2026-12-21 it counted as another running game,
the test failed now and then, and a removal could be refused for one of the game's own helpers), nor one in another folder; one
that Windows does not let the test open counts for both; this game's own helper only for `another_game_running`. `test_module.cpp` adds that a server realm gets only `NativeLoaderLeftovers`, raw, acting for that state, the module's own folder and this process's `gmod.exe`, with no path from Lua.

`test_addon_list.cpp` (ADR 0189) checks the add-on list writer against GMod's own file byte for byte (and the
loader's reader of it), a missing list and one written on one line, refusals of other files, bad ids and links, and,
through the real deployer with a Workshop fixture, that the RTX item in the list removes the package at the next start
and that it comes back once the entry is out. `test_steam_switch.cpp` reads Steam's per-account list layout (enabled,
switched off, not listed, not Steam's list) and finds it per account below a Steam folder. `test_module.cpp` adds that
both menu functions act on the verified RTX item only, in the menu realm.

`test_catalog.cpp` exercises the actual `catalog::prepare` policy in synthetic game folders under
the test build's scratch directory. `CMakeLists.txt` builds `nl_client_catalog_tests` with the
existing `loader/tests/test_main.cpp` / `nl_test.h` harness. No game, network, real install, or user
configuration is opened.

Cases cover exact RTX package/source ownership, local/dev-folder/Workshop allowlists, unrelated
files and add-ons, disabled policy, module binding, byte/size/NUL limits, missing files, case
collisions, junctions and immutable snapshots. Committed-journal parsing is checked separately for
unsafe paths, preserving the loader's existing path and protected-folder rules. Junction creation
uses a generated directory and is skipped if the platform refuses it; the target is never followed
during cleanup.
The excluded-source case also checks that the optional `rtx_debug` autorun is absent from the
forced remote catalog while normal local add-on loading remains outside that catalog policy.

The secure-render policy cases use independent copies of the seven shipped recipe specifications,
not accepted digest values. They require the exact owner/module/name/find/offset/replace fields,
and reject altered ordering, additional patches and every proper subset. The separate config
suite checks the opt-out's boolean type and that it does not alter native allowlists or the general
insecure patch gate. The render-recipe refusal cases (ADR 0056) require activation to fall back
exactly when the opt-out leaves the reviewed recipes skipped: no `-insecure` on the command line
(case-insensitive, quoted values excluded) or in the plan's own arguments, and the general gate
closed. Other owners, changed recipes or no patch sets never refuse.

Build with `cmake --build --preset win64-release --target nl_client_catalog_tests`, then
`ctest --test-dir out/build/win64-release -R ^nl_client_catalog_tests$ --output-on-failure`.

`test_disk_space.cpp` (ADR 0260) sums a generation's packages apart (payload folder by the journal's case rules, a
sibling folder not counted, other files, a package the generation does not list left out, an id listed twice once),
saturates at the largest size, reads the free space of this folder's drive (and nothing for a volume that does not
exist), and checks in `module.cpp` that `disk_space` answers in the menu realm only, from the verified game folder, and
that the sizes are taken from the committed generation before the menu scripts run.

`test_system_facts.cpp` (ADR 0335) decodes CPUID's family and model as Intel and AMD document them (a Ryzen 5 5600X is
family 25, a Ryzen 5 3600 family 23, an i5-10600K family 6 model 0xA5; a family-5 chip takes no extension), trims the
brand string (spaces, NULs), counts physical cores in a `GetLogicalProcessorInformationEx` buffer (only processor-core
records; a record of size 0 or one that runs past the buffer ends the count), reads this computer (Windows 10 or later
with a build, a named processor with cores no more than threads, usable memory, an installed total no smaller), and
checks in `module.cpp` that `system` answers in the menu realm only, takes no argument from Lua and is offered with the
other menu helpers.

`test_prelude.cpp` (ADR 0246) checks the client prelude hook against a stand-in Lua state, an object whose vtable lies in
this test executable's data and whose 128 slots are distinct functions of its code: calls through the vendored
`ILuaInterface` header land in the slots `prelude.h` names (IsClient 76, FindAndRunScript 97 at `0x308`, RunStringEx
111); which calls start a realm and which catalog keys are prelude scripts; refusals (no state, module or runner, a
module that is not an image, a vtable on the heap, a slot that points at data) change nothing; once installed, the
runner gets the state before the engine's `includes/init.lua` and the engine's function then gets the same arguments and
gives its answer back, other files and calls that do not run reach the engine alone, a runner that ran nothing is not
counted, and a second install keeps one hook and only replaces the runner; `calls_through_slot` finds client.dll's call (`lea rdx` naming the file, then `call [reg+0x308]` within 64 bytes: rax, rcx, r9 with its REX byte) and refuses another slot, a call too far away, another string, another register and a SIB form; `confirm_engine_call` refuses a missing module and a buffer that is not an image, and, where `NL_CLIENT_DLL` names a real `client.dll`, finds the call in it (mapped as an image resource, never run). `test_module.cpp` adds that the prelude runs
only in a client realm of a verified start, only the catalog's prelude scripts, with the marker raw-set while they run,
and that the hook goes in from the engine's own menu state after verification and the pin, never from `Poll`.

`test_update_consent.cpp` checks the automatic consent's rules (ADR 0394): the player's choices file read back as written and anything else as the defaults, kept only beside a loader's own folder; only this start's active, self-updating loader of a known version takes part; without the start's offer nothing is installed but an approval can be withdrawn; only the update the RTX package delivered is installed by itself.

`test_update_request.cpp` loads a synthetic bootstrap from its expected folder. It checks the current-session capability, exact export and refusal of missing, inactive and stale reports. An unloaded bootstrap stays unloaded.

ADR 0336: `test_catalog.cpp` adds a subscribed Workshop RTX package's Lua joining (a file over the RTX package's 2 MiB, `Script::package`, `Catalog::packages`), local, development, non-RTX, misplaced and non-numeric Workshop packages kept out and reported, packages that fail a check (a changed file, the companion's add-on folder, an unsafe path, a file over 8 MiB) left out whole while the RTX payload stays, and packages without add-on Lua neither loaded nor reported; `test_module.cpp` adds that the menu scripts, the menu's `read` and the prelude take only the RTX package's files and that the client API names the packages.

Since the review of 2026-12-07 (ADR 0370) `test_owned_paths.cpp` also checks that a search path the view does not
project (a mounted game's folder, an add-on's title, `DOWNLOAD`, `WORKSHOP`, `BSP`, `THIRDPARTY`) shows its own files and
hides the package's, and that every package's `native/` folder is hidden in the game's search paths.
