# Test-only signing keys

`test-only.json` is a public, **unprotected test-only private key**. Anyone can sign fixtures with it.
`test_keys.inc` is an alternate public key table for targets compiled with `NL_TEST_HOOKS`. Its
second entry is an independent update-only public point for the release-policy test. Production
targets use `loader/core/src/project_keys.inc`.

`test_keys.inc` includes the reserved public points from the core. The release-policy fixture has a captured signature of the exact bytes `release policy fixture` for `loader-update`. Its temporary private half was discarded. The production exclusion check also covers the retired update fixture point.
