# test_package_workshop.py

Unit tests for [`package_workshop.py`](../package_workshop.py.md). They build small packages under
`out\tmp` and combine them; nothing else is touched.

```powershell
cd tools; python -m unittest tests.test_package_workshop
```

| Test | Checks |
|---|---|
| the combined manifest is compact and within the loader's limit | review finding 30 (2026-11-16): `native/manifest.json` has no indentation and parses to the merged manifest; with `MANIFEST_LIMIT` lowered to 64 bytes the combine is refused ("the loader reads at most 64"); the limit is 1 MiB |
| two folders become one package and archive | the merged manifest's kinds, loader requirement, Remix entry, root files, patch sets and session variables, every file's bytes including the Enhanced sky's shader and credits, `addon.json`, and the archive's entries and SHA-256 |
| an archive part is read in place | a `.gma` part gives the same digest as its folder |
| the digest ignores version and name but not content | same digest for two versions; a changed file changes it |
| a file in two parts is refused | including two paths that differ only in case |
| two runtimes are refused | at most one part may carry `remix` |
| a file that does not match its manifest is refused | and nothing is written |
| a path outside the package is refused before anything is written | R3-008: absolute paths (either slash), `..`, an empty segment, a backslash, a path outside `native/` and a colon are refused, and the file the absolute path names keeps its bytes |
| conflicting session values and unknown keys are refused | |
| nlctl validates a real combination | runs only when `nlctl.exe` is built: a mod package plus a binary-module package passes `nlctl manifest` |
| layout vanilla keeps the package where vanilla gmod mounts it | ADR 0391: the folder and archive in layout 2, the manifest byte for byte layout 1's, every file under its `.dat` name with its bytes, every archive name on Garry's Mod's whitelist, no `native/`; layout 1's archive and digest as before (the digest recomputed the old way), layout 2's digest another; an unknown layout refused |
| layout vanilla refuses a file vanilla gmod refuses and warns past 4 GiB | with the limits lowered: a file over the limit refused, nothing written, layout 1 unaffected; data past the limit a warning in the summary, the archive written |
| a part in layout 2 is read as in layout 1 | a layout-2 archive and folder part and a layout-1 archive and folder part give the same digest and files; a layout-2 folder not named after its id is refused |
| nlctl reads a layout 2 combination | runs only when `nlctl.exe` is built (with ADR 0391): `--layout vanilla` through `main`, then `nlctl manifest --json` reads the folder and the archive as layout `data_static` |

Exit 0 when every test passes.

`test_only_a_delivered_loader_update_is_under_payload_loader`: a part may put only the four names of a delivered loader update under `native/payload/loader/` (ADR 0323).
