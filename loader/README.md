# loader/

C++20 sources of the native loader: the two bootstrap DLLs that 64-bit Garry's Mod loads from `bin\win64`
(`winmm.dll`, the loader, and `wsock32.dll`, which hands the start to it on the default, prerelease and dev
branches), the core library they share with a command-line tool, the RTX package's client module, and their
tests. Built with [`tools/build.ps1`](../tools/build.ps1.md) through the root `CMakeLists.txt` and
`CMakePresets.json`.

| Folder | Target | Contents |
|---|---|---|
| [`core/`](core/README.md) | `nl_core` (static library) | Everything that can run outside the game: GMA and LZMA reading, JSON, path rules, manifests, packages, `config.json`, discovery, planning, deployment and its journal, activation, signed files, render recipes, the signed-in account's subscriptions |
| [`proxy/`](proxy/README.md) | `winmm.dll`, `wsock32.dll` | The bootstrap: forwarding to the system DLLs, the two start-up routes, loading the runtime, patches and module redirects, the loading, crash and update windows, the loader's own update |
| [`client/`](client/README.md) | `gmsv_nlrtxclient_win64.dll` | The RTX package's client module: the package's verified Lua on servers, the menu's API, the player's consent to loader updates, cleaning up after a removed loader. It ships in the package, not with the loader |
| [`guard/`](guard/README.md) | `nl_render_guard` (static library) | The render guard's early start, before any add-on's Lua |
| [`cli/`](cli/README.md) | `nlctl.exe` | Inspects, checks, plans, deploys, rolls back and uninstalls packages without starting the game; makes and checks the project's keys and signatures |
| [`tests/`](tests/README.md) | `nl_tests` and other CTests | Unit and fault tests for `nl_core` with a small in-repo harness; `proxy/`, `client/`, `guard/` and `cli/` have test folders of their own |

`CMakeLists.txt` here only adds the sub-folders. Every module folder keeps a `README.md` that names each
of its source files; [`tools/check_repo.py`](../tools/check_repo.py.md) enforces this.

Design: [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md). Component map: [docs/COMPONENTS.md](../docs/COMPONENTS.md).
