// SPDX-License-Identifier: GPL-2.0-only
#pragma once

#include "patch_group.h"

namespace CullingSites {
using PatchGroup::Locator;

// PatchManager scans executable sections. Ordered rows for the same part are fallbacks.
// Every distinct part of one switch must resolve before its first byte can change.

inline constexpr char CullBoxEntryX[] =
    "48 83 EC 48 0F 10 22 33 C0 48 8D 51 20 41 0F 10 28";
inline constexpr char CullBoxBodyX[] =
    "0F 10 22 33 C0 48 8D 51 20 41 0F 10 28 0F 29 74 24 30";
inline constexpr char BrushBranchX[] =
    "85 F6 75 ? F3 0F 10 15 ? ? ? ? F3 0F 59 51 04 F3 0F 10 05 ? ? ? ?";
inline constexpr char BrushBodyX[] =
    "F3 0F 10 15 ? ? ? ? F3 0F 59 51 04 F3 0F 10 05 ? ? ? ? F3 0F 59 01";
inline constexpr char WorldBranch1X[] =
    "4D 85 F6 7E ? 8B EF 0F 1F 80 ? ? ? ? 48 8B 05 ? ? ? ? 49 8B 0C EC";
inline constexpr char WorldBody1X[] =
    "8B EF 0F 1F 80 ? ? ? ? 48 8B 05 ? ? ? ? 49 8B 0C EC 48 2B 88 E8 00 00 00";
inline constexpr char WorldBranch2X[] =
    "41 85 D1 75 ? F7 45 00 00 02 00 00 75 ? 48 8B 45 ? F3 0F 10 15 ? ? ? ?";
inline constexpr char WorldBody2X[] =
    "48 8B 45 ? F3 0F 10 15 ? ? ? ? F3 0F 10 05 ? ? ? ? F3 0F 10 0D ? ? ? ?";
inline constexpr char CullNodeEntryX[] =
    "48 83 EC 48 80 3D ? ? ? ? 00 48 8B D1 0F 29 74 24 30 0F 29 7C 24 20";
inline constexpr char CullNodeBodyX[] =
    "48 8B D1 0F 29 74 24 30 0F 29 7C 24 20 44 0F 29 44 24 10";
inline constexpr char DrawChains[] =
    "48 83 EC 60 48 89 6C 24 70 41 8B E8";
inline constexpr char DrawChainsLegacy[] =
    "48 83 EC 60 48 89 6C 24 70 41 0F B6 E8";
inline constexpr char DrawChainsBody[] =
    "4C 89 64 24 58 4D 8B E1 4C 89 6C 24 50 4C 89 74 24 48 4C 8B F1";
inline constexpr char ForceNoVis[] =
    "0F B6 81 54 03 00 00 C3";
inline constexpr char ForceNoVisNeighbors[] =
    "C6 81 ? ? ? ? 01 C3 CC CC CC CC CC CC CC CC 0F B6 81 ? ? ? ? C3 CC CC CC CC "
    "CC CC CC CC 8B 81 ? ? ? ? C3";
// The two classic engine box tests agree up to their fifth plane (near or far).
// Start at the entry and include that plane in both signatures.
inline constexpr char CullBoxClassic[] =
    "48 89 5C 24 08 48 89 74 24 10 57 48 83 EC 20 49 8B D8 48 8B FA 48 8B F1 E8 ? "
    "? ? ? 83 F8 02 74 ? 4C 8D 43 14 48 8B D7 48 8B CE E8 ? ? ? ? 83 F8 02 74 ? "
    "4C 8D 43 28 48 8B D7 48 8B CE E8 ? ? ? ? 83 F8 02 74 ? 4C 8D 43 3C 48 8B D7 "
    "48 8B CE E8 ? ? ? ? 83 F8 02 74 ? 4C 8D 43 50";
inline constexpr char CullBoxSkipNearClassic[] =
    "48 89 5C 24 08 48 89 74 24 10 57 48 83 EC 20 49 8B D8 48 8B FA 48 8B F1 E8 ? "
    "? ? ? 83 F8 02 74 ? 4C 8D 43 14 48 8B D7 48 8B CE E8 ? ? ? ? 83 F8 02 74 ? "
    "4C 8D 43 28 48 8B D7 48 8B CE E8 ? ? ? ? 83 F8 02 74 ? 4C 8D 43 3C 48 8B D7 "
    "48 8B CE E8 ? ? ? ? 83 F8 02 74 ? 4C 8D 43 64";
// Four unrolled iterations and the scalar remainder each have their own depth-mode branch.
inline constexpr char BrushBranch1Classic[] =
    "48 8B 42 F0 45 85 ED 75 ? 0F 28 D4 0F 28 C5 F3 0F 59 50 04";
inline constexpr char BrushBranch2Classic[] =
    "C6 84 0D 90 02 00 00 00 45 85 ED 75 ? 0F 28 D4 0F 28 C5 F3 0F 59 50 04";
inline constexpr char BrushBranch3Classic[] =
    "C6 84 0D 91 02 00 00 00 45 85 ED 75 ? 0F 28 D4 0F 28 C5 F3 0F 59 50 04";
inline constexpr char BrushBranch4Classic[] =
    "C6 84 0D 92 02 00 00 00 45 85 ED 75 ? 0F 28 D4 0F 28 C5 F3 0F 59 50 04";
inline constexpr char BrushBranch5Classic[] =
    "48 8B 02 45 85 ED 75 ? 0F 28 D4 0F 28 C5 F3 0F 59 50 04";
inline constexpr char WorldBranch1Classic[] =
    "4C 0F BF 55 48 48 89 5C 24 ? 33 DB 48 8B 88 18 01 00 00 4C 8D 1C D1 4D 85 D2 "
    "7E";
inline constexpr char WorldBranch2Classic[] =
    "41 85 D1 75 ? 41 F7 02 00 02 00 00 75 ? 49 8B 42 04 F3 0F 10 15";
inline constexpr char CullNodeEntryClassic[] =
    "40 53 80 3D ? ? ? ? 00 4D 8B D8 48 8B DA 75 ? 4C 0F BF 52 10";

inline constexpr Locator X[] = {
    {"rtx_patch_frustumcull_engine", "engine.dll", "R_CullBox",
        "current R_CullBox entry", CullBoxEntryX, 0, 0, {0x48, 0x83, 0xEC, 0x48, 0x0F, 0x10, 0x22}, {0x31, 0xC0, 0xC3}},
    {"rtx_patch_frustumcull_engine", "engine.dll", "R_CullBox",
        "stable R_CullBox body", CullBoxBodyX, -4, 8, {0x48, 0x83, 0xEC}, {0x31, 0xC0, 0xC3}},
    {"rtx_patch_brush_backfaces", "engine.dll", "DrawOpaqueBrushModel",
        "current brush backface branch", BrushBranchX, 2, 0, {0x75}, {0xEB}},
    {"rtx_patch_brush_backfaces", "engine.dll", "DrawOpaqueBrushModel",
        "stable brush lighting body", BrushBodyX, -2, 4, {0x75}, {0xEB}},
    {"rtx_patch_world_backfaces1", "engine.dll", "R_DrawLeaf branch 1",
        "current R_DrawLeaf backface branch #1", WorldBranch1X, 3, 0, {0x7E}, {0xEB}},
    {"rtx_patch_world_backfaces1", "engine.dll", "R_DrawLeaf branch 1",
        "stable R_DrawLeaf body after branch #1", WorldBody1X, -2, 4, {0x7E}, {0xEB}},
    {"rtx_patch_world_backfaces2", "engine.dll", "R_DrawLeaf branch 2",
        "current R_DrawLeaf backface branch #2", WorldBranch2X, 12, 0, {0x75}, {0xEB}},
    {"rtx_patch_world_backfaces2", "engine.dll", "R_DrawLeaf branch 2",
        "stable R_DrawLeaf body after branch #2", WorldBody2X, -2, 4, {0x75}, {0xEB}},
    {"rtx_patch_cullnode", "engine.dll", "R_CullNode",
        "current R_CullNode entry", CullNodeEntryX, 0, 0, {0x48, 0x83, 0xEC, 0x48}, {0x31, 0xC0, 0xC3}},
    {"rtx_patch_cullnode", "engine.dll", "R_CullNode",
        "stable R_CullNode body", CullNodeBodyX, -11, 8, {0x48, 0x83, 0xEC}, {0x31, 0xC0, 0xC3}},
    {"rtx_patch_frustumcull_client", "client.dll", "R_CullBox",
        "current R_CullBox entry", CullBoxEntryX, 0, 0, {0x48, 0x83, 0xEC, 0x48, 0x0F, 0x10, 0x22}, {0x31, 0xC0, 0xC3}},
    {"rtx_patch_frustumcull_client", "client.dll", "R_CullBox",
        "stable R_CullBox body", CullBoxBodyX, -4, 8, {0x48, 0x83, 0xEC}, {0x31, 0xC0, 0xC3}},
};

inline constexpr Locator Classic[] = {
    {"rtx_patch_frustumcull_engine", "engine.dll", "R_CullBox",
        "six-plane entry", CullBoxClassic, 0, 0, {0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x74, 0x24, 0x10}, {0x31, 0xC0, 0xC3}},
    {"rtx_patch_frustumcull_engine", "engine.dll", "R_CullBoxSkipNear",
        "five-plane entry", CullBoxSkipNearClassic, 0, 0, {0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x74, 0x24, 0x10}, {0x31, 0xC0, 0xC3}},
    {"rtx_patch_brush_backfaces", "engine.dll", "DrawOpaqueBrushModel branch 1",
        "depth-mode branch", BrushBranch1Classic, 7, 0, {0x75}, {0xEB}},
    {"rtx_patch_brush_backfaces", "engine.dll", "DrawOpaqueBrushModel branch 2",
        "depth-mode branch", BrushBranch2Classic, 11, 0, {0x75}, {0xEB}},
    {"rtx_patch_brush_backfaces", "engine.dll", "DrawOpaqueBrushModel branch 3",
        "depth-mode branch", BrushBranch3Classic, 11, 0, {0x75}, {0xEB}},
    {"rtx_patch_brush_backfaces", "engine.dll", "DrawOpaqueBrushModel branch 4",
        "depth-mode branch", BrushBranch4Classic, 11, 0, {0x75}, {0xEB}},
    {"rtx_patch_brush_backfaces", "engine.dll", "DrawOpaqueBrushModel branch 5",
        "depth-mode branch", BrushBranch5Classic, 6, 0, {0x75}, {0xEB}},
    {"rtx_patch_world_backfaces1", "engine.dll", "R_DrawLeaf branch 1",
        "surface-count test", WorldBranch1Classic, 26, 0, {0x7E}, {0xEB}},
    {"rtx_patch_world_backfaces2", "engine.dll", "R_DrawLeaf branch 2",
        "surface-flags test", WorldBranch2Classic, 12, 0, {0x75}, {0xEB}},
    {"rtx_patch_cullnode", "engine.dll", "R_CullNode",
        "frustum test entry", CullNodeEntryClassic, 0, 0, {0x40, 0x53, 0x80, 0x3D}, {0x31, 0xC0, 0xC3}},
    {"rtx_patch_frustumcull_client", "client.dll", "R_CullBox",
        "six-plane entry", CullBoxClassic, 0, 0, {0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x74, 0x24, 0x10}, {0x31, 0xC0, 0xC3}},
};

inline constexpr Locator Shared[] = {
    {"rtx_patch_skip_world_draw", "engine.dll", "Shader_DrawChains",
        "current 32-bit draw-mode parameter", DrawChains, -2, 0, {0x40, 0x53, 0x48, 0x83, 0xEC, 0x60}, {0xC3}},
    {"rtx_patch_skip_world_draw", "engine.dll", "Shader_DrawChains",
        "legacy 8-bit draw-mode parameter", DrawChainsLegacy, -2, 0, {0x40, 0x53, 0x48, 0x83, 0xEC, 0x60}, {0xC3}},
    {"rtx_patch_skip_world_draw", "engine.dll", "Shader_DrawChains",
        "stable Shader_DrawChains body", DrawChainsBody, -15, 8, {0x40, 0x53, 0x48, 0x83, 0xEC, 0x60}, {0xC3}},
    {"rtx_patch_forcenovis", "client.dll", "CViewRender::ShouldForceNoVis",
        "current ShouldForceNoVis getter", ForceNoVis, 0, 0, {0x0F, 0xB6, 0x81}, {0xB0, 0x01, 0xC3}},
    {"rtx_patch_forcenovis", "client.dll", "CViewRender::ShouldForceNoVis",
        "stable ShouldForceNoVis accessor neighborhood", ForceNoVisNeighbors, 16, 0, {0x0F, 0xB6, 0x81}, {0xB0, 0x01, 0xC3}},
};

} // namespace CullingSites
