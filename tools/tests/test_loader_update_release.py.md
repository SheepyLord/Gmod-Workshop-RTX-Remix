# test_loader_update_release.py

Runs the record tool's life cycle with the test CLI (`nlctl_test.exe`) and the fixture key: a first record, the next
release's record carrying the previous release's pair in `known` with a greater sequence even within the same
second, refusal of a release that is not newer, of a prerelease without `--allow-prerelease` and of `make` without a
previous record or `--first`; `renew`, `disable` and `revoke` signing newer records for the same release; a previous
record whose signature does not verify being refused; a missing key stopping everything; a history broken by a
record made as the first one, repaired with `--known` (the older release's pair kept, oldest first, never twice),
and `--known` refused for a release that is not older, for a record that does not verify and outside `make`
(ADR 0398). With a Release build
present, it bundles the real shipping DLLs, signs with the test CLI and checks that the shipping CLI and the other
purpose refuse the signature.

Run `python -m unittest discover -s tests -p test_loader_update_release.py` from `tools`. Tests that need the
compiled test CLI are skipped without it. Temporary inputs and outputs stay under `out/tmp`. An assertion failure
gives a nonzero exit. No network, release or game install is used.

Fix round of ADR 0323: the import needs a release-tier `nlctl` (`test_the_import_needs_a_release_build_nlctl`: the test CLI is refused, and this checkout's own `nlctl` is refused when it is a development build; in a tag's build and under `tools\build.ps1 -ReleaseTrust` it is a release build, and there the import accepts its tier and stops at the folder that holds no release. `test_the_tier_check_goes_by_the_nlctls_own_key_table` checks both answers on fixture images of both tiers, whichever tier the checkout was built with; the last rehearsal before the v1.0.4 tag found the first test asserting that the checkout's `nlctl` is never a release build), refuses a record a development key signed, and `test_the_packaged_delivered_update_is_a_signed_release` is the gate's check of `packages/fixes/loader/` (nothing there: nothing checked; skipped where those DLLs are Git LFS pointers, as in GitHub's `build.yml`, which checks out no LFS content: its first run after loader 1.0.5's files went into the package failed there, 2026-12-12), while `test_a_delivered_update_a_development_key_signed_is_refused` imports a development-signed release into a temporary `packages/` with a bare `inputs.py import` and has it refused, everywhere.
