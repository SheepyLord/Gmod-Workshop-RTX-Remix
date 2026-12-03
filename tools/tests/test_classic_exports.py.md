# test_classic_exports.py

From `tools`, run `python -m unittest discover -s tests -p test_classic_exports.py -v`. The offline test checks the exact definition hashes, headers, name order, uniqueness, LF endings and DATA records. Set `NL_GMOD_PUBLIC` or `NL_GMOD_DEV` to a corresponding local game root to exercise that provider check. An unset variable skips its check. A configured copy with missing DLLs or incompatible exports fails. The tests read the DLLs and write no game files. Unittest returns zero on success. [Definitions](../ci/classic-exports/README.md)
