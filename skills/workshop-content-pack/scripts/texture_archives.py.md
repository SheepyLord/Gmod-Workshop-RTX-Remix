# texture_archives.py

Packs a Remix mod folder's DDS textures into a few stored `.usdz` archives, so a large mod fits a Workshop content
package ([ADR 0340](../../../docs/decisions/0340-textures-in-usdz-archives.md)). A content package lists every file
it deploys in `native/manifest.json`. Loader 1.1.0 reads a manifest of 4 MiB, 1.0.5 and older only 1 MiB, which about
5,600 files with a map's usual names fill as `package_content.py` writes them. The RTX package's runtime also finds a
DDS that a mod references in the `.usdz` files at the mod's top folder, read where it lies, so the package lists a few
archives instead of thousands of textures. Every loader deploys `.usdz` files into a Remix mod folder.

```powershell
python -I texture_archives.py pack <mod folder> --out <new mod folder> [--max-bytes 1073741824] [--prefix textures] [--link] [--json]
python -I texture_archives.py verify <new mod folder> --against <mod folder> [--json]
python -I texture_archives.py list <archive> [--json]
```

- **`pack`** copies the mod folder to `--out` (named as the mod, since `package_content.py --mod` deploys a folder
  under its own name): every file that is not a DDS as it is (`--link`: hard links where the volume allows), and
  the DDS files, in key order, in `<prefix>-1.usdz`, `<prefix>-2.usdz`, ... at its top, each holding at most
  `--max-bytes` (1 GiB by default; a larger texture gets an archive of its own). Each archive's members keep their
  paths in the mod (`textures/wall.dds`), so the layers reference them as before. Refused (exit 1, nothing left in
  `--out`): a missing or empty mod, an `--out` that is not empty or overlaps the mod, a path that is not ASCII
  (the loader deploys only ASCII paths), two DDS names the runtime cannot tell apart (case), a file at the mod's
  top named like the archives.
- **`verify`** reads each archive as the runtime does and checks every member's alignment and CRC-32; a texture
  both loose and archived (the loose file wins) is reported. With `--against`, every file of the original mod must
  be there with the same SHA-256, loose or archived, and no archived texture may be one the mod does not have.
  Exit 1 on any problem.
- **Packed members** ([ADR 0750](../../../docs/decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)): the RTX package's own
  mods keep their textures compressed in such archives. This script neither writes nor reads those (`list` names them among what is left
  out). A content pack keeps stored members: it is also for players whose runtime is older, and for the loader's reader of packages in place.
- **`list`** prints an archive's members: data offset, size, CRC-32, name, and the members the runtime leaves out.

## The archives

What the USDZ specification asks: a zip archive of **stored** members (no compression, no encryption), each
member's data on 64 bytes (the local extra field pads it, id `0x1986` as USD's own writer uses), a USD layer first
(`<prefix>-<n>.usda`, an empty layer whose doc says what the archive is), no ZIP64 (at most 4 GiB and 65,534
members), names with `/`, the date 1980-01-01. An archive is written as `<name>.partial` and renamed when complete.

`read` takes an archive by the rules the runtime reads it by (`rtx_usdz_archive.h`): one disk, no ZIP64, at most
64 MiB of directory; a member that is compressed, encrypted, a folder, a second copy of a name or whose bytes run
past the directory is left out. `key` is the runtime's lookup name (lower case, `/`, no `./`), and the runtime
searches a folder's archives in reverse natural order (`textures-10` before `textures-9`), after its `.pkg`
packages and after a loose file of the same name.

**Library use:** `write_archives(out, [(name, size, source)], prefix, max_bytes)` writes archives from any byte
source (a source is a callable that yields the member's bytes), so a package's members can be packed without
staging them loose first; `archived(folder)` gives the textures a folder's archives serve, which
[check_pack.py](check_pack.py.md) counts as present.

**Needs:** Python 3.10, the standard library. **Writes:** only `--out`. **Exit:** 0 ok; 1 refused, a problem
found or an archive the runtime refuses; 2 bad arguments.

Tested by [tools/tests/test_texture_archives.py](../../../tools/tests/test_texture_archives.py.md); the runtime's
reader on its archives by [tools/tests/test_runtime_usdz_archive.py](../../../tools/tests/test_runtime_usdz_archive.py.md).
