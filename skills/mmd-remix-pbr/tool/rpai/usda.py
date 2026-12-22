"""Write the Remix replacement mod.

Layout under ``rtx-remix/mods/<mod>/``::

    mod.usda                 root layer; one sublayer per model
    models/<model>.usda      ``over "mat_<HASH>"`` shader inputs
    textures/<model>/*.dds   content-named, never overwritten in place

The runtime watches only the root file's modification time
(``UsdMod::Impl::haveFilesChanged``), so every publish rewrites ``mod.usda``
atomically, which triggers its async reload. A brand-new mod folder is only
discovered by the Remix menu's "Rescan Mods & Reload USD Stage" or a restart.
"""

from __future__ import annotations

import math
import os
from pathlib import Path

GAME_NAME = "Garry's Mod (x64)"

_INPUTS = {
    "albedo": ("inputs:diffuse_texture", "auto"),
    "normal": ("inputs:normalmap_texture", "raw"),
    "roughness": ("inputs:reflectionroughness_texture", "raw"),
    "metallic": ("inputs:metallic_texture", "raw"),
    "height": ("inputs:height_texture", "raw"),
    "emissive": ("inputs:emissive_mask_texture", "auto"),
    "anisotropy": ("inputs:anisotropy_texture", "raw"),
}


def atomic_write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(text, encoding="utf-8", newline="\n")
    os.replace(tmp, path)


def check_adaptive_intensity(value: float) -> float:
    """Validate the runtime's finite 0..65504 material-input range."""
    if not math.isfinite(value) or not 0 <= value <= 65504:
        raise ValueError("emissive_adaptive_intensity must be finite and in 0..65504")
    return value


BLEND_TYPES = {"alpha": 0, "alpha_emissive": 1, "reverse_alpha_emissive": 2, "color": 3, "color_emissive": 4,
               "reverse_color_emissive": 5, "emissive": 6, "multiplicative": 7, "double_multiplicative": 8,
               "reverse_alpha": 9, "reverse_color": 10}
ALPHA_TESTS = {"never": 0, "less": 1, "equal": 2, "less_equal": 3, "greater": 4, "not_equal": 5, "greater_equal": 6,
               "always": 7}


def alpha_inputs(alpha: dict) -> list[str]:
    """A texture's ``alpha`` setting as AperturePBR_Opacity inputs, replacing the game's draw state.

    Remix takes a material's transparency from the game's D3D9 state unless ``use_legacy_alpha_state`` is 0. A
    sheet painted with soft alpha (a sheer chiffon panel at alpha 0.3-0.6, 2026-12-07) that the game draws
    alpha-tested renders as a ragged, opaque patch; ``{"blend": "alpha", "alpha_test": "always"}`` draws it
    blended by the albedo's alpha instead. Keys: ``blend`` (a BLEND_TYPES name or 0-10; false or absent: no
    blending), ``alpha_test`` (an ALPHA_TESTS name or 0-7, default "always") and ``alpha_test_reference`` (0-1).
    Enum values: the runtime's surface_shared.h; enums and the reference are read as integers and a float.
    Anything else (an unknown name, a number out of range, a setting that is not an object) raises ValueError."""
    if not isinstance(alpha, dict):
        raise ValueError(f"bad alpha setting {alpha!r}: an object with blend, alpha_test, alpha_test_reference")
    blend = alpha.get("blend")
    if isinstance(blend, str):
        if blend not in BLEND_TYPES:
            raise ValueError(f"bad alpha setting {alpha!r}: blend {blend!r} is none of {', '.join(BLEND_TYPES)}")
        blend = BLEND_TYPES[blend]
    # Identity, not equality: blend type 0 ("alpha") equals False in Python and must still blend.
    off = blend is None or blend is False
    test = alpha.get("alpha_test", "always")
    if isinstance(test, str):
        if test not in ALPHA_TESTS:
            raise ValueError(f"bad alpha setting {alpha!r}: alpha_test {test!r} is none of {', '.join(ALPHA_TESTS)}")
        test = ALPHA_TESTS[test]
    if not (off or (type(blend) is int and 0 <= blend <= 10)) or type(test) is not int or not 0 <= test <= 7:
        raise ValueError(f"bad alpha setting {alpha!r}")
    lines = ["                bool inputs:use_legacy_alpha_state = 0",
             f"                bool inputs:blend_enabled = {0 if off else 1}"]
    if not off:
        lines.append(f"                int inputs:blend_type = {int(blend)}")
    lines.append(f"                int inputs:alpha_test_type = {int(test)}")
    if "alpha_test_reference" in alpha:
        reference = float(alpha["alpha_test_reference"])
        if not 0 <= reference <= 1:
            raise ValueError("alpha_test_reference must be in 0..1")
        lines.append(f"                float inputs:alpha_test_reference_value = {reference:g}")
    return lines


