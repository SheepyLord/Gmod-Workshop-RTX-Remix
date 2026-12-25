// RTX Water: waves too short for the simulation's cells (see fineband.h).

#include "fineband.h"

#include <immintrin.h>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace wave {
namespace {

// The vertical-derivative filter for 2-unit cells; tap (a, b) stands for all its mirror images.
// Together with a spring of 1/s^2 its response is within 8 % below and 12 % above deep water's
// from 5 to 24 units of wavelength, 0.78 of it at 32 and 0.56 at 48: the push holds little that
// is longer. The fit had a hole where neighbours go up and down in turn both ways: nothing pushed such a pattern back,
// and it stood for half a minute, a lattice of light on the floor of a pool. 0.8 ((1 - cos x) / 2)^2 ((1 - cos y) / 2)^2
// is added for it (x, y: the wave's turn from cell to cell), which leaves all waves of 5 units and more as they were.
struct KernelTap {
	int a, b;
	float w;
};
constexpr KernelTap kKernel[] = {
	{ 0, 0, +9.124172e-01f }, { 1, 0, -4.479285e-02f }, { 1, 1, -9.665750e-02f }, { 2, 0, -6.736701e-02f },
	{ 2, 1, -1.294902e-02f }, { 2, 2, +3.728095e-02f }, { 3, 0, +3.792769e-02f }, { 3, 1, +1.257257e-02f },
	{ 3, 2, -2.274042e-02f }, { 3, 3, -2.994237e-03f }, { 4, 0, -2.249029e-02f }, { 4, 1, -1.331967e-02f },
	{ 4, 2, +1.931125e-03f },
};

constexpr int kOrg = 8;                    // where cell 0 lies in a pad row: whole vectors
constexpr int kStride = kF + 2 * kOrg;     // values from one pad row to the next
constexpr int kRows = kF + 2 * kFineR;
constexpr float kDepth = 3.0f;             // units: short waves feel nothing of what a body presses deeper down
constexpr float kSteep = 0.20f;            // square of the slope above which they break

struct Tap {
	int at;
	float w;
};
const std::vector<Tap>& taps() {
	static const std::vector<Tap> all = [] {
		std::vector<Tap> out;
		for (const KernelTap& t : kKernel)
			for (int y = -kFineR; y <= kFineR; ++y)
				for (int x = -kFineR; x <= kFineR; ++x) {
					const int a = std::abs(x), b = std::abs(y);
					if (std::max(a, b) == t.a && std::min(a, b) == t.b) out.push_back({ y * kStride + x, t.w });
				}
		return out;
	}();
	return all;
}

void convolveVector(const float* pad, const Tap* k, size_t nk, float* vd) {
	for (int y = 0; y < kF; y += 2)
		for (int x = 0; x < kF; x += 32) {
			__m256 a[8];
			for (__m256& v : a) v = _mm256_setzero_ps();
			const float* org = pad + (y + kFineR) * kStride + kOrg + x;
			for (size_t i = 0; i < nk; ++i) {
				const float* s = org + k[i].at;
				const __m256 w = _mm256_broadcast_ss(&k[i].w);
				for (int q = 0; q < 4; ++q) {
					a[q] = _mm256_fmadd_ps(w, _mm256_loadu_ps(s + 8 * q), a[q]);
					a[q + 4] = _mm256_fmadd_ps(w, _mm256_loadu_ps(s + kStride + 8 * q), a[q + 4]);
				}
			}
			for (int q = 0; q < 4; ++q) {
				_mm256_store_ps(vd + y * kF + x + 8 * q, a[q]);
				_mm256_store_ps(vd + (y + 1) * kF + x + 8 * q, a[q + 4]);
			}
		}
	_mm256_zeroupper();
}
void convolvePlain(const float* pad, const Tap* k, size_t nk, float* vd) {
	for (int y = 0; y < kF; ++y)
		for (int x = 0; x < kF; x += 16) {
			__m128 a[4] = { _mm_setzero_ps(), _mm_setzero_ps(), _mm_setzero_ps(), _mm_setzero_ps() };
			const float* org = pad + (y + kFineR) * kStride + kOrg + x;
			for (size_t i = 0; i < nk; ++i) {
				const float* s = org + k[i].at;
				const __m128 w = _mm_set1_ps(k[i].w);
				for (int q = 0; q < 4; ++q) a[q] = _mm_add_ps(a[q], _mm_mul_ps(w, _mm_loadu_ps(s + 4 * q)));
			}
			for (int q = 0; q < 4; ++q) _mm_store_ps(vd + y * kF + x + 4 * q, a[q]);
		}
}

alignas(64) const float kZero[kFineCells] = {};

// Between every two values of a row one more (Catmull-Rom's midpoint), n values in, 2 n out.
void doubled(const float* in, int n, int step, float* out, int outStep) {
	const auto at = [&](int i) { return i < 0 || i >= n ? 0.0f : in[i * step]; };
	for (int i = 0; i < n; ++i) {
		out[2 * i * outStep] = in[i * step];
		out[(2 * i + 1) * outStep] = (9.0f * (at(i) + at(i + 1)) - (at(i - 1) + at(i + 2))) * (1.0f / 16.0f);
	}
}

}  // namespace

