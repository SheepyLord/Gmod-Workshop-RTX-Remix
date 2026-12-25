// RTX Water: the drawn surface of simulated tiles (see wavemesh.h).

#include "wavemesh.h"
#include "wavesim.h"

#include <immintrin.h>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace wave {
namespace {

constexpr int M = Sim::kMargin, S = Sim::kPadStride, kRow = Nodes::kRow;

// The cells' heights at every second node of a grid twice as fine, and Catmull-Rom's between
// them: nodes -1 .. 33, node -2 first in a row, rows kUp apart, row -1 first.
constexpr int kUp = 40, kUpRows = 35;
struct Fine2 {
	alignas(64) float v[kUpRows * kUp + 16];
};

void doubledVector(const float* cells, Fine2& out) {
	alignas(64) float rows[21][kUp + 8];
	const __m256 nine = _mm256_set1_ps(9.0f / 16.0f), one = _mm256_set1_ps(-1.0f / 16.0f);
	for (int y = -2; y <= 18; ++y) {
		const float* c = cells + (y + M) * S + M;
		for (int k = -1; k <= 16; k += 8) {
			const __m256 a = _mm256_loadu_ps(c + k), b = _mm256_loadu_ps(c + k + 1);
			const __m256 mid = _mm256_fmadd_ps(nine, _mm256_add_ps(a, b), _mm256_mul_ps(one, _mm256_add_ps(_mm256_loadu_ps(c + k - 1), _mm256_loadu_ps(c + k + 2))));
			const __m256 l = _mm256_unpacklo_ps(a, mid), h = _mm256_unpackhi_ps(a, mid);
			_mm256_storeu_ps(rows[y + 2] + 2 * (k + 1), _mm256_permute2f128_ps(l, h, 0x20));
			_mm256_storeu_ps(rows[y + 2] + 2 * (k + 1) + 8, _mm256_permute2f128_ps(l, h, 0x31));
		}
	}
	for (int j = -1; j <= 33; ++j) {
		float* o = out.v + (j + 1) * kUp;
		const int m = (j + 2) / 2 - 1;  // the cell row at or below node row j
		const float* b = rows[m + 2];
		if ((j & 1) == 0) {
			for (int i = 0; i < kUp; i += 8) _mm256_store_ps(o + i, _mm256_load_ps(b + i));
			continue;
		}
		const float *a = rows[m + 1], *c = rows[m + 3], *d = rows[m + 4];
		for (int i = 0; i < kUp; i += 8)
			_mm256_store_ps(o + i, _mm256_fmadd_ps(nine, _mm256_add_ps(_mm256_load_ps(b + i), _mm256_load_ps(c + i)),
			                                       _mm256_mul_ps(one, _mm256_add_ps(_mm256_load_ps(a + i), _mm256_load_ps(d + i)))));
	}
	_mm256_zeroupper();
}
void doubledPlain(const float* cells, Fine2& out) {
	float rows[21][kUp + 8];
	for (int y = -2; y <= 18; ++y) {
		const float* c = cells + (y + M) * S + M;
		for (int k = -1; k <= 17; ++k) {
			rows[y + 2][2 * (k + 1)] = c[k];
			rows[y + 2][2 * (k + 1) + 1] = k <= 16 ? (9.0f * (c[k] + c[k + 1]) - (c[k - 1] + c[k + 2])) * (1.0f / 16.0f) : 0.0f;
		}
	}
	for (int j = -1; j <= 33; ++j) {
		float* o = out.v + (j + 1) * kUp;
		const int m = (j + 2) / 2 - 1;
		const float* b = rows[m + 2];
		if ((j & 1) == 0) {
			for (int i = 0; i < 38; ++i) o[i] = b[i];
			continue;
		}
		const float *a = rows[m + 1], *c = rows[m + 3], *d = rows[m + 4];
		for (int i = 0; i < 38; ++i) o[i] = (9.0f * (b[i] + c[i]) - (a[i] + d[i])) * (1.0f / 16.0f);
	}
}

// Heights and normals of n + 1 nodes a row and as many rows, from heights `step` values apart in
// a row and `line` from one row of nodes to the next; slopes over `reach` nodes either way.
struct Grid {
	const float* at;      // node (0, 0)
	int step, line;
	float inv;            // 1 / (the distance between the two heights a slope is taken from)
};
void nodesVector(const Grid& g, int n, Nodes& out) {
	const __m256 inv = _mm256_set1_ps(g.inv), one = _mm256_set1_ps(1.0f), half = _mm256_set1_ps(0.5f), most = _mm256_set1_ps(1.5f), sign = _mm256_set1_ps(-0.0f);
	const __m256i order = _mm256_setr_epi32(0, 1, 4, 5, 2, 3, 6, 7);
	// eight nodes from p on: every cell, or every second
	const auto load = [&](const float* p) {
		if (g.step == 1) return _mm256_loadu_ps(p);
		return _mm256_permutevar8x32_ps(_mm256_shuffle_ps(_mm256_loadu_ps(p), _mm256_loadu_ps(p + 8), 0x88), order);
	};
	for (int j = 0; j <= n; ++j) {
		const float* r = g.at + j * g.line;
		for (int i = 0; i <= n; i += 8) {
			const float* p = r + i * g.step;
			const __m256 sx = _mm256_mul_ps(inv, _mm256_sub_ps(load(p + g.step), load(p - g.step)));
			const __m256 sy = _mm256_mul_ps(inv, _mm256_sub_ps(load(p + g.line), load(p - g.line)));
			const __m256 l2 = _mm256_fmadd_ps(sx, sx, _mm256_fmadd_ps(sy, sy, one));
			__m256 l = _mm256_rsqrt_ps(l2);
			l = _mm256_mul_ps(l, _mm256_fnmadd_ps(_mm256_mul_ps(half, l2), _mm256_mul_ps(l, l), most));
			const int k = j * kRow + i;
			_mm256_store_ps(out.h + k, load(p));
			_mm256_store_ps(out.nx + k, _mm256_xor_ps(sign, _mm256_mul_ps(sx, l)));
			_mm256_store_ps(out.ny + k, _mm256_xor_ps(sign, _mm256_mul_ps(sy, l)));
			_mm256_store_ps(out.nz + k, l);
		}
	}
	_mm256_zeroupper();
}
void nodesPlain(const Grid& g, int n, Nodes& out) {
	for (int j = 0; j <= n; ++j)
		for (int i = 0; i <= n; ++i) {
			const float* p = g.at + j * g.line + i * g.step;
			const float sx = (p[g.step] - p[-g.step]) * g.inv, sy = (p[g.line] - p[-g.line]) * g.inv, l = 1.0f / std::sqrt(sx * sx + sy * sy + 1.0f);
			const int k = j * kRow + i;
			out.h[k] = p[0];
			out.nx[k] = -sx * l;
			out.ny[k] = -sy * l;
			out.nz[k] = l;
		}
}

void verticesVector(const Nodes& q, float x0, float y0, float z, float repeatInv, MeshVertex* out) {
	const int n = q.n, row = n + 1;
	const float cs = kTile / n;
	const __m256 step = _mm256_setr_ps(0, 1, 2, 3, 4, 5, 6, 7), CS = _mm256_set1_ps(cs), X0 = _mm256_set1_ps(x0), Z = _mm256_set1_ps(z), R = _mm256_set1_ps(repeatInv);
	const __m256 rest = _mm256_castsi256_ps(_mm256_setr_epi32(-1, 0, 0, 0, 0, 0, 0, 0));  // white, and nothing
	for (int j = 0; j <= n; ++j) {
		const __m256 Y = _mm256_set1_ps(y0 + j * cs);
		for (int i = 0; i <= n; i += 8) {
			const int k = j * kRow + i, m = n + 1 - i < 8 ? n + 1 - i : 8;
			const __m256 X = _mm256_fmadd_ps(_mm256_add_ps(step, _mm256_set1_ps(static_cast<float>(i))), CS, X0);
			const __m256 c0 = X, c1 = Y, c2 = _mm256_add_ps(_mm256_load_ps(q.h + k), Z), c3 = _mm256_load_ps(q.nx + k);
			const __m256 c4 = _mm256_load_ps(q.ny + k), c5 = _mm256_load_ps(q.nz + k), c6 = _mm256_mul_ps(X, R), c7 = _mm256_mul_ps(Y, R);
			// eight columns into eight vertices
			const __m256 u0 = _mm256_unpacklo_ps(c0, c1), u1 = _mm256_unpackhi_ps(c0, c1), u2 = _mm256_unpacklo_ps(c2, c3), u3 = _mm256_unpackhi_ps(c2, c3);
			const __m256 u4 = _mm256_unpacklo_ps(c4, c5), u5 = _mm256_unpackhi_ps(c4, c5), u6 = _mm256_unpacklo_ps(c6, c7), u7 = _mm256_unpackhi_ps(c6, c7);
			const __m256 v0 = _mm256_shuffle_ps(u0, u2, 0x44), v1 = _mm256_shuffle_ps(u0, u2, 0xEE), v2 = _mm256_shuffle_ps(u1, u3, 0x44), v3 = _mm256_shuffle_ps(u1, u3, 0xEE);
			const __m256 v4 = _mm256_shuffle_ps(u4, u6, 0x44), v5 = _mm256_shuffle_ps(u4, u6, 0xEE), v6 = _mm256_shuffle_ps(u5, u7, 0x44), v7 = _mm256_shuffle_ps(u5, u7, 0xEE);
			const __m256 w[8] = { _mm256_permute2f128_ps(v0, v4, 0x20), _mm256_permute2f128_ps(v1, v5, 0x20), _mm256_permute2f128_ps(v2, v6, 0x20), _mm256_permute2f128_ps(v3, v7, 0x20),
			                      _mm256_permute2f128_ps(v0, v4, 0x31), _mm256_permute2f128_ps(v1, v5, 0x31), _mm256_permute2f128_ps(v2, v6, 0x31), _mm256_permute2f128_ps(v3, v7, 0x31) };
			float* o = reinterpret_cast<float*>(out + j * row + i);
			for (int a = 0; a < m; ++a) {
				_mm256_storeu_ps(o + 16 * a, w[a]);
				_mm256_storeu_ps(o + 16 * a + 8, rest);
			}
		}
	}
	_mm256_zeroupper();
}
void verticesPlain(const Nodes& q, float x0, float y0, float z, float repeatInv, MeshVertex* out) {
	const float cs = kTile / q.n;
	for (int j = 0; j <= q.n; ++j)
		for (int i = 0; i <= q.n; ++i) {
			const int k = j * kRow + i;
			const float x = x0 + i * cs, y = y0 + j * cs;
			*out++ = MeshVertex { { x, y, q.h[k] + z }, { q.nx[k], q.ny[k], q.nz[k] }, { x * repeatInv, y * repeatInv }, 0xFFFFFFFFu, {}, {}, 0 };
		}
}

float smooth(float t) {
	t = t < 0.0f ? 0.0f : (t > 1.0f ? 1.0f : t);
	return t * t * (3.0f - 2.0f * t);
}

}  // namespace

