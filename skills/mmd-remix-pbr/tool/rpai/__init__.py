"""Remix PBR AI: generate and upscale PBR textures for RTX Remix replacements.

The pipeline reads a PMX model, finds the Remix texture hashes of its
textures in a running Garry's Mod RTX session, runs AI upscaling and PBR map
generation, and publishes the result as a hot-reloadable Remix mod.
"""

# 0.1.1 (2026-12-02): metallic blurred 0.5 texel at class borders, not 1-2; part of every final map's signature, so
# each sheet recomposes once (the AI stage's cache keeps its own RAW_VERSION).
__version__ = "0.1.1"
