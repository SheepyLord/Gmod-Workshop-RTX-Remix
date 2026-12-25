# loader/cli/ (`nlctl.exe`)

The loader core on the command line, so packages and installs can be examined and deployed without
starting Garry's Mod. It links `nl_core`, the same library the bootstrap uses.

R6: `status` also prints the bootstrap report's `previous_session` (reason, UTC time and relative
evidence folder), including when there is no deployment journal. `--json` adds that object or `null`
when the report is missing/invalid. This is a read-only view; it never collects or uploads evidence.

| File | Purpose |
|---|---|
| `CMakeLists.txt` | Builds `nlctl`; registers the `nlctl_crosscheck_gmapack`, `nlctl_e2e_plan`, `nlctl_e2e_deploy` and `nlctl_uninstall_loader` CTests |
| `nlctl.cpp` | Command parsing (`wmain`, Unicode paths) and the commands below |
| `journal_scope.cpp` | Keeps an identical journal parse available to discovery and deployment for the lifetime of the CLI command. |
| `tests/crosscheck_gmapack.py` | CTest: `nlctl` must agree with the Python reference reader ([doc](tests/crosscheck_gmapack.py.md)) |
| `tests/e2e_plan.py` | CTest: the whole M2 chain on gmapack-built packages in a fake Steam library ([doc](tests/e2e_plan.py.md)) |
| `tests/e2e_deploy.py` | CTest: `apply`, `status`, `rollback` and `uninstall` end to end, refusals included ([doc](tests/e2e_deploy.py.md)) |
| `tests/shared_payload.py` | Exercises payload sharing, damaged files and `status --verify`. Accepts a v0.16.0 CLI for journal checks in both directions. [Test instructions](tests/shared_payload.py.md) |
| `tests/fixtures/v0.16.0/state.json`, `private-files.json` | The released writer's frozen two-generation journal, hold and private files restored by the standard CLI gate. [Fixture provenance](tests/fixtures/v0.16.0/README.md) |
| `tests/uninstall_tests.ps1` | CTest: `tools\uninstall-loader.ps1` end to end in synthetic game folders ([doc](tests/uninstall_tests.ps1.md)) |

## Commands

```powershell
nlctl inspect <file.gma> [--json]   # header and file index (LZMA-wrapped: decoded only that far)
nlctl verify  <file.gma> [--json]   # one pass: every nonzero file CRC, the archive CRC, trailing data
nlctl scan    <folder>   [--json]   # read-only parse of every .gma / .bin archive below the folder
nlctl manifest <file.gma|folder> [--json]  # validate a native package; summarise its manifest
nlctl plan <game root> [--steam-dir <dir>] [--json]  # what the loader would deploy, read-only
nlctl apply <game root> [--steam-dir <dir>] [--legacy-source <vanilla root>] [--dry-run] [--json]
nlctl activation <game root> [--json]  # what start-up would load, set and add from the runtime (read-only)
nlctl status <game root> [--verify] [--json]   # the journal; are the deployed files as placed (read-only)
nlctl rollback <game root> [--dry-run] [--json]   # return to the previous generation, and hold it
nlctl uninstall <game root> [--dry-run] [--json]  # remove everything the loader placed, and its journal
nlctl version
```

`apply` deploys what `plan` shows, as one transaction
([ADR 0007](../../docs/decisions/0007-transactional-deployment.md)). It reports its `outcome`:

- `deployed`, with the new generation number;
- `unchanged`: nothing to do, and nothing was written;
- `held`: a rollback is being kept;
- `planned`: a `--dry-run`;
- `refused` or `failed`.

