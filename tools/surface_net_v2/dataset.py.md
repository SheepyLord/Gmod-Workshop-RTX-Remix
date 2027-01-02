# dataset.py

Dataset fetcher, local Remix authored-mod pair extractor, and multi-material UV atlas batch generator for Surface PBR v2.

## Usage

Imported by `train_and_export.py`.

## Inputs and Outputs

- `decode_remix_octahedral_rgb(arr_01, min_z)`: exact inverse of Remix's 45-degree rotated hemispherical octahedral normal encoding (`R=(ox+oy)*0.5+0.5, G=(ox-oy)*0.5+0.5`) to DirectX tangent-space slopes `(sx, sy)`.
- `fetch_cc0_scans(out_dir, max_per_family, workers)`: fetches balanced CC0 scans from ambientCG and Poly Haven into 8-channel `448x448x8` uint8 `.npy` arrays (`RGB, sx, sy, rough, metal, height`) and writes `index.json`.
- `collect_local_remix_pairs(mods_root, out_dir, max_pairs)`: reads local Remix `.usda` + `.dds` pairs into `out_dir` (git-ignored `out/`) for domain adaptation.
- `make_atlas_batch(...)`: composes single-surface and 2-3-material UV atlases with Source Engine lighting/DXT degradation.

## Side Effects and Exit Codes

Writes cached `.npy` tensors and `index.json` under the caller's `--work-dir` (strictly under `out/`). Library module; no CLI exit codes.
