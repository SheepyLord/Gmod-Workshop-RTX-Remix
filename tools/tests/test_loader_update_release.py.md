# test_loader_update_release.py

Runs the record tool's life cycle with the test CLI (`nlctl_test.exe`) and the fixture key: a first record, the next
release's record carrying the previous release's pair in `known` with a greater sequence even within the same
second, refusal of a release that is not newer, of a prerelease without `--allow-prerelease` and of `make` without a
previous record or `--first`; `renew`, `disable` and `revoke` signing newer records for the same release; a previous
record whose signature does not verify being refused; a missing key stopping everything. With a Release build
present, it bundles the real shipping DLLs, signs with the test CLI and checks that the shipping CLI and the other
purpose refuse the signature.

Run `python -m unittest discover -s tests -p test_loader_update_release.py` from `tools`. Tests that need the
compiled test CLI are skipped without it. Temporary inputs and outputs stay under `out/tmp`. An assertion failure
gives a nonzero exit. No network, release or game install is used.

Fix round of ADR 0321: the import needs a release-tier `nlctl` (`test_the_import_needs_a_release_build_nlctl`), refuses a record a development key signed, and `test_the_packaged_delivered_update_is_a_signed_release` is the gate's check of `packages/fixes/loader/` (nothing there: nothing checked; a bare `inputs.py import` of a development-signed release into a temporary `packages/` is refused).
