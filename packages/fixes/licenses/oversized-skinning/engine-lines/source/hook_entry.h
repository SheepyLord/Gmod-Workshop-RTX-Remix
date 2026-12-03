// SPDX-License-Identifier: GPL-2.0-only
#pragma once

#include <cstdint>

namespace HookEntry {

inline constexpr char SkinAndLightingX64[] = "48 89 5C 24 ? 48 89 54 24 ? 48 89 4C 24 ? 55 56";
inline constexpr char EarlierSkinAndLightingX64[] = "48 89 54 24 ? 48 89 4C 24 ? 55 56";

// Studio renderer entries. The flex pattern includes the studio-header displacement
// and the call to GetFatVertexData at +0x25, which the hook reuses.
inline constexpr char DrawGroupHWSkin_signX[] =
    "40 55 53 56 57 41 54 41 55 41 56 41 57 48 8D AC 24 A8 FD FF FF";
inline constexpr char DrawGroupHWSkin_signClassic[] =
    "48 89 5C 24 08 48 89 74 24 10 48 89 7C 24 18 55 41 54 41 55 41 56 "
    "41 57 48 8D AC 24 C0 FD FF FF 48 81 EC 40 03 00 00";
inline constexpr char ProcessFlexedMesh_signX[] =
    "48 89 5C 24 18 48 89 74 24 20 57 48 83 EC 20 "
    "48 8B C2 49 63 F1 48 8B 91 08 01 00 00 48 8B F9 "
    "48 8B C8 49 8B D8 E8 ? ? ? ? 48 85 C0";
inline constexpr char ProcessFlexedMesh_signClassic[] =
    "48 89 5C 24 18 48 89 74 24 20 57 48 83 EC 20 "
    "48 8B C2 49 63 F1 48 8B 91 10 01 00 00 48 8B F9 "
    "48 8B C8 49 8B D8 E8 ? ? ? ? 48 85 C0";
inline constexpr char DrawEyeball_signX[] =
    "40 55 53 56 57 41 54 41 55 41 56 41 57 48 8D AC 24 58 FC FF FF 48 81 EC A8 04 00 00";
inline constexpr char DrawEyeball_signClassic[] =
    "4C 89 4C 24 20 4C 89 44 24 18 48 89 54 24 10 48 89 4C 24 08 55 53 56 57 "
    "41 54 41 55 41 56 41 57 48 8D AC 24 88 FC FF FF 48 81 EC 78 04 00 00";
inline constexpr char R_StudioDrawDynamicMesh_signX[] = "40 55 53 57 41 54 41 55 41 56 41 57";
inline constexpr char R_StudioDrawDynamicMesh_signClassic[] =
    "4C 89 44 24 18 55 53 56 41 54 41 55 41 56 41 57 48 8D AC 24 A0 FD FF FF 48 81 EC 60 03 00 00";

// ComputeVertexSpec's BLENDINDICES declaration. Classic has an extra REX prefix.
inline constexpr char blendIndicesTypeSigX[] = "66 C7 44 C7 05 00 02 88 54 C7 07 C6 44 C7 04 04";
inline constexpr char blendIndicesTypeSigClassic[] = "66 C7 44 C2 05 00 02 40 88 74 C2 07 C6 44 C2 04 04";

inline constexpr char mdlCacheFlushAllSignatureX[] =
    "48 89 5C 24 08 48 89 6C 24 10 48 89 74 24 18 48 89 7C 24 20 "
    "41 56 48 83 EC 20 0F B7 59 50 8B F2 48 8B F9 41 BE FF FF 00 00";
inline constexpr char mdlCacheFlushAllSignatureClassic[] =
    "48 89 5C 24 08 48 89 6C 24 10 48 89 74 24 18 48 89 7C 24 20 "
    "41 56 48 83 EC 20 0F B7 59 58 8B EA 48 8B F1 41 BE FF FF 00 00";
inline constexpr char queuedLoaderAddJobSignatureX[] =
    "40 56 57 48 81 EC A8 02 00 00 48 8B 05 ? ? ? ? "
    "48 33 C4 48 89 84 24 80 02 00 00 80 79 09 00 48 8B FA 48 8B F1";
inline constexpr char queuedLoaderAddJobSignatureClassic[] =
    "40 56 57 48 81 EC 88 02 00 00 80 79 11 00 48 8B FA 48 8B F1 "
    "74 ? 80 79 14 00 74 ? 80 79 12 00 75 ? 48 8B 12 48 8D 0D";

// Checked at the VFileSystem022 slot. Only the address of the classic async
// routine's RIP-relative global varies between public and dev.
inline constexpr char expectedGetSearchPathPrologueX[] = "40 55 53 56 57 41 54 41 55 41 56 48 8D AC 24 00";
inline constexpr char expectedGetSearchPathPrologueClassic[] = "48 8B C4 4C 89 48 20 55 56 57 41 54 41 56 48 8D";
inline constexpr char expectedOpenExPrologueX[] = "40 53 55 56 57 41 56 41";
inline constexpr char expectedOpenExPrologueClassic[] = "48 89 5C 24 08 48 89 6C 24 18 48 89 54 24 10 56";
inline constexpr char expectedAsyncReadMultipleCreditAllocPrologueX[] = "40 53 56 41 55 48 83 EC 40 48 8B F1 41 8B D8";
inline constexpr char expectedAsyncReadMultipleCreditAllocPrologueClassic[] =
    "40 53 56 41 55 48 83 EC 50 48 8B 05 ? ? ? ? 48 8B F1 4C 8B 48 78";

enum class Unwind { Optional, Required };

// A secondary .pdata fragment has its own BeginAddress. AMD64 represents it
// either by an indirect RUNTIME_FUNCTION (low RVA bit) or UNW_FLAG_CHAININFO
// in the high five bits of the first UNWIND_INFO byte.
template<class ReadHeader>
bool IsPrimaryUnwind(std::uint32_t unwindRva, ReadHeader readHeader) {
    if (unwindRva == 0 || (unwindRva & 1u) != 0)
        return false;
    std::uint8_t versionAndFlags = 0;
    return readHeader(unwindRva, versionAndFlags) && (versionAndFlags & 0x20u) == 0;
}

// A zero begin means there is no unwind record covering the match, as for an x64 leaf.
constexpr bool Allows(std::uintptr_t address, std::uintptr_t begin, Unwind unwind = Unwind::Optional)
{
    if (address == 0)
        return false;
    return begin ? address == begin : unwind == Unwind::Optional;
}

} // namespace HookEntry
