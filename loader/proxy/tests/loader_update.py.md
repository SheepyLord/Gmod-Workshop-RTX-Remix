# loader_update.py

CTest supplies a route's synthetic host, optional fixture launcher, two versions of test proxy pairs, fixture signing CLI, repository root and scratch folder. Run `ctest --preset win64-release -R nl_loader_update_` after building, or the script directly with `--cases a,b` for a subset. Each scenario builds a synthetic game and a signed release source under `out/tmp`, opens the native review window and drives its buttons. Every wait for the exit helper is a wait for its last log line (`The update helper has finished.`), never for a journal phase it may still be writing. Failed assertions return a nonzero status. The source is local and the scratch path must be inside `out`.

| Case | What it shows |
|---|---|
| `missing`, `decline`, `truncated`, `wrong-name`, `wrong-version`, `wrong-pe` | No record, the player's Not now, and staged files refused by length, identity, version or PE header: nothing is approved or replaced. `missing` also checks that the report names `self-update` (the test proxies' fixture key is trusted for loader updates and System32 holds `winhttp.dll`) |
| `race` | A start while the approval waits, the deployment lock held, a second helper started by hand, the installed DLLs renamed while the helper runs from its copy |
| `retry`, `rollback` | Off-switch starts spend no attempt; one failed start then success; two failed starts roll back through the saved helper of the old loader (every helper that ran names the old loader's digest), the version is then not offered by itself, and the review's Try this version again installs it deliberately |
| `offline`, `kill`, `renew`, `revoked` | Deferral with one try counted and a later install; a withdrawal and a revocation cancelling the approval; a renewed record proceeding |
| `edited` | A DLL replaced by someone else while the approval waits: the journal is set aside (or, if the helper was already verifying the approval, cancelled with the reason) and their file kept |
| `withdraw` | A second game's review withdraws the waiting approval; nothing is replaced and the staging is removed |
| `mid-swap` | The mixed pair keeps a start from loader work; then, with the helper holding the game lock just after it wrote `trial` (`hold-trial`), a start waits for it and counts and acknowledges the trial instead of starting without the loader |
| `interrupted` | A helper killed after the first rename: the next start (mixed pair) does no loader work, the saved helper undoes the swap back to `pending` and installs again under the same approval |
| `busy` | A DLL mapped after the helper's last check (`busy-swap`): the first rename fails with nothing replaced, the approval waits and is installed after |
| `image` | Two starts whose trial image check fails (`fail-image`) count as two failed attempts and lead to the rollback |
| `repair` | Receipt with originals and symbols: the symbols retire with the update and come back; the repair command works with the `native-loader\disable` switch set and restores the receipt byte for byte |
| `manual` | A finished update's journal left in place under a pair installed by hand: the start runs the loader normally and sets the journal aside; the repair command then says there is nothing to undo |
| `junction` | The Steam library reached through a junction: the whole update works |
| `pkg`, `pkg-both` | ADR 0321: an RTX package (built with `tools/package_runtime.py` from `--runtime`, deployed from an allowlisted development folder) carries the release under `native/payload/loader/`; the package passes `nlctl manifest` and `nlctl plan`; the start reports the offer in `status.json`; Review update (or, in `pkg-both`, the explicit check with the same record on "GitHub": a tie the package wins) installs it through the whole flow, the journal saying `package` |
| `review-only` | Review update with a record only on "GitHub": no update information, GitHub not asked (the GitHub cases use the explicit check, `--check-update`) |
| `pkg-tampered-record`, `pkg-untrusted`, `pkg-older`, `pkg-current` | A record changed after signing, signed by a key no build enrolls, older than one accepted, or for the installed release: no offer, one line in the log |
| `pkg-tampered-file` | A delivered DLL that is not the record's: offered, then refused by its SHA-256 before anything is staged |