void runOut(float* cells, const uint8_t around[9]) {
	bool any = false;
	for (int k = 0; k < 9; ++k) any |= k != 4 && around[k] == kFlat;
	if (!any) return;
	// how far a cell's column (or row) lies from the columns of the tile to the left, of this
	// tile and of the one to the right, as a factor from 0 (on them) to 1 (kRunOut away)
	constexpr int W = Sim::kPadRows;
	float away[3][W];
	for (int c = 0; c < W; ++c) {
		const float x = (c - M) * kCell;
		away[0][c] = smooth(x / kRunOut);
		away[1][c] = smooth(std::max(-x, x - kTile) / kRunOut);
		away[2][c] = smooth((kTile - x) / kRunOut);
	}
	for (int k = 0; k < 9; ++k) {
		if (k == 4 || around[k] != kFlat) continue;
		const float *ax = away[k % 3], *ay = away[k / 3];
		for (int y = 0; y < W; ++y) {
			if (ay[y] >= 1.0f) continue;
			float* row = cells + y * S;
			const float b = ay[y];
			for (int x = 0; x < W; ++x) row[x] *= ax[x] > b ? ax[x] : b;
		}
	}
}

void eyeAllows(float above, float away, float& up, float& down) {
	// A fifth of the eye's height over the water (or its depth), and a cone of one degree that opens from two metres
	// on: at arm's length the peaks of one's own bow wave are a mountain range, and their steep faces mirror the sun.
	// Troughs alike: a flank between a deep trough and the next crest bends the look into the water so that it runs
	// nearly level there and meets nothing.
	const float far_ = away * (1.0f / 85.0f);
	up = down = 0.18f * std::fabs(above) + 0.018f * away + far_ * far_ * far_;
}

