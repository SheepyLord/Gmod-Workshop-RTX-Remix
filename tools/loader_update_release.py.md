# loader_update_release.py

Creates the two version-named DLL assets and the signed update record from a local manual bundle produced by `package_loader.py`. The input zip is trusted release tooling output. It reads each DLL by its exact archive member name and checks its size, the bundle/tag match and the build markers.

```powershell
python tools/loader_update_release.py --bundle <bundle.zip> --tag v<version> --out out/release --nlctl out/build/win64-release/loader/cli/nlctl.exe --require-release
```

`tools/loader-update-policy.json` records the publication sequence, kill switch, cumulative revoked DLL hashes and known earlier releases. For every new publication advance the sequence, append the previous published DLL identities, and retain all withdrawals. The public 0.16.0 row needs the SHA-256 of the DLL from the released single-file bundle. A missing hash stops publication. Use a new sequence when renewing the 90-day expiry. Reusing a sequence for different bytes is refused by clients.

The tool takes base64 of the entire unprotected private-key JSON from the named environment variable (`--key-env`, default `NL_LOADER_UPDATE_KEY`). The CLI signs and verifies with purpose `loader-update`. Only after verification does the tool place the four assets in the output directory. The signing key is never passed as a command-line value. The tool returns 0 on success and 1 for rejected input, signing or file errors. It performs no network requests and publishes nothing. [Signing format](../docs/decisions/0310-signed-project-files.md)
