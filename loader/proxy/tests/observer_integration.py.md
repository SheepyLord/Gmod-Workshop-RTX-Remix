# observer_integration.py

On both bootstrap routes a generated Windows dump contains the held fixture process's PID,
image, creation time and exception address. The observer must log its module and offset. A
second fixture supplies unreadable dump bytes and checks the fallback.

CTest integration for the real embedded observer through System32 `rundll32.exe`.
Uses synthetic game executables and the proxy for the selected layout. Scratch must
resolve below this worktree's `out/`; each generated root is checked before removal.
Failed cases remain for diagnosis. No network, downloads, install writes or consent changes.

```powershell
python loader/proxy/tests/observer_integration.py --host out/build/win64-release/loader/proxy/tests/nl_proxy_host.exe --proxy out/build/win64-release/loader/proxy/winmm.dll --scratch out/tmp/observer-manual
```

`nl_exit_observer_integration` uses the default `--layout bin_win64` with `nl_proxy_host.exe`
as `bin\win64\gmod.exe` beside `winmm.dll`. `nl_exit_observer_integration_main` uses
`--layout game_root --host <nl_main_host.exe> --proxy <wsock32.dll> --launcher <launcher.dll> --check-image-folders`.
It copies the host to `gmod_win64.exe` in the root and both DLLs to `bin\win64`. The observer
runs from the selected proxy in both layouts.

Prints a PASS line for each completed case. Checks waiting before exit, exact NTSTATUS/Win32 values,
all log/dump/commit sources, zero-exit fatal Remix paths, clean silence, quiet JSON persistence,
observer exit, manual-invocation refusal, all loader off switches and Chromium helpers.
The entry layout tests an unrelated executable name. With `--check-image-folders`, the main layout
also runs `garrysmod64.exe` in the game root and requires the observer's ready note and clean exit
record. The negative case passes rundll32 the inherited query handle for its actual parent, the Python
interpreter outside both game folders, a matching PID and creation time, and an inherited ready event.
It must return `0x4E4C0000 + 7` (image path), leave the event unsignalled and write nothing.
The entry CTest runs 24 cases and the main-layout CTest runs 25.
The chosen exit codes simulate failures; no actual memory exhaustion or driver reset occurs.
The `commit-sample` case replaces the loader's own commit sample (`garrysmod/data/native-loader/memory.json`, which
the loader's memory worker writes by replacement as it starts and then every ten seconds): it waits for the worker's
first sample with the session's token, then writes its own, retrying while a replacement holds the file. Writing at
once raced the worker; GitHub's runner met the collision as `PermissionError` (2026-12-12).
The manual export call is refused for its process id (exit code `0x4E4C0000 + 2`). A case without an
`exit observer ready` note fails, with the loader log, which names a refusal's reason.
First (R19, proxy F-06), rundll32 calls the proxy's forwarded `timeGetTime` (winmm) or
`WSAGetLastError` (wsock32). It must exit 0 with no loader files written.
Exit 0 on success; nonzero on an assertion, timeout or OS error. The time limits end a hang and measure
nothing, and everything runs at normal priority ([busy_computer.py](busy_computer.py.md)). Run via CTest normally.
The `clean` case also checks that no thread of the running game or of its observer is below normal priority: a start, the
end of a game and an update wait for them, for minutes where other programs use every processor.

The main-route synthetic executable can seed an unrelated WER flag before loading its launcher.
The parent reads the held process's flags to check an enabled start, disabled configuration
and all three off switches. The fixture-only switch is compiled with `NL_TEST_HOOKS`.
On both routes the first exit case and two of the switch cases run without the seed, as a game does: no flag
was ever set for the process, Windows answers "not found" for its flag word, and an enabled start must then
read back the crash and hang bits (384, or the crash bit alone) while a loader that is switched off leaves the
word unwritten. Until 2026-12-02 the switch took "not found" for an unreadable word and skipped every real
start; only the seeded host passed.

A held evidence mutex lets the test terminate one synthetic process and start a second in the same root before
the first observer can finish. The old stop location goes to the rotated log and the new header survives. A
separate early termination checks the durable WER result before the status report exists. Additional cases cover
live crash-folder and Sentry `.mdmp` files omitted from the archive, the existing GPU supporting-file policy and a handled exception followed by Win32 exit code 8.
