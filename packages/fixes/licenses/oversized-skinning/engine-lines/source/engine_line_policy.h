// SPDX-License-Identifier: GPL-2.0-only
#pragma once

#include <cstddef>
#include <string_view>

namespace EngineLine {
enum class Line { Unknown, X, Classic };

constexpr Line FromCvar(std::string_view version) {
    if (version == "VEngineCvar007") return Line::X;
    if (version == "VEngineCvar004") return Line::Classic;
    return Line::Unknown;
}

template<Line line, typename T>
constexpr T SelectFor(T x, T classic) {
    static_assert(line == Line::X || line == Line::Classic, "unsupported engine line");
    if constexpr (line == Line::Classic) return classic;
    return x;
}

// The first non-code pointer ends the vtable. Read one more than the expected
// count so a longer table cannot masquerade as the expected one.
template<typename Pointer, typename IsCode>
constexpr std::size_t CountCodePointers(const Pointer* table, std::size_t available, IsCode isCode) {
    std::size_t count = 0;
    while (count < available && isCode(table[count])) ++count;
    return count;
}
} // namespace EngineLine
