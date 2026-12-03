# test_loader_update_release.py

Runs the record generator against a local bundle and policy fixtures. Checks exact member and zip digests, release-tier enforcement, missing secrets and malformed history. With a Release build present, it bundles the real shipping DLLs, signs using the test CLI and fixture key and checks that the shipping CLI and the other purpose refuse the signature.

Run `python -m unittest discover -s tests -p test_loader_update_release.py` from `tools`. Temporary inputs and outputs stay under `out/tmp`. An assertion failure gives a nonzero exit. No network, release or game install is used.
