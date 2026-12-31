# 0750. The package carries its shaders and textures packed

- **Status** Proposed 2026-12-30. The user asked how the package could get smaller for accessibility: "We don't want to lose RTX
  Remix functionality, keep everything available is the standing point of size optimization."
- **Scope** Runtime patches 0264 and 0265, the package build, and two modules that read textures themselves. Package only, no
  loader change.
- **Builds on** [0340](0340-textures-in-usdz-archives.md) (archives), [0456](0456-shaders-with-the-same-spir-v-stored-once.md)
  (equal shaders once), [0064](0064-performance-tier-defaults.md) and [0227](0227-the-night-sky-editor.md) (the low tier's sky),
  [0595](0595-read-workshop-enhancements-in-place.md) (reading textures from archives for add-ons).

## Context

The package grew from 1.8 GB in October to 3.87 GB. The largest parts are 723 MB of SPIR-V in `d3d9.dll`, 1,588 MB of textures in
the Remix mods and 340 MB of sky textures. Every player downloads them, and keeps the renderer three times: in the package, installed, and from before the last update.

All of it packs well without a change to a single byte. Only our renderer reads the shaders and nearly all of the textures, so it can
unpack them itself, and no loader needs to know.

## Decision

**Nothing is dropped and nothing looks different.** The same bytes are stored packed with Zstandard, level 19, and the renderer
unpacks what it needs when it needs it.

1. **Shaders** (0264, 713 to 90 MB). A shader's ids are ever new numbers, which no compressor can shorten. Counted back from the id
   that was made last they are a few small numbers that repeat. The build brings each shader into this form, compresses it, unpacks it
   again and compares. The array in the C++ header is still named after the shader's own contents (ADR 0456), and each header depends
   on its shader alone. The renderer unpacks where it copied before: when it registers a shader and when it makes a pipeline.
2. **Textures of the mods** (0265, 1,533 to 885 MB). When the package is built, `tools/pack_textures.py` puts a mod's DDS files into
   `textures-1.usdz` at its top. A texture is a member of zip method 93: the DDS header, frames of at most 4 MiB for each level of
   64 KiB or more, one frame for the smaller levels. Every zip program that knows Zstandard gives the DDS file back.
   - The archive's directory repeats the header and the five smallest levels, about 1 KB a texture, so a mod loads without a read
     from its textures, at its first start too. [ADR 0195](0195-the-mod-loader-keeps-its-texture-reads-between-starts.md) needed a
     cache for that.
   - A level is unpacked alone, straight into staging memory, by the thread that would have read it.
   - **A loose file still wins**, as in every archive (ADR 0340). With live reload on (`rtx.texturemanager.hotReload`, for people who make
     textures) a packed texture waits for a file of its name: one that appears is shown in the running game, and the packed one comes back
     when it goes.
3. **Sky** (340 to 61 MB). The large images lie in such an archive beside the DLL. The four `*_4096` files are the large images without
   their largest level, so they are left out once the build has compared them, and their names give the large image from its second
   level on. `low.conf` stays as it is.
4. **What stays a file.** `~gmod_topbr`, which the material converter writes, and what a program opens by its name: the water's
   textures and the glass crumbs. A test looks through the repository's Lua and C++ for others.
5. **The material editor** shows and copies packed textures through the renderer's export `NativeLoaderReadPackedDdsV1`, which has the
   form of the loader's `NativeLoaderReadDdsV1`. The engine guard and the editor's bridge ask the loader first, then the renderer. Either is
   enough: loaders before 1.1.1 have no reader of their own, and the package supports them.
6. **The inputs in Git LFS stay as they are.** Packed archives are kept in `out/workshop/textures`, by the textures' hashes, for the
   next build.
7. **Proof at every step.** `spirv-pack` and `texpack` unpack and compare all they write, or fail. `spirv-pack check <d3d9.dll>` finds
   every shader in a built DLL and compares its SHA-256.

## Consequences

| | Before | After |
|---|---:|---:|
| The package | 3,865 MB | 2,317 MB |
| `d3d9.dll` | 748 MB | 125 MB |
| On a player's disk: the package, the installed copy, the renderer before an update | 8.5 GB | 4.8 GB |
| First download, as Steam packs it (estimate) | 1.9 GB | 1.7 GB |
| An update of the renderer (estimate) | 230 MB | 100 MB |

- **Speed and memory**: no worse in the game ([measurements](../RESEARCH.md#the-package-with-its-shaders-and-textures-packed-30-december-2026)).
- **Older renderers** leave packed members out and say how many. Content packs from the Workshop therefore keep stored archives until
  every player's renderer reads packed ones.
- **To change one texture**, a player puts a DDS file of the same name where the mod names it, as before. The original comes out of the
  archive with any zip program that knows Zstandard, or with `texpack unpack`.
- **Zstandard 1.6.0** (BSD) is new third-party code: [`third_party/zstd`](../../third_party/zstd/README.md) for the packer, a clone in
  `runtime/base.json` for the renderer. Its notice ships with the renderer.
- A checkout builds `texpack.exe` by itself when the package needs it, in ten seconds.
- NVIDIA's `shader_xxd.py` and `compile_shaders.py` differ in a few lines more. A build for another processor embeds the shaders as before.

## What else was considered

- **The four bytes of each word apart**, as in the first trial: 104 MB instead of 90, more memory and half as fast again to unpack.
- **Variants of a shader against each other.** They are near copies, and this would save most of the 90 MB. But a shader's header would
  depend on another shader, which ADR 0456 rejected, and unpacking one would unpack two. Left for later.
- **Shaders in a file beside the DLL.** Only if Windows Defender disliked packed data in the DLL. It finds nothing.
- **NVIDIA's `.pkg` archives with GDeflate.** The renderer reads them, but it uploads every level at once, and they pack less.
- **Frames of 1 MiB**: 1.5 % larger, for less memory while a texture is unpacked. **Level 22**: nothing smaller.
- **Byte planes of the texture blocks**: 1.7 % smaller, for slower unpacking.
- **Equal textures of one mod once**: 15 MB. A zip member cannot refer to another one, so other programs could not unpack it.

## Left for the user

- A loader that unpacks the remaining files at installation: about 650 MB more, with a loader release.
- Optional content in Workshop items of its own, the only step that makes the first download much smaller.