bool passEye(float* cells, float* fine, const EyeAt& eye) {
	constexpr int W = Sim::kPadRows;
	// the nearest place of the tile (its pad reaches a little farther)
	const float nx = std::max(std::max(-eye.x, eye.x - kTile) - M * kCell, 0.0f), ny = std::max(std::max(-eye.y, eye.y - kTile) - M * kCell, 0.0f);
	float up, down;
	eyeAllows(eye.above, std::sqrt(nx * nx + ny * ny), up, down);
	const float least = std::min(up, down);
	if (least > 100) return false;
	// (by the pad, border and all: two tiles that share a node must come to the same)
	float highest = 0;
	for (int y = 0; y < W; ++y)
		for (int x = 0; x < W; ++x) highest = std::max(highest, std::fabs(cells[y * S + x]));
	if (highest < 0.15f * least) return false;
	// h as it is while it is small, never more than `most`: no edge where it begins, and no plate
	const auto bend = [](float h, float most) {
		const float q = h / std::max(most, 1e-4f), q2 = q * q;
		return h / std::sqrt(std::sqrt(1.0f + q2 * q2));
	};
	for (int y = 0; y < W; ++y) {
		const float dy = (y - M) * kCell - eye.y;
		float* row = cells + y * S;
		for (int x = 0; x < W; ++x) {
			const float dx = (x - M) * kCell - eye.x;
			eyeAllows(eye.above, std::sqrt(dx * dx + dy * dy), up, down);
			row[x] = bend(row[x], row[x] > 0 ? up : down);
		}
	}
	if (!fine) return true;
	for (int y = 0; y < Sim::kFineRows; ++y) {
		const float dy = (y - 1) * 0.5f * kCell - eye.y;
		float* row = fine + y * Sim::kFineStride;
		for (int x = 0; x < Sim::kFineRows; ++x) {
			const float dx = (x - 1) * 0.5f * kCell - eye.x;
			eyeAllows(eye.above, std::sqrt(dx * dx + dy * dy), up, down);
			row[x] = bend(row[x], 0.15f * up);  // (what stands on the others is short: so high it would be steep at once)
		}
	}
	return true;
}