It also reports each change (`add`, `replace`, `remove`, `adopt`, `payload`, `delete`, and from loader
0.6.0 `put-back`, `take-over`, `restore-original`:
[ADR 0035](../../docs/decisions/0035-restore-automatically.md)), the packages it did not deploy and
why, notes about files it left alone or kept aside (and where), and `operations`, the number of
file-system changes it made. Loader 0.8.0 adds `archive-legacy` and `restore-stock` for a recognized
earlier Remix installation ([ADR 0042](../../docs/decisions/0042-legacy-remix-migration.md)). The
complete package and stock recovery bytes are staged and checked before any migration move.
`--legacy-source` supplies an optional offline vanilla root; every accepted file still needs the
known stock SHA-256. Without it, recovery checks Steam's registered game and launcher backups.
The archive stays under native-loader/backup/legacy after uninstall. `rollback`
returns to the previous generation (the generation before that is not kept); the next `apply`
leaves it in place until the planned packages differ from the ones it rolled back from. `uninstall`
removes what the journal lists, puts back the originals it kept, then removes the journal and
`native-loader\lock`. M4 also removes generated
status files and the empty `garrysmod/data/native-loader` folder, preserving unrelated files there.
It leaves `config.json`
and the bootstrap; [`uninstall-loader.ps1`](../../tools/uninstall-loader.ps1.md) does both steps.

These four commands, and `status`, exit with:

- `0`: done, or nothing to do;
- `1`: refused or failed, with the install as it was. That covers: this folder's `gmod.exe` is
  running, another deployment holds the lock, a failure was undone, there is nothing to roll back
  to, or (`status`) a file is not as placed or a transaction is pending;
- `2`: an invalid `config.json` or `state.json`.

`plan` runs the deployment half of what the bootstrap runs at start-up, without changing anything:
it reads `native-loader\config.json`, finds every allowlisted source and every subscribed Workshop
item that holds a package (marked "subscribed, content only",
[ADR 0027](../../docs/decisions/0027-content-packages-from-any-subscription.md); subscribed by an account
of this computer according to Steam's record, not merely installed,
[ADR 0111](../../docs/decisions/0111-content-packages-only-from-subscribed-items.md)), loads each package
and prints one decision per source (active, or why not;
[ADR 0006](../../docs/decisions/0006-package-precedence-and-planning.md)). `--steam-dir` replaces the
registry lookup of Steam's folder when the game root is outside a Steam library. Exit `0` when a plan was made (even if everything was skipped), `2` for an invalid config.

