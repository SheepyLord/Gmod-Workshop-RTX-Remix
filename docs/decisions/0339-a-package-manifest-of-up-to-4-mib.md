# 0339. A package's manifest may be up to 4 MiB

- **Status** Accepted 2026-12-04 at the user's request ("raise the manifest limit"), relayed by the Workshop PBR session;
  for the next loader release, which only the user starts.
- **Scope** The loader (`nl_core`): the read cap of `native/manifest.json` and the limits of its JSON parse.

## Context

The loader read a package's `native/manifest.json` up to 1 MiB (`kMaxManifestBytes`) and parsed it with the JSON
reader's defaults (1 MiB, 100,000 values). A map's PBR content package with loose DDS textures lists every file it
deploys: the Site 19 item (Workshop 3850506859) needs 11,994 files, 1,897,808 bytes written compactly. Packed into
Remix's `.pkg` containers instead, its files are not Remix mod data the loader accepts from a content package
(`kRemixModTypes`), and the loader skips the item. The user chose a larger manifest over allowing `.pkg`, two items or
a map-only item.

## Decision

`nl::manifest::kMaxBytes` is 4 MiB and `kMaxValues` 500,000; the package reader (`kMaxManifestBytes`) and the manifest
parse use them. Every other check of a manifest stays (schema, paths, sizes, hashes, allowlist, content rules). The
journal's limits (64 MiB, 4,000,000 values) already cover a package of this many files.

The RTX package's own manifest stays within 1 MiB (`tools/package_workshop.py`'s `MANIFEST_LIMIT`), so loaders before
this one keep reading it. A content package whose manifest is larger needs this loader: an earlier loader skips it,
with "larger than 1048576 bytes" in its log.

## Consequences

A package's manifest costs at most 4 MiB to read and parse at each start; 4 MiB of JSON parses in tens of
milliseconds. The bound is still small against a crafted package.