void runOutFine(float* fine, const bool shown[9]) {
	bool any = false;
	for (int k = 0; k < 9; ++k) any |= k != 4 && !shown[k];
	if (!any) return;
	constexpr int W = Sim::kFineRows;
	float away[3][W];
	for (int c = 0; c < W; ++c) {
		// (nothing on the border and one node into the tile, so that the slopes agree there too)
		constexpr float node = kCell * 0.5f;
		const float x = (c - 1) * node;
		away[0][c] = smooth((x - node) / (kFineRunOut - node));
		away[1][c] = smooth((std::max(-x, x - kTile) - node) / (kFineRunOut - node));
		away[2][c] = smooth((kTile - x - node) / (kFineRunOut - node));
	}
	for (int k = 0; k < 9; ++k) {
		if (k == 4 || shown[k]) continue;
		const float *ax = away[k % 3], *ay = away[k / 3];
		for (int y = 0; y < W; ++y) {
			if (ay[y] >= 1.0f) continue;
			float* row = fine + y * Sim::kFineStride;
			const float b = ay[y];
			for (int x = 0; x < W; ++x) row[x] *= ax[x] > b ? ax[x] : b;
		}
	}
}

void meshNodes(const float* cells, const float* fine, const uint8_t around[9], int n, Nodes& out) {
	out.n = n;
	const float* origin = cells + M * S + M;
	Fine2 up;
	if (n > kN) {
		if (vectorCode()) doubledVector(cells, up);
		else doubledPlain(cells, up);
		if (fine)
			for (int j = 0; j < kUpRows; ++j)
				for (int i = 1; i <= kUpRows; ++i) up.v[j * kUp + i] += fine[j * Sim::kFineStride + i - 1];
		const Grid g { up.v + kUp + 2, 1, kUp, 0.25f };
		if (vectorCode()) nodesVector(g, n, out);
		else nodesPlain(g, n, out);
	} else {
		const int st = kN / n;
		const Grid g { origin, st, st * S, 1.0f / (2.0f * st * kCell) };
		if (vectorCode() && st <= 2) nodesVector(g, n, out);
		else nodesPlain(g, n, out);
	}

	// The borders. A node there belongs to the coarsest tile it touches: that tile's nodes keep
	// its slopes, and the finer tile's nodes between them lie on the straight line it draws.
	const auto detail = [&](int k) { return around[k] == kFlat || around[k] == kNoWater ? n : std::min<int>(around[k], n); };
	const auto put = [&](int k, float h, float sx, float sy) {
		const float l = 1.0f / std::sqrt(sx * sx + sy * sy + 1.0f);
		out.h[k] = h;
		out.nx[k] = -sx * l;
		out.ny[k] = -sy * l;
		out.nz[k] = l;
	};
	// the node of a tile with m cells a side at cell (cx, cy)
	const auto coarse = [&](int k, int cx, int cy, int m) {
		const int st = kN / m;
		const float* p = origin + cy * S + cx;
		const float inv = 1.0f / (2.0f * st * kCell);
		put(k, p[0], (p[st] - p[-st]) * inv, (p[st * S] - p[-st * S]) * inv);
	};
	struct Side {
		int nb, a, b;            // the tile beyond it, and the two past its ends
		int from, step;          // its first node in `out`, and the step from one to the next
		int cx, cy, dx, dy;      // the cells along it
	};
	const Side sides[4] = {
		{ 1, 0, 2, 0, 1, 0, 0, 1, 0 },
		{ 7, 6, 8, n * kRow, 1, 0, kN, 1, 0 },
		{ 3, 0, 6, 0, kRow, 0, 0, 0, 1 },
		{ 5, 2, 8, n, kRow, kN, 0, 0, 1 },
	};
	const int corner[4][3] = { { 0, 1, 3 }, { 2, 1, 5 }, { 6, 7, 3 }, { 8, 7, 5 } };  // tiles round each corner
	int least[4];
	for (int c = 0; c < 4; ++c) least[c] = std::min({ detail(corner[c][0]), detail(corner[c][1]), detail(corner[c][2]) });
	const int cornerAt[4] = { 0, n, n * kRow, n * kRow + n };
	for (int c = 0; c < 4; ++c) {
		if (around[corner[c][0]] == kFlat || around[corner[c][1]] == kFlat || around[corner[c][2]] == kFlat)
			put(cornerAt[c], 0, 0, 0);  // where flat water begins, the surface is flat
		else if (least[c] < n)
			coarse(cornerAt[c], c & 1 ? kN : 0, c & 2 ? kN : 0, least[c]);
	}
	for (const Side& s : sides) {
		const int m = detail(s.nb);
		if (m >= n) continue;
		const int r = n / m, st = kN / m;
		for (int c = 1; c < m; ++c) coarse(s.from + c * r * s.step, s.cx + c * st * s.dx, s.cy + c * st * s.dy, m);
		for (int c = 0; c < m; ++c) {
			const int a = s.from + c * r * s.step, b = a + r * s.step;
			for (int q = 1; q < r; ++q) {
				const float t = static_cast<float>(q) / r;
				const int k = a + q * s.step;
				const float x = out.nx[a] + (out.nx[b] - out.nx[a]) * t, y = out.ny[a] + (out.ny[b] - out.ny[a]) * t, z = out.nz[a] + (out.nz[b] - out.nz[a]) * t;
				const float l = 1.0f / std::sqrt(x * x + y * y + z * z);
				out.h[k] = out.h[a] + (out.h[b] - out.h[a]) * t;
				out.nx[k] = x * l;
				out.ny[k] = y * l;
				out.nz[k] = z * l;
			}
		}
	}
	for (const Side& s : sides)
		if (around[s.nb] == kFlat)
			for (int i = 0; i <= n; ++i) put(s.from + i * s.step, 0, 0, 0);
}

