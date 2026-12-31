# third_party/zstd

Zstandard, the compression that the RTX package's textures and shaders are packed with
([ADR 0750](../../docs/decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)).
[`tools/texpack`](../../tools/texpack/README.md) links it. The renderer has its own copy as a source clone
(`submodules/zstd` in [`runtime/base.json`](../../runtime/base.json)), at the same release.

| | |
|---|---|
| Source | <https://github.com/facebook/zstd>, release `v1.6.0` (commit `916e8e70b33317d469a41ee837e47317807815c8`), `zstd-1.6.0.tar.gz` |
| SHA-256 of the archive | `2ba599ae2a257976278e7e71e998433a387bfd18aa7b78678229fd5d84f5e9b8`, as the release's `.sha256` file says |
| Fetched | 2026-12-30 |
| Licence | BSD 3-Clause ([LICENSE](LICENSE)); the project offers it or GPL-2.0, and we take the BSD licence |
| Changes | None. `LICENSE` and the files under `lib/` are byte-identical to the archive's |
| Left out | `lib/deprecated`, `lib/dictBuilder`, `lib/dll`, `lib/legacy`, build files, programs, tests and documentation |

## Build

[`CMakeLists.txt`](CMakeLists.txt) compiles the C files into the static library `nl_zstd`, at `/W3` and without `/WX`, one
thread per frame and without the old formats. Nothing of the loader links it.

## Updating

Take the same files of a newer release, compare the archive's hash with the release's, and change the version, the commit and
the hash here and in `runtime/base.json` (`clones`). Another version may pack to other bytes, so every player loads the
packed textures again: run `tools/tests/test_texpack.py` and say so in `CHANGELOG.md`.