void FineTile::clear() {
	std::memset(surface, 0, sizeof surface);
	std::memset(push, 0, sizeof push);
	std::memset(kick, 0, sizeof kick);
	quiet = 0;
	pushed = kicked = stirred = young = false;
	amp = calm = 0;
}

void keepWet(FineTile& t, const float* water) {
	for (int y = 0; y < kF; ++y) {
		const float* m = water + (y >> 1) * kN;
		for (int x = 0; x < kF; ++x) {
			t.push[y * kF + x] *= m[x >> 1];
			t.kick[y * kF + x] *= m[x >> 1];
		}
	}
}

void stepFine(const FineTile* const around[9], const float* water, const FineStep& s, FineTile& t, float edge[9]) {
	alignas(64) float pad[kRows * kStride];  // h + push over the tile and kFineR cells around it
	alignas(64) float vel[kRows * kStride];  // h - hp over it and one cell around it
	alignas(64) float vd[kFineCells];
	for (int py = 0; py < kRows; ++py) {
		const int cy = py - kFineR, dy = cy < 0 ? 0 : (cy >= kF ? 2 : 1), row = (cy - (dy - 1) * kF) * kF;
		for (int dx = 0; dx < 3; ++dx) {
			const FineTile* f = around[dy * 3 + dx];
			const int n = dx == 1 ? kF : kOrg, from = dx == 0 ? kF - kOrg : 0, to = py * kStride + (dx == 0 ? 0 : (dx == 1 ? kOrg : kOrg + kF));
			if (!f) {
				std::memset(pad + to, 0, sizeof(float) * n);
				std::memset(vel + to, 0, sizeof(float) * n);
				continue;
			}
			const float *h = f->h + row + from, *q = f->hp + row + from, *p = (f->pushed ? f->push : kZero) + row + from;
			for (int x = 0; x < n; ++x) {
				pad[to + x] = h[x] + p[x];
				vel[to + x] = h[x] - q[x];
			}
			if (f->kicked)
				for (int x = 0; x < n; ++x) pad[to + x] += f->kick[row + from + x];
		}
	}
	const std::vector<Tap>& k = taps();
	if (vectorCode()) convolveVector(pad, k.data(), k.size(), vd);
	else convolvePlain(pad, k.data(), k.size(), vd);

	float most = 0;
	for (int y = 0; y < kF; ++y) {
		const float *p = pad + (y + kFineR) * kStride + kOrg, *v = vel + (y + kFineR) * kStride + kOrg, *h = t.h + y * kF, *d = vd + y * kF, *w = t.push + y * kF;
		float* o = t.next + y * kF;
		float top = 0;
		for (int x = 0; x < kF; ++x) {
			const float gx = p[x + 1] - p[x - 1], gy = p[x + kStride] - p[x - kStride];  // over four units
			const float over = (gx * gx + gy * gy) * (1.0f / 16.0f) - kSteep, broken = std::min(std::max(over * 3.0f, 0.0f), 0.5f);
			const float curved = v[x - 1] + v[x + 1] + v[x - kStride] + v[x + kStride] - 4.0f * v[x];
			const float n = h[x] + (v[x] + s.cv * curved) * s.c2 * (1.0f - broken) - s.cg * d[x] - s.cs * p[x];
			o[x] = n;
		}
		if (water) {
			const float* m = water + (y >> 1) * kN;
			for (int x = 0; x < kF; ++x) o[x] *= m[x >> 1];
		}
		if (s.keep < 1.0f)
			for (int x = 0; x < kF; ++x) o[x] = (o[x] + w[x]) * s.keep - w[x];
		if (t.pushed)
			for (int x = 0; x < kF; ++x) top = std::max(top, std::fabs(o[x] + w[x]));
		else
			for (int x = 0; x < kF; ++x) top = std::max(top, std::fabs(o[x]));
		most = std::max(most, top);
	}
	t.amp = most;
	for (int n = 0; n < 9; ++n) edge[n] = 0;
	if (most <= 0) return;
	const auto look = [&](int n, int x0, int x1, int y0, int y1) {
		for (int y = y0; y < y1; ++y)
			for (int x = x0; x < x1; ++x) edge[n] = std::max(edge[n], std::fabs(t.next[y * kF + x] + (t.pushed ? t.push[y * kF + x] : 0.0f)));
	};
	constexpr int R = kFineR;
	look(0, 0, R, 0, R); look(1, 0, kF, 0, R); look(2, kF - R, kF, 0, R);
	look(3, 0, R, 0, kF); look(5, kF - R, kF, 0, kF);
	look(6, 0, R, kF - R, kF); look(7, 0, kF, kF - R, kF); look(8, kF - R, kF, kF - R, kF);
}

