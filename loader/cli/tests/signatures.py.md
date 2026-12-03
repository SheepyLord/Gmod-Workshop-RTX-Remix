# Project signing command tests

CTest runs `nlctl_signatures` with the production CLI, fixture-key CLI, unprotected test key and build scratch directory. It creates temporary protected and unprotected P-256 keys, verifies both signatures independently through Windows .NET, and exercises co-signing, replacement, tampering, domain separation and unknown keys. It removes its scratch files. A failed assertion returns a nonzero exit status.
