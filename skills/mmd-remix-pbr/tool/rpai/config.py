"""Paths and defaults.

Runtime data (venv, model weights, work files) lives in ``RPAI_HOME``
(default ``%USERPROFILE%\\.rpai``) rather than beside the code: PyTorch's
DLLs fail to load from long paths (WinError 206), and work files are large.
"""

from __future__ import annotations

import difflib
import json
import math
import os
import re
from dataclasses import dataclass, field, replace
from pathlib import Path

from .classify import CLASS_KEYS, CLASSES

HOME = Path(os.environ.get("RPAI_HOME", Path.home() / ".rpai"))
MODELS = HOME / "models"
WORK = HOME / "work"

REMIX_TOOLKIT = Path(os.environ.get("RPAI_REMIX_TOOLKIT", r"C:\Program Files\NVIDIA Corporation\RTX Remix"))
NVTT_CANDIDATES = [
    REMIX_TOOLKIT / "exts" / "omni.flux.resources" / "deps" / "tools" / "nvtt" / "nvtt_export.exe",
    REMIX_TOOLKIT / "exts" / "lightspeed.trex.app.resources" / "deps" / "tools" / "nvtt" / "nvtt_export.exe",
]

# PBRify_Remix (Kim2091, CC0). NVIDIA's ComfyUI Remix workflow chains these:
# upscale first, then the 1x normal / roughness / height generators.
UPSCALERS = {
    "v4": MODELS / "pbrify" / "4x-PBRify-UpscalerV4.safetensors",
    "span": MODELS / "pbrify" / "4x-PBRify_UpscalerSPANV4.pth",
}
NORMAL_MODEL = MODELS / "pbrify" / "1x-PBRify_NormalV3.pth"
ROUGHNESS_MODEL = MODELS / "pbrify" / "1x-PBRify_RoughnessV2.pth"
HEIGHT_MODEL = MODELS / "pbrify" / "1x-PBRify_Height.pth"


def emission_multiplier(value: str | float) -> float:
    """A publish-time multiplier; reject NaN/infinity as well as negative levels."""
    number = float(value)
    if not math.isfinite(number) or number < 0:
        raise ValueError("emission multiplier must be finite and non-negative")
    return number


# What a sheet's entry in "textures" and a rule in "regions" may hold (tool README); see check_settings.
TEXTURE_KEYS = ("max_size", "presets", "albedo_source", "normal_map", "normal_convention", "rough_map", "metal_map",
                "pattern_map", "ai_detail", "alpha")
REGION_KEYS = ("texture", "within", "class", "rect", "hue", "sat", "val", "islands", "box", "mask", "open")


class SettingsError(ValueError):
    """A settings file holds a name rpai does not know. The message lists every such name in the file."""


def check_settings(data: dict, path: Path) -> None:
    """Refuse a settings file with a key, class or setting that nothing in rpai reads.

    Such a name used to be passed over in silence: after a slip of the hand, or with a preset written for a newer
    rpai, the material stayed as it was, and a mistyped colour range made a region rule take every texel of its
    classes. "doc" and any key that starts with an underscore are notes for people.
    """
    problems = []

    def check(names, known, where: str, what: str, notes: bool = False) -> None:
        for name in names:
            if isinstance(name, str) and (name in known or notes and (name == "doc" or name.startswith("_"))):
                continue
            nearest = difflib.get_close_matches(str(name), known, n=1, cutoff=0.0)[0]
            problems.append(f'{where}unknown {what} "{name}"; the nearest known one is "{nearest}"')

    def is_object(value, where: str) -> bool:
        if not isinstance(value, dict):
            problems.append(f"{where}an object is expected")
        return isinstance(value, dict)

    def check_classes(presets, where: str) -> None:
        for cls, params in presets.items() if is_object(presets, f"{where}presets: ") else ():
            if cls not in CLASSES:
                check([cls], CLASSES, where, "class")
            elif is_object(params, f'{where}class "{cls}": '):
                check(params, CLASS_KEYS, f'{where}class "{cls}": ', "key", notes=True)

    if is_object(data, ""):
        check(data, [*Settings.__dataclass_fields__, "include"], "", "setting", notes=True)
        presets = data.get("presets", {})
        if isinstance(presets, dict) and is_object(presets.get("_materials", {}), "_materials: "):
            pins = presets.get("_materials", {})  # the class pins, for the whole model only
            check(pins.values(), CLASSES, "_materials: ", "class")
            problems.extend(f'_materials: "{index}" is not a material index' for index in pins if not index.isdigit())
            presets = {cls: params for cls, params in presets.items() if cls != "_materials"}
        check_classes(presets, "")
        textures = data.get("textures", {})
        for sheet, override in textures.items() if is_object(textures, "textures: ") else ():
            if is_object(override, f'texture "{sheet}": '):
                check(override, TEXTURE_KEYS, f'texture "{sheet}": ', "setting", notes=True)
                check_classes(override.get("presets", {}), f'texture "{sheet}": ')
        for number, rule in enumerate(data.get("regions", []), 1):
            if is_object(rule, f"region rule {number}: "):
                where = f'region rule {number} ({rule.get("texture", "no texture")}): '
                check(rule, REGION_KEYS, where, "key", notes=True)
                check([rule["class"]] if "class" in rule else [], CLASSES, where, "class")
                check(rule.get("within", []), CLASSES, f"{where}within: ", "class")
                problems.extend(f'{where}it has no "{key}"' for key in ("texture", "class") if key not in rule)
    if problems:
        raise SettingsError(f"{path}\n  " + "\n  ".join(problems))


