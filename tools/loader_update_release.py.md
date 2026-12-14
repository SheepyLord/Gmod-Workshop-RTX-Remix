# loader_update_release.py

Makes and signs `loader-update.json` (the record the loader's review reads at the project's latest GitHub
release) through its whole life cycle, and for a release also the two DLL assets beside it. The record's format,
and why each field exists, are in [ADR 0317](../docs/decisions/0317-the-loader-updates-itself.md); the signing
format is [ADR 0320](../docs/decisions/0320-signed-project-files.md).

```powershell
python tools/loader_update_release.py make --previous <folder> --bundle <bundle.zip> --tag v<version> --out <out> --nlctl <nlctl.exe> --require-release
python tools/loader_update_release.py make --first ...      # the first release that can update itself
python tools/loader_update_release.py make --previous <folder> --known <older release's folder> ...   # repeatable --known (ADR 0398)
python tools/loader_update_release.py renew   --previous <folder> --out <out> --nlctl <nlctl.exe>
python tools/loader_update_release.py disable --previous <folder> --out <out> --nlctl <nlctl.exe>
python tools/loader_update_release.py revoke  --previous <folder> --digest <sha256> [--digest ...] --out <out> --nlctl <nlctl.exe>
python tools/loader_update_release.py import  --release <folder> --nlctl <release build's nlctl.exe>
```

## What each mode makes

| Mode | Record |
|---|---|
| `make` | A new release: its two DLLs (read from the manual bundle by their exact member names, checked for size, test markers and, with `--require-release`, the release-trust marker), the bundle's own size and SHA-256, `disabled` false. `known` is the previous record's `known` plus the previous record's own release pair; `revoked` carries over. `--first` (no previous record) starts with both empty. The version must be newer than the previous record's. A prerelease version is refused unless `--allow-prerelease` says that offering it to every player is meant |
| `renew` | The previous record with new `issued` and `expires`: same release, history and switches |
| `disable` | The previous record with the kill switch set: no player is offered it, and a waiting approval is cancelled at its final check |
| `revoke` | The previous record with the given DLL digests added to `revoked`: a client never installs or keeps them as an update target |
| `import` | Signs nothing: takes a folder holding a published release's record, signature and two DLLs. It refuses an `nlctl` whose linked key table (`.nltrust`, read as `package_loader.py` reads it) is not the release tier, before anything is written; copies the folder once and checks that copy: exactly those four files, the signature verifies for `loader-update` and the signer is a release key `loader/core/src/project_keys.inc` enrolls for `loader-update`, each DLL is the record's (size and SHA-256), a release build and no test build, the version has no prerelease part, and at least 30 days of validity remain. Then it imports exactly those bytes into the fixes part's `loader/` folder with `tools/inputs.py`, replacing the previous release's files. The RTX package carries them as its delivered update ([ADR 0323](../docs/decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)); prints the import's JSON summary |

Every mode signs a record with a newer `sequence`: the signing time in whole seconds (UTC), or one more than the
previous record's when the clock is behind it, so nobody keeps a counter. Clients refuse a record older than one
they accepted and treat two different records with one sequence as a signing problem (an approval waiting on such
a record is cancelled). `--previous` names a folder holding the published `loader-update.json` and its `.sig`; the
tool believes it only after `nlctl verify --purpose loader-update` accepts it, so the `--nlctl` given must trust
the release key (the shipping `nlctl.exe` of a release build).

Validity: `expires` is `issued` plus 180 days. Renewal is a manual step, so the period is long enough that a missed
reminder does not stop updates for months, and short enough that a record signed by a key that was lost or retired
stops being accepted within half a year. A client reads an expired record as "no update information", never as an
error; an approval whose record expires before the game exits is cancelled with that reason.

