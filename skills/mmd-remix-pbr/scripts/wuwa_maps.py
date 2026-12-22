"""Turn a Wuthering Waves rip's own maps into rpai inputs for the PMX's sheets.

A Wuthering Waves character folder holds the game's textures (``Textures/T_<...>Md<5 digits><Part>_D``
and its family) beside a PMX whose sheets are the modeller's copies of the ``_D`` maps: unchanged,
upscaled, edited, or two families laid side by side in one atlas (one ``Down01_D`` is 4096 x 2048,
the game's ``Down01_D`` and ``Down02_D`` left and right). The game's material instances (``Materials/
MI_*.json``) name the maps:

    MainTex                    _D     base colour; alpha a toon mask, not coverage
    Normal_Roughness_Metallic  _N     RG the tangent-space normal, A the roughness, B the metalness
                                      (0 on every sheet of some characters: their metal is matcap-only)
    TypeMask                   _FTM   shading types (outlines in A)
    RegionIDTex                _RGID  per-region ramp and specular IDs (0-4, stored as 0..66/255)
    R_Noise_A_Mask             _FX    effect masks: breathing light (emission) and the patterned
                                      "Second" overlay, by channel

The reading follows the RTX fixes' imported game PBR (R23, ADR 0131) so both paths agree:
roughness = clip(A, 0.08, 0.95), metalness = smoothstep(B, 0.55, 0.80), the normal from RG with z rebuilt.

What the script does, for every sheet the PMX uses:

1. Finds which game ``_D`` map(s) it is made of. It tries the layouts 1x1, 2x1, 1x2 and 2x2 and,
   per tile, the game base colour with the highest luminance correlation on 128 x 128 thumbnails
   (accepted from ``--min-corr``, default 0.90, and a mean colour difference up to 0.15).
2. For a sheet whose every tile has an ``_N``: writes ``<sheet>_normal.png`` (RGB, z in blue),
   ``<sheet>_rough.png`` and, when any texel is metal, ``<sheet>_metal.png``, at the sheet's size.
   A sheet with a tile that has no ``_N`` (Wuthering Waves hair has only a tiling ``_HN``) gets nothing:
   rpai's own maps stay better there than a half-flat one.
3. With ``--masks``: ``<sheet>_fx_r.png`` ... ``_fx_a.png`` (``_FX`` channels above 0.5) and
   ``<sheet>_ftm_a.png`` at the sheet's size, white where set, for rpai region rules (``"mask"``).
4. Writes ``wuwa_maps.json``: each sheet's layout, matched families and their scores, outputs, roughness
   percentiles and metal share, and a ready ``textures`` block for the per-model preset with paths
   written from ``%USERPROFILE%``.

    python wuwa_maps.py --pmx <model.pmx> --out-dir %USERPROFILE%\\.rpai\\sources\\<name>_<id8>\\wuwa --masks
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tool"))
from rpai.pmx import read_pmx  # noqa: E402

Image.MAX_IMAGE_PIXELS = None
THUMB = 128
LAYOUTS = ((1, 1), (2, 1), (1, 2), (2, 2))
PREFER_N_MARGIN = 0.10
ROUGH_RANGE = (0.08, 0.95)
METAL_EDGES = (0.55, 0.80)


def smoothstep(x: np.ndarray, lo: float, hi: float) -> np.ndarray:
    t = np.clip((x - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def thumb(image: Image.Image) -> np.ndarray:
    return np.asarray(image.convert("RGB").resize((THUMB, THUMB), Image.BILINEAR), np.float32) / 255


def score(a: np.ndarray, b: np.ndarray) -> tuple[float, float]:
    la, lb = a.mean(-1).ravel(), b.mean(-1).ravel()
    if la.std() < 1e-4 or lb.std() < 1e-4:
        return 0.0, 1.0
    return float(np.corrcoef(la, lb)[0, 1]), float(np.abs(a - b).mean())


def families(game: Path) -> dict[str, dict]:
    """Game base colours (T_..._D) and the maps of their family, by lower-case file name."""
    by_name = {p.name.lower(): p for p in game.glob("*.png")}
    out = {}
    for name, path in by_name.items():
        m = re.match(r"^(t_.+?)_d\.png$", name)
        if not m:
            continue
        stem = m.group(1)
        members = {}
        for kind in ("n", "fx", "ftm", "rgid"):
            path_kind = by_name.get(f"{stem}_{kind}.png")
            # A part's colour variants share its maps: Up01_D and Up02_D draw Up_N, and Up_Switch_D draws Up_N
            # (2026-12-01: without this two characters' outfits found no maps).
            for base in (re.sub(r"\d+$", "", stem), re.sub(r"_switch$", "", stem),
                         re.sub(r"\d+$", "", re.sub(r"_switch$", "", stem))):
                if path_kind is None and base != stem:
                    path_kind = by_name.get(f"{base}_{kind}.png")
            members[kind] = path_kind
        with Image.open(path) as image:
            out[stem] = {"d": path, "thumb": thumb(image), **{k: v for k, v in members.items() if v}}
    return out


def match_sheet(sheet: Image.Image, fams: dict[str, dict], min_corr: float, max_diff: float) -> tuple[tuple[int, int], list]:
    w, h = sheet.size
    best = None
    for cols, rows in LAYOUTS:
        tw, th = w // cols, h // rows
        if w % cols or h % rows or not 0.5 <= tw / th <= 2:
            continue
        tiles = []
        for r in range(rows):
            for c in range(cols):
                t = thumb(sheet.crop((c * tw, r * th, (c + 1) * tw, (r + 1) * th)))
                cands = sorted(((*score(t, f["thumb"]), stem) for stem, f in fams.items()), reverse=True)
                good = [x for x in cands if x[0] >= min_corr and x[1] <= max_diff]
                # A recolour variant without maps of its own (Denia's Up11 beside Up01) can beat the family
                # whose _N the sheet's UVs share: among close candidates, the one with an _N wins.
                with_n = [x for x in good if "n" in fams[x[2]] and x[0] >= good[0][0] - PREFER_N_MARGIN] if good else []
                corr, diff, stem = (with_n or good or cands or [(0.0, 1.0, None)])[0]
                ok = bool(good)
                tiles.append({"box": [c * tw, r * th, (c + 1) * tw, (r + 1) * th], "family": stem if ok else None,
                              "corr": round(corr, 4), "diff": round(diff, 4), "best": stem,
                              "candidates": [[s, round(cc, 4), round(dd, 4)] for cc, dd, s in cands[:3]]})
        matched = [t for t in tiles if t["family"]]
        key = (len(matched) == len(tiles), np.mean([t["corr"] for t in tiles]) if tiles else 0, -len(tiles))
        if best is None or key > best[0]:
            best = (key, (cols, rows), tiles)
    return (best[1], best[2]) if best else ((1, 1), [])


def load_rgba(path: Path, size: tuple[int, int]) -> np.ndarray:
    """An RGBA map at ``size`` as float 0-1, each channel resized on its own: Pillow resizes RGBA premultiplied by
    alpha, which zeroes the colour where alpha is 0 and scales it elsewhere, and a game map's alpha is data (the
    roughness of _N, the outline mask of _FTM), not coverage (2026-12-01: a 4096 sheet over a 2048 _N got its
    normal scaled by its roughness)."""
    with Image.open(path) as image:
        a = np.asarray(image.convert("RGBA"), np.float32) / 255
    if a.shape[1::-1] != tuple(size):
        a = np.dstack([np.asarray(Image.fromarray(a[..., c], "F").resize(size, Image.BILINEAR)) for c in range(4)])
    return a


def load_n(path: Path, size: tuple[int, int]) -> dict[str, np.ndarray]:
    a = load_rgba(path, size)
    x, y = a[..., 0] * 2 - 1, a[..., 1] * 2 - 1
    z = np.sqrt(np.clip(1 - x * x - y * y, 0, 1))
    return {"normal": np.dstack([a[..., 0], a[..., 1], z * 0.5 + 0.5]),
            "rough": np.clip(a[..., 3], *ROUGH_RANGE),
            "metal": smoothstep(a[..., 2], *METAL_EDGES)}


def load_mask(path: Path, size: tuple[int, int], channel: int) -> np.ndarray:
    return load_rgba(path, size)[..., channel] > 0.5


def to8(x: np.ndarray) -> np.ndarray:
    return (np.clip(x, 0, 1) * 255 + 0.5).astype(np.uint8)


def profile_path(path: Path) -> str:
    home = Path(os.environ.get("USERPROFILE", str(Path.home())))
    try:
        return "%USERPROFILE%\\" + str(path.resolve().relative_to(home.resolve()))
    except ValueError:
        return str(path.resolve())


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--pmx", required=True, type=Path)
    ap.add_argument("--game", type=Path, help="the game's texture folder (default: Textures beside the PMX)")
    ap.add_argument("--out-dir", required=True, type=Path)
    ap.add_argument("--sheets", help="comma-separated sheet file names (default: every sheet the PMX uses)")
    ap.add_argument("--min-corr", type=float, default=0.90)
    ap.add_argument("--max-diff", type=float, default=0.15)
    ap.add_argument("--masks", action="store_true", help="also write the _FX channel and _FTM alpha masks")
    args = ap.parse_args()

    pmx = args.pmx.resolve()
    game = (args.game or pmx.parent / "Textures").resolve()
    out = Path(os.path.expandvars(str(args.out_dir))).expanduser().resolve()
    out.mkdir(parents=True, exist_ok=True)
    fams = families(game)
    if not fams:
        print(f"no game base colours (T_*_D.png) in {game}")
        return 1
    model = read_pmx(pmx)
    used = sorted({model.textures[m.texture] for m in model.materials if m.texture >= 0})
    wanted = {s.strip().lower() for s in args.sheets.split(",")} if args.sheets else None
    summary = {"pmx": str(pmx), "game": str(game), "reading": {"roughness": f"clip(N.a, {ROUGH_RANGE[0]}, {ROUGH_RANGE[1]})",
               "metalness": f"smoothstep(N.b, {METAL_EDGES[0]}, {METAL_EDGES[1]})", "normal": "N.rg, z rebuilt"},
               "sheets": {}, "preset_textures": {}}
    for rel in used:
        src = pmx.parent / rel.replace("\\", "/")
        if not src.exists() or (wanted and src.name.lower() not in wanted):
            continue
        with Image.open(src) as image:
            sheet = image.convert("RGB")
        size = sheet.size
        layout, tiles = match_sheet(sheet, fams, args.min_corr, args.max_diff)
        entry = {"size": list(size), "layout": list(layout), "tiles": tiles, "outputs": {}}
        summary["sheets"][src.name] = entry
        matched = [t for t in tiles if t["family"]]
        if not matched:
            near = ", ".join(f"{t['candidates'][0][0]} {t['candidates'][0][1]:.2f}" for t in tiles if t.get("candidates"))
            print(f"- {src.name}: no game family (closest per tile: {near or '-'})")
            continue
        names = ", ".join(f"{t['family']} ({t['corr']:.3f})" for t in tiles if t["family"])
        has_n = all(t["family"] and "n" in fams[t["family"]] for t in tiles)
        print(f"- {src.name} {size[0]}x{size[1]} as {layout[0]}x{layout[1]}: {names}"
              + ("" if has_n else "; no _N for every tile, so no normal/roughness/metal maps"))
        stem = src.stem
        if has_n:
            normal = np.zeros((size[1], size[0], 3), np.float32)
            rough = np.zeros((size[1], size[0]), np.float32)
            metal = np.zeros_like(rough)
            for t in tiles:
                x0, y0, x1, y1 = t["box"]
                maps = load_n(fams[t["family"]]["n"], (x1 - x0, y1 - y0))
                normal[y0:y1, x0:x1], rough[y0:y1, x0:x1], metal[y0:y1, x0:x1] = maps["normal"], maps["rough"], maps["metal"]
            files = {"normal_map": out / f"{stem}_normal.png", "rough_map": out / f"{stem}_rough.png"}
            Image.fromarray(to8(normal), "RGB").save(files["normal_map"])
            Image.fromarray(to8(rough), "L").save(files["rough_map"])
            share = float((metal > 0.5).mean())
            if metal.max() > 0.02:
                files["metal_map"] = out / f"{stem}_metal.png"
                Image.fromarray(to8(metal), "L").save(files["metal_map"])
            p = np.percentile(rough, [5, 25, 50, 75, 95]).round(3).tolist()
            entry["outputs"].update({k: str(v) for k, v in files.items()})
            entry["roughness_percentiles_5_25_50_75_95"] = p
            entry["metal_share"] = round(share, 4)
            summary["preset_textures"][src.name] = {k: profile_path(v) for k, v in files.items()}
            print(f"    roughness p5-p95 {p}, metal {share * 100:.1f}%")
        if args.masks:
            specs = [("fx", c, i) for i, c in enumerate("rgba")] + [("ftm", "a", 3)]
            for kind, cname, ch in specs:
                mask = np.zeros((size[1], size[0]), bool)
                for t in matched:
                    src_map = fams[t["family"]].get(kind)
                    if src_map is None:
                        continue
                    x0, y0, x1, y1 = t["box"]
                    mask[y0:y1, x0:x1] = load_mask(src_map, (x1 - x0, y1 - y0), ch)
                share = float(mask.mean())
                if 0.0005 < share < 0.95:
                    path = out / f"{stem}_{kind}_{cname}.png"
                    Image.fromarray(mask.astype(np.uint8) * 255, "L").save(path)
                    entry["outputs"][f"{kind}_{cname}"] = str(path)
                    print(f"    mask {kind}.{cname}: {share * 100:.2f}% of the sheet -> {path.name}")
    (out / "wuwa_maps.json").write_text(json.dumps(summary, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"wrote {out / 'wuwa_maps.json'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
