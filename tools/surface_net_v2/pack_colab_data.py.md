# pack_colab_data.py

Packs local authored RTX Remix PBR materials into compact, deduplicated `.tar` shards ready to upload to Google Drive
for Colab A100 training of Surface PBR v2 (`colab_a100_train.py`).

## What it does

- Reads `rpai` character workspaces (`<char>/generated.json`), pairing each uncompressed source or upscaled albedo with
  its Remix octahedral normal, roughness, metallic maps, and pixel-exact UV semantic class mask recovered by inverting
  `uvmask.preview()`'s `0.55 * palette + 0.45 * albedo` blend on `masks/<hash>_classes.png`.
- Streams paired DDS textures directly from Workshop RTX `.gma` archives (and nested `.usdz` archives) without unpacking
  the full multi-gigabyte mods to disk, decoding Remix's 45-degree rotated hemispherical octahedral normals accurately.
- Deduplicates across sources by texture hash and 64-bit perceptual albedo dHash, filters out blank/dummy flat map
  entries, caps per-map sample counts for balanced diversity, and assigns deterministic zero-leakage held-out validation
  flags by character or whole map.
- Optionally copies existing training archives (`wspbr.zip`, `corpus256.zip`, `stock256.zip`, `ws256.zip`) into the
  same upload directory.

## Usage

```powershell
python tools/surface_net_v2/pack_colab_data.py `
  --out-dir out/tmp/colab_a100_pack `
  --rpai-roots "~/.rpai/work" "<modding>/ipg/HSR_RTX/rpai/work" "<modding>/ipg/NTE_RTX/rpai/work" `
  --workshop-root "<SteamLibrary>/steamapps/workshop/content/4000" `
  --extra-zips "<cache>/wspbr.zip" "<cache>/corpus256.zip" "<cache>/stock256.zip" "<cache>/ws256.zip"
```

## Inputs and outputs

- **Inputs:** CLI paths to `rpai` work folders, Workshop 4000 `.gma` folder, and optional existing `.zip` datasets.
- **Outputs (in `--out-dir`, kept under git-ignored `out/`):** `rpai_chars.tar`, `gma_chars.tar`, `gma_maps.tar`,
  copied `--extra-zips`, and `pack_summary.json`.

## Side effects and exit codes

- Read-only on all source directories; writes only inside `--out-dir`.
- Exits `0` on success, non-zero on invalid arguments or I/O failure.
