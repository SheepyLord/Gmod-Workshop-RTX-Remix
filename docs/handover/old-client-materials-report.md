# Old API clients' material extensions read at their own size

2026-12-21 · Claude · branch `old-client-materials`; the runtime fork's local branch `claude/old-client-materials`
(`ff35942b2`, after 0145's `88998c236`, not pushed) · runtime patch 0147 ·
[ADR 0445](../decisions/0445-old-api-clients-material-extensions-read-at-their-own-size.md)

## The request

The user's request of 2026-12-21: "Please continue to implement these: ... 2. Runtime: old API clients' material
checks (patch 0140)". It is an item of their "Unshipped work" tracker, which they marked Continue with the direction
"Perform the fix." The bug was found during the poolrooms round ([poolrooms-water-report.md](poolrooms-water-report.md),
[RESEARCH.md](../RESEARCH.md)) and left open since 2026-12-18.

## What was wrong

- The Remix API's opaque and translucent material extensions grew at their ends:
  - on the fork's line, 0.1000.1 appended the DLSS control mask to the opaque extension;
  - 0.1000.2 appended the texture transform to both.

  Measured with the runtime's `remix_c.h`:

  | Extension | Whole | A 0.1000.1 client writes | A 0.1000.0 client writes |
  |---|---|---|---|
  | `remixapi_MaterialInfoOpaqueEXT` | 160 bytes | 128 | 112 |
  | `remixapi_MaterialInfoTranslucentEXT` | 88 bytes | 56 | 56 |
- The upstream merge of 2026-12-17 (patch 0140) took upstream's `toRtMaterialWithoutTexturePreload`, which reads every
  field. It kept the fork's two version flags but no longer used them. Upstream's own gates (0.6.5, 0.6.6) cannot serve
  the fork's line, because every 0.1000.x version compares above them.
- Every API client of the package is 0.1000.1: RTX Water's native core, the RTX fixes' client module (its Lua material
  bindings) and the debug module. So since 2026-12-17 the runtime has read 32 bytes past each of their opaque and
  translucent extensions.
- In RTX Water's material job those bytes are its own `MaterialInfo`. They came out as a texture scale near 7.2e22 and
  an offset near 2.7e11. RTX Water's instances ignore a material's texture transform, so nothing showed.
- In the package's own Lua, only RTX Water's translucent material and portal materials (an extension that did not
  change) are made through the API. No opaque API material is made by default.

## The fix

- **`rtx_fork_api_material_versions.h`** (fork-owned):
  - the version rules `clientHasDlssControlMask` and `clientHasTextureTransform`: 0.1000.1 and 0.1000.2 on the fork's
    line, and upstream's 0.6.5 and 0.6.6 for any other minor;
  - the copies `clientOpaqueMaterial` and `clientTranslucentMaterial`. Each holds only the bytes the client's version
    wrote, and the rest takes the values such a client always had: no texture transform, and before 0.1000.1 the DLSS
    control mask on at full strength, as before the merge;
  - static asserts that fail the build when a field is appended after the texture transform.
- **`rtx_remix_api.cpp`**: both extensions are read through the copies, an inline tweak of about eight lines; the unused
  flags are gone.
- **The fork's own records**, as its rules ask:
  - its API changelog has a Fixed entry under 0.1000.4;
  - `docs/fork-touchpoints.md` has a section for this change.
- **The bridge's client** lost its copies of these rules in the same merge. The package does not use the bridge, so it
  is left as upstream has it.

## Tests

- **The fork's unit test**, `test_fork_api_material_versions`, all checks passed:
  - the version rules on both lines;
  - the copies' values for 0.1000.0, 0.1000.1, 0.1000.2 and 0.1000.4 clients;
  - clients whose extensions end where readable memory ends (a `PAGE_NOACCESS` page): reading the whole extension
    faults there, as the merge's read would, and the copies do not.

  `test_remix_api_version` still passes with the rebuilt `d3d9.dll`.
- **The runtime build**: `build_runtime.ps1` built 0001-0145 and 0147. All 718 shader declarations match their layouts.
  The result is **`d3d9.dll` 635,487,232 bytes, SHA-256 `845a2ef9cf07f8afb377b0e29675b666d53010e5ea6a0fa1857fb5b7464b42be`**.
- **This repository's gate test**,
  [test_runtime_old_client_materials.py](../../tools/tests/test_runtime_old_client_materials.py.md), 5 tests:
  - the hunks of patch 0147;
  - that no later patch drops the copies, so a future merge cannot do again what patch 0140 did;
  - the header's rules and defaults;
  - the fork's unit test and its registration;
  - the fork's records.
- **Game runs** in the PoC (public build 27128702) on gm_construct, with a probe that stops time at noon:
  - **A**: the published package (runtime 0145).
  - **B**: this branch's package (runtime 0147, `0.0.0-dev.20261221090705+46a70a49`).

  Both runs: no Lua errors, no status errors, RTX Water's native core Version 5 running. The views through RTX Water's
  material are the same:

  | View | Mean difference R, G, B (0-255) | Pixels moved by more than 8 levels |
  |---|---|---|
  | Above the lake | 0.24, 0.46, 0.61 | 0.03% |
  | Under the water, looking up (the camera's medium is the water material, ADR 0440) | 0.34, 0.36, 0.39 | 0.01% |

  The probe's third view, from the player's spawn, was not compared: gm_construct put the player at another of its
  spawn points in each run. It has no API material.
- **The dev branch's copy** (build 27327625), package B with the same probe: no Lua errors, no status errors, the native
  core running. All three views are path traced, and the sky shows through Snell's window from under the water.
- **After each uninstall** the copy matched its manifests again: the PoC's 2,902 files and the dev copy's 2,861, with
  nothing missing or changed.
- **Windows Defender** on package B: the `.gma` (SHA-256 `7767e9ed...`) and its 2,463 unpacked files are clean.
  - The first scan gave the package's path relative to the folder. Defender's service resolves a path in its own
    folder, did not find the file (`hr = 0x80508023`), and `av_check.py` reported that as `DETECTED (no verdict)`.
  - Rescanned by its full path, the package was clean.
  - `av_check.py` now makes every path absolute first, with a test.
- **The Release gate** (`tools\test.ps1 -Config Release`) on the branch:
  - 64 C++ tests and 3,236 Python tests passed (3,062 in `tools`, 15 skipped);
  - its first convention check failed on three links to this report, which did not exist yet. Run again once it
    did, the conventions pass, and so do `test_av_check` and this change's gate test, which changed during the run.

## Published

Pushed to `main` as `d95d4bf2` and published as `0.0.0-dev.20261221093513+887befa9`. Its content digest,
`5bc5bb22...`, is the checked package's (Defender, the dev copy). Steam's record: 3,553,795,309 bytes, updated
2026-12-21 09:36 UTC.

## Not covered

- **A client that would show the bug.** No package client makes an opaque API material by default, and RTX Water
  ignores the transform, so nothing in a game looked different before or after. The fix rests on the fork's unit test
  and the gate test; the game runs show that nothing else changed.
- **Clients of different versions in one game.** The version compared is still `s_apiVersion`, the last client to
  initialise; every client of the package is 0.1000.1. A table per client, or reading at the oldest client's version,
  is left until a newer client ships ([ADR 0445](../decisions/0445-old-api-clients-material-extensions-read-at-their-own-size.md)).
- **The fork branch** `claude/old-client-materials` is only in the local clone. Pushing it to the fork remote needs the
  user's word, as for the earlier runtime branches.