@dataclass
class Settings:
    mod_name: str = "ai_pbr"
    max_size: int = 4096  # long side of generated maps; Model Hotloader caps game textures at 4096
    upscaler: str = "v4"
    height: bool = False  # PBRify's height model needs delit input; off unless asked for
    displacement: float = 0.0  # Remix displace_in; only used with height maps
    # Multiplies every class's emissive weight at publish time, so emission can
    # be re-levelled in game without regenerating any map.
    emissive_intensity: float = 1.0
    # Ratio to the fallback USD intensity, per unit of adapted scene luminance. 25 = 4.5 / 0.18:
    # 4.5x the old eye level at exposure 1, tuned in game on Robin (C-16, ADR 0069) so the eye
    # whites sit near the cheek by day and below it at night. Publish-only (also for cached maps);
    # 0 writes an explicit opt-out.
    emissive_adaptive_intensity: float = 25.0
    tile: int = 512
    presets: dict = field(default_factory=dict)  # class name -> overrides of classify.CLASSES
    # Per texture (source file name or sha16 key), TEXTURE_KEYS: "max_size" (N or "source"), "presets" (class keys
    # for that sheet alone), "albedo_source" (a recoloured copy used and published as the albedo), "normal_map",
    # "rough_map" and "metal_map" (maps used as made), "normal_convention", "pattern_map", "ai_detail", "alpha".
    # Model Hotloader caps game textures at 4096; Firefly's fishnet stockings
    # sheet is 11059x8847 and its mesh lines blur at 4096, so it opts out.
    textures: dict = field(default_factory=dict)
    # Colour-keyed reclassification inside a texture; see uvmask.apply_regions.
    regions: list = field(default_factory=list)
    # UV morphs (by name; a group morph counts for the UV morphs it holds) whose switched triangles are
    # also rasterised at their morphed UVs: an outfit switched by sliding UVs across an atlas (pmx.with_uv_morphs).
    uv_morphs: list = field(default_factory=list)

    @classmethod
    def load(cls, paths: list[Path]) -> "Settings":
        settings = cls()
        for path in paths:
            settings.merge_file(Path(path))
        return settings

    def merge_file(self, path: Path) -> None:
        """Merge a settings file; its ``include`` list (relative paths) is merged first."""
        data = json.loads(path.read_text(encoding="utf-8"))
        check_settings(data, path)
        for included in data.get("include", []):
            self.merge_file((path.parent / included).resolve())
        for key, value in data.items():
            if key in ("presets", "textures"):
                for name, params in value.items():
                    getattr(self, key).setdefault(name, {}).update(params)
            elif key == "regions":
                self.regions.extend(value)
            elif key in self.__dataclass_fields__:
                setattr(self, key, value)

    def for_texture(self, key: str, name: str, source_size: tuple[int, int]) -> "Settings":
        """These settings with one texture's own overrides applied: its size cap and class presets.

        ``"textures": {"Body.png": {"presets": {"skin": {...}}}}`` changes a class on that sheet
        only; Guinaifen's skin class also covers her neck on the cloth atlas, which must not get the
        body sheet's relief strength or scattering.
        """
        override = self.textures.get(name) or self.textures.get(key) or {}
        max_size = override.get("max_size", self.max_size)
        if max_size == "source":
            max_size = max(source_size)
        changes = {}
        if max_size != self.max_size:
            changes["max_size"] = int(max_size)
        if override.get("presets"):
            merged = {cls: dict(params) for cls, params in self.presets.items()}
            for cls, params in override["presets"].items():
                merged.setdefault(cls, {}).update(params)
            changes["presets"] = merged
        return replace(self, **changes) if changes else self


TOOL = Path(__file__).resolve().parents[1]


def model_presets(key: str) -> Path:
    """Per-model settings (class pins, style) merged automatically when present."""
    return TOOL / "presets" / "models" / f"{key}.json"


def nvtt_path() -> Path:
    for candidate in NVTT_CANDIDATES:
        if candidate.exists():
            return candidate
    raise FileNotFoundError(
        "nvtt_export.exe not found. It ships with the RTX Remix Toolkit; set RPAI_REMIX_TOOLKIT to its folder."
    )


def _model_names():
    """The skill's naming rule (scripts/model_names.py), loaded by path: rpai is not a package of scripts/."""
    import importlib.util

    path = TOOL.parent / "scripts" / "model_names.py"
    spec = importlib.util.spec_from_file_location("rpai_model_names", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


_NAMES = None
# The PMX editor's default English name ("New MMD Model") says nothing about the character.
_GENERIC_WORDS = {"new", "model"}


def model_key(asset_id: str, english_name: str) -> str:
    """The model's key: its English name without the naming rule's tags (model_names.strip), as a slug, then
    the asset id's first 8 characters: a rating tag after the name is dropped (robin_f9c3e4b4), and the
    PMX editor's default English name, New MMD Model, gives model_1c2ed2fc."""
    global _NAMES
    if _NAMES is None:
        _NAMES = _model_names()
    slug = re.sub(r"[^a-z0-9]+", "_", _NAMES.strip(english_name)).strip("_")[:32]
    if set(slug.split("_")) <= _GENERIC_WORDS:
        slug = ""
    return f"{slug or 'model'}_{asset_id[:8]}"


def legacy_model_key(asset_id: str, english_name: str) -> str:
    """The key before 2026-11-17, which kept the English name's tags (a rating or format word, a
    version). The CLI moves a work folder under it to model_key's, still reads a preset named after it and
    replaces its published layer at the next publish."""
    slug = re.sub(r"[^a-z0-9]+", "_", english_name.lower()).strip("_")[:32]
    return f"{slug or 'model'}_{asset_id[:8]}"
