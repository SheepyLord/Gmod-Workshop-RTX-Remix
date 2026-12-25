# RTX Remix API header

The C interface of NVIDIA's RTX Remix runtime (`d3d9.dll`), MIT, Copyright NVIDIA Corporation; see [LICENSE](LICENSE).

Unchanged from this project's runtime fork (Remix API 0.1000.3), commit `6317746b2`, path `public/include/remix/remix_c.h`:

| Path | Bytes | SHA-256 |
|---|---:|---|
| include/remix_c.h | 79510 | 6784be20fb38131c8c66955ee16d4b5906ba90609ac08a5f50a19996cc71eea2 |
| LICENSE | 1147 | 374cf90c1e4f2b42451ecd6c0884e1253bd9aa980dcec732b717e4d872220a25 |

The [glass module](../../glass/native/README.md) uses it as a SYSTEM include and resolves the functions in the running
`d3d9.dll`; nothing is linked. What the package's own runtime adds to that interface (the `rtxwater_` exports) is looked up by name there too.
Vendored bytes stay identical to the source (the root `.gitattributes` disables third-party newline conversion). Bring it up to date with the
runtime when `REMIXAPI_VERSION_MAJOR` or `_MINOR` changes.
