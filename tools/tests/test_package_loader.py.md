# test_package_loader.py

Unit tests for [`package_loader.py`](../package_loader.py.md). They bundle a fake `winmm.dll`,
`wsock32.dll` and their PDBs under `out\tmp`. Nothing else is touched.

```powershell
cd tools; python -m unittest tests.test_package_loader
```

| Test | Checks |
|---|---|
| the bundle holds the loader, the default config and the README | the zip's four members, both DLLs' bytes under `bin/win64`, their sizes and SHA-256 in the summary, and both PDBs in the symbols zip. `config.json` equals `dist/native-loader/config.json` and allows item 3829070317 |
| two bundles of the same files are the same bytes | fixed member times |
| no loader or no image is refused | a missing `winmm.dll` or one without the `MZ` header |
| a bundle without the second file is refused | a missing `wsock32.dll` |
| symbols hold what the build wrote | with only `winmm.pdb` the symbols zip holds that file alone. With neither PDB the summary's `symbols` is `None` |
| a config the loader would refuse is refused | the wrong schema, an unknown key, invalid JSON |
| the version comes from CMake | |
| the shipped config is accepted by the loader | The test CLI plans the unmodified shipped config using a synthetic account folder with no subscriptions file. It reports a known account result and item 3829070317 as not listed. |

Exit 0 when every test passes.

Also checks the trust tier, mixed pairs and refusal of either marked proxy, including the actual synthetic targets when built.

Covers missing and unknown linked sections, inconsistent tiers, resource-only or stripped test markers, positive release identity and the tag requirement.

## Both trust tiers (the release rehearsal of 2026-12-03)

The bundle tests run twice, on development-tier fixtures (`BundleTests`) and on release-tier fixtures of the enrolled release keys with the release build's resource mark (`ReleaseTierBundleTests`). The nlctl check is a mock there, asserted to be called with the bundle's tier and table hash: before, the development fixtures were checked against this checkout's built nlctl, and a build with release trust (the tag's) failed three tests with "no matching nlctl". `NlctlValidationTests` test the real `validate_points`: a candidate of the other tier never vouches and `check-keys` is not run, one of the same tier does, a failing `check-keys` is refused, in both directions; the nlctl beside the build comes first; and, when this checkout is built, its own nlctl vouches for a bundle of its own tier, whichever tier the build was configured with. A release bundle with one unmarked file is refused, and a release-tier build marked as a `-ReleaseTrust` rehearsal is refused by the command line.
