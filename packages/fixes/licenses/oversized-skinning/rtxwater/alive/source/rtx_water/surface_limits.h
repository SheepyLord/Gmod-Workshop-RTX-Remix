// SPDX-License-Identifier: GPL-2.0-only
#pragma once
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>

namespace SurfaceLimits {
constexpr int Planes = 192, Faces = 6144, VerticesPerFace = 128;
// Tiles and candidates cover a map's whole sea (gm_thermae: 352,240 tiles on two planes); full tiles
// are neither clipped nor masked, so the clip, mask and output budgets count the water's edges only.
constexpr size_t InputVertices = 75000, Tiles = 1048576, CandidateTiles = 4194304, OutputVertices = 1048576;
constexpr size_t ClipSteps = 64 * 1024 * 1024, MaskSteps = 256 * 1024 * 1024;
constexpr size_t GhostSteps = 64 * 1024 * 1024;
constexpr int PiecesPerTile = 32;
constexpr double Coordinate = 65536.0;
inline bool InRange(double value, double low, double high) {
    // The renderer is compiled with /fp:fast. Reject NaNs and infinities by their bits first.
    uint64_t bits;
    std::memcpy(&bits, &value, sizeof(bits));
    return ((bits >> 52) & 0x7ff) != 0x7ff && value >= low && value <= high;
}
inline bool Spend(size_t& left, size_t cost) {
    if (cost > left) return false;
    left -= cost;
    return true;
}
struct Bounds { int x0, y0, x1, y1; };
inline bool TileBounds(double x0, double y0, double x1, double y1, Bounds& out, size_t& visits) {
    if (!InRange(x0, -Coordinate, Coordinate) || !InRange(y0, -Coordinate, Coordinate) ||
        !InRange(x1, x0, Coordinate) || !InRange(y1, y0, Coordinate)) return false;
    out = {static_cast<int>(std::floor(x0 / 64)), static_cast<int>(std::floor(y0 / 64)),
           static_cast<int>(std::floor((x1 - 0.0001) / 64)), static_cast<int>(std::floor((y1 - 0.0001) / 64))};
    const size_t nx = out.x1 >= out.x0 ? static_cast<size_t>(out.x1 - out.x0 + 1) : 0;
    const size_t ny = out.y1 >= out.y0 ? static_cast<size_t>(out.y1 - out.y0 + 1) : 0;
    return !ny || (nx <= visits / ny && Spend(visits, nx * ny));
}
}