The private key (base64 of the whole key JSON from `nlctl keygen`) comes from the environment variable named by
`--key-env` (default `NL_LOADER_UPDATE_KEY`); it is never a command-line value. Without it nothing is signed. Only
after the signature verifies are the record, its `.sig` and (for `make`) the two `gmod-native-loader-<version>-*.dll`
assets moved into `--out`. Exit status 0 on success, 1 for rejected input, a failed verification, signing or file
errors. The tool performs no network requests and publishes nothing.

## Procedure

Who: the project owner, the only holder of the loader-update release key. Where the key lives: the GitHub
environment `loader-release` (secret `NL_LOADER_UPDATE_KEY`) for releases, and the owner's own machine for the other
modes; never in this repository.

1. **A release.** Pushing a `v<version>` tag runs `.github/workflows/build.yml`. Its release job (environment
   `loader-release`) reads the latest release's list of files; when it holds a record the job downloads it and runs
   `make --previous`; when it holds none, the job continues the record the RTX package delivers
   (`packages/fixes/loader/loader-update.json` and its `.sig`, the latest release's record as `import` took it), and
   only without that one either does it run `make --first` (ADR 0398: the releases v1.0.4 and v1.0.5 list their zip
   alone). Every folder under `tools/ci/loader-releases/` is passed as `--known`: an older release's own record and
   signature, verified like `--previous`, whose DLL pair joins `known` when the history lacks it (1.0.5's record was
   made as the first one and dropped 1.0.4). A hand-installed loader has no install receipt and recognises its own
   release only among `known`; a release not older than the new one, or a record that does not verify, stops the
   signing. Then it
   creates the release with the zip, the two DLL assets, the record and its signature. A latest release that cannot
   be read, or a record that cannot be downloaded, stops the job with nothing released: a failed download must not
   look like "no record yet", since a record made as the first one drops the published history (`known`,
   `revoked`). A tag with a prerelease part (`v1.2.3-rc.1`) becomes a GitHub prerelease, never "latest", and gets
   no record, so players are offered full releases only.
2. **Renew.** With every release (automatic) and whenever the latest record has fewer than 30 days left: download
   the two record files from the latest release (`gh release download <tag> --pattern "loader-update.json*"`), run
   `renew --previous`, then upload the new pair over the old one on the same release:
   `gh release upload <tag> <out>/loader-update.json <out>/loader-update.json.sig --clobber`.
3. **Kill switch.** The same with `disable`. Players are offered nothing, and every waiting approval is cancelled at
   its final check before the swap. A later `make` (the next release) clears it.
4. **Revoke.** The same with `revoke --digest <sha256>` for each DLL that must never be installed again.

Upload the record and its `.sig` together, always onto the release GitHub calls latest; a record whose signature
does not match is refused by every client.

5. **Into the RTX package** (ADR 0323), after the release is published: download its four files and import them,
   then publish the package as usual (Git LFS stores the two DLLs, xz-compressed):

   ```powershell
   gh release download v<version> --pattern "loader-update.json*" --pattern "gmod-native-loader-<version>-*.dll" --dir out\release-import
   python tools\loader_update_release.py import --release out\release-import --nlctl out\build\win64-release\loader\cli\nlctl.exe
   ```

   The `nlctl` must be a release build's (a tagged CI build trusts only release keys); a development build's refuses
   the release key's signature. Renewals, withdrawals and revocations published to GitHub reach the package the same
   way: import the release folder again with the new record. The package workflow keeps `fixes/loader/` as released
   (`--keep-packaged fixes/loader/`).

## Checks the package build and the gate use

`check_published(folder, nlctl)` is what a carried release must pass (the import's checks above, without the
`nlctl` tier, which matters only for the import). `tools/package_fixes.py --loader-update` calls it with the `nlctl`
it reads the recipes with. `check_packaged()` runs it on whatever `packages/fixes/loader/` holds, whichever route put
it there (a bare `tools\inputs.py import` included); `tools/tests/test_loader_update_release.py` runs that in the gate,
and with the folder absent it checks nothing. ([ADR 0323](../docs/decisions/0323-the-loader-update-delivered-with-the-rtx-package.md))
