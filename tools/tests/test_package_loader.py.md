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
