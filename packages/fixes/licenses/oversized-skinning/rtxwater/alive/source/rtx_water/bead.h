// RTX Water: a drop in the air, for spray and for what runs off a body. Round without corners at any
// distance, longer along its way the faster it is, and none right before the eye.
//
// No game or renderer code. test/cardtest.cpp runs it alone.
#pragma once

#include "spray.h"

#include <algorithm>
#include <cmath>
#include <cstdint>

namespace wave {

// How a drop is drawn. Distances in units from the eye.
constexpr float kDropPixels = 2200.0f;       // a radius over its distance, in pixels, about, at 3840 x 2160
constexpr float kDropNone = 22.0f, kDropAll = 32.0f;  // nothing nearer than the first, all of it from the second on
constexpr float kDropLargest = 0.21f;        // radius (4 mm) at most within...
constexpr float kDropLargestTo = 60.0f;      // ...this distance: a larger one is a ball of glass there
constexpr float kDropShutter = 1.0f / 90;    // s: as long as it moves in this time it is drawn...
constexpr float kDropLongest = 2.4f;         // ...but so many times its width at most: a longer clear one looks like a glass bullet
constexpr float kSparkLongest = 6.0f;        // a small fast one is a line of light instead: white water, so many times its width...
constexpr float kClearStretch = 1.79256201f, kSparkStretch = 3.30192733f;  // the stretch (bead) that gives these two: its
                                             // width shrinks with the root of it, so their power of 2/3
constexpr float kSparkPixels = 3.6f;         // ...as long as its radius is under so many pixels: a thicker white one is a grain of rice
constexpr float kDropStreaks = 110.0f, kDropNoStreaks = 150.0f;  // farther away it is only a little longer than wide

// The share of its thickness water in the air has at this distance.
inline float beforeEye(float distance) { return std::clamp((distance - kDropNone) / (kDropAll - kDropNone), 0.0f, 1.0f); }

// The radius a drop of radius r is drawn with.
inline float dropRadius(float r, float distance) {
	if (r > kDropLargest) r = kDropLargest + (r - kDropLargest) * std::clamp((distance - kDropLargestTo) / 40.0f, 0.0f, 1.0f);
	return std::max(r, distance * 0.00042f) * beforeEye(distance);  // (at least about a pixel wide, or it flickers)
}

// How a drop looks: how much longer than round (bead's stretch), and whether it is a spark, drawn white.
// Near the eye it is as long as it moves while a picture is taken; one that is so small and fast that it
// would be a needle of glass is a line of light. Farther away it is `usual`.
struct DropLook {
	float stretch;
	bool spark;
};
inline DropLook dropLook(float r, float speed, float distance, float usual) {
	const float moves = 1.0f + speed * kDropShutter * 0.5f / std::max(r, 0.01f), far_ = std::clamp((distance - kDropStreaks) / (kDropNoStreaks - kDropStreaks), 0.0f, 1.0f);
	const bool spark = far_ < 0.5f && moves > 1.35f * kClearStretch && r / std::max(distance, 1.0f) * kDropPixels < kSparkPixels;
	const float streak = std::min(moves, spark ? kSparkStretch : kClearStretch);
	return { streak + (usual - streak) * far_, spark };
}

// A small round thing, longer along its way: two poles, and rings of points between them. The points of
// one kind of bead are worked out once.
struct BeadShape {
	static constexpr int kMostRings = 9, kMostAround = 24;
	int rings, around, vertices, indices;
	float up[kMostRings], out[kMostRings];  // a ring's place between the poles
	float cosine[kMostRings][kMostAround], sine[kMostRings][kMostAround];
	uint16_t index[6 * kMostRings * kMostAround];
	BeadShape(int rings_, int around_) : rings(rings_), around(around_), vertices(2 + rings_ * around_), indices(6 * rings_ * around_) {
		constexpr float pi = 3.14159265f;
		for (int i = 0; i < rings; ++i) {
			const float e = -pi * 0.5f + pi * (i + 1) / (rings + 1);
			up[i] = std::sin(e);
			out[i] = std::cos(e);
			for (int j = 0; j < around; ++j) {
				const float t = 2 * pi * (j + 0.5f * ((i + 1) & 1)) / around;
				cosine[i][j] = std::cos(t);
				sine[i][j] = std::sin(t);
			}
		}
		const int last = 1 + rings * around;
		const auto ring = [&](int i, int j) { return 1 + i * around + j % around; };
		uint16_t* o = index;
		// clockwise seen from outside
		for (int j = 0; j < around; ++j) {
			for (int v : { 0, ring(0, j), ring(0, j + 1), last, ring(rings - 1, j + 1), ring(rings - 1, j) }) *o++ = static_cast<uint16_t>(v);
			for (int i = 0; i + 1 < rings; ++i) {
				const int p = ring(i, j), q = ring(i, j + 1), s = ring(i + 1, j), t = ring(i + 1, j + 1);
				for (int v : { p, s, t, p, t, q }) *o++ = static_cast<uint16_t>(v);
			}
		}
	}
};

struct BeadShapes {
	const BeadShape best { 9, 24 }, good { 7, 16 }, finest { 5, 12 }, fine { 3, 8 }, plain { 3, 6 }, least { 1, 4 }, speck { 1, 3 };
	static const BeadShapes& all() {
		static const BeadShapes shapes;
		return shapes;
	}
};
// How many of the finest a picture may still have: only a handful of drops is ever so near, and no script can fill the
// view with them. One for each picture.
struct BeadBudget {
	int best = 48, good = 200, finest = 1200;
	const BeadShapes& shapes = BeadShapes::all();
};
// The bead for a radius of so many pixels: with its corners half a pixel off the circle at most.
inline const BeadShape& beadFor(float pixels, BeadBudget& budget) {
	const BeadShapes& s = budget.shapes;
	if (pixels > 26 && budget.best > 0) return --budget.best, s.best;
	if (pixels > 12 && budget.good > 0) return --budget.good, s.good;
	if (pixels > 7 && budget.finest > 0) return --budget.finest, s.finest;
	return pixels > 4 ? s.fine : (pixels > 2.5f ? s.plain : s.least);
}

// Adds a bead at `at`, a picture ago at `before`, longer along `along` by `stretch` and thinner by its
// root. The alpha of its colour says how clear it is (rtx_water_api.h).
inline void bead(SprayMesh& out, const BeadShape& shape, const float at[3], const float before[3], const float along[3], float r, float stretch, uint32_t color) {
	float a[3] = { 0, 0, 1 }, b[3], d[3];
	const float l = std::sqrt(along[0] * along[0] + along[1] * along[1] + along[2] * along[2]);
	if (l > 1e-5f) for (int k = 0; k < 3; ++k) a[k] = along[k] / l;
	// (two sides across it)
	if (std::fabs(a[2]) < 0.9f) b[0] = a[1], b[1] = -a[0], b[2] = 0;
	else b[0] = 0, b[1] = a[2], b[2] = -a[1];
	const float bl = 1.0f / std::sqrt(b[0] * b[0] + b[1] * b[1] + b[2] * b[2]);
	for (float& v : b) v *= bl;
	d[0] = a[1] * b[2] - a[2] * b[1], d[1] = a[2] * b[0] - a[0] * b[2], d[2] = a[0] * b[1] - a[1] * b[0];
	const float ra = r / std::sqrt(stretch), rs = r * stretch, back[3] = { before[0] - at[0], before[1] - at[1], before[2] - at[2] };
	const uint32_t base = static_cast<uint32_t>(out.vertices.size());
	MeshVertex* v = out.vertices.grow(shape.vertices);
	const auto put = [&](float px, float py, float pz, float nx, float ny, float nz) {
		*v++ = MeshVertex { { px, py, pz }, { nx, ny, nz }, { px * (1.0f / 64.0f), (py + pz) * (1.0f / 64.0f) }, color, {}, { px + back[0], py + back[1], pz + back[2] }, 0 };
	};
	put(at[0] - a[0] * rs, at[1] - a[1] * rs, at[2] - a[2] * rs, -a[0], -a[1], -a[2]);
	for (int i = 0; i < shape.rings; ++i) {
		// the normal of the stretched shape: the same length all round a ring
		const float n1 = shape.up[i] / rs, n2 = shape.out[i] / ra, len = 1.0f / std::sqrt(n1 * n1 + n2 * n2);
		const float along_ = shape.up[i] * rs, tilt = n1 * len, wide = shape.out[i] * ra, side = n2 * len;
		for (int j = 0; j < shape.around; ++j) {
			const float c = shape.cosine[i][j], e = shape.sine[i][j], wx = b[0] * c + d[0] * e, wy = b[1] * c + d[1] * e, wz = b[2] * c + d[2] * e;
			put(at[0] + a[0] * along_ + wx * wide, at[1] + a[1] * along_ + wy * wide, at[2] + a[2] * along_ + wz * wide, a[0] * tilt + wx * side, a[1] * tilt + wy * side, a[2] * tilt + wz * side);
		}
	}
	put(at[0] + a[0] * rs, at[1] + a[1] * rs, at[2] + a[2] * rs, a[0], a[1], a[2]);
	uint32_t* o = out.indices.grow(shape.indices);
	for (int i = 0; i < shape.indices; ++i) o[i] = base + shape.index[i];
}

}  // namespace wave
