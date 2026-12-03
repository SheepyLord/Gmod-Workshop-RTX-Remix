// SPDX-License-Identifier: GPL-2.0-only
#pragma once
#include "surface_limits.h"

namespace WaterMatrix {
// client.dll makes an 80-byte userdata. The typed pointer refers to the four
// consecutive 16-byte rows stored immediately after its 16-byte wrapper.
template<class Matrix34>
bool Read(const void* userdata, size_t bytes, Matrix34& result) {
    if (!userdata || bytes != 80) return false;
    const auto* raw = static_cast<const unsigned char*>(userdata);
    const void* payload = nullptr;
    std::memcpy(&payload, raw, sizeof(payload));
    if (raw[8] != 29 || payload != raw + 16) return false;
    Matrix34 candidate{};
    static_assert(sizeof(candidate.m) == 48);
    std::memcpy(candidate.m, raw + 16, sizeof(candidate.m));
    for (const auto& row : candidate.m)
        for (float value : row)
            if (!SurfaceLimits::InRange(value, -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate)) return false;
    result = candidate;
    return true;
}
}

