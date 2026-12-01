#pragma once

#include <cstdint>

namespace HookEntry {

inline constexpr char SkinAndLightingX64[] = "48 89 5C 24 ? 48 89 54 24 ? 48 89 4C 24 ? 55 56";
inline constexpr char EarlierSkinAndLightingX64[] = "48 89 54 24 ? 48 89 4C 24 ? 55 56";

enum class Unwind { Optional, Required };

// A zero begin means there is no unwind record covering the match, as for an x64 leaf.
constexpr bool Allows(std::uintptr_t address, std::uintptr_t begin, Unwind unwind = Unwind::Optional)
{
    if (address == 0)
        return false;
    return begin ? address == begin : unwind == Unwind::Optional;
}

} // namespace HookEntry
