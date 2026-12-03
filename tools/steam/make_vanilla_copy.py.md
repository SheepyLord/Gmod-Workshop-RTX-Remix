# make_vanilla_copy.py

Builds a byte-exact vanilla copy of a Steam app from an existing install, with no download and no
Steam login. It copies exactly the files the cached depot manifests list, hashes each file while
copying, and keeps only files whose SHA-1 matches. Anything the user added (DXVK, MMD Hotloader,
addons, ...) is never copied, and modified depot files are rejected. This is how the PoC install
`H:\SteamLibrary\steamapps\common\GarrysMod_PoC` was made (see [docs/TESTING.md](../../docs/TESTING.md)).

## Usage

```powershell
python tools\steam\make_vanilla_copy.py `
  "H:\SteamLibrary\steamapps\common\GarrysMod" `
  "H:\SteamLibrary\steamapps\common\GarrysMod_PoC" --report out\poc_copy.json
```

| Option | Meaning |
|---|---|
| `--manifest FILE` | Use these manifests instead of the source's installed ones (repeatable) |
| `--fallback DIR` | Another folder to take files from when the source copy does not verify (repeatable) |
| `--steam-dir DIR` | Steam client folder, if the registry lookup fails |
| `--appid ID` | The Steam app id for `steam_appid.txt` (4000 for Garry's Mod). Without it: the installed app's when the manifests are the source's own; else the one in the source folder's own `steam_appid.txt`; else the `app_<id>` folder of a Steam console download (`...\steamapps\content\app_4000\depot_4001`) |
| `--no-appid-file` | Do not write `steam_appid.txt` (a copy Steam does not manage needs it to launch) |
| `--report FILE` | Write the full JSON report |

## Behaviour

- Refuses a destination that exists and is not empty, or that overlaps the source or a fallback.
  Rebuilding the PoC after a GMod update therefore means deleting it first, on purpose.
- Writes through `<file>.partial` and renames only after the hash matches; keeps source mtimes.
- Creates the empty folders the manifests list; skips depot symlinks (GMod has none).
- User-config files that differ (GMod: `garrysmod\cfg\autoexec.cfg`) are skipped, not failed;
  Steam itself only installs them when missing.
- A non-empty depot file that the manifest gives no SHA-1 (Steam writes 20 zero bytes) is not copied
  and is listed under `unverified` (exit 1): a file of the right size proves nothing about its bytes.
  [`verify_install.py`](verify_install.py.md) reports it the same way. Until review R19 (F-05) such a
  file was copied whenever its size matched, and the run could report a copy that was not vanilla.
  An empty file and a user-config file without a hash are still copied. The R19 review found a SHA-1
  for all 2,878 files of GMod's manifests, so this changes nothing for GMod today.
- Writes `steam_appid.txt` into the copy's root as the game writes it (the id, a newline and a NUL; `4000` gives 6
  bytes), also when `--manifest` names the manifests. A game started from a copy Steam does not manage finds its app
  id there; without the file it stops at an error window, "Failed to initialize Steamworks API. No appID found",
  that stays on the screen. Until 2026-12-02 a copy made with `--manifest` got no file and no warning: the
  dev-branch copy showed that window. The game writes the file itself at every start, but only once Steam is
  initialised, so a copy must be given it. When nothing says the app id, the copy gets no file, the report's `appid_file` says
  `not written: no app id known` and a warning names `--appid`.
- Exit `0` = every depot file copied; `1` = some files could not be verified (listed);
  `2` = setup error (destination not empty, manifests missing).

Never writes to the source or fallback folders. Tests: [`tests/test_install_tools.py`](tests/test_install_tools.py.md).
