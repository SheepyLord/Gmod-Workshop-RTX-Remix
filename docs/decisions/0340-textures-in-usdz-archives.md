# 0340. A Remix mod keeps its textures in .usdz archives

- **Status** Accepted 2026-12-05: the user's choice "One item, archives", over waiting for a loader release
  (ADR 0339, a 4 MiB manifest, bookmarked on a local loader branch) and over two Workshop items, for the Site 19 item
  (Workshop 3850506859). Package only.
- **Scope** The runtime (patch 0138): texture lookup in a mod's folder. The content-pack skill: a packer and the
  pack check. No loader change.

## Context

A Workshop content package lists every file it deploys in `native/manifest.json`, with its size and SHA-256, and
the released loaders read at most 1 MiB of that list. Each entry costs at least about 130 bytes (the path under
`native/root/rtx-remix/mods/`, the size, a 64-digit hash), so a package holds about 8,000 files at the shortest
names and 6,600 at a map's usual ones. The Site 19 item has 11,994 files, 11,985 of them DDS textures: 1,897,809
bytes of manifest. Two items would fit (0.85 MB and 1.05 MB of manifest, the second 445 bytes under the limit); one
item cannot as loose files. Remix's own `.pkg` containers are not data a content package may deploy
(`kRemixModTypes`), and changing that is a loader release. `.usdz` is: every loader deploys `.usdz` files into a
Remix mod folder.

The runtime ships inside the RTX package, which reaches every player with the package's next update. Its texture
lookup (`AssetDataManager::findAsset`) already takes a texture that is not on disk from the `.pkg` packages in the
mod's search paths, and its partial DDS loader maps a file and reads each mip level by offset.

## Decision

**The runtime (patch 0138)** also reads `.usdz` archives in a mod's folders:

- Each search path (a mod's folder, a sub-layer's folder) opens the `.usdz` files in it beside its `.pkg` packages,
  in natural order, reading only the central directory. A member is found by the path a mod references it by, in
  lower case with `/`. Only a plain archive is read: one disk, no ZIP64 (USD's own zip reader has none), at most
  64 MiB of directory; a member that is compressed, encrypted, a folder, a second copy of a name or whose bytes run
  past the directory is left out. `rtx_usdz_archive.h` depends on the standard library alone.
- `findAsset` looks a `.dds` up in a folder's archives after its packages, and a loose file still comes first. The
  member is found under the search path lock and read after it: the partial DDS loader parses it at its offset, no
  further than its length, maps only its bytes (from the allocation granule they start in), and gives readers such
  as RTX IO offsets in the archive. Its asset hash is the referenced path's, as a loose file there would have.
- Nothing else changes: a mod without archives loads as before, and DDS is the only type served from an archive.

**The content-pack skill** gets `texture_archives.py`, which packs a mod folder's DDS files into
`textures-1.usdz`, `textures-2.usdz`, ... of at most 1 GiB each, as the USDZ specification asks (stored members,
data on 64 bytes, a USD layer first), and checks them; `check_pack.py` counts an archived texture as present.

**Site 19** keeps one item: its 11,985 textures in five archives (0.52 to 1.07 GB), its manifest 3,276 bytes.

## Consequences

- A content package of any number of textures fits the released loaders: `.usdz` has been in the loader's list of
  Remix data since content packages from subscriptions began (ADR 0027, in every release from v0.10.1). The runtime needs patch 0138: an RTX package before it shows the mod's materials without the
  archived textures (Remix's "asset data cannot be found" in its log), which is why a pack is uploaded only after the
  RTX package that carries the patch is published.
- An archived texture costs what a loose one costs: one header read where it lies, then its mips mapped on demand,
  streamed by sampler feedback as a loose file's are. (The earlier `.pkg` build uploaded every mip at once, so it was
  sharper on grazing floors; in the PoC archives and loose files draw the same.)
  The mod texture cache (ADR 0195) keeps no record for it, so each start reads its header from the archive.
- The loader checks an archive as one file (size, SHA-256): a damaged archive is refused whole at deployment, as a
  damaged texture is.
- ADR 0339 (a 4 MiB manifest) stays bookmarked for a loader release the user starts; Site 19 no longer needs it.
