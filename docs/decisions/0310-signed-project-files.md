# 0310: Signed project files

- **Status** Accepted 2026-12-02. The user approved the designs with “With Codex, please built all items recorded in the loader-next-designs.md”.
- **Scope** Project-file authenticity, signing tools and build identity. Render recipe consumption is recorded in [ADR 0311](0311-render-recipes-from-a-signed-file.md).

## Context

A Workshop package and its deployment journal can agree on the bytes of a file from any author. Render recipes need evidence that the project reviewed those bytes. The proposed loader updater also needs a way to authenticate its own metadata. Both run on installations where the bootstrap has only KERNEL32 in its import table. [Loader designs 1 and 5](../handover/loader-next-designs.md)

## Decision

Use ECDSA on P-256 and SHA-256. The hash input, in order, is the ASCII text `gmod-native-loader signed file v1`, LF, the ASCII purpose, LF and the exact file bytes. The two purposes are `render-recipes` and `loader-update`. A single final LF, a BOM or different line endings in the file change the signature. The C++ digest object retains its purpose through verification. Windows CNG supplies the hash and ECDSA implementation. The loader binds bcrypt from System32 at use time, outside its DLL initialization and module notification callbacks.

The detached file is named `<file>.sig`. It is strict UTF-8 JSON with an 8192-byte limit. Schema 1 has exactly the following fields.

```json
{"schema":1,"signatures":[{"key":"project-dev-1","algorithm":"ecdsa-p256-sha256","signature":"<base64 of r || s>"}]}
```

Each scalar is 32 bytes, big-endian. The raw 64 bytes use canonical padded base64. A sidecar can contain up to eight entries. The verifier validates the whole envelope, including field names, duplicate JSON keys, types, algorithms and lengths, before testing signatures. One valid signature by a compiled key authorized for the purpose authenticates the file. The verifier skips unfamiliar key IDs and keys outside their authorized purpose. This lets reviewers co-sign one file for different builds.

Each row in `loader/core/src/project_keys.inc` gives an ID, permitted purposes, a base64 P-256 public point (32-byte x followed by 32-byte y), and a development or release classification. IDs are 1–64 ASCII letters, digits, dots, dashes or underscores and start with a letter or digit. `trusted_keys.cpp` compiles the table. Release builds retain release keys. Development builds retain both kinds. An empty development table grants no signed-file capability. A release compilation with zero release keys stops with an enrollment diagnostic. Choosing the release private key's custodian and enrolling its public half are release steps for the user.

A push of a `v*` tag in the loader workflow sets `NL_RELEASE_BUILD` through the build environment. The PowerShell build script checks the event and ref and resets the CMake option on every configure. Local optimized builds and manual workflow runs use development trust. Only the tagged push reaches the release job. The proxy version resource marks release trust and test hooks. The bundler checks both images before writing the zip, rejects test builds or mixed tiers and reports `build` as `release` or `development`. [Build workflow](../../.github/workflows/build.yml) · [Bundle tool](../../tools/package_loader.py.md)

`nlctl keygen --id <id> --out <file>` creates a key pair and prints only the public JSON and table row. The private JSON has `schema`, `id`, `algorithm`, `protection` and `secret`. The secret encodes a CNG P-256 private blob. With the default `dpapi-user` protection, Windows DPAPI protects that blob for the current Windows user before base64 encoding. The CLI binds crypt32 from System32. `--unprotected` writes base64 of the plain blob for a test fixture or a CI secret. Key generation requires a new destination.

`nlctl sign --purpose <purpose> --key <private-file> <file>` replaces that ID's entry in the sidecar and preserves other IDs. `--key-env <NAME>` supplies base64 of the entire unprotected private JSON file. The CLI streams the input file, locks the sidecar during its read/merge/write and renames the flushed temporary into place. `nlctl verify --purpose <purpose> <file>` reports the verifying ID and returns 0 on success or 1 on authentication or input failure. Archive verification keeps its own `nlctl verify <file.gma>` form. [CLI](../../loader/cli/README.md)

## Consequences

The development key can be enrolled after building the CLI. The committed unprotected private key is explicitly test-only. Its public table is substituted at link time only in `NL_TEST_HOOKS` targets. Neither the shipping proxies nor the shipping CLI trust this fixture. The RTX client module gets its current-session diagnostics from the loader. The updater can reuse the purpose-bound verifier with its own file limits. This decision implements its signature primitive.

## Alternatives considered

A vendored cryptography library or downloaded verifier would add distribution and maintenance dependencies. Authenticode would change the format and the trust authority for ordinary JSON. An environment-selected trust root in the shipping loader would let a launch environment authorize its own files. The compiled public table and separate test binaries keep that decision at build time.