float finePush(const float* depth, int w, int h, float strength, std::vector<float>& out) {
	const int sw = 2 * w, sh = 2 * h;
	const size_t samples = static_cast<size_t>(sw) * sh, cells = static_cast<size_t>(w) * h;
	static thread_local std::vector<float> d, c, t, u;
	d.resize(samples);
	for (size_t i = 0; i < samples; ++i) d[i] = depth[i] * kDepth / (depth[i] + kDepth);
	// what the first grid makes of it: the mean of each cell's samples, blurred over a cell
	c.assign(cells, 0.0f);
	t.assign(cells, 0.0f);
	for (int j = 0; j < h; ++j)
		for (int i = 0; i < w; ++i) {
			const float* a = d.data() + static_cast<size_t>(2 * j) * sw + 2 * i;
			c[static_cast<size_t>(j) * w + i] = 0.25f * (a[0] + a[1] + a[sw] + a[sw + 1]);
		}
	for (int j = 0; j < h; ++j)
		for (int i = 0; i < w; ++i) {
			const float* a = c.data() + static_cast<size_t>(j) * w + i;
			t[static_cast<size_t>(j) * w + i] = 0.25f * ((i ? a[-1] : 0.0f) + 2.0f * a[0] + (i + 1 < w ? a[1] : 0.0f));
		}
	for (int j = 0; j < h; ++j)
		for (int i = 0; i < w; ++i) {
			const float* a = t.data() + static_cast<size_t>(j) * w + i;
			c[static_cast<size_t>(j) * w + i] = 0.25f * ((j ? a[-w] : 0.0f) + 2.0f * a[0] + (j + 1 < h ? a[w] : 0.0f));
		}
	// ...as it is drawn on the fine grid
	u.assign(static_cast<size_t>(sw) * h, 0.0f);
	out.assign(samples, 0.0f);
	for (int j = 0; j < h; ++j) doubled(c.data() + static_cast<size_t>(j) * w, w, 1, u.data() + static_cast<size_t>(j) * sw, 1);
	for (int i = 0; i < sw; ++i) doubled(u.data() + i, h, sw, out.data() + i, sw);
	// the samples themselves, half a sample on: a cell of the fine grid lies between two of them
	t.assign(samples, 0.0f);
	const auto half = [](float a, float b, float e, float f) { return (9.0f * (b + e) - (a + f)) * (1.0f / 16.0f); };
	for (int j = 0; j < sh; ++j)
		for (int i = 1; i + 2 < sw; ++i) {
			const float* a = d.data() + static_cast<size_t>(j) * sw + i;
			t[static_cast<size_t>(j) * sw + i] = half(a[-1], a[0], a[1], a[2]);
		}
	float most = 0;
	for (int j = 1; j + 2 < sh; ++j)
		for (int i = 0; i < sw; ++i) {
			const size_t q = static_cast<size_t>(j) * sw + i;
			const float* a = t.data() + q;
			out[q] = strength * (half(a[-sw], a[0], a[sw], a[2 * sw]) - out[q]);
			most = std::max(most, std::fabs(out[q]));
		}
	return most;
}

void dentShare(float radius, float& wide, float& high) {
	// blurred over a cell and its neighbours, a bell is wider by three units (added in squares)
	// and lower, with as much in it as before
	const float r = std::max(radius, 1.0f);
	wide = std::sqrt(r * r + 9.0f);
	high = r * r / (wide * wide);
}

void fineDent(float x, float y, float radius, FineDent& out) {
	const float fine = std::max(radius, 1.0f);
	float coarse, high;
	dentShare(radius, coarse, high);
	const float root = std::sqrt(high), reach = 2.5f * coarse;
	const auto line = [&](float at, int& first, int& n, float* a, float* b) {
		// the first grid's cells the dent reaches, and two more on either side
		const int c0 = static_cast<int>(std::ceil((at - reach) / kCell)) - 2, c1 = static_cast<int>(std::floor((at + reach) / kCell)) + 2;
		const int cells = std::min(c1 - c0 + 1, FineDent::kMost / 2);
		float c[FineDent::kMost / 2];
		for (int i = 0; i < cells; ++i) {
			const float d = (c0 + i) * kCell - at;
			c[i] = std::fabs(d) > reach ? 0.0f : root * std::exp(-d * d / (2.0f * coarse * coarse));
		}
		first = 2 * c0;
		n = 2 * cells;
		doubled(c, cells, 1, b, 1);
		for (int i = 0; i < n; ++i) {
			const float d = (first + i) * kFineCell - at;
			a[i] = std::exp(-d * d / (2.0f * fine * fine));
		}
	};
	int nx = 0, ny = 0;
	line(x, out.x0, nx, out.ax, out.bx);
	line(y, out.y0, ny, out.ay, out.by);
	out.n = std::max(nx, ny);
	for (int i = nx; i < out.n; ++i) out.ax[i] = out.bx[i] = 0;
	for (int i = ny; i < out.n; ++i) out.ay[i] = out.by[i] = 0;
}

}  // namespace wave