void meshVertices(const Nodes& nodes, float x0, float y0, float z, float repeatInv, MeshVertex* out) {
	if (vectorCode()) verticesVector(nodes, x0, y0, z, repeatInv, out);
	else verticesPlain(nodes, x0, y0, z, repeatInv, out);
}

void meshIndices(int n, uint32_t base, uint32_t* out) {
	// one template for each detail, moved to the tile's first vertex
	static const std::vector<uint32_t>* made = [] {
		auto* t = new std::vector<uint32_t>[6];
		for (int q = 0; q < 6; ++q) {
			const uint32_t m = 1u << q, row = m + 1;
			for (uint32_t j = 0; j < m; ++j)
				for (uint32_t i = 0; i < m; ++i) {
					const uint32_t a = j * row + i, b = a + 1, c = a + row, d = c + 1;
					for (uint32_t v : { a, c, d, a, d, b }) t[q].push_back(v);
				}
		}
		return t;
	}();
	int q = 0;
	while ((1 << q) < n) ++q;
	const uint32_t* t = made[q].data();
	const size_t count = made[q].size();
	for (size_t i = 0; i < count; ++i) out[i] = t[i] + base;
}

size_t shareDetail(std::vector<Wanted>& tiles, int most, size_t budget, float full, const std::function<size_t(int tile, int n)>& cost) {
	most = std::clamp(most, 4, kFinest);
	// what it was drawn with last counts a little, so that two tiles that matter alike do not
	// take turns
	for (Wanted& w : tiles) w.weight *= w.had > 0 ? 1.0f + 0.1f * w.had / kFinest : 1.0f;
	std::sort(tiles.begin(), tiles.end(), [](const Wanted& a, const Wanted& b) { return a.weight != b.weight ? a.weight > b.weight : a.tile < b.tile; });
	const auto wish = [&](const Wanted& w) {
		int n = w.distance < full * 0.45f ? 32 : (w.distance < full * 1.25f ? 16 : 8);
		if (w.fine && w.distance < full) return std::min(32, most);
		// What shows is the slope: between two nodes it is off by cell^2 / 8 of its bend, which for
		// waves 16 units long is 0.0076 cell^2 of a unit's height. A quarter of a degree near the eye
		// is nothing, more farther off. (With a margin before a tile gives detail back.)
		const float cell = std::sqrt(0.004f * (1.0f + w.distance / 200.0f) / (0.0076f * std::max(w.high, 1e-4f)));
		const float need = kTile / (1.25f * cell);
		int enough = 4;
		while (enough < kFinest && enough < need) enough *= 2;
		if (w.had > enough && need > 0.4f * w.had) enough = std::min(w.had, kFinest);
		return std::min({ n, enough, most });
	};
	// everybody the coarsest first, then rounds of better ones, the most important tile first
	size_t used = 0;
	size_t drawn = 0;
	for (Wanted& w : tiles) {
		w.n = 0;
		const size_t c = cost(w.tile, 4);
		if (used + c > budget) continue;
		w.n = 4;
		used += c;
		++drawn;
	}
	for (int n = 8; n <= most; n *= 2)
		for (Wanted& w : tiles) {
			if (w.n * 2 != n || wish(w) < n) continue;
			const size_t c = cost(w.tile, n), had = cost(w.tile, n / 2);
			if (used - had + c > budget) {
				if (n > 8) break;  // (the rest matter less)
				continue;
			}
			used += c - had;
			w.n = n;
		}
	if (drawn < tiles.size()) std::stable_partition(tiles.begin(), tiles.end(), [](const Wanted& w) { return w.n > 0; });
	return used;
}

}  // namespace wave
