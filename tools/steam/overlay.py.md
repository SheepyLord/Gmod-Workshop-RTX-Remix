# overlay.py

Tries changed files in a test copy without building the 3.8 GB package
([ADR 0722](../../docs/decisions/0722-changed-files-are-tried-over-the-deployed-package.md)): it puts them over what the loader deployed
there, so that the next start keeps and loads them. For test copies only.

```powershell
python tools\steam\overlay.py <copy> --branch                              # every shipped file this branch changed, translations included
python tools\steam\overlay.py <copy> --branch --root <checkout>            # the same for another worktree
python tools\steam\overlay.py <copy> <build>\d3d9.dll <x>\gmcl_rtx_win64.dll   # built files: their names find their places
python tools\steam\overlay.py <copy> <file>=garrysmod\addons\nlglass\lua\x.lua
python tools\steam\overlay.py <copy> packages\audio\nlaudio=garrysmod\addons\nlaudio   # an add-on the package does not have yet
python tools\steam\overlay.py <copy> --status
python tools\steam\overlay.py <copy> --undo
```

The copy needs a package deployed once: `poc_session.py --root <copy> install --allow-local <package.gma>`, then `nlctl.exe apply <copy>` (or a
start of the game). Close the copy's game before each call.

**How the files stay.** At a start the loader compares each deployed file with its journal, `native-loader\state.json`, and with the package,
and puts back what differs. The tool writes the new file's SHA-256, size and time into the journal and sets the journal's `hold` to the
packages that are deployed, as a rollback does ([layout](../../docs/ON_DISK_LAYOUT.md)): while the plan names exactly these, the loader deploys
nothing and starts what the journal has. Nothing in the loader changes. A new package, another allowed item or a changed set ends the hold: then
every packaged file comes back by itself, and nothing is saved as somebody's edit.

**`--branch`** compares the checkout with `origin/main` (`--base`), uncommitted and new files included. A file goes where the bytes it had before
the branch are deployed; a new one beside the deployed files of its folder. Files that `packages\` stores compressed are unpacked, and the
interface's translations are built with `companion_i18n.py`. What has no place is named: give it as `<file or folder>=<deployed path>`.

Branch discovery includes the fluid add-on. The native source and patch history in a part's
`packages\<part>\source\` are build inputs only. The fixes' debug add-on
(`packages\fixes\source\debug\addon`) is the exception: the package ships it as it is.
For a native change build and import the binaries and policy first,
or give the tool explicit tested payloads. Source files are never inferred from a DLL's folder.

**`--undo`** moves the originals back and restores their journal entries and the former hold. They wait in `native-loader\overlay`. A placed file that somebody has
changed since is not lost: `--undo`, or placing it anew, first moves it to `native-loader\backup\edits\overlay-<time>` and says so.

**Refuses** the install Steam manages, the field install, `GarrysMod_RTX_c` and its backups (the check of the
[game tools](../gmod_mcp/mcp_copies.py.md)), a copy whose game runs, a copy where the loader is at work (it holds the loader's own lock), and a
path where a file lies that the loader did not place. After placing it asks the loader what the next start would do (`nlctl apply --dry-run`);
if that would deploy again, everything is put back.

| Option | Meaning |
|---|---|
| `--root`, `--base` | With `--branch`: the checkout (default: this one) and what it is compared with |
| `--nlctl` | The `nlctl.exe` to ask (default: a built one of this checkout or the main one) |

**Exit:** 0 done, 1 refused or failed (nothing changed, or put back), 2 wrong call. **Writes** only in the copy, and scratch in `out\tmp`.
Tests: [`tests/test_overlay.py`](tests/test_overlay.py.md).