def material_block(texture_hash: str, maps: dict[str, str], displacement: float, emissive_intensity: float = 0.0,
                   subsurface: dict | None = None, emissive_adaptive_intensity: float | None = None,
                   alpha: dict | None = None) -> str:
    """maps: kind -> asset path relative to the model layer; subsurface: {"radius_scale", "radius"} or None;
    alpha: a texture's ``alpha`` setting (alpha_inputs), ignored with subsurface, which forces the material opaque."""
    name = texture_hash.upper().replace("0X", "")
    lines = [
        f'        over "mat_{name}"',
        "        {",
        '            over "Shader"',
        "            {",
        "                uniform asset info:mdl:sourceAsset = @AperturePBR_Opacity.mdl@",
        '                uniform token info:mdl:sourceAsset:subIdentifier = "AperturePBR_Opacity"',
        # Remix's own default; the Advanced Material Editor bridge found
        # replacement maps without sampler-feedback stamps load reliably with it.
        "                bool inputs:preload_textures = 1",
    ]
    for kind in ("albedo", "normal", "roughness", "metallic", "anisotropy", "height", "emissive"):
        if kind in maps:
            attr, space = _INPUTS[kind]
            lines.append(f'                asset {attr} = @{maps[kind]}@ (')
            lines.append(f'                    colorSpace = "{space}"')
            lines.append("                )")
    if "normal" in maps:
        lines.append("                int inputs:encoding = 0")  # octahedral
    if "height" in maps:
        lines.append(f"                float inputs:displace_in = {displacement:g}")
    if "emissive" in maps:
        # The texture replaces emissive_color_constant entirely, so the
        # constant is not written (this runtime rejects color3f values anyway).
        lines.append("                bool inputs:enable_emission = 1")
        lines.append(f"                float inputs:emissive_intensity = {emissive_intensity:g}")
        if emissive_adaptive_intensity is not None:
            adaptive = check_adaptive_intensity(emissive_adaptive_intensity)
            lines.append(f"                float inputs:emissive_adaptive_intensity = {adaptive:.9g}")
    if subsurface and "albedo" in maps:
        # Diffusion-profile scattering only renders on an opaque material with the skin colour as
        # transmittance (measured on Guinevere's forearm; README "Subsurface scattering").
        lines.append("                bool inputs:subsurface_diffusion_profile = 1")
        lines.append("                bool inputs:use_legacy_alpha_state = 0")
        lines.append("                bool inputs:blend_enabled = 0")
        lines.append(f'                asset inputs:subsurface_transmittance_texture = @{maps["albedo"]}@ (')
        lines.append('                    colorSpace = "auto"')
        lines.append("                )")
        lines.append(f"                float inputs:subsurface_radius_scale = {subsurface['radius_scale']:g}")
        if subsurface.get("radius"):
            # Colour inputs load since runtime c6b48ed1; 384581b1 rejected them.
            r, g, b = subsurface["radius"]
            lines.append(f"                color3f inputs:subsurface_radius = ({r:g}, {g:g}, {b:g})")
    elif alpha:
        lines += alpha_inputs(alpha)
    lines += ["            }", "        }"]
    return "\n".join(lines)


def write_model_layer(path: Path, materials: list[tuple], displacement: float, comment: str) -> None:
    """materials: (texture hash, maps, fallback intensity[, subsurface[, adaptive intensity[, alpha]]])."""
    blocks = "\n\n".join(material_block(m[0], m[1], displacement, m[2], m[3] if len(m) > 3 else None,
                                        m[4] if len(m) > 4 else None, m[5] if len(m) > 5 else None)
                         for m in materials)
    text = (
        "#usda 1.0\n(\n"
        f'    doc = "{comment}"\n'
        '    upAxis = "Z"\n'
        ")\n\n"
        'over "RootNode"\n{\n    over "Looks"\n    {\n'
        f"{blocks}\n"
        "    }\n}\n"
    )
    atomic_write(path, text)


def write_mod_root(mod_dir: Path, exclude: set[str] | None = None) -> list[str]:
    """Rewrite mod.usda listing every model layer except the ``exclude`` stems."""
    layers = sorted(
        p.relative_to(mod_dir).as_posix()
        for p in (mod_dir / "models").glob("*.usda")
        if p.stem not in (exclude or set())
    )
    sublayers = ",\n".join(f"        @./{layer}@" for layer in layers)
    text = (
        "#usda 1.0\n(\n"
        "    customLayerData = {\n"
        f'        string lightspeed_game_name = "{GAME_NAME}"\n'
        '        string lightspeed_layer_type = "replacement"\n'
        "    }\n"
        '    doc = "Generated by Remix PBR AI (rpai). Edits are overwritten on the next publish."\n'
        "    metersPerUnit = 0.01\n"
        f"    subLayers = [\n{sublayers}\n    ]\n"
        "    timeCodesPerSecond = 24\n"
        '    upAxis = "Z"\n'
        ")\n"
    )
    atomic_write(mod_dir / "mod.usda", text)
    return layers
