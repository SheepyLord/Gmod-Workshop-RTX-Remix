# 0354: The same-state server view breaks DLib and ULib callbacks

- **Status:** Rejected after the 2026-12-05 PoC compatibility gate.
- **Scope:** A test-only package client module and embedded Lua view in the existing CLIENT interface. No filter, carrier or disconnect behavior shipped.
- **Updates ADR 0353:** The next PoC removed the selected guard-source traces and made the engine call private RTX hooks, but it did not preserve server-delivered hook libraries. Accepted ADRs 0052, 0246 and 0336 remain unchanged.
- **Decision:** Do not ship this same-state view. A zero-hit bounded probe and zero reported Lua errors did not mean server Lua ran normally.

## Controlled evidence

The disposable LAN-bound server used stock Nova Defender 1.12.0 and a deliberate client probe. Separate runs added unchanged GitHub source copies of DLib (`4e3d9871`, MIT) and ULib (`147657e3`, CC BY-NC-SA 3.0) under `out/server-invisible/fixtures/`; neither was subscribed through Workshop or downloaded with steamcmd. Client game windows ran through `tools/lib/hidden_desktop.py`. The dedicated server ran outside that desktop because `srcds` fails inside it.

The PoC package copied early stock API functions into the proven-server-Lua view, kept a live server-facing hook table, tracked exact package-created Lua convars, blocked journal-owned binary module names, and registered one real engine carrier per private RTX hook event. The 100 carriers made the verified package's private `Think` counter advance. The selected after-map walk found no RTX-related name among at most 2,000 values, and direct file, convar, module, command, registry and renderer probes hid their tested package names. Single-player and a listen host retained the tested RTX start, sky, Remix configuration and debug tables with zero Lua errors. These checks are narrower than the requested invisibility guarantee.

The native `RunStringEx` observer was extended to carry return values from server-delivered includes. A controlled include returned four positions, including a nil second value and the `server_file` marker. DLib and ULib included files then ran in the filtered environment. The decisive matched comparison was the same server, add-on source, probe, PoC game and loader, with Remix disabled for the control. The loader-off control still had deployed package files, so it is a renderer and Lua-behavior control, not a true vanilla file-system baseline.

| Hook library | Loader-off public `Think` calls | Filtered RTX public `Think` calls | Trapped included-file errors | Game-reported Lua errors, both |
| --- | ---: | ---: | ---: | ---: |
| DLib | 3,728 | **0** | 7 | 0 |
| ULib | 3,828 | **0** | 1 | 0 |

In both filtered runs the server probe still found its `InitPostEntity` registration in the view, but that callback did not run after the map. The engine's real hook carrier and the server-facing DLib/ULib hook lists had diverged. DLib's trapped includes lacked string/table extensions such as `split`, `trim` and `formatname`; ULib tried to change a protected metatable. The view's protected call consumed those errors, explaining the misleading zero game Lua-error count. The matched loader-off runs executed `InitPostEntity`, advanced public `Think`, and reported zero Lua errors. Nova authenticated in the tested runs and logged no player warning, which did not reveal this feature loss.

The no-loader PoC reference exited `0x00000000` before opening a console or loading a map. The user chose to keep the field game windows open and use the labeled loader-off control; no true vanilla comparison is claimed. The view still had a diagnostic origin marker, heuristic name filtering, unproved paths and no unsupported-path disconnect. The full Release gate, broad protocol comparison and completion audit were not run on a candidate that failed DLib and ULib. Evidence, candidate GMAs and archived source are under `out/server-invisible/{provenance,releases}/`; the latest patch is `out/server-invisible/provenance/hook-libs-source/tracked.patch`.

Tracked experimental code was restored. Automatic approval review had rejected removal of eight untracked experimental source files as “blocked by policy”; the restored CMake list does not build them, but `tools/check_repo.py` cannot pass while they remain. The shared PoC was restored to `0.0.0-dev.20261205230332+nodebug`; `gm_construct` loaded, exited `0x00000000` and reported zero Lua errors. The field install, DeepSeek's worktree, `main` and Workshop were untouched.

## Next gate

A replacement must allow server-delivered libraries to extend Lua metatables and install their own hook dispatchers while preventing their reads from reaching RTX state. It must prove that their engine callbacks run, not merely that their entries appear in a filtered table. Any native or loader proposal needs that concrete bridge and matched DLib/ULib, Nova, host, protocol and fail-closed evidence before a filter can ship. A loader change requires separate user approval.