`activation` shows the other half: from the deployed current generation it prints what start-up
would do with the runtime ([ADR 0008](../../docs/decisions/0008-activation-at-startup.md)) — the
`d3d9.dll` it would preload, the folder added to the DLL search, whether System32's `vulkan-1.dll`
is preloaded first, the environment variables it would set (config-file layer lists and the
package's own, skipping any this shell already has set) and the launch arguments it would add.
Package config layers precede the existing user list; absent/empty config lists use the default
root conf last. From loader 0.6.0 the lists name the short copies the bootstrap writes in
`native-loader/remix`, and `layer_copies` (a `layer copy` line in text) gives each copy's source in the
payload ([ADR 0036](../../docs/decisions/0036-remix-layers-as-short-copies.md)). Missing/disabled config
and pending journal transactions are inactive. It
reads the journal and config only. Launch arguments are shown as the package's whole set, since
nlctl does not have the game's command line. Like start-up, it reports "would not load" when
`patch_sets.allow_rtx_render_patches` is false and the reviewed rendering recipes would be skipped
for want of `-insecure`, the configuration that crashed
([ADR 0056](../../docs/decisions/0056-guard-and-startup-fallbacks.md)); it links the client catalog
library for that recipe check. Exit `0` always (or `2` for an invalid journal/config).

`manifest` exits `0` for a valid package, `1` when the input has no `native/manifest.json` or the
manifest breaks a schema-1 rule (the message names the field), `2` for a damaged archive. It reads
either package layout ([ADR 0391](../../docs/decisions/0391-two-package-layouts.md)): a package kept
under `data_static/native-loader-package/<id>/` (layout 2) prints a `layout` line, and `--json` has
`"layout"` (`native` or `data_static`); an input the reader refuses for its layout (both layouts, two
manifests, a file outside layout 2's rules, a folder that is not the manifest's id) exits `1` with
the reason.

Plain (`.gma`) and LZMA-wrapped (Workshop `*_legacy.bin`) archives are both read.

- `inspect` reports `container` (`gmad` / `lzma`), `stream_size` (file size, or the declared
  decompressed size; `null` if undeclared), `complete` (all contents present) and `crc_trailer`
  (the optional 4-byte archive CRC is there).
- `verify` decodes everything and also reports `crc_trailer` and, for LZMA, `lzma_gmod_footer`.
  A damaged LZMA container (cut stream, wrong footer, bytes after it) is a format error: exit 2.
- `scan` reads headers and indexes only. It counts `parsed`, `lzma`, `without_crc_trailer` and
  `with_trailing_data`, and fails only archives whose contents or trailer are cut short. A folder it
  cannot list ("folder not scanned", walk continues past it) and an entry whose attributes cannot be
  read are failures too (R19, proxy F-07): before, a folder denied by its permissions was skipped
  without a word, so an inventory could pass while missing archives. Links and junctions are not
  followed.

Exit codes: `0` ok, `1` a check found problems (bad CRC, trailing data, failed archives in a scan),
`2` bad usage or unreadable / malformed input, `3` internal error.

Output is UTF-8. JSON strings come from `nl::json::quote`: invalid UTF-8 bytes in archive paths are
shown as U+FFFD, never passed through raw.

## R6 performance and GPU diagnostics preview

`activation` reports interface I2 (`performance_tier`) and recoverable config/activation `notes`,
in text and JSON. It reads the same DXGI adapter details and one-start marker as the bootstrap,
including the absolute dump destination, but never writes a layer/folder or consumes next_start.
The new optional config keys are validated by the shared schema-1 parser; an invalid performance
value uses auto with a note, while an invalid diagnostics mode remains a config error.

## Project files

```text
nlctl keygen --id <id> --out <private key file> [--unprotected]
nlctl sign --purpose <purpose> (--key <private key file> | --key-env <NAME>) <file>
nlctl verify --purpose <purpose> <file>
```

Purposes are `render-recipes` and `loader-update`. Key generation requires a new file and prints the public point and a table row. The default protects the secret for the current Windows user with DPAPI. For a CI secret, base64-encode the entire unprotected JSON key file into the named variable. Signing preserves other IDs in the adjacent `.sig` file. Verification prints the trusted signer and exits 0, or exits 1 with the failure reason. The separate `nlctl_test` executable accepts a test-only key for synthetic runs. [ADR 0320](../../docs/decisions/0320-signed-project-files.md)

The project signing integration checks the production and test CLIs and verifies their signatures independently through Windows .NET. [Signing command tests](tests/signatures.py.md)

`key_io.h` and `key_io.cpp` own private-file ACLs, held input handles and the signing lock. New private files and their temporaries have a protected DACL granting only the current user access, including in unprotected mode. Signing first acquires the exclusive OS handle for the adjacent `.sig.lock`, then opens the input with read sharing only and holds it until publication. `check-recipes` validates the exact public byte pair a package tool supplies on stdin. `check-keys` imports the build's enrolled points with CNG. [Key lifecycle tests](tests/key_lifecycle.py.md)

The package builders can pass ordinary paths longer than 260 characters to `manifest`,
`inspect`, `verify` and `scan`. Folder packages refuse nested file links and junctions.
The separate runtime activation limit still applies in a game.

`tests/relocated_packages.py` compares the allowlisted Workshop item, Workshop content folder and local archive
parent using ordinary directories and NTFS junctions, and directory symlinks when available.

`nlctl plan` reports the current Workshop account check and individual item states. `nlctl status` displays the last start's account decisions. `nlctl rollback` checks the previous Workshop generation before a dry run or a restore, and checks again under the deployment lock before the first write; with `workshop.account` "off", an unreadable config or an invalid journal it is 0.16.0's rollback unchanged. The optional `--steam-dir` argument to plan and apply selects the shared archive library only. [ADR 0313](../../docs/decisions/0313-workshop-packages-follow-the-signed-in-account.md)

## Enhancement storage

In a deployment report, `enhancements` describes what the selected combined package can read in
place. `files` and `bytes` count the selected GMAD members, `archives` counts the participating
subscriptions and `cache_hits` counts archives whose identity and checked ranges matched a prior
receipt. A dry run is an estimate. It never writes receipts or serves files to the game.
The running game's `activation.enhancements_active` confirms whether it enabled the readers.
