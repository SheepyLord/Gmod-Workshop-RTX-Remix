// SPDX-License-Identifier: GPL-2.0-only
#pragma once

#include "engine_line_policy.h"
#include <icvar.h>

namespace EngineLine {
inline constexpr Line Current = FromCvar(CVAR_INTERFACE_VERSION);
static_assert(Current != Line::Unknown, "Unknown SDK CVAR_INTERFACE_VERSION for RTXFixesBinary");
inline constexpr bool IsClassic = Current == Line::Classic;

template<typename T>
constexpr T Select(T x, T classic) { return SelectFor<Current>(x, classic); }

inline constexpr std::size_t MaterialSystemSlots = Select(151u, 147u);
inline constexpr int StudioHdrOffset = Select(0x108, 0x110);
inline constexpr int PoseToWorldOffset = Select(0xE8, 0xF0);
} // namespace EngineLine
