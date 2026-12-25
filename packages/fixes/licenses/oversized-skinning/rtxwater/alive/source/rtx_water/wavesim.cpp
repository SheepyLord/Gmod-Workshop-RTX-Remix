// RTX Water wave simulation (see wavesim.h).

#include "wavesim.h"
#include "fineband.h"
#include "surface_limits.h"

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <immintrin.h>
#include <intrin.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <deque>
#include <unordered_map>

namespace wave {
namespace {

// Radial taps of the vertical-derivative kernel, per unit, for kCell = 4, kR = 6 and
// kSpring = 10 (tools/fit_wave_kernel.py). Tap (a, b) applies to the offsets (+-a, +-b) and
// (+-b, +-a). As stepped, against deep water, phase speeds are within 1.2 % from 12 to 64
// units of wavelength and 4 % from 96 to 192 (13 % fast at 256); the shortest waves (two
// cells) are damped by the grid. g R + kSpring is never below 9 / s^2, so the steps are
// stable, and Kelvin wakes keep close to their 19.5 degrees.
struct KernelTap {
	int a, b;
	float w;
};
constexpr KernelTap kKernel[] = {
	{ 0, 0, +3.371498938e-01f },
	{ 1, 0, +2.463361640e-02f },
	{ 1, 1, -6.355932578e-02f },
	{ 2, 0, -4.459326454e-02f },
	{ 2, 1, -8.016419700e-03f },
	{ 2, 2, +1.840441140e-02f },
	{ 3, 0, +1.887157855e-02f },
	{ 3, 1, +1.007970414e-02f },
	{ 3, 2, -9.222485794e-03f },
	{ 3, 3, -3.565634468e-03f },
	{ 4, 0, -1.184604843e-02f },
	{ 4, 1, -8.543691906e-03f },
	{ 4, 2, +6.841157714e-04f },
	{ 4, 3, +3.398630006e-03f },
	{ 4, 4, -1.014706925e-03f },
	{ 5, 0, +5.429091629e-03f },
	{ 5, 1, +4.107296524e-03f },
	{ 5, 2, +6.387001358e-04f },
	{ 5, 3, -1.682754653e-03f },
	{ 5, 4, -7.988129631e-04f },
	{ 6, 0, -2.425486382e-03f },
	{ 6, 1, -1.902414310e-03f },
	{ 6, 2, -1.052706438e-03f },
};

constexpr int kCells = kN * kN;
constexpr int kPad = kN + 2 * kR;      // rows of a pad: a tile and the margin its kernel reads
constexpr int kStride = 32;            // values from one pad row to the next: whole vectors, 2 spare at each end
constexpr int kOrg = 8;                // where cell 0 lies in a pad row
constexpr float kSpring = 10.0f;       // 1/s^2: pulls the free surface back to rest (see the step)
constexpr float kFadeTau = 0.3f;       // s: the push of a body that has gone (removed, out of reach) fades
constexpr float kQuietAmp = 0.01f;     // units: a tile whose free surface is lower than this...
constexpr float kQuietRate = 0.004f;   // ...changing less than this a step...
constexpr int kQuietSteps = 90;        // ...for this many steps stops being simulated,
constexpr float kQuietFade = 0.06f;    // having run out by this share a step over the last half of them
constexpr float kSpread = 0.008f;      // waves this high near a side wake the tile beyond it
constexpr float kDeepFade = 16.0f;     // a part wholly under water pushes less: exp(-depth / this)
constexpr int kMaxBodyCells = 128;     // body footprints larger than this many cells a side are skipped
constexpr int kHistory = 8;            // body samples kept for interpolation
constexpr int kMaxSteps = 6;           // steps of kStep an advance takes at most (keeps real time down to 10 fps)
constexpr float kBreakSlope = 0.45f;   // free-surface slope above which waves break
constexpr float kViscosity = 0.04f;    // damping of the surface velocity's curvature (short waves die first)
constexpr float kBreakRate = 0.5f;     // how much of the excess a step takes out
constexpr float kImpulseHead = 30.0f;  // head of an impulse for its one step, per unit of depth
constexpr float kSameMove = 0.02f;     // units: a body that has moved less than this since a sample is where it was...
constexpr float kSameTurn = 0.0005f;   // ...and turned less than this (an axis' components)
constexpr double kSeldom = 1.0 / 12;     // s between two looks at a body that lies still (Lua)
constexpr float kSettled = 0.002f;     // units: the slow part of a push has caught up with it
constexpr float kFoamGain = 1.00f;     // white water a body leaves as it goes into a cell with all its depth...
constexpr float kFoamLoss = 0.37f;     // ...and out of it (the water that closes behind it): together some 0.4 a cell
constexpr float kFoamShallow = 2.0f;   // units: one that reaches less deep leaves less
constexpr float kFoamMiddle = 0.5f;    // only where it is deeper than this share of its deepest: the middle of its way
constexpr float kFoamFrom = 150.0f, kFoamFull = 180.0f;  // units/s of the whole body across the water: none, all of it. Who
                                       // walks leaves only waves, who runs or is dragged fast a trace of white
constexpr float kFoamEye = 26.0f;      // units from the eye: none nearer, all of it at twice that. The white at one's own legs
                                       // is a sheet over the view when the water reaches the chin
constexpr float kFoamPart = 120.0f;    // units/s: a part slower than this (the leg that stands) leaves none
constexpr float kWaterPass = 6.0f;     // Hz: bodies feel nothing of the water faster than this
constexpr float kFineStir = 5.0f;      // units/s: a push on the fine band changing faster makes a tile of it
constexpr float kFineSpread = 0.018f;  // fine waves this high near a side go on in the tile beyond it
constexpr float kFineQuiet = 0.009f;   // a tile whose fine waves are lower than this...
constexpr float kFineQuietFor = 0.5f;  // ...for so many seconds has none any more
constexpr float kFineSpring = 1.0f;    // 1/s^2
constexpr float kFineViscosity = 0.02f;
constexpr float kFineDamping = 0.25f;  // 1/s, on top of the surface's: the smallest waves die first
constexpr float kFineFor = 4.0f;       // s after the last thing that stirred it: fine waves begin to run out
constexpr float kFineDeepest = 0.55f;  // a dent's fine part: this much of its radius deep at most
constexpr float kFineLargest = 5.0f;   // dents of this radius and larger leave it alone

int64_t key3(int a, int b, int c) {
	return (static_cast<int64_t>(a) << 48) ^ (static_cast<int64_t>(static_cast<uint32_t>(b) & 0xFFFFFFu) << 24) ^
	       static_cast<int64_t>(static_cast<uint32_t>(c) & 0xFFFFFFu);
}

int floorDiv(int a, int b) { return a >= 0 ? a / b : -((-a + b - 1) / b); }

// The mask of a tile wholly on the water, shared by every such tile.
const float* allWater() {
	static const std::vector<float> mask(kCells, 1.0f);
	return mask.data();
}

// AVX2 and FMA, and an OS that saves the YMM registers.
bool hasAvx2() {
	int r[4];
	__cpuid(r, 0);
	if (r[0] < 7) return false;
	__cpuid(r, 1);
	const bool fma = (r[2] >> 12) & 1, osxsave = (r[2] >> 27) & 1, avx = (r[2] >> 28) & 1;
	if (!fma || !osxsave || !avx || (_xgetbv(0) & 6) != 6) return false;
	__cpuidex(r, 7, 0);
	return (r[1] >> 5) & 1;
}
const bool kAvx2 = hasAvx2();
bool g_vector = kAvx2;

// ---------------------------------------------------------------- the loops of a step
//
// Each twice: vector code for processors with AVX2 and FMA, and plain loops for the others.
// The vector functions use no library code, so none of theirs ends up in the rest of the
// module, and clear the upper halves of the registers when they end.

struct Tap {
	int at;    // offset in a pad
	float w;
};
std::vector<Tap> expandKernel() {
	std::vector<Tap> out;
	for (const KernelTap& t : kKernel) {
		const int pts[8][2] = { { t.a, t.b }, { -t.a, t.b }, { t.a, -t.b }, { -t.a, -t.b },
		                        { t.b, t.a }, { -t.b, t.a }, { t.b, -t.a }, { -t.b, -t.a } };
		for (int i = 0; i < 8; ++i) {
			bool seen = false;
			for (int j = 0; j < i; ++j) seen |= pts[j][0] == pts[i][0] && pts[j][1] == pts[i][1];
			if (!seen) out.push_back({ pts[i][1] * kStride + pts[i][0], t.w });
		}
	}
	return out;
}

alignas(64) const float kZero[kCells] = {};

// The 3 x 3 tiles around one: the surface, a step ago, and what bodies push (kZero for none).
struct Around {
	const float* h[9];
	const float* hp[9];
	const float* head[9];
};

// pad = h + head over the tile and kR cells around it; vel = h - hp over it and one cell around.
void gatherVector(const Around& a, float* pad, float* vel) {
	for (int py = 0; py < kPad; ++py) {
		const int cy = py - kR, dy = cy < 0 ? 0 : (cy >= kN ? 2 : 1), row = (cy - (dy - 1) * kN) * kN, b = dy * 3;
		float* p = pad + py * kStride;
		_mm256_store_ps(p, _mm256_add_ps(_mm256_load_ps(a.h[b] + row + 8), _mm256_load_ps(a.head[b] + row + 8)));
		_mm256_store_ps(p + 8, _mm256_add_ps(_mm256_load_ps(a.h[b + 1] + row), _mm256_load_ps(a.head[b + 1] + row)));
		_mm256_store_ps(p + 16, _mm256_add_ps(_mm256_load_ps(a.h[b + 1] + row + 8), _mm256_load_ps(a.head[b + 1] + row + 8)));
		_mm256_store_ps(p + 24, _mm256_add_ps(_mm256_load_ps(a.h[b + 2] + row), _mm256_load_ps(a.head[b + 2] + row)));
		if (cy < -1 || cy > kN) continue;
		float* v = vel + py * kStride;
		_mm256_store_ps(v, _mm256_sub_ps(_mm256_load_ps(a.h[b] + row + 8), _mm256_load_ps(a.hp[b] + row + 8)));
		_mm256_store_ps(v + 8, _mm256_sub_ps(_mm256_load_ps(a.h[b + 1] + row), _mm256_load_ps(a.hp[b + 1] + row)));
		_mm256_store_ps(v + 16, _mm256_sub_ps(_mm256_load_ps(a.h[b + 1] + row + 8), _mm256_load_ps(a.hp[b + 1] + row + 8)));
		_mm256_store_ps(v + 24, _mm256_sub_ps(_mm256_load_ps(a.h[b + 2] + row), _mm256_load_ps(a.hp[b + 2] + row)));
	}
	_mm256_zeroupper();
}
void gatherPlain(const Around& a, float* pad, float* vel) {
	for (int py = 0; py < kPad; ++py) {
		const int cy = py - kR, dy = cy < 0 ? 0 : (cy >= kN ? 2 : 1), row = (cy - (dy - 1) * kN) * kN, b = dy * 3;
		float* p = pad + py * kStride;
		float* v = vel + py * kStride;
		const bool velocity = cy >= -1 && cy <= kN;
		for (int side = 0; side < 3; ++side) {
			const int n = side == 1 ? kN : 8, from = side == 0 ? kN - 8 : 0, to = side == 0 ? 0 : (side == 1 ? 8 : 24);
			const float* h = a.h[b + side] + row + from;
			const float* d = a.head[b + side] + row + from;
			const float* q = a.hp[b + side] + row + from;
			for (int x = 0; x < n; ++x) p[to + x] = h[x] + d[x];
			if (velocity)
				for (int x = 0; x < n; ++x) v[to + x] = h[x] - q[x];
		}
	}
}

// The kernel over one tile: vd = K * pad, eight cells a lane, four rows at a time so enough
// multiply-adds are in flight.
void convolveVector(const float* pad, const Tap* k, size_t nk, float* vd) {
	for (int y = 0; y < kN; y += 4) {
		__m256 a[8];
		for (__m256& v : a) v = _mm256_setzero_ps();
		const float* org = pad + (y + kR) * kStride + kOrg;
		for (size_t i = 0; i < nk; ++i) {
			const float* s = org + k[i].at;
			const __m256 w = _mm256_broadcast_ss(&k[i].w);
			for (int r = 0; r < 4; ++r) {
				a[2 * r] = _mm256_fmadd_ps(w, _mm256_loadu_ps(s + r * kStride), a[2 * r]);
				a[2 * r + 1] = _mm256_fmadd_ps(w, _mm256_loadu_ps(s + r * kStride + 8), a[2 * r + 1]);
			}
		}
		for (int r = 0; r < 4; ++r) {
			_mm256_store_ps(vd + (y + r) * kN, a[2 * r]);
			_mm256_store_ps(vd + (y + r) * kN + 8, a[2 * r + 1]);
		}
	}
	_mm256_zeroupper();
}
void convolvePlain(const float* pad, const Tap* k, size_t nk, float* vd) {
	for (int y = 0; y < kN; ++y) {
		__m128 a0 = _mm_setzero_ps(), a1 = _mm_setzero_ps(), a2 = _mm_setzero_ps(), a3 = _mm_setzero_ps();
		const float* org = pad + (y + kR) * kStride + kOrg;
		for (size_t i = 0; i < nk; ++i) {
			const float* s = org + k[i].at;
			const __m128 w = _mm_set1_ps(k[i].w);
			a0 = _mm_add_ps(a0, _mm_mul_ps(w, _mm_loadu_ps(s)));
			a1 = _mm_add_ps(a1, _mm_mul_ps(w, _mm_loadu_ps(s + 4)));
			a2 = _mm_add_ps(a2, _mm_mul_ps(w, _mm_loadu_ps(s + 8)));
			a3 = _mm_add_ps(a3, _mm_mul_ps(w, _mm_loadu_ps(s + 12)));
		}
		_mm_store_ps(vd + y * kN, a0);
		_mm_store_ps(vd + y * kN + 4, a1);
		_mm_store_ps(vd + y * kN + 8, a2);
		_mm_store_ps(vd + y * kN + 12, a3);
	}
}

// Linear waves can grow steeper than real water allows (a blunt body at the wrong speed
// keeps feeding its own wake). Where the free surface (h + head) is steeper than
// kBreakSlope, the Stokes limit, its vertical motion is damped: the energy a breaking
// crest loses (white-capping). Damping only takes energy out, so it stays stable. The
// slope comes from a 3 x 3 (Sobel) stencil and the damping is blurred over 3 x 3: a
// damping that switches on and off from one cell to the next, measured with central
// differences (blind to them), feeds waves two cells long that line a wake like stitches.
// False when nothing breaks (brk is then not written): a Sobel slope is at most 0.354 times
// the largest |value| it reads, so a tile whose waves are lower than that cannot break.
bool breakingVector(const float* pad, float rate, float* brk) {
	const __m256 magnitude = _mm256_castsi256_ps(_mm256_set1_epi32(0x7fffffff));
	__m256 top = _mm256_setzero_ps();
	for (int y = -2; y < kN + 2; ++y) {
		const float* c = pad + (y + kR) * kStride + kOrg - 2;
		top = _mm256_max_ps(top, _mm256_and_ps(magnitude, _mm256_loadu_ps(c)));
		top = _mm256_max_ps(top, _mm256_and_ps(magnitude, _mm256_loadu_ps(c + 8)));
		top = _mm256_max_ps(top, _mm256_and_ps(magnitude, _mm256_loadu_ps(c + 12)));
	}
	if (!_mm256_movemask_ps(_mm256_cmp_ps(_mm256_mul_ps(top, _mm256_set1_ps(0.354f)), _mm256_set1_ps(kBreakSlope), _CMP_GT_OQ))) {
		_mm256_zeroupper();
		return false;
	}
	constexpr int kRow = 24;  // 18 used
	alignas(32) float raw[(kN + 2) * kRow];
	const __m256 e = _mm256_set1_ps(0.125f / kCell), two = _mm256_set1_ps(2.0f), limit = _mm256_set1_ps(kBreakSlope),
	             inv = _mm256_set1_ps(rate / kBreakSlope), most = _mm256_set1_ps(rate);
	for (int y = -1; y <= kN; ++y)
		for (int x = 0; x < kRow; x += 8) {
			const float* c = pad + (y + kR) * kStride + kOrg - 1 + (x > 10 ? 10 : x);  // the last lane again over the last cells
			const __m256 d0 = _mm256_loadu_ps(c - kStride - 1), d1 = _mm256_loadu_ps(c - kStride), d2 = _mm256_loadu_ps(c - kStride + 1);
			const __m256 u0 = _mm256_loadu_ps(c + kStride - 1), u1 = _mm256_loadu_ps(c + kStride), u2 = _mm256_loadu_ps(c + kStride + 1);
			const __m256 l = _mm256_loadu_ps(c - 1), r = _mm256_loadu_ps(c + 1);
			const __m256 gx = _mm256_mul_ps(e, _mm256_add_ps(_mm256_mul_ps(two, _mm256_sub_ps(r, l)), _mm256_add_ps(_mm256_sub_ps(u2, u0), _mm256_sub_ps(d2, d0))));
			const __m256 gy = _mm256_mul_ps(e, _mm256_add_ps(_mm256_mul_ps(two, _mm256_sub_ps(u1, d1)), _mm256_add_ps(_mm256_sub_ps(u2, d2), _mm256_sub_ps(u0, d0))));
			const __m256 s = _mm256_sqrt_ps(_mm256_fmadd_ps(gx, gx, _mm256_mul_ps(gy, gy)));
			_mm256_storeu_ps(raw + (y + 1) * kRow + (x > 10 ? 10 : x),
			                 _mm256_min_ps(most, _mm256_max_ps(_mm256_setzero_ps(), _mm256_mul_ps(_mm256_sub_ps(s, limit), inv))));
		}
	const __m256 f4 = _mm256_set1_ps(0.25f), f2 = _mm256_set1_ps(0.125f), f1 = _mm256_set1_ps(0.0625f);
	for (int y = 0; y < kN; ++y)
		for (int x = 0; x < kN; x += 8) {
			const float* r = raw + (y + 1) * kRow + x + 1;
			const __m256 cross = _mm256_add_ps(_mm256_add_ps(_mm256_loadu_ps(r + 1), _mm256_loadu_ps(r - 1)),
			                                   _mm256_add_ps(_mm256_loadu_ps(r + kRow), _mm256_loadu_ps(r - kRow)));
			const __m256 corner = _mm256_add_ps(_mm256_add_ps(_mm256_loadu_ps(r + kRow + 1), _mm256_loadu_ps(r + kRow - 1)),
			                                    _mm256_add_ps(_mm256_loadu_ps(r - kRow + 1), _mm256_loadu_ps(r - kRow - 1)));
			_mm256_store_ps(brk + y * kN + x, _mm256_fmadd_ps(f4, _mm256_loadu_ps(r), _mm256_fmadd_ps(f2, cross, _mm256_mul_ps(f1, corner))));
		}
	_mm256_zeroupper();
	return true;
}
bool breakingPlain(const float* pad, float rate, float* brk) {
	constexpr int M = kN + 2;
	float top = 0;
	for (int y = -2; y < kN + 2; ++y) {
		const float* c = pad + (y + kR) * kStride + kOrg - 2;
		for (int x = 0; x < kN + 4; ++x) top = std::max(top, std::fabs(c[x]));
	}
	if (top * 0.354f <= kBreakSlope) return false;
	float raw[M * M];
	for (int y = -1; y <= kN; ++y)
		for (int x = -1; x <= kN; ++x) {
			const float* c = pad + (y + kR) * kStride + x + kOrg;
			const float gx = (2.0f * (c[1] - c[-1]) + (c[1 + kStride] - c[-1 + kStride]) + (c[1 - kStride] - c[-1 - kStride])) * (0.125f / kCell);
			const float gy = (2.0f * (c[kStride] - c[-kStride]) + (c[kStride + 1] - c[-kStride + 1]) + (c[kStride - 1] - c[-kStride - 1])) * (0.125f / kCell);
			const float s2 = gx * gx + gy * gy;
			raw[(y + 1) * M + x + 1] = s2 > kBreakSlope * kBreakSlope ? std::min(1.0f, (std::sqrt(s2) - kBreakSlope) / kBreakSlope) * rate : 0.0f;
		}
	for (int y = 0; y < kN; ++y)
		for (int x = 0; x < kN; ++x) {
			const float* r = raw + (y + 1) * M + x + 1;
			brk[y * kN + x] = (4.0f * r[0] + 2.0f * (r[1] + r[-1] + r[M] + r[-M]) + r[M + 1] + r[M - 1] + r[-M + 1] + r[-M - 1]) * (1.0f / 16.0f);
		}
	return true;
}

// What a step needs besides the pads. Coefficients: see Impl::step.
struct StepInput {
	const float* h;
	const float* hp;
	const float* head;    // null: nothing pushes
	const float* dip;
	const float* water;   // null: every cell is water
	const float* vd;
	const float* vel;     // pad of velocities: its curvature is the viscosity
	const float* brk;     // null: nothing breaks
	float c2, cv, cg, cs;
	float keep;           // of the height: less than 1 while a quiet tile runs out
	bool edgeFree;        // the edges by the free surface (h + head) instead of h
};
// What it found: the largest drawn height, |free surface|, change and rise, and the largest |h|
// (or |free surface|) within kR of each neighbour, by neighbour index.
struct StepRange {
	float shown, amp, rate, rise;
	float edge[9];
};

void integrateVector(const StepInput& in, float* next, StepRange& out) {
	const __m256 magnitude = _mm256_castsi256_ps(_mm256_set1_epi32(0x7fffffff)), one = _mm256_set1_ps(1.0f), quarter = _mm256_set1_ps(0.25f);
	const __m256 C2 = _mm256_set1_ps(in.c2), CV = _mm256_set1_ps(in.cv * in.c2), CG = _mm256_set1_ps(in.cg), CS = _mm256_set1_ps(in.cs);
	const __m256 zero = _mm256_setzero_ps(), keep = _mm256_set1_ps(in.keep);
	__m256 shown = zero, amp = zero, rate = zero, rise = zero, edge[3][2] = { { zero, zero }, { zero, zero }, { zero, zero } };
	for (int y = 0; y < kN; ++y) {
		const int ey = y < kR ? 0 : (y >= kN - kR ? 2 : 1);
		for (int x = 0; x < kN; x += 8) {
			const int k = y * kN + x;
			const float* c = in.vel + (y + kR) * kStride + x + kOrg;
			const __m256 h = _mm256_load_ps(in.h + k), v = _mm256_load_ps(c);
			const __m256 around = _mm256_add_ps(_mm256_add_ps(_mm256_loadu_ps(c + 1), _mm256_loadu_ps(c - 1)),
			                                    _mm256_add_ps(_mm256_load_ps(c + kStride), _mm256_load_ps(c - kStride)));
			const __m256 visc = _mm256_fmsub_ps(quarter, around, v);
			__m256 damped = _mm256_mul_ps(v, C2);
			if (in.brk) damped = _mm256_mul_ps(damped, _mm256_sub_ps(one, _mm256_load_ps(in.brk + k)));
			const __m256 head = in.head ? _mm256_load_ps(in.head + k) : zero;
			__m256 n = _mm256_add_ps(h, _mm256_fmadd_ps(CV, visc, damped));
			n = _mm256_fnmadd_ps(CG, _mm256_load_ps(in.vd + k), n);
			n = _mm256_mul_ps(_mm256_fnmadd_ps(CS, _mm256_add_ps(h, head), n), keep);
			if (in.water) n = _mm256_mul_ps(n, _mm256_loadu_ps(in.water + k));
			_mm256_store_ps(next + k, n);
			const __m256 change = _mm256_sub_ps(n, h);
			__m256 open = _mm256_add_ps(n, head);
			if (in.water) open = _mm256_mul_ps(open, _mm256_loadu_ps(in.water + k));
			rate = _mm256_max_ps(rate, _mm256_and_ps(magnitude, change));
			rise = _mm256_max_ps(rise, change);
			amp = _mm256_max_ps(amp, _mm256_and_ps(magnitude, open));
			shown = _mm256_max_ps(shown, _mm256_and_ps(magnitude, in.dip ? _mm256_sub_ps(n, _mm256_load_ps(in.dip + k)) : n));
			edge[ey][x >> 3] = _mm256_max_ps(edge[ey][x >> 3], _mm256_and_ps(magnitude, in.edgeFree ? open : n));
		}
	}
	alignas(32) float t[8], e[6][8];
	const auto most = [&t](__m256 v) {
		_mm256_store_ps(t, v);
		float m = t[0];
		for (int i = 1; i < 8; ++i) m = t[i] > m ? t[i] : m;
		return m;
	};
	out.shown = most(shown);
	out.amp = most(amp);
	out.rate = most(rate);
	out.rise = most(rise);
	for (int i = 0; i < 6; ++i) _mm256_store_ps(e[i], edge[i >> 1][i & 1]);
	_mm256_zeroupper();
	for (float& v : out.edge) v = 0;
	for (int r = 0; r < 3; ++r) {
		float left = 0, right = 0, all = 0;
		for (int i = 0; i < 8; ++i) {
			const float a = e[2 * r][i], b = e[2 * r + 1][i];
			all = a > all ? a : all;
			all = b > all ? b : all;
			if (i < kR) left = a > left ? a : left;
			if (i >= 8 - kR) right = b > right ? b : right;
		}
		out.edge[3] = left > out.edge[3] ? left : out.edge[3];
		out.edge[5] = right > out.edge[5] ? right : out.edge[5];
		if (r == 1) continue;
		out.edge[3 * r] = left;
		out.edge[3 * r + 1] = all;
		out.edge[3 * r + 2] = right;
	}
}
void integratePlain(const StepInput& in, float* next, StepRange& out) {
	out = {};
	for (int y = 0; y < kN; ++y) {
		const int ey = y < kR ? 0 : (y >= kN - kR ? 2 : 1);
		for (int x = 0; x < kN; ++x) {
			const int k = y * kN + x;
			const float* c = in.vel + (y + kR) * kStride + x + kOrg;
			const float h = in.h[k], v = c[0], head = in.head ? in.head[k] : 0.0f, wet = in.water ? in.water[k] : 1.0f;
			const float visc = 0.25f * (c[1] + c[-1] + c[kStride] + c[-kStride]) - v;
			const float n = (h + in.c2 * (v * (in.brk ? 1.0f - in.brk[k] : 1.0f) + in.cv * visc) - in.cg * in.vd[k] - in.cs * (h + head)) * in.keep * wet;
			next[k] = n;
			const float open = (n + head) * wet, a = std::fabs(in.edgeFree ? open : n);
			out.rate = std::max(out.rate, std::fabs(n - h));
			out.rise = std::max(out.rise, n - h);
			out.amp = std::max(out.amp, std::fabs(open));
			out.shown = std::max(out.shown, std::fabs(in.dip ? n - in.dip[k] : n));
			const int ex = x < kR ? 0 : (x >= kN - kR ? 2 : 1);
			if (ex != 1) out.edge[3 + ex] = std::max(out.edge[3 + ex], a);
			if (ey != 1) out.edge[ey * 3 + 1] = std::max(out.edge[ey * 3 + 1], a);
			if (ex != 1 && ey != 1) out.edge[ey * 3 + ex] = std::max(out.edge[ey * 3 + ex], a);
		}
	}
}

// ---------------------------------------------------------------- bodies seen from above

// A convex part: its corners once, and its triangles.
struct Part {
	std::vector<float> v;           // x, y, z a corner
	std::vector<uint16_t> tri;      // three corners a triangle
};

// The samples a part covers, seen from above: how low and how high it reaches in each. `lo` and
// `hi` hold rows of `st` samples for the box [i0, i1] x [j0, j1] of a grid whose sample (0, 0)
// lies at (ox, oy).
struct Footing {
	float ox, oy;
	int i0, i1, j0, j1, st;
	float* lo;
	float* hi;
};

void coverVector(const float* v, const uint16_t* tri, size_t count, const Footing& f) {
	const __m256 step8 = _mm256_setr_ps(0, 1, 2, 3, 4, 5, 6, 7), eps = _mm256_set1_ps(-2e-5f), one = _mm256_set1_ps(1.0f);
	constexpr float inverse = 1.0f / kSample;
	for (size_t t = 0; t + 2 < count; t += 3) {
		const float* a = v + 3 * tri[t];
		const float* b = v + 3 * tri[t + 1];
		const float* c = v + 3 * tri[t + 2];
		const float area = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1]);
		if (area < 1e-4f && area > -1e-4f) continue;  // edge-on from above
		const float inv = 1.0f / area;
		const float x0 = a[0] < b[0] ? (a[0] < c[0] ? a[0] : c[0]) : (b[0] < c[0] ? b[0] : c[0]);
		const float x1 = a[0] > b[0] ? (a[0] > c[0] ? a[0] : c[0]) : (b[0] > c[0] ? b[0] : c[0]);
		const float y0 = a[1] < b[1] ? (a[1] < c[1] ? a[1] : c[1]) : (b[1] < c[1] ? b[1] : c[1]);
		const float y1 = a[1] > b[1] ? (a[1] > c[1] ? a[1] : c[1]) : (b[1] > c[1] ? b[1] : c[1]);
		int i0 = static_cast<int>(ceilf((x0 - f.ox) * inverse)), i1 = static_cast<int>(floorf((x1 - f.ox) * inverse));
		int j0 = static_cast<int>(ceilf((y0 - f.oy) * inverse)), j1 = static_cast<int>(floorf((y1 - f.oy) * inverse));
		i0 = i0 < f.i0 ? f.i0 : i0;
		i1 = i1 > f.i1 ? f.i1 : i1;
		j0 = j0 < f.j0 ? f.j0 : j0;
		j1 = j1 > f.j1 ? f.j1 : j1;
		// barycentric weights are linear in x and y; each row starts from differences to its first
		// sample, which keeps samples on an edge inside
		const float wax = (b[1] - c[1]) * inv * kSample, wbx = (c[1] - a[1]) * inv * kSample;
		const __m256 da = _mm256_set1_ps(8 * wax), db = _mm256_set1_ps(8 * wbx);
		const __m256 za = _mm256_set1_ps(a[2]), zb = _mm256_set1_ps(b[2]), zc = _mm256_set1_ps(c[2]);
		for (int j = j0; j <= j1; ++j) {
			const float py = f.oy + j * kSample, px = f.ox + i0 * kSample;
			__m256 wa = _mm256_add_ps(_mm256_set1_ps(((b[0] - px) * (c[1] - py) - (c[0] - px) * (b[1] - py)) * inv), _mm256_mul_ps(step8, _mm256_set1_ps(wax)));
			__m256 wb = _mm256_add_ps(_mm256_set1_ps(((c[0] - px) * (a[1] - py) - (a[0] - px) * (c[1] - py)) * inv), _mm256_mul_ps(step8, _mm256_set1_ps(wbx)));
			float* lo = f.lo + static_cast<size_t>(j - f.j0) * f.st - f.i0;
			float* hi = f.hi + static_cast<size_t>(j - f.j0) * f.st - f.i0;
			for (int i = i0; i <= i1; i += 8) {
				const __m256 wc = _mm256_sub_ps(_mm256_sub_ps(one, wa), wb);
				const __m256 in = _mm256_and_ps(_mm256_and_ps(_mm256_cmp_ps(wa, eps, _CMP_GE_OQ), _mm256_cmp_ps(wb, eps, _CMP_GE_OQ)), _mm256_cmp_ps(wc, eps, _CMP_GE_OQ));
				if (_mm256_movemask_ps(in)) {
					const __m256 z = _mm256_fmadd_ps(wa, za, _mm256_fmadd_ps(wb, zb, _mm256_mul_ps(wc, zc)));
					const __m256 l = _mm256_loadu_ps(lo + i), h = _mm256_loadu_ps(hi + i);
					_mm256_storeu_ps(lo + i, _mm256_blendv_ps(l, _mm256_min_ps(l, z), in));
					_mm256_storeu_ps(hi + i, _mm256_blendv_ps(h, _mm256_max_ps(h, z), in));
				}
				wa = _mm256_add_ps(wa, da);
				wb = _mm256_add_ps(wb, db);
			}
		}
	}
	_mm256_zeroupper();
}
void coverPlain(const float* v, const uint16_t* tri, size_t count, const Footing& f) {
	constexpr float inverse = 1.0f / kSample;
	for (size_t t = 0; t + 2 < count; t += 3) {
		const float* a = v + 3 * tri[t];
		const float* b = v + 3 * tri[t + 1];
		const float* c = v + 3 * tri[t + 2];
		const float area = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1]);
		if (std::fabs(area) < 1e-4f) continue;  // edge-on from above
		const float inv = 1.0f / area;
		const int i0 = std::max(f.i0, static_cast<int>(std::ceil((std::min({ a[0], b[0], c[0] }) - f.ox) * inverse)));
		const int i1 = std::min(f.i1, static_cast<int>(std::floor((std::max({ a[0], b[0], c[0] }) - f.ox) * inverse)));
		const int j0 = std::max(f.j0, static_cast<int>(std::ceil((std::min({ a[1], b[1], c[1] }) - f.oy) * inverse)));
		const int j1 = std::min(f.j1, static_cast<int>(std::floor((std::max({ a[1], b[1], c[1] }) - f.oy) * inverse)));
		for (int j = j0; j <= j1; ++j) {
			const float py = f.oy + j * kSample;
			float* lo = f.lo + static_cast<size_t>(j - f.j0) * f.st - f.i0;
			float* hi = f.hi + static_cast<size_t>(j - f.j0) * f.st - f.i0;
			for (int i = i0; i <= i1; ++i) {
				const float px = f.ox + i * kSample;
				const float wa = ((b[0] - px) * (c[1] - py) - (c[0] - px) * (b[1] - py)) * inv;
				const float wb = ((c[0] - px) * (a[1] - py) - (a[0] - px) * (c[1] - py)) * inv;
				const float wc = 1.0f - wa - wb;
				if (wa < -2e-5f || wb < -2e-5f || wc < -2e-5f) continue;
				const float z = wa * a[2] + wb * b[2] + wc * c[2];
				lo[i] = std::min(lo[i], z);
				hi[i] = std::max(hi[i], z);
			}
		}
	}
}

// exp(-x) for x in [0, 3]: a series at x / 8, squared three times (within 3e-5 of it).
float fade(float x) {
	const float y = x * -0.125f;
	float e = 1.0f + y * (1.0f + y * (0.5f + y * (1.0f / 6.0f + y * (1.0f / 24.0f + y * (1.0f / 120.0f)))));
	e *= e;
	e *= e;
	return e * e;
}

// One part's columns under water, into the body's: `pierce` where the part reaches out of the
// water (with the part's number where it reaches deepest), `under` where it does not.
struct Columns {
	float zs, headMax, depthMax;
	float* pierce;
	float* under;
	int16_t* part;
	int sw;
};
void columnsVector(const Footing& f, const Columns& c, int part) {
	const __m256 zs = _mm256_set1_ps(c.zs), floor = _mm256_set1_ps(c.zs - c.depthMax), most = _mm256_set1_ps(c.headMax), zero = _mm256_setzero_ps();
	const __m256 scale = _mm256_set1_ps(-0.125f / kDeepFade), one = _mm256_set1_ps(1.0f);
	const __m128i number = _mm_set1_epi16(static_cast<short>(part));
	for (int j = f.j0; j <= f.j1; ++j) {
		const float* lo = f.lo + static_cast<size_t>(j - f.j0) * f.st;
		const float* hi = f.hi + static_cast<size_t>(j - f.j0) * f.st;
		const size_t to = static_cast<size_t>(j) * c.sw + f.i0;
		for (int i = 0; i <= f.i1 - f.i0; i += 8) {
			const __m256 l = _mm256_loadu_ps(lo + i), h = _mm256_loadu_ps(hi + i);
			const __m256 s = _mm256_sub_ps(_mm256_min_ps(h, zs), _mm256_max_ps(l, floor));
			const __m256 in = _mm256_and_ps(_mm256_cmp_ps(h, l, _CMP_GE_OQ), _mm256_cmp_ps(s, zero, _CMP_GT_OQ));
			if (!_mm256_movemask_ps(in)) continue;
			const __m256 depth = _mm256_and_ps(in, _mm256_min_ps(s, most)), out = _mm256_cmp_ps(h, zs, _CMP_GE_OQ);
			const __m256 p = _mm256_loadu_ps(c.pierce + to + i), pn = _mm256_and_ps(out, depth);
			const __m256 deeper = _mm256_cmp_ps(pn, p, _CMP_GT_OQ);
			if (_mm256_movemask_ps(deeper)) {
				_mm256_storeu_ps(c.pierce + to + i, _mm256_max_ps(p, pn));
				const __m256i wide = _mm256_castps_si256(deeper);
				const __m128i which = _mm_packs_epi32(_mm256_castsi256_si128(wide), _mm256_extracti128_si256(wide, 1));
				__m128i* at = reinterpret_cast<__m128i*>(c.part + to + i);
				_mm_storeu_si128(at, _mm_blendv_epi8(_mm_loadu_si128(at), number, which));
			}
			const __m256 un = _mm256_andnot_ps(out, depth);
			if (_mm256_movemask_ps(_mm256_cmp_ps(un, zero, _CMP_GT_OQ))) {
				const __m256 y = _mm256_mul_ps(_mm256_sub_ps(zs, _mm256_max_ps(h, floor)), scale);
				__m256 e = _mm256_fmadd_ps(y, _mm256_set1_ps(1.0f / 120.0f), _mm256_set1_ps(1.0f / 24.0f));
				e = _mm256_fmadd_ps(y, e, _mm256_set1_ps(1.0f / 6.0f));
				e = _mm256_fmadd_ps(y, e, _mm256_set1_ps(0.5f));
				e = _mm256_fmadd_ps(y, e, one);
				e = _mm256_fmadd_ps(y, e, one);
				e = _mm256_mul_ps(e, e);
				e = _mm256_mul_ps(e, e);
				e = _mm256_mul_ps(e, e);
				_mm256_storeu_ps(c.under + to + i, _mm256_max_ps(_mm256_loadu_ps(c.under + to + i), _mm256_mul_ps(un, e)));
			}
		}
	}
	_mm256_zeroupper();
}
void columnsPlain(const Footing& f, const Columns& c, int part) {
	const float floor = c.zs - c.depthMax;
	for (int j = f.j0; j <= f.j1; ++j) {
		const float* lo = f.lo + static_cast<size_t>(j - f.j0) * f.st;
		const float* hi = f.hi + static_cast<size_t>(j - f.j0) * f.st;
		const size_t to = static_cast<size_t>(j) * c.sw + f.i0;
		for (int i = 0; i <= f.i1 - f.i0; ++i) {
			if (hi[i] < lo[i]) continue;
			const float s = std::min(hi[i], c.zs) - std::max(lo[i], floor);
			if (s <= 0.0f) continue;
			const float depth = std::min(s, c.headMax);
			if (hi[i] >= c.zs) {
				if (depth > c.pierce[to + i]) {
					c.pierce[to + i] = depth;
					c.part[to + i] = static_cast<int16_t>(part);
				}
			} else {
				c.under[to + i] = std::max(c.under[to + i], depth * fade((c.zs - std::max(hi[i], floor)) / kDeepFade));
			}
		}
	}
}

// A little of the box's margin on every side, so that the loops below need no borders: a cell
// for the blur to spread into and one more that stays empty.
constexpr int kBoxMargin = 2;

// (1 2 1) / 4 both ways over the box's inner cells.
void blur(std::vector<float>& cell, std::vector<float>& tmp, int w, int h) {
	tmp.assign(cell.size(), 0.0f);
	for (int j = 0; j < h; ++j) {
		const float* c = cell.data() + static_cast<size_t>(j) * w;
		float* o = tmp.data() + static_cast<size_t>(j) * w;
		for (int i = 1; i + 1 < w; ++i) o[i] = 0.25f * (c[i - 1] + 2.0f * c[i] + c[i + 1]);
	}
	for (int j = 1; j + 1 < h; ++j) {
		const float* c = tmp.data() + static_cast<size_t>(j) * w;
		float* o = cell.data() + static_cast<size_t>(j) * w;
		for (int i = 1; i + 1 < w; ++i) o[i] = 0.25f * (c[i - w] + 2.0f * c[i] + c[i + w]);
	}
}

// Smallest value of each cell's 3 x 3 neighbourhood.
void erode(const std::vector<float>& in, std::vector<float>& tmp, std::vector<float>& out, int w, int h) {
	tmp.assign(in.size(), 0.0f);
	out.assign(in.size(), 0.0f);
	for (int j = 0; j < h; ++j) {
		const float* c = in.data() + static_cast<size_t>(j) * w;
		float* o = tmp.data() + static_cast<size_t>(j) * w;
		for (int i = 1; i + 1 < w; ++i) {
			const float a = c[i - 1] < c[i] ? c[i - 1] : c[i];
			o[i] = a < c[i + 1] ? a : c[i + 1];
		}
	}
	for (int j = 1; j + 1 < h; ++j) {
		const float* c = tmp.data() + static_cast<size_t>(j) * w;
		float* o = out.data() + static_cast<size_t>(j) * w;
		for (int i = 1; i + 1 < w; ++i) {
			const float a = c[i - w] < c[i] ? c[i - w] : c[i];
			o[i] = a < c[i + w] ? a : c[i + w];
		}
	}
}

bool samePlace(const std::vector<Mat34>& a, const std::vector<Mat34>& b) {
	if (a.size() != b.size()) return false;
	for (size_t i = 0; i < a.size(); ++i)
		for (int r = 0; r < 3; ++r) {
			for (int k = 0; k < 3; ++k)
				if (std::fabs(a[i].m[r][k] - b[i].m[r][k]) > kSameTurn) return false;
			if (std::fabs(a[i].m[r][3] - b[i].m[r][3]) > kSameMove) return false;
		}
	return true;
}

}  // namespace

bool vectorCode() { return g_vector; }
void setVectorCode(bool on) { g_vector = on && kAvx2; }

struct Sim::Impl {
	explicit Impl(Sim& s) : owner(s), settings(s.settings) {}

	Sim& owner;
	Settings& settings;
	std::vector<float> planeZ;

	struct Tile {
		int plane = 0, gx = 0, gy = 0;
		int nb[9];                       // the 3 x 3 tiles around it, (dy + 1) * 3 + dx + 1; -1: none
		const float* water = nullptr;    // kN * kN, 1 on the water: allWater() for a full tile, else in masks
		bool full = false;               // every node on the water
		bool walls = false;              // ghostOf and ghosts are worked out (while it is simulated)
		int slot = -1;                   // its simulation state, or -1
		// Walls: each dry position of the kernel's pad (land, or no tile at all) that the
		// kernel reads takes the height of its mirror image in the water, so the edge
		// reflects waves the way a vertical wall does (no flow through it, the surface free
		// to rise and fall against it). ghostOf: pad position (rows of kPad) -> mirror pad
		// position, or -1; empty for tiles with water all around. ghosts: the same as pairs of
		// places in a pad as it is kept (rows of kStride), dry then mirror. Worked out when the
		// tile starts to be simulated (wallsOf) and dropped when it settles.
		std::vector<int16_t> ghostOf;
		std::vector<std::pair<int16_t, int16_t>> ghosts;
	};
	std::vector<Tile> tiles;
	std::vector<std::unique_ptr<float[]>> masks;  // the masks of the tiles that are not full
	std::unordered_map<int64_t, int> tileAt;

	struct Slot {
		alignas(64) float surface[3][kCells];
		alignas(64) float head[kCells];  // what bodies push with this step
		alignas(64) float dip[kCells];   // drawn = h - dip: bodies' dips pulled inside their waterlines
		alignas(64) float foam[kCells];  // white water made since it was last taken
		float* h = surface[0];           // the simulated surface
		float* hp = surface[1];          // ...a step ago
		float* next = surface[2];        // ...as the step under way leaves it
		int tile = -1;
		int place = -1;                  // in `awake`, or in `asleep`
		bool rests = false;
		bool hasHead = false, hasFoam = false;
		bool stirred = false;            // something that moves pushed it this step
		float amp = 0;                   // largest drawn |h - dip|
		int quiet = 0;
		FineTile* fine = nullptr;        // its fine band, while it has one
	};
	std::vector<std::unique_ptr<Slot>> slots;
	std::vector<int> freeSlots;
	std::vector<int> awake, asleep;     // simulated tiles: stepped, and at rest
	std::vector<int> wake;              // tiles to simulate from the next step on
	size_t foamed = 0;                  // slots with foam
	std::vector<std::unique_ptr<FineTile>> fineTiles;
	std::vector<FineTile*> freeFine, fines;  // ...at hand, and in use
	struct FineWake { int tile; float calm; };
	std::vector<FineWake> fineWake;     // tiles fine waves run into with the next step

	struct Shape {
		std::vector<Part> parts;
	};
	std::unordered_map<int, Shape> shapes;
	struct Sample {
		double t = 0, until = 0;        // when it was there: from the sample's time, as long as it stood still
		uint32_t serial = 0;
		std::vector<Mat34> m;
	};
	// A cell a body has left: what of its push still fades there.
	struct Left {
		float s, p, e;
		int plane, cx, cy;
	};
	// What a body pushes on one plane: a box of cells.
	struct Patch {
		int plane = -1;
		int x0 = 0, y0 = 0, w = 0, h = 0;
		std::vector<float> s;           // the slow (resting) part of `d`
		std::vector<float> p, d, e;     // what pierces the surface, what is under water, the dip drawn
		std::vector<float> churn;       // white water this step makes
		bool churns = false;
		std::vector<int> under;         // the tiles it lies on
		std::vector<float> depth;       // the samples of the pose, for the hook
		std::vector<int16_t> part;
		std::vector<float> fine;        // its push on the fine band, 2 w x 2 h cells; empty: none
		float fineStir = 0;             // how fast that changed with the pose, units/s
		bool entered = false;           // it was not in the water before this pose
		bool settled = false;
	};
	struct Body {
		int id = 0, shape = 0;
		std::deque<Sample> samples;
		bool present = false;
		bool moving = true;
		uint32_t posed = 0;             // the sample its patches are made from; 0: a place between two, or none
		std::vector<Mat34> pose;        // where it was placed last
		double posedAt = -1;            // when it was last seen there: its way since took that long, not a step
		double calmUntil = -1;          // until then it leaves no white wake (Sim::calm)
		float goes[2] = {};             // how fast all of it goes across the water, units/s, smoothed
		std::vector<Patch> patches;     // one for each plane it reaches
		std::vector<Left> trail;
		float share = 0;
		BodyWater water;
		float lp[3] = {};               // level and slopes, low-passed
		bool wet = false;               // `water` counts
		bool gone() const { return !present && patches.empty() && trail.empty(); }
	};
	std::unordered_map<int, Body> bodies;
	uint32_t serials = 0;
	struct Impulse {
		int plane;
		float x, y, depth, radius;
		bool shared = false;            // the fine band has its part of it
	};
	std::vector<Impulse> impulses;

	std::vector<Tap> kernel = expandKernel();
	double simTime = -1;
	double stepNow = kStep;             // the step the surface's velocities (h - hp) are in
	float ratio = 1.0f;                 // stepNow / kStep: per-step constants are scaled by it
	float strengthNow = 1.0f;
	uint64_t revision = 1;
	int movingBodies = 0;
	Stats stats;

	// scratch
	std::vector<Mat34> mats;
	std::vector<float> world, zlo, zhi, subP, subS, tmp, before;
	std::vector<int16_t> subPart, partBefore;
	struct Stirred { size_t cell; float change, lively; };
	std::vector<Stirred> stirred;       // cells a fast part has just gone into or left
	std::vector<float> lively;          // by part: whitens()
	std::vector<Patch> fresh;
	std::vector<std::pair<size_t, size_t>> spans;
	alignas(64) float pad[kPad * kStride];   // h + head of a tile and its kernel margin
	alignas(64) float vel[kPad * kStride];   // h - h_prev (the surface velocity), one cell of margin

	// ------------------------------------------------------------ tiles

	Slot* slotOf(int tile) { return tiles[tile].slot >= 0 ? slots[tiles[tile].slot].get() : nullptr; }
	const Slot* slotOf(int tile) const { return tiles[tile].slot >= 0 ? slots[tiles[tile].slot].get() : nullptr; }

	Slot* activate(int tile) {
		Tile& t = tiles[tile];
		if (t.slot >= 0) {
			Slot& S = *slots[t.slot];
			if (S.rests) rouse(S);
			return &S;
		}
		if (static_cast<int>(awake.size() + asleep.size()) >= settings.maxTiles) return nullptr;
		if (!t.walls) wallsOf(t);
		int s;
		if (!freeSlots.empty()) {
			s = freeSlots.back();
			freeSlots.pop_back();
		} else {
			s = static_cast<int>(slots.size());
			slots.push_back(std::make_unique<Slot>());
		}
		Slot& S = *slots[s];
		std::memset(S.surface, 0, sizeof S.surface);
		std::memset(S.head, 0, sizeof S.head);
		std::memset(S.dip, 0, sizeof S.dip);
		std::memset(S.foam, 0, sizeof S.foam);
		S.tile = tile;
		S.fine = nullptr;
		S.rests = S.hasHead = S.hasFoam = S.stirred = false;
		S.amp = 0;
		S.quiet = 0;
		t.slot = s;
		S.place = static_cast<int>(awake.size());
		awake.push_back(tile);
		return &S;
	}

	void unlist(std::vector<int>& list, Slot& S) {
		const int last = list.back();
		list[S.place] = last;
		slots[tiles[last].slot]->place = S.place;
		list.pop_back();
	}

	// A tile at rest is stepped again. What bodies push on it is added up anew with the next step.
	void rouse(Slot& S) {
		unlist(asleep, S);
		S.rests = false;
		S.quiet = 0;
		S.place = static_cast<int>(awake.size());
		awake.push_back(S.tile);
	}
	void rouseAll() {
		while (!asleep.empty()) rouse(*slotOf(asleep.back()));
	}

	void release(int tile) {
		Tile& t = tiles[tile];
		if (t.slot < 0) return;
		if (slots[t.slot]->hasFoam) --foamed;
		slots[t.slot]->hasFoam = false;
		if (slots[t.slot]->fine) dropFine(*slots[t.slot]);
		freeSlots.push_back(t.slot);
		t.slot = -1;
		// the walls go with the simulation state: a long shore would otherwise keep them all
		std::vector<int16_t>().swap(t.ghostOf);
		std::vector<std::pair<int16_t, int16_t>>().swap(t.ghosts);
		t.walls = false;
	}

	// The fine band of a tile, made when it is near enough and there is room for one more.
	FineTile* refine(int tile) {
		if (static_cast<int>(fines.size()) >= settings.fineTiles || !nearFine(tiles[tile], 1.0f)) return nullptr;
		Slot* S = activate(tile);
		if (!S || S->fine) return S ? S->fine : nullptr;
		if (freeFine.empty()) {
			fineTiles.push_back(std::make_unique<FineTile>());
			freeFine.push_back(fineTiles.back().get());
		}
		FineTile* f = freeFine.back();
		freeFine.pop_back();
		f->clear();
		f->tile = tile;
		f->young = true;
		fines.push_back(f);
		return S->fine = f;
	}
	void dropFine(Slot& S) {
		freeFine.push_back(S.fine);
		fines.erase(std::find(fines.begin(), fines.end(), S.fine));
		S.fine = nullptr;
	}
	bool nearFine(const Tile& T, float share) const {
		const float dx = (T.gx + 0.5f) * kTile - settings.eye[0], dy = (T.gy + 0.5f) * kTile - settings.eye[1], dz = planeZ[T.plane] - settings.eye[2], r = settings.fineRange * share;
		return dx * dx + dy * dy + dz * dz < r * r;
	}

	int tileOf(int plane, int cx, int cy, int& lx, int& ly) const {
		int gx = floorDiv(cx, kN), gy = floorDiv(cy, kN);
		auto it = tileAt.find(key3(plane, gx, gy));
		if (it == tileAt.end()) return -1;
		lx = cx - gx * kN;
		ly = cy - gy * kN;
		return it->second;
	}

	void addHead(int plane, int cx, int cy, float v, float dip) {
		int lx, ly;
		int t = tileOf(plane, cx, cy, lx, ly);
		if (t < 0 || !tiles[t].water[ly * kN + lx]) return;
		Slot* S = activate(t);
		if (!S) return;
		S->head[ly * kN + lx] += v;
		S->dip[ly * kN + lx] += dip;
		S->hasHead = S->stirred = true;
	}

	// The drawn height of cell (cx, cy) of `tile`'s neighbourhood (cx, cy in [-kR, kN + kR)):
	// the simulated surface less the dip under bodies; dry cells show their mirror image.
	float displayAt(int tile, int cx, int cy) const {
		const Tile& T = tiles[tile];
		if (!T.ghostOf.empty()) {
			int q = T.ghostOf[(cy + kR) * kPad + cx + kR];
			if (q >= 0) {
				cx = q % kPad - kR;
				cy = q / kPad - kR;
			}
		}
		int dx = cx < 0 ? -1 : (cx >= kN ? 1 : 0), dy = cy < 0 ? -1 : (cy >= kN ? 1 : 0);
		int t = T.nb[(dy + 1) * 3 + dx + 1];
		if (t < 0) return 0;
		const Slot* S = slotOf(t);
		if (!S) return 0;
		int k = (cy - dy * kN) * kN + (cx - dx * kN);
		return S->h[k] - S->dip[k];
	}

	// The walls of one tile: mirror positions for the dry cells of its pad. A full tile with full
	// tiles all around has none, which open water shows at once. The work is bounded per tile (its
	// pad, each dry cell probing at most (2 (kR + 2) + 1)^2 positions).
	void wallsOf(Tile& t) {
		t.walls = true;
		t.ghostOf.clear();
		t.ghosts.clear();
		if (t.full) {
			bool open = true;
			for (int n = 0; n < 9 && open; ++n) open = t.nb[n] >= 0 && tiles[t.nb[n]].full;
			if (open) return;
		}
		const int search = kR + 2;
		uint8_t wet[kPad * kPad];
		bool dry = false;
		for (int py = 0; py < kPad; ++py)
			for (int px = 0; px < kPad; ++px) {
				int cx = px - kR, cy = py - kR;
				int dx = cx < 0 ? -1 : (cx >= kN ? 1 : 0), dy = cy < 0 ? -1 : (cy >= kN ? 1 : 0);
				int nt = t.nb[(dy + 1) * 3 + dx + 1];
				bool w = nt >= 0 && tiles[nt].water[(cy - dy * kN) * kN + (cx - dx * kN)] > 0;
				wet[py * kPad + px] = w;
				dry |= !w;
			}
		if (!dry) return;
		const auto place = [](int q) { return static_cast<int16_t>((q / kPad) * kStride + q % kPad + kOrg - kR); };
		t.ghostOf.assign(kPad * kPad, -1);
		for (int py = 0; py < kPad; ++py)
			for (int px = 0; px < kPad; ++px) {
				if (wet[py * kPad + px]) continue;
				// only what the kernel (radius kR + 0.5) of one of the tile's own cells reads
				int ox = std::max({ kR - px, 0, px - (kR + kN - 1) }), oy = std::max({ kR - py, 0, py - (kR + kN - 1) });
				if (ox * ox + oy * oy > (kR + 1) * (kR + 1)) continue;
				int best = -1, bestD = 1 << 30;
				for (int sy = -search; sy <= search; ++sy)
					for (int sx = -search; sx <= search; ++sx) {
						int qx = px + sx, qy = py + sy;
						if (qx < 0 || qy < 0 || qx >= kPad || qy >= kPad || !wet[qy * kPad + qx]) continue;
						int d = sx * sx + sy * sy;
						if (d < bestD) {
							bestD = d;
							best = qy * kPad + qx;
						}
					}
				if (best < 0) continue;
				// reflect through the wall, which runs half a cell beyond the nearest water
				int wx = best % kPad, wy = best / kPad;
				int mx = 2 * wx + (px > wx) - (px < wx) - px, my = 2 * wy + (py > wy) - (py < wy) - py;
				int q = (mx >= 0 && my >= 0 && mx < kPad && my < kPad && wet[my * kPad + mx]) ? my * kPad + mx : best;
				t.ghostOf[py * kPad + px] = static_cast<int16_t>(q);
				t.ghosts.push_back({ place(py * kPad + px), place(q) });
			}
	}

	// ------------------------------------------------------------ bodies

	// Where body b is at time t: its matrices, and the number of the sample when it stands still
	// there (0: on its way between two).
	bool interpolate(const Body& b, double t, std::vector<Mat34>& out, uint32_t& serial) const {
		if (b.samples.empty()) return false;
		const Sample* a = &b.samples.front();
		const Sample* c = nullptr;
		for (const Sample& s : b.samples) {
			if (s.t <= t) {
				a = &s;
				continue;
			}
			c = &s;
			break;
		}
		if (!c || t <= a->until || c->m.size() != a->m.size() || c->t - a->until < 1e-6 || t < a->t) {
			out = a->m;
			serial = a->serial;
			return true;
		}
		const float u = static_cast<float>(std::clamp((t - a->until) / (c->t - a->until), 0.0, 1.0));
		serial = u >= 1.0f ? c->serial : 0;
		out.resize(a->m.size());
		for (size_t i = 0; i < out.size(); ++i)
			for (int r = 0; r < 3; ++r)
				for (int k = 0; k < 4; ++k) out[i].m[r][k] = a->m[i].m[r][k] + (c->m[i].m[r][k] - a->m[i].m[r][k]) * u;
		return true;
	}

	// The slow parts of a patch's cells outside a box (none: all of them) go on as a trail.
	void leave(Body& b, const Patch& o, const Patch* now, float keepP) {
		for (int j = 0; j < o.h; ++j)
			for (int i = 0; i < o.w; ++i) {
				const int cx = o.x0 + i, cy = o.y0 + j;
				if (now && cx >= now->x0 && cy >= now->y0 && cx < now->x0 + now->w && cy < now->y0 + now->h) continue;
				const size_t k = static_cast<size_t>(j) * o.w + i;
				if (o.s[k] > 1e-4f || o.p[k] * keepP > 1e-4f) b.trail.push_back({ o.s[k], o.p[k] * keepP, o.e[k] * keepP, o.plane, cx, cy });
			}
	}

	// How white each part of a body leaves the water it is drawn through on its way to its pose in `mats`:
	// by how fast the whole body goes across the water (a leg that swings is fast in a stroll, too), and
	// only parts that are fast themselves. Not what falls, nor what sinks for a second after it fell in: that
	// is told as one splash (StepHook::body). False: no part leaves any.
	bool whitens(Body& b, bool enters, double t, float dt) {
		if (!settings.foam || b.pose.size() != mats.size() || mats.empty()) return false;
		lively.assign(mats.size(), 0.0f);
		float way[3] = {};
		bool any = false;
		for (size_t i = 0; i < mats.size(); ++i) {
			const Mat34 &now = mats[i], &then = b.pose[i];
			const float dx = now.m[0][3] - then.m[0][3], dy = now.m[1][3] - then.m[1][3], dz = now.m[2][3] - then.m[2][3], across = std::sqrt(dx * dx + dy * dy);
			way[0] += dx, way[1] += dy, way[2] += dz;
			if (across <= kFoamPart * dt || -dz > across) continue;
			lively[i] = 1;
			any = true;
		}
		const float each = 1.0f / (static_cast<float>(mats.size()) * dt), follow = enters ? 1.0f : std::min(dt / 0.25f, 1.0f);
		for (int k = 0; k < 2; ++k) b.goes[k] += (way[k] * each - b.goes[k]) * follow;  // (arms that swing do not run)
		// one that falls in is told as a splash a moment later
		if (enters && -way[2] * each > kFoamFrom) b.calmUntil = std::max(b.calmUntil, t + 0.15);
		if (!any || enters || t < b.calmUntil) return false;
		const float share = std::min((std::hypot(b.goes[0], b.goes[1]) - kFoamFrom) / (kFoamFull - kFoamFrom), 1.0f);
		if (share <= 0) return false;
		for (float& v : lively) v *= share;
		return true;
	}
	// The white wake of a body on its way from `old` to P: where it goes in, and where the water closes
	// behind it, along the middle of each part. (The change of depth in a cell says how much water, not how
	// fast: at the edge of a box that drifts by it is as sudden as in a fall.)
	void whiteWake(Patch& P, const Patch& old) {
		const auto partIn = [](const Patch& p, int i, int j) {
			const size_t q = static_cast<size_t>(2 * j) * 2 * p.w + 2 * i, row = 2 * static_cast<size_t>(p.w);
			for (const size_t k : { q, q + 1, q + row, q + row + 1 })
				if (p.part[k] >= 0) return static_cast<int>(p.part[k]);
			return -1;
		};
		stirred.clear();
		float most[2] = {}, deepest = kFoamShallow;
		for (int j = 1; j + 1 < P.h; ++j)
			for (int i = 1; i + 1 < P.w; ++i) {
				const int oi = P.x0 + i - old.x0, oj = P.y0 + j - old.y0;
				const bool was = oi >= 0 && oj >= 0 && oi < old.w && oj < old.h;
				const size_t c = static_cast<size_t>(j) * P.w + i;
				const float before = was ? old.p[static_cast<size_t>(oj) * old.w + oi] : 0.0f, change = P.p[c] - before;
				if (std::fabs(change) < 1e-3f) continue;
				const int part = change > 0 ? partIn(P, i, j) : (was ? partIn(old, oi, oj) : -1);
				const float v = part < 0 ? 0.0f : lively[std::min<size_t>(part, lively.size() - 1)];
				if (v <= 0) continue;
				most[change < 0] = std::max(most[change < 0], std::fabs(change));
				deepest = std::max({ deepest, P.p[c], before });
				stirred.push_back({ c, change, v });
			}
		for (const Stirred& q : stirred) {
			const float over = std::fabs(q.change) - kFoamMiddle * most[q.change < 0];
			if (over <= 0) continue;
			const float dx = (P.x0 + static_cast<int>(q.cell % P.w)) * kCell - settings.eye[0], dy = (P.y0 + static_cast<int>(q.cell / P.w)) * kCell - settings.eye[1], dz = planeZ[P.plane] - settings.eye[2];
			const float seen = std::clamp((std::sqrt(dx * dx + dy * dy + dz * dz) - kFoamEye) / kFoamEye, 0.0f, 1.0f);
			if (seen <= 0) continue;
			P.churn[q.cell] = over / deepest * (q.change > 0 ? kFoamGain : kFoamLoss) * q.lively * seen;
			P.churns = true;
		}
	}

	// The push of body b at the pose in `mats`. Each column where the body pierces the surface
	// presses with the depth it reaches below it there (capped), as a pressure patch does in linear
	// ship-wave theory: moving, that makes the bow wave, the trough behind and the wake; at rest,
	// the surface settles into the body's dip and lies flat around it. Parts wholly under water
	// push only with what changed lately (high-passed with settings.tau), and less the deeper they
	// are: a body resting on the bottom leaves the surface alone, one moving under it does not. The
	// surface is simulated with the push blurred over a cell, which keeps grid noise down; what is
	// drawn has the dip pulled back a cell inside the waterline, so it stays hidden in the body
	// (hollow hulls stay dry inside) and the water around a floating body shows no moat.
	void place(Body& b, const Shape& shape, double t, float dt) {
		// its way since it was last placed took so long: more than a step after a long frame
		if (b.posedAt >= 0) dt = std::max(dt, static_cast<float>(std::min(t - b.posedAt, 100.0)));
		const std::vector<Part>& parts = shape.parts;
		const float k = settings.strength;
		// parts in world space, and their bounds
		world.clear();
		spans.clear();
		float x0 = 1e30f, y0 = 1e30f, z0 = 1e30f, x1 = -1e30f, y1 = -1e30f, z1 = -1e30f;
		for (size_t pi = 0; pi < parts.size(); ++pi) {
			const Mat34& M = mats.size() == 1 ? mats[0] : mats[std::min(pi, mats.size() - 1)];
			const std::vector<float>& v = parts[pi].v;
			spans.push_back({ world.size(), v.size() / 3 });
			for (size_t c = 0; c + 2 < v.size(); c += 3) {
				const float x = M.m[0][0] * v[c] + M.m[0][1] * v[c + 1] + M.m[0][2] * v[c + 2] + M.m[0][3];
				const float y = M.m[1][0] * v[c] + M.m[1][1] * v[c + 1] + M.m[1][2] * v[c + 2] + M.m[1][3];
				const float z = M.m[2][0] * v[c] + M.m[2][1] * v[c + 1] + M.m[2][2] * v[c + 2] + M.m[2][3];
				world.push_back(x);
				world.push_back(y);
				world.push_back(z);
				x0 = std::min(x0, x); x1 = std::max(x1, x);
				y0 = std::min(y0, y); y1 = std::max(y1, y);
				z0 = std::min(z0, z); z1 = std::max(z1, z);
			}
		}
		const bool bounded = SurfaceLimits::InRange(x0, -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate) &&
		    SurfaceLimits::InRange(x1, x0, SurfaceLimits::Coordinate) &&
		    SurfaceLimits::InRange(y0, -SurfaceLimits::Coordinate, SurfaceLimits::Coordinate) &&
		    SurfaceLimits::InRange(y1, y0, SurfaceLimits::Coordinate);
		size_t used = 0;
		for (int plane = 0; bounded && plane < static_cast<int>(planeZ.size()); ++plane) {
			const float zs = planeZ[plane];
			if (z0 > zs + 1.0f || z1 < zs - settings.depthMax) continue;
			const int cx0 = static_cast<int>(std::floor(x0 / kCell + 0.5f)) - kBoxMargin, cx1 = static_cast<int>(std::floor(x1 / kCell + 0.5f)) + kBoxMargin;
			const int cy0 = static_cast<int>(std::floor(y0 / kCell + 0.5f)) - kBoxMargin, cy1 = static_cast<int>(std::floor(y1 / kCell + 0.5f)) + kBoxMargin;
			const int w = cx1 - cx0 + 1, h = cy1 - cy0 + 1;
			if (w > kMaxBodyCells + 2 || h > kMaxBodyCells + 2) continue;
			bool any = false;
			for (int gy = floorDiv(cy0, kN); gy <= floorDiv(cy1, kN) && !any; ++gy)
				for (int gx = floorDiv(cx0, kN); gx <= floorDiv(cx1, kN) && !any; ++gx) any = tileAt.count(key3(plane, gx, gy)) != 0;
			if (!any) continue;  // another plane's height, no water of it here
			if (used == fresh.size()) fresh.emplace_back();
			Patch& P = fresh[used++];
			P.plane = plane;
			P.x0 = cx0; P.y0 = cy0; P.w = w; P.h = h;
			const int sw = 2 * w, sh = 2 * h;
			const size_t samples = static_cast<size_t>(sw) * sh + 8;  // eight spare: whole vectors at the end
			subP.assign(samples, 0.0f);
			subS.assign(samples, 0.0f);
			subPart.assign(samples, -1);
			for (size_t pi = 0; pi < parts.size(); ++pi) cover(world.data() + spans[pi].first, spans[pi].second, parts[pi].tri, static_cast<int>(pi), zs, cx0, cy0, sw, sh);
			// cells: the mean of their samples (partly covered edge cells press less)
			const size_t cells = static_cast<size_t>(w) * h;
			P.p.resize(cells);
			P.d.resize(cells);
			for (int j = 0; j < h; ++j) {
				const float* a = subP.data() + static_cast<size_t>(2 * j) * sw;
				const float* c = subS.data() + static_cast<size_t>(2 * j) * sw;
				float* p = P.p.data() + static_cast<size_t>(j) * w;
				float* d = P.d.data() + static_cast<size_t>(j) * w;
				for (int i = 0; i < w; ++i) {
					p[i] = 0.25f * (a[2 * i] + a[2 * i + 1] + a[2 * i + sw] + a[2 * i + 1 + sw]);
					d[i] = 0.25f * (c[2 * i] + c[2 * i + 1] + c[2 * i + sw] + c[2 * i + 1 + sw]);
				}
			}
			// the drawn dip stays a cell inside the waterline, where the body hides it
			erode(P.p, tmp, P.e, w, h);
			blur(P.d, tmp, w, h);
			blur(P.p, tmp, w, h);
			for (size_t c = 0; c < cells; ++c) {
				P.p[c] *= k;
				P.d[c] *= k;
				P.e[c] *= k;
			}
			P.depth.assign(subP.begin(), subP.begin() + static_cast<ptrdiff_t>(samples - 8));
			P.part.assign(subPart.begin(), subPart.begin() + static_cast<ptrdiff_t>(samples - 8));
			P.fine.clear();
			P.fineStir = 0;
			if (settings.fineTiles > 0) {
				const float dx = (cx0 + 0.5f * w) * kCell - settings.eye[0], dy = (cy0 + 0.5f * h) * kCell - settings.eye[1], reach = settings.fineRange + 0.5f * (w + h) * kCell;
				if (dx * dx + dy * dy < reach * reach) finePush(P.depth.data(), w, h, k, P.fine);
			}
			P.s.assign(cells, 0.0f);
			P.churn.assign(settings.foam ? cells : 0, 0.0f);
			P.churns = false;
			P.settled = false;
			// what it was on this plane a step ago
			Patch* old = nullptr;
			for (Patch& o : b.patches)
				if (o.plane == plane) old = &o;
			if (old) {
				leave(b, *old, &P, 0.0f);
				const int i0 = std::max(0, old->x0 - cx0), i1 = std::min(w, old->x0 + old->w - cx0);
				for (int j = std::max(0, old->y0 - cy0); j < std::min(h, old->y0 + old->h - cy0); ++j)
					for (int i = i0; i < i1; ++i)
						P.s[static_cast<size_t>(j) * w + i] = old->s[static_cast<size_t>(j + cy0 - old->y0) * old->w + (i + cx0 - old->x0)];
			}
			P.entered = !old;
			if (!P.fine.empty()) {
				float change = 0;
				for (int j = 0; j < 2 * h; ++j)
					for (int i = 0; i < 2 * w; ++i) {
						float was = 0;
						if (old && !old->fine.empty()) {
							const int oi = i + 2 * (cx0 - old->x0), oj = j + 2 * (cy0 - old->y0);
							if (oi >= 0 && oj >= 0 && oi < 2 * old->w && oj < 2 * old->h) was = old->fine[static_cast<size_t>(oj) * 2 * old->w + oi];
						}
						change = std::max(change, std::fabs(P.fine[static_cast<size_t>(j) * 2 * w + i] - was));
					}
				P.fineStir = change / dt;
			}
			// back over cells it had left
			for (size_t q = 0; q < b.trail.size();) {
				const Left& l = b.trail[q];
				const int ci = l.cx - cx0, cj = l.cy - cy0;
				if (l.plane == plane && ci >= 0 && cj >= 0 && ci < w && cj < h) {
					P.s[static_cast<size_t>(cj) * w + ci] += l.s;
					b.trail[q] = b.trail.back();
					b.trail.pop_back();
				} else {
					++q;
				}
			}
			if (whitens(b, !old, t, dt)) whiteWake(P, *old);
			P.under.clear();
			for (int gy = floorDiv(cy0, kN); gy <= floorDiv(cy1, kN); ++gy)
				for (int gx = floorDiv(cx0, kN); gx <= floorDiv(cx1, kN); ++gx) {
					auto it = tileAt.find(key3(plane, gx, gy));
					if (it != tileAt.end()) P.under.push_back(it->second);
				}
			if (owner.hook) {
				onlyOnWater(P);
				tellHook(b, P, old, t, dt);
			}
		}
		// planes it has left: what pierced them is gone at once (the water rushes in)
		for (Patch& o : b.patches) {
			bool still = false;
			for (size_t q = 0; q < used; ++q) still |= fresh[q].plane == o.plane;
			if (still) continue;
			leave(b, o, nullptr, 0.0f);
			if (owner.hook) tellHook(b, Patch {}, &o, t, dt);
		}
		// how much of it is under water: each part by its bounds
		float all = 0, in = 0;
		if (used) {
			const float zs = planeZ[fresh[0].plane];
			for (const auto& span : spans) {
				float a0 = 1e30f, a1 = -1e30f, b0 = 1e30f, b1 = -1e30f, c0 = 1e30f, c1 = -1e30f;
				for (size_t c = 0; c < span.second; ++c) {
					const float* v = world.data() + span.first + 3 * c;
					a0 = std::min(a0, v[0]); a1 = std::max(a1, v[0]);
					b0 = std::min(b0, v[1]); b1 = std::max(b1, v[1]);
					c0 = std::min(c0, v[2]); c1 = std::max(c1, v[2]);
				}
				const float size = std::max(a1 - a0, 0.0f) * std::max(b1 - b0, 0.0f) * std::max(c1 - c0, 0.0f);
				all += size;
				in += size * std::clamp((zs - c0) / std::max(c1 - c0, 1e-3f), 0.0f, 1.0f);
			}
		}
		b.share = all > 0 ? in / all : 0.0f;
		b.patches.resize(used);
		for (size_t q = 0; q < used; ++q) std::swap(b.patches[q], fresh[q]);
	}

	// What a body reaches beside the water (the dry floor round a raised pool) is no water to throw.
	void onlyOnWater(Patch& P) {
		for (int gy = floorDiv(P.y0, kN); gy <= floorDiv(P.y0 + P.h - 1, kN); ++gy)
			for (int gx = floorDiv(P.x0, kN); gx <= floorDiv(P.x0 + P.w - 1, kN); ++gx) {
				const auto it = tileAt.find(key3(P.plane, gx, gy));
				const Tile* T = it == tileAt.end() ? nullptr : &tiles[it->second];
				if (T && T->full) continue;
				for (int cy = std::max(P.y0, gy * kN); cy < std::min(P.y0 + P.h, gy * kN + kN); ++cy)
					for (int cx = std::max(P.x0, gx * kN); cx < std::min(P.x0 + P.w, gx * kN + kN); ++cx) {
						if (T && T->water[(cy - gy * kN) * kN + cx - gx * kN] > 0) continue;
						for (int q = 0; q < 4; ++q) {
							const size_t k = static_cast<size_t>(2 * (cy - P.y0) + (q >> 1)) * 2 * P.w + 2 * (cx - P.x0) + (q & 1);
							P.depth[k] = 0;
							P.part[k] = -1;
						}
					}
			}
	}

	// One part of the body into the samples of its box.
	void cover(const float* v, size_t corners, const std::vector<uint16_t>& tri, int part, float zs, int cx0, int cy0, int sw, int sh) {
		float x0 = 1e30f, y0 = 1e30f, x1 = -1e30f, y1 = -1e30f, zmin = 1e30f;
		for (size_t c = 0; c < corners; ++c) {
			x0 = std::min(x0, v[3 * c]); x1 = std::max(x1, v[3 * c]);
			y0 = std::min(y0, v[3 * c + 1]); y1 = std::max(y1, v[3 * c + 1]);
			zmin = std::min(zmin, v[3 * c + 2]);
		}
		if (zmin >= zs) return;  // wholly above the water
		Footing f;
		// sample (i, j) sits at ((cx0 + 0.5 i - 0.25) kCell, (cy0 + 0.5 j - 0.25) kCell)
		f.ox = (cx0 - 0.25f) * kCell;
		f.oy = (cy0 - 0.25f) * kCell;
		f.i0 = std::max(0, static_cast<int>(std::ceil((x0 - f.ox) / kSample)));
		f.i1 = std::min(sw - 1, static_cast<int>(std::floor((x1 - f.ox) / kSample)));
		f.j0 = std::max(0, static_cast<int>(std::ceil((y0 - f.oy) / kSample)));
		f.j1 = std::min(sh - 1, static_cast<int>(std::floor((y1 - f.oy) / kSample)));
		if (f.i1 < f.i0 || f.j1 < f.j0) return;
		f.st = (f.i1 - f.i0 + 8) & ~7;
		const size_t size = static_cast<size_t>(f.st) * (f.j1 - f.j0 + 1) + 8;
		zlo.assign(size, 1e30f);
		zhi.assign(size, -1e30f);
		f.lo = zlo.data();
		f.hi = zhi.data();
		const Columns c { zs, settings.headMax, settings.depthMax, subP.data(), subS.data(), subPart.data(), sw };
		if (g_vector) {
			coverVector(v, tri.data(), tri.size(), f);
			columnsVector(f, c, part);
		} else {
			coverPlain(v, tri.data(), tri.size(), f);
			columnsPlain(f, c, part);
		}
	}

	// The body's step for whoever makes the water fly: both sets of samples on one grid.
	void tellHook(Body& b, const Patch& now, const Patch* old, double t, float dt) {
		const Patch& any = now.w ? now : *old;
		int x0 = any.x0, y0 = any.y0, x1 = any.x0 + any.w, y1 = any.y0 + any.h;
		if (old && now.w) {
			x0 = std::min(x0, old->x0); y0 = std::min(y0, old->y0);
			x1 = std::max(x1, old->x0 + old->w); y1 = std::max(y1, old->y0 + old->h);
			if (x1 - x0 > 2 * kMaxBodyCells || y1 - y0 > 2 * kMaxBodyCells) return;  // it jumped
		}
		const int w = 2 * (x1 - x0), h = 2 * (y1 - y0);
		const auto lay = [&](const Patch& p, std::vector<float>& depth, std::vector<int16_t>& part) {
			depth.assign(static_cast<size_t>(w) * h, 0.0f);
			part.assign(depth.size(), -1);
			for (int j = 0; j < 2 * p.h; ++j) {
				const size_t to = static_cast<size_t>(j + 2 * (p.y0 - y0)) * w + 2 * (p.x0 - x0), from = static_cast<size_t>(j) * 2 * p.w;
				std::memcpy(depth.data() + to, p.depth.data() + from, sizeof(float) * 2 * p.w);
				std::memcpy(part.data() + to, p.part.data() + from, sizeof(int16_t) * 2 * p.w);
			}
		};
		std::vector<float>& depthNow = subP;
		std::vector<int16_t>& partNow = subPart;
		if (now.w) lay(now, depthNow, partNow);
		else lay(Patch {}, depthNow, partNow);
		lay(old ? *old : Patch {}, before, partBefore);
		BodyStep s;
		s.id = b.id;
		s.plane = any.plane;
		s.time = t;
		s.dt = dt;
		s.z = planeZ[any.plane];
		s.x0 = (x0 - 0.25f) * kCell;
		s.y0 = (y0 - 0.25f) * kCell;
		s.w = w;
		s.h = h;
		s.depth = depthNow.data();
		s.before = before.data();
		s.part = partNow.data();
		s.partBefore = partBefore.data();
		s.now = mats.data();
		s.then = b.pose.size() == mats.size() ? b.pose.data() : mats.data();
		s.parts = static_cast<int>(mats.size());
		s.first = !old;
		owner.hook->body(s);
	}

	// First half of a step for one body: where it is, what it covers now, whether it stirs the
	// water. The tiles it stirs are awake afterwards.
	void prepare(Body& b, double t, float dt) {
		const float follow = std::min(1.0f, dt / std::max(settings.tau, 0.01f));
		const float gone = b.present ? 1.0f : std::min(1.0f, dt / kFadeTau);
		uint32_t serial = 0;
		auto sh = shapes.find(b.shape);
		const bool posed = b.present && interpolate(b, t, mats, serial);
		bool moved = false;
		if (posed && sh == shapes.end()) {
			b.posed = serial;  // of a shape nobody has told yet: nothing to push with
		} else if (posed) {
			moved = serial == 0 || serial != b.posed;
			if (moved) {
				for (const Patch& p : b.patches)
					for (int ti : p.under) stir(ti);
				// One that lay still did so until its sample ends; and one that has lain still for a
				// while is not looked at in every frame, so it may have set out that much sooner.
				for (const Sample& q : b.samples)
					if (b.posed && q.serial == b.posed) b.posedAt = std::max(b.posedAt, std::min(q.until, t - dt)) - (q.until - q.t > 0.5 ? kSeldom : 0.0);
				place(b, sh->second, t, dt);
				b.pose = mats;
				b.posed = serial;
			}
			b.posedAt = t;
		} else if (!b.patches.empty()) {
			// out of the water's reach, or gone: a body that is gone altogether lets go over kFadeTau
			// rather than leaving a hole at once
			for (const Patch& p : b.patches) {
				for (int ti : p.under) stir(ti);
				leave(b, p, nullptr, b.present ? 0.0f : 1.0f);
			}
			b.patches.clear();
			b.posed = 0;
			moved = true;
		}
		bool settled = true;
		for (Patch& p : b.patches) {
			if (!moved && p.settled) continue;
			float off = 0;
			const size_t cells = p.s.size();
			for (size_t c = 0; c < cells; ++c) {
				p.s[c] += (p.d[c] - p.s[c]) * follow;
				const float o = std::fabs(p.d[c] - p.s[c]);
				off = o > off ? o : off;
			}
			p.settled = !moved && off < kSettled;
			if (p.settled) p.s = p.d;
			if (!moved && p.churns) p.churns = false;
			settled = settled && p.settled;
			for (int ti : p.under) stir(ti);
		}
		for (size_t q = 0; q < b.trail.size();) {
			Left& l = b.trail[q];
			l.s -= l.s * follow;
			l.p -= l.p * gone;
			l.e -= l.e * gone;
			if (std::fabs(l.s) < 1e-4f && std::fabs(l.p) < 1e-4f && std::fabs(l.e) < 1e-4f) {
				b.trail[q] = b.trail.back();
				b.trail.pop_back();
			} else {
				int lx, ly;
				const int ti = tileOf(l.plane, l.cx, l.cy, lx, ly);
				if (ti >= 0) stir(ti);
				++q;
			}
		}
		b.moving = moved || !settled || !b.trail.empty();
	}
	void stir(int tile) {
		if (Slot* S = slotOf(tile))
			if (S->rests) rouse(*S);
	}

	// Second half: its heads and dips on the tiles that are awake.
	void push(Body& b) {
		for (Patch& p : b.patches) {
			for (int ti : p.under) {
				const Tile& T = tiles[ti];
				const int i0 = std::max(p.x0, T.gx * kN), i1 = std::min(p.x0 + p.w, T.gx * kN + kN);
				const int j0 = std::max(p.y0, T.gy * kN), j1 = std::min(p.y0 + p.h, T.gy * kN + kN);
				Slot* S = slotOf(ti);
				if (!S) {
					// a new tile only for a push that is there
					float any = 0;
					for (int cy = j0; cy < j1; ++cy) {
						const size_t q = static_cast<size_t>(cy - p.y0) * p.w - p.x0;
						for (int cx = i0; cx < i1; ++cx) any = std::max(any, std::max(p.p[q + cx], std::max(p.d[q + cx], p.s[q + cx])));
					}
					if (any <= 0.0f || !(S = activate(ti))) continue;
				}
				if (S->rests) continue;
				S->hasHead = true;
				S->stirred = S->stirred || b.moving;
				for (int cy = j0; cy < j1; ++cy) {
					const ptrdiff_t q = static_cast<ptrdiff_t>(cy - p.y0) * p.w - p.x0, r = static_cast<ptrdiff_t>(cy - T.gy * kN) * kN - T.gx * kN;
					const float *pp = p.p.data() + q, *pd = p.d.data() + q, *ps = p.s.data() + q, *pe = p.e.data() + q, *water = T.water + r;
					float* head = S->head + r;
					float* dip = S->dip + r;
					for (int cx = i0; cx < i1; ++cx) {
						head[cx] += water[cx] * (pp[cx] + pd[cx] - ps[cx]);
						dip[cx] += water[cx] * (pe[cx] - pp[cx]);
					}
				}
				if (p.churns) {
					for (int cy = j0; cy < j1; ++cy)
						for (int cx = i0; cx < i1; ++cx) {
							const float c = p.churn[static_cast<size_t>(cy - p.y0) * p.w + (cx - p.x0)];
							if (c > 0) whiten(*S, T, (cy - T.gy * kN) * kN + cx - T.gx * kN, c);
						}
				}
			}
			p.churns = false;
		}
		for (const Left& l : b.trail) addHead(l.plane, l.cx, l.cy, l.p - l.s, l.e - l.p);
	}

	void whiten(Slot& S, const Tile& T, int k, float amount) {
		if (!T.water[k]) return;
		if (!S.hasFoam) {
			S.hasFoam = true;
			++foamed;
		}
		S.foam[k] += std::min(amount, 1.0f) * (1.0f - S.foam[k]);  // (it fills up, it does not add up)
	}

	// The free water (h + head) under a body, for what the water does to it.
	void feel(Body& b, float dt) {
		const Patch* p = b.patches.empty() ? nullptr : &b.patches.front();
		if (p && !b.moving && b.wet) {
			bool rests = true;
			for (int ti : p->under) {
				const Slot* S = slotOf(ti);
				rests = rests && (!S || S->rests);
			}
			if (rests) {
				b.water.vz = b.water.tiltX = b.water.tiltY = 0;
				return;
			}
		}
		double w = 0, x = 0, y = 0, f = 0, xx = 0, yy = 0, xf = 0, yf = 0;
		if (p) {
			const double ox = (p->x0 + 0.5 * p->w) * kCell, oy = (p->y0 + 0.5 * p->h) * kCell;
			for (int ti : p->under) {
				const Tile& T = tiles[ti];
				const Slot* S = slotOf(ti);
				if (!S) continue;
				for (int cy = std::max(p->y0, T.gy * kN); cy < std::min(p->y0 + p->h, T.gy * kN + kN); ++cy)
					for (int cx = std::max(p->x0, T.gx * kN); cx < std::min(p->x0 + p->w, T.gx * kN + kN); ++cx) {
						const size_t c = static_cast<size_t>(cy - p->y0) * p->w + (cx - p->x0);
						const float in = std::max(p->p[c], p->d[c]);
						if (in <= 0.05f) continue;
						const int q = (cy - T.gy * kN) * kN + cx - T.gx * kN;
						if (!T.water[q]) continue;
						const double v = S->h[q] + S->head[q], dx = cx * kCell - ox, dy = cy * kCell - oy;
						w += 1; x += dx; y += dy; f += v;
						xx += dx * dx; yy += dy * dy; xf += dx * v; yf += dy * v;
					}
			}
		}
		if (w < 1) {
			b.wet = false;
			return;
		}
		const double mx = x / w, my = y / w, mf = f / w, vx = xx / w - mx * mx, vy = yy / w - my * my;
		const float now[3] = { static_cast<float>(mf), vx > 4 ? static_cast<float>((xf / w - mx * mf) / vx) : 0.0f, vy > 4 ? static_cast<float>((yf / w - my * mf) / vy) : 0.0f };
		BodyWater& o = b.water;
		if (!b.wet || o.plane != p->plane) {
			o = {};
			for (int i = 0; i < 3; ++i) b.lp[i] = now[i];
		}
		const float pass = std::min(1.0f, 6.2831853f * kWaterPass * dt);
		float rate[3];
		for (int i = 0; i < 3; ++i) {
			const float last = b.lp[i];
			b.lp[i] += (now[i] - last) * pass;
			rate[i] = (b.lp[i] - last) / dt;
		}
		o.id = b.id;
		o.plane = p->plane;
		o.level = b.lp[0];
		o.slopeX = b.lp[1];
		o.slopeY = b.lp[2];
		o.vz = rate[0];
		o.tiltX = rate[1];
		o.tiltY = rate[2];
		o.share = b.share;
		b.wet = true;
	}

	// ------------------------------------------------------------ the step

	template<class Each>
	void impulseCells(const Impulse& im, Each&& each) {
		if (im.plane < 0 || im.plane >= static_cast<int>(planeZ.size())) return;
		float sigma = std::max(im.radius, kCell * 0.5f), high = 1.0f;
		if (im.shared) dentShare(im.radius, sigma, high);
		const float reach = 2.5f * sigma;
		const int cx0 = static_cast<int>(std::ceil((im.x - reach) / kCell)), cx1 = static_cast<int>(std::floor((im.x + reach) / kCell));
		const int cy0 = static_cast<int>(std::ceil((im.y - reach) / kCell)), cy1 = static_cast<int>(std::floor((im.y + reach) / kCell));
		for (int cy = cy0; cy <= cy1; ++cy)
			for (int cx = cx0; cx <= cx1; ++cx) {
				const float dx = cx * kCell - im.x, dy = cy * kCell - im.y, d2 = dx * dx + dy * dy;
				if (d2 > reach * reach) continue;
				int lx, ly;
				const int t = tileOf(im.plane, cx, cy, lx, ly);
				if (t >= 0 && tiles[t].water[ly * kN + lx]) each(t, ly * kN + lx, d2, sigma, high);
			}
	}

	// An impulse is a pressure on the surface for one step (a head of kImpulseHead per unit
	// of depth): the kernel turns it into a push down in the middle and up around it, with no
	// net flow, so the crater refills from its rim instead of leaving the area sunk.
	void applyImpulses() {
		for (const Impulse& im : impulses)
			impulseCells(im, [&](int t, int k, float d2, float sigma, float high) {
				Slot* S = activate(t);
				if (!S) return;
				// a head held for one step: the same push per second whatever the step
				S->head[k] += im.depth * high * (kImpulseHead / ratio) * std::exp(-d2 / (2.0f * sigma * sigma));
				S->hasHead = S->stirred = true;
			});
		impulses.clear();
	}

	// The fine band's share of a step: what bodies and small dents press on it, then every tile of
	// it once. (After push(): a body's tiles are awake.)
	void stepFines(float dt) {
		if (settings.fineTiles <= 0 && fines.empty()) return;
		for (const FineWake& w : fineWake) {
			const Slot* S = slotOf(w.tile);
			if (S && S->fine) continue;
			if (FineTile* f = refine(w.tile)) f->calm = w.calm;
		}
		fineWake.clear();
		for (FineTile* f : fines) {
			if (f->pushed) std::memset(f->push, 0, sizeof f->push);
			if (f->kicked) std::memset(f->kick, 0, sizeof f->kick);
			f->pushed = f->kicked = f->stirred = false;
		}
		for (auto& kv : bodies)
			for (Patch& p : kv.second.patches) {
				if (p.fine.empty()) continue;
				const bool stirs = p.fineStir > kFineStir;
				p.fineStir = 0;
				for (int ti : p.under) {
					Slot* S = slotOf(ti);
					if (!S) continue;
					FineTile* f = S->fine ? S->fine : (stirs ? refine(ti) : nullptr);
					if (!f) continue;
					f->stirred = f->stirred || stirs;
					f->pushed = true;
					const Tile& T = tiles[ti];
					const int i0 = 2 * std::max(p.x0, T.gx * kN), i1 = 2 * std::min(p.x0 + p.w, T.gx * kN + kN), j0 = 2 * std::max(p.y0, T.gy * kN), j1 = 2 * std::min(p.y0 + p.h, T.gy * kN + kN);
					for (int j = j0; j < j1; ++j) {
						const float* a = p.fine.data() + static_cast<ptrdiff_t>(j - 2 * p.y0) * 2 * p.w - 2 * p.x0;
						const ptrdiff_t row = static_cast<ptrdiff_t>(j - T.gy * kF) * kF - T.gx * kF;
						float *o = f->push + row, *h = f->h + row, *q = f->hp + row;
						for (int i = i0; i < i1; ++i) o[i] += a[i];
						// a tile made round a body that was there already: the water has long given way to it
						if (f->young && !p.entered)
							for (int i = i0; i < i1; ++i) {
								h[i] -= a[i];
								q[i] -= a[i];
							}
					}
				}
			}
		for (Impulse& im : impulses) {
			if (im.radius >= kFineLargest || std::fabs(im.depth) < 0.02f || im.plane < 0 || im.plane >= static_cast<int>(planeZ.size())) continue;
			FineDent d;
			fineDent(im.x, im.y, im.radius, d);
			const int gx0 = floorDiv(d.x0, kF), gx1 = floorDiv(d.x0 + d.n - 1, kF), gy0 = floorDiv(d.y0, kF), gy1 = floorDiv(d.y0 + d.n - 1, kF);
			// shared only where every tile it reaches has a fine band, or gets one
			bool all = true;
			for (int gy = gy0; gy <= gy1 && all; ++gy)
				for (int gx = gx0; gx <= gx1 && all; ++gx) {
					const auto it = tileAt.find(key3(im.plane, gx, gy));
					if (it == tileAt.end()) continue;
					const Slot* S = slotOf(it->second);
					all = (S && S->fine) || refine(it->second);
				}
			if (!all) continue;
			im.shared = true;
			// small water does not hold a deep hole: no deeper than kFineDeepest of its radius (a dent
			// of depth d becomes a wave of 9.9 d / sqrt(radius) in linear theory)
			const float radius = std::max(im.radius, 1.0f), most = kFineDeepest * radius * std::sqrt(radius) / 9.9f;
			const float size = std::clamp(im.depth, -most, most) * (kImpulseHead / ratio);
			for (int gy = gy0; gy <= gy1; ++gy)
				for (int gx = gx0; gx <= gx1; ++gx) {
					const auto it = tileAt.find(key3(im.plane, gx, gy));
					if (it == tileAt.end()) continue;
					FineTile* f = slotOf(it->second)->fine;
					f->kicked = f->stirred = true;
					const int i0 = std::max(d.x0, gx * kF), i1 = std::min(d.x0 + d.n, gx * kF + kF), j0 = std::max(d.y0, gy * kF), j1 = std::min(d.y0 + d.n, gy * kF + kF);
					for (int j = j0; j < j1; ++j) {
						float* o = f->kick + static_cast<ptrdiff_t>(j - gy * kF) * kF - gx * kF;
						const float a = size * d.ay[j - d.y0], b = size * d.by[j - d.y0];
						for (int i = i0; i < i1; ++i) o[i] += a * d.ax[i - d.x0] - b * d.bx[i - d.x0];
					}
				}
		}
		FineStep s;
		s.c2 = 1.0f / (1.0f + (settings.damping + kFineDamping) * dt);
		s.cg = kGravity * dt * dt * s.c2;
		s.cs = kFineSpring * dt * dt * s.c2;
		s.cv = kFineViscosity * ratio;
		const int quietFor = std::max(2, static_cast<int>(kFineQuietFor / dt));
		for (FineTile* f : fines)
			if (!tiles[f->tile].full && (f->pushed || f->kicked)) keepWet(*f, tiles[f->tile].water);
		for (FineTile* f : fines) {
			const Tile& T = tiles[f->tile];
			const FineTile* around[9];
			for (int n = 0; n < 9; ++n) {
				const Slot* S = T.nb[n] >= 0 ? slotOf(T.nb[n]) : nullptr;
				around[n] = S ? S->fine : nullptr;
			}
			// it runs out when nothing has stirred it for a while, when nothing is left to see, and
			// when the eye has gone
			f->calm = f->stirred ? 0.0f : f->calm + dt;
			s.keep = 1.0f - 0.05f * ratio * std::clamp((f->calm - kFineFor) / kFineFor, 0.0f, 1.0f);
			if (f->quiet > quietFor / 2) s.keep = 1.0f - 0.10f * ratio;
			if (settings.fineTiles <= 0 || !nearFine(T, 1.15f)) s.keep = 1.0f - 0.12f * ratio;
			float edge[9];
			stepFine(around, T.full ? nullptr : T.water, s, *f, edge);
			for (int n = 0; n < 9; ++n) {
				if (n == 4 || edge[n] <= kFineSpread || T.nb[n] < 0 || around[n]) continue;
				fineWake.push_back({ T.nb[n], f->calm });
			}
			f->quiet = f->amp < kFineQuiet && !f->stirred ? f->quiet + 1 : 0;
			f->young = false;
		}
		for (size_t i = 0; i < fines.size();) {
			FineTile* f = fines[i];
			std::swap(f->hp, f->h);
			std::swap(f->h, f->next);
			if (f->quiet > quietFor) dropFine(*slotOf(f->tile));  // (the next one takes this place)
			else ++i;
		}
	}

	void gather(const Tile& T) {
		Around a;
		for (int n = 0; n < 9; ++n) {
			const Slot* S = T.nb[n] >= 0 ? slotOf(T.nb[n]) : nullptr;
			a.h[n] = S ? S->h : kZero;
			a.hp[n] = S ? S->hp : kZero;
			a.head[n] = S && S->hasHead ? S->head : kZero;
		}
		if (g_vector) gatherVector(a, pad, vel);
		else gatherPlain(a, pad, vel);
		for (const auto& g : T.ghosts) {
			pad[g.first] = pad[g.second];
			const int row = g.first / kStride - kR;
			if (row < -1 || row > kN) continue;
			// (the mirror cell may lie outside the one cell of margin the velocities have)
			const int qx = g.second % kStride - kOrg, qy = g.second / kStride - kR;
			const int ex = qx < 0 ? 0 : (qx >= kN ? 2 : 1), ey = qy < 0 ? 0 : (qy >= kN ? 2 : 1), n = ey * 3 + ex;
			const int c = (qy - (ey - 1) * kN) * kN + qx - (ex - 1) * kN;
			vel[g.first] = a.h[n][c] - a.hp[n][c];
		}
	}

	// The surface's velocities are h - hp, a step's travel: a new step keeps them per second.
	void setStep(double next) {
		if (next == stepNow) return;
		const float scale = static_cast<float>(next / stepNow);
		for (int tile : awake) {
			Slot& S = *slots[tiles[tile].slot];
			for (int k = 0; k < kCells; ++k) S.hp[k] = S.h[k] - (S.h[k] - S.hp[k]) * scale;
		}
		for (FineTile* f : fines)
			for (int k = 0; k < kFineCells; ++k) f->hp[k] = f->h[k] - (f->h[k] - f->hp[k]) * scale;
		stepNow = next;
		ratio = static_cast<float>(stepNow / kStep);
	}

	// Nothing that a step could change.
	bool idle(double t) const {
		if (!awake.empty() || !wake.empty() || !fines.empty() || !impulses.empty() || settings.strength != strengthNow) return false;
		for (const auto& kv : bodies) {
			const Body& b = kv.second;
			if (b.moving || !b.present) return false;
			const Sample* at = nullptr;
			for (const Sample& s : b.samples)
				if (!at || s.t <= t) at = &s;
			if (!at || at->serial != b.posed) return false;
		}
		return true;
	}

	void step(double t) {
		const float dt = static_cast<float>(stepNow);
		if (settings.strength != strengthNow) {
			// every body pushes anew
			strengthNow = settings.strength;
			for (auto& kv : bodies) kv.second.posed = 0;
			rouseAll();
		}
		++revision;
		for (int tile : wake) activate(tile);
		wake.clear();
		for (const Impulse& im : impulses) impulseCells(im, [&](int ti, int, float, float, float) { stir(ti); });
		movingBodies = 0;
		for (auto& kv : bodies) {
			prepare(kv.second, t, dt);
			movingBodies += kv.second.moving ? 1 : 0;
		}
		for (int tile : awake) {
			Slot& S = *slots[tiles[tile].slot];
			S.stirred = false;
			if (!S.hasHead) continue;
			std::memset(S.head, 0, sizeof S.head);
			std::memset(S.dip, 0, sizeof S.dip);
			S.hasHead = false;
		}
		for (auto it = bodies.begin(); it != bodies.end();) {
			push(it->second);
			it = it->second.gone() ? bodies.erase(it) : std::next(it);
		}
		stepFines(dt);
		applyImpulses();

		// iWave, d2h/dt2 + a dh/dt = -(g K + kSpring) (h + head), with the damping on the
		// velocity only: h' = h + (h - h_prev - dt^2 (g K + kSpring) (h + head)) / (1 + a dt),
		// plus viscosity and breaking, which damp the velocity too. (Tessendorf's paper has
		// (2 - a dt) / (1 + a dt) for the factor of h, which also pulls the height itself back to
		// rest: a stiff spring, waves up to 70 % too fast, and bodies that never settle.)
		// g K + kSpring together are fitted to g |k|: the kernel, a few cells wide, cannot
		// carry the longest waves alone, and the spring gives them what it lacks. Acting on
		// the free surface h + head, the spring also keeps the rest state exact (h = -head
		// under a floating body) and lets the water a body displaces go, as into the whole
		// pool, instead of spreading it as a swell over every tile.
		// Viscosity is the discrete Laplacian of the surface velocity, so the damping rate grows
		// with k^2 and the grid's shortest waves (noise from sharp shapes) die within a few steps
		// while long waves keep travelling.
		// Every tile is worked out into a third buffer from what its neighbours were, and all
		// change over together at the end, so one pass does it.
		StepInput in;
		in.c2 = 1.0f / (1.0f + settings.damping * dt);
		in.cg = kGravity * dt * dt * in.c2;
		in.cs = kSpring * dt * dt * in.c2;
		// viscosity, breaking, the quiet test: per step, so scaled to stay the same per second
		in.cv = kViscosity * ratio;
		const float breakRate = ratio == 1.0f ? kBreakRate : 1.0f - std::pow(1.0f - kBreakRate, ratio);
		const float quietRate = kQuietRate * ratio;
		const int quietSteps = ratio == 1.0f ? kQuietSteps : static_cast<int>(std::ceil(kQuietSteps / ratio));
		const float crest = owner.hook && owner.hook->crestSpeed > 0 ? owner.hook->crestSpeed * dt : 0.0f;
		alignas(64) float vd[kCells];
		alignas(64) float brk[kCells];
		in.vd = vd;
		in.vel = vel;
		for (int tile : awake) {
			const Tile& T = tiles[tile];
			Slot& S = *slots[T.slot];
			gather(T);
			StepRange r;
			in.h = S.h;
			in.hp = S.hp;
			in.head = S.hasHead ? S.head : nullptr;
			in.dip = S.hasHead ? S.dip : nullptr;
			in.water = T.full ? nullptr : T.water;
			in.edgeFree = !S.stirred;
			in.keep = S.quiet > quietSteps / 2 && !S.hasHead ? 1.0f - kQuietFade * ratio : 1.0f;
			if (g_vector) {
				convolveVector(pad, kernel.data(), kernel.size(), vd);
				in.brk = breakingVector(pad, breakRate, brk) ? brk : nullptr;
				integrateVector(in, S.next, r);
			} else {
				convolvePlain(pad, kernel.data(), kernel.size(), vd);
				in.brk = breakingPlain(pad, breakRate, brk) ? brk : nullptr;
				integratePlain(in, S.next, r);
			}
			if (crest > 0 && r.rise > crest) {
				const float z = planeZ[T.plane];
				for (int k = 0; k < kCells; ++k)
					if (S.next[k] - S.h[k] > crest && !(S.hasHead && S.head[k] > 0.01f))
						owner.hook->crest(T.plane, (T.gx * kN + k % kN) * kCell, (T.gy * kN + k / kN) * kCell, z, S.next[k], (S.next[k] - S.h[k]) / dt, t, dt);
			}
			S.amp = r.shown;
			for (int n = 0; n < 9; ++n) {
				if (n == 4 || r.edge[n] <= kSpread || T.nb[n] < 0) continue;
				const Slot* N = slotOf(T.nb[n]);
				if (!N || N->rests) wake.push_back(T.nb[n]);
			}
			S.quiet = (r.amp < kQuietAmp && r.rate < quietRate && !S.stirred && !S.fine) ? S.quiet + 1 : 0;
		}
		for (size_t ai = 0; ai < awake.size();) {
			const int tile = awake[ai];
			Slot& S = *slots[tiles[tile].slot];
			float* oldest = S.hp;
			S.hp = S.h;
			S.h = S.next;
			S.next = oldest;
			if (S.quiet <= quietSteps) {
				++ai;
				continue;
			}
			unlist(awake, S);  // (the last tile takes this place: it is looked at next)
			if (S.hasHead) {
				// something lies still in it: the tile keeps its shape
				std::memcpy(S.hp, S.h, sizeof(float) * kCells);
				S.rests = true;
				S.place = static_cast<int>(asleep.size());
				asleep.push_back(tile);
			} else {
				release(tile);
			}
		}
		for (auto& kv : bodies)
			if (kv.second.moving || kv.second.wet || !kv.second.patches.empty()) feel(kv.second, dt);
	}
};

double stepOf(const Settings& s) {
	// by the bits first: the module is compiled with /fp:fast; not a number: the default
	if (SurfaceLimits::InRange(s.step, kStepMin, kStepMax)) return s.step;
	if (!SurfaceLimits::InRange(s.step, -1e300, 1e300)) return kStep;
	return s.step > kStepMax ? kStepMax : kStepMin;
}

Sim::Sim() : p_(std::make_unique<Impl>(*this)) {}
Sim::~Sim() = default;

bool Sim::setSurface(const std::vector<float>& planeZ, const std::vector<TileDesc>& tiles, size_t ghostSteps) {
	(void)ghostSteps;  // the walls are worked out per tile when it starts to be simulated
	Impl& I = *p_;
	clear();
	I.planeZ = planeZ;
	I.tiles.assign(tiles.size(), Impl::Tile {});
	I.masks.clear();
	I.tileAt.clear();
	I.tileAt.reserve(tiles.size());
	for (size_t i = 0; i < tiles.size(); ++i) I.tileAt[key3(tiles[i].plane, tiles[i].gx, tiles[i].gy)] = static_cast<int>(i);
	const float* open = allWater();
	for (size_t i = 0; i < tiles.size(); ++i) {
		Impl::Tile& t = I.tiles[i];
		const TileDesc& d = tiles[i];
		t.plane = d.plane;
		t.gx = d.gx;
		t.gy = d.gy;
		// a mask of all water is the shared one, however the caller gave it
		bool full = d.full;
		if (!full) {
			full = d.water.size() >= static_cast<size_t>(kCells);
			for (int k = 0; k < kCells && full; ++k) full = d.water[k] != 0;
		}
		t.full = full;
		if (full) {
			t.water = open;
		} else {
			std::unique_ptr<float[]> mask(new float[kCells]);
			for (int k = 0; k < kCells; ++k) mask[k] = (k < static_cast<int>(d.water.size()) && d.water[k]) ? 1.0f : 0.0f;
			t.water = mask.get();
			I.masks.push_back(std::move(mask));
		}
		for (int dy = -1; dy <= 1; ++dy)
			for (int dx = -1; dx <= 1; ++dx) {
				auto it = I.tileAt.find(key3(t.plane, t.gx + dx, t.gy + dy));
				t.nb[(dy + 1) * 3 + dx + 1] = it == I.tileAt.end() ? -1 : it->second;
			}
	}
	return true;
}

void Sim::inheritShapes(Sim& previous) noexcept {
	p_->shapes.swap(previous.p_->shapes);
	settings = previous.settings;
	hook = previous.hook;
}

void Sim::setShape(int key, const std::vector<std::vector<float>>& parts) {
	Impl::Shape shape;
	for (const std::vector<float>& v : parts) {
		// each corner once: a soup of triangles repeats them
		Part p;
		const size_t corners = v.size() / 3;
		for (size_t c = 0; c + 2 < corners; c += 3) {
			uint16_t tri[3];
			bool fits = true;
			for (int k = 0; k < 3; ++k) {
				const float* at = v.data() + 3 * (c + k);
				const size_t have = p.v.size() / 3;
				size_t i = have;
				// the last corners first: neighbours in the soup share them
				for (size_t back = 0; back < have && back < 512; ++back) {
					const float* q = p.v.data() + 3 * (have - 1 - back);
					if (q[0] == at[0] && q[1] == at[1] && q[2] == at[2]) {
						i = have - 1 - back;
						break;
					}
				}
				if (i == have) {
					if (have >= 65535) {
						fits = false;
						break;
					}
					p.v.insert(p.v.end(), at, at + 3);
				}
				tri[k] = static_cast<uint16_t>(i);
			}
			if (!fits) break;
			p.tri.insert(p.tri.end(), tri, tri + 3);
		}
		if (!p.tri.empty()) shape.parts.push_back(std::move(p));
	}
	p_->shapes[key] = std::move(shape);
	for (auto& kv : p_->bodies)
		if (kv.second.shape == key) kv.second.posed = 0;
}

void Sim::setBodies(double time, std::vector<BodyInput> bodies) {
	Impl& I = *p_;
	for (auto& kv : I.bodies) kv.second.present = false;
	for (BodyInput& in : bodies) {
		if (in.parts.empty()) {
			// where it was
			auto it = I.bodies.find(in.id);
			if (it == I.bodies.end() || it->second.samples.empty()) continue;
			Impl::Sample& last = it->second.samples.back();
			last.until = std::max(last.until, time);
			it->second.present = true;
			continue;
		}
		Impl::Body& b = I.bodies[in.id];
		b.id = in.id;
		if (b.shape != in.shape) {
			b.shape = in.shape;
			b.samples.clear();
			b.posed = 0;
		}
		b.present = true;
		if (!b.samples.empty()) {
			Impl::Sample& last = b.samples.back();
			if (samePlace(last.m, in.parts)) {
				last.until = std::max(last.until, time);
				continue;
			}
			if (time <= last.t) {
				last.m = std::move(in.parts);
				last.serial = ++I.serials;
				last.until = last.t = time;
				continue;
			}
			last.until = std::min(last.until, time);
		}
		Impl::Sample s;
		s.t = s.until = time;
		s.serial = ++I.serials;
		s.m = std::move(in.parts);
		b.samples.push_back(std::move(s));
		while (b.samples.size() > static_cast<size_t>(kHistory)) b.samples.pop_front();
	}
}

void Sim::addImpulse(int plane, float x, float y, float depth, float radius) {
	p_->impulses.push_back({ plane, x, y, depth, radius });
}

void Sim::clear() {
	Impl& I = *p_;
	for (int tile : I.awake) I.release(tile);
	for (int tile : I.asleep) I.release(tile);
	I.awake.clear();
	I.asleep.clear();
	I.wake.clear();
	I.bodies.clear();
	I.impulses.clear();
	I.fineWake.clear();
	I.simTime = -1;
	++I.revision;
}

void Sim::advance(double now) {
	Impl& I = *p_;
	I.stats.steps = 0;
	if (I.tiles.empty()) return;
	LARGE_INTEGER f, t0, t1;
	QueryPerformanceFrequency(&f);
	QueryPerformanceCounter(&t0);
	I.setStep(stepOf(settings));
	const double dt = I.stepNow;
	// as much simulated time at most as kMaxSteps of kStep
	const int maxSteps = std::max(1, static_cast<int>(std::floor(kMaxSteps * kStep / dt + 1e-6)));
	double target = now - dt;  // a step behind: body samples are interpolated, not extrapolated
	if (I.simTime < 0 || target - I.simTime > 0.5 || target < I.simTime - 1.0) I.simTime = target - dt;
	int n = 0;
	while (I.simTime + dt <= target && n < maxSteps) {
		I.simTime += dt;
		++n;
		if (!I.idle(I.simTime)) I.step(I.simTime);
	}
	if (I.simTime + dt <= target) I.simTime = target;  // fell behind: skip ahead
	QueryPerformanceCounter(&t1);
	I.stats.steps = n;
	I.stats.ms = (t1.QuadPart - t0.QuadPart) * 1000.0 / f.QuadPart;
	I.stats.tiles = static_cast<int>(I.awake.size() + I.asleep.size());
	I.stats.resting = static_cast<int>(I.asleep.size());
	int b = 0;
	for (const auto& kv : I.bodies) b += kv.second.present ? 1 : 0;
	I.stats.bodies = b;
	I.stats.moving = I.movingBodies;
	I.stats.fine = static_cast<int>(I.fines.size());
}

bool Sim::simulated(int tile) const { return tile >= 0 && tile < static_cast<int>(p_->tiles.size()) && p_->tiles[tile].slot >= 0; }

bool Sim::resting(int tile) const { return simulated(tile) && p_->slotOf(tile)->rests; }

float Sim::amplitude(int tile) const {
	const Impl::Slot* S = simulated(tile) ? p_->slotOf(tile) : nullptr;
	return S ? S->amp : 0.0f;
}

void Sim::simulatedTiles(std::vector<int>& out) const {
	out = p_->awake;
	out.insert(out.end(), p_->asleep.begin(), p_->asleep.end());
}

namespace {

// Catmull-Rom weights of the four samples around t in [0, 1), and of their derivative.
void catmullRom(float t, float w[4], float d[4]) {
	const float t2 = t * t, t3 = t2 * t;
	w[0] = 0.5f * (-t + 2.0f * t2 - t3);
	w[1] = 0.5f * (2.0f - 5.0f * t2 + 3.0f * t3);
	w[2] = 0.5f * (t + 4.0f * t2 - 3.0f * t3);
	w[3] = 0.5f * (-t2 + t3);
	d[0] = 0.5f * (-1.0f + 4.0f * t - 3.0f * t2);
	d[1] = 0.5f * (-10.0f * t + 9.0f * t2);
	d[2] = 0.5f * (1.0f + 8.0f * t - 9.0f * t2);
	d[3] = 0.5f * (-2.0f * t + 3.0f * t2);
}

}  // namespace

void Sim::sampleNodes(int tile, int n, float* h, float* sx, float* sy) const {
	const Impl& I = *p_;
	if (n > kN) {
		// Finer than the cells: the drawn heights of cells -1 .. kN + 1 (within displayAt's
		// reach, kR >= 2), then each node from the 4 x 4 cells around it. A node on a cell
		// takes exactly what n = kN gives there.
		static_assert(kR >= 2, "displayAt reaches the cells sampleNodes reads");
		constexpr int G = kN + 3;
		float g[G * G];
		for (int cy = -1; cy <= kN + 1; ++cy)
			for (int cx = -1; cx <= kN + 1; ++cx) g[(cy + 1) * G + cx + 1] = I.displayAt(tile, cx, cy);
		auto at = [&](int cx, int cy) { return g[(cy + 1) * G + cx + 1]; };
		const float inv = 1.0f / (2.0f * kCell), invCell = 1.0f / kCell;
		const float scale = static_cast<float>(kN) / static_cast<float>(n);
		size_t k = 0;
		for (int j = 0; j <= n; ++j) {
			const float v = j * scale;
			const int cy = std::min(static_cast<int>(v), kN);
			const float fy = v - cy;
			float wy[4], dy[4];
			catmullRom(fy, wy, dy);
			for (int i = 0; i <= n; ++i, ++k) {
				const float u = i * scale;
				const int cx = std::min(static_cast<int>(u), kN);
				const float fx = u - cx;
				if (fx == 0.0f && fy == 0.0f) {
					h[k] = at(cx, cy);
					sx[k] = (at(cx + 1, cy) - at(cx - 1, cy)) * inv;
					sy[k] = (at(cx, cy + 1) - at(cx, cy - 1)) * inv;
					continue;
				}
				float wx[4], dx[4];
				catmullRom(fx, wx, dx);
				float hv = 0, gx = 0, gy = 0;
				for (int b = 0; b < 4; ++b) {
					float row = 0, rowD = 0;
					for (int a = 0; a < 4; ++a) {
						// a node on the last column or row has fx or fy 0: its weights past it are 0
						const float c = at(std::min(cx - 1 + a, kN + 1), std::min(cy - 1 + b, kN + 1));
						row += wx[a] * c;
						rowD += dx[a] * c;
					}
					hv += wy[b] * row;
					gx += wy[b] * rowD;
					gy += dy[b] * row;
				}
				h[k] = hv;
				sx[k] = gx * invCell;
				sy[k] = gy * invCell;
			}
		}
		return;
	}
	int st = kN / n;
	const float inv = 1.0f / (2.0f * kCell);
	size_t k = 0;
	for (int j = 0; j <= n; ++j)
		for (int i = 0; i <= n; ++i, ++k) {
			int cx = i * st, cy = j * st;
			h[k] = I.displayAt(tile, cx, cy);
			sx[k] = (I.displayAt(tile, cx + 1, cy) - I.displayAt(tile, cx - 1, cy)) * inv;
			sy[k] = (I.displayAt(tile, cx, cy + 1) - I.displayAt(tile, cx, cy - 1)) * inv;
		}
}

void Sim::drawnCells(int tile, float* out) const {
	const Impl& I = *p_;
	const Impl::Tile& T = I.tiles[tile];
	static_assert(kPadRows <= kPadStride && kMargin <= kR);
	for (int dy = -1; dy <= 1; ++dy)
		for (int dx = -1; dx <= 1; ++dx) {
			const int nt = T.nb[(dy + 1) * 3 + dx + 1];
			const Impl::Slot* S = nt >= 0 ? I.slotOf(nt) : nullptr;
			const int x0 = dx < 0 ? -kMargin : (dx ? kN : 0), x1 = dx < 0 ? 0 : (dx ? kN + kMargin : kN);
			const int y0 = dy < 0 ? -kMargin : (dy ? kN : 0), y1 = dy < 0 ? 0 : (dy ? kN + kMargin : kN);
			for (int y = y0; y < y1; ++y) {
				float* o = out + (y + kMargin) * kPadStride + kMargin;
				if (!S) {
					for (int x = x0; x < x1; ++x) o[x] = 0;
					continue;
				}
				const float* h = S->h + (y - dy * kN) * kN - dx * kN;
				const float* d = S->dip + (y - dy * kN) * kN - dx * kN;
				if (S->hasHead)
					for (int x = x0; x < x1; ++x) o[x] = h[x] - d[x];
				else
					for (int x = x0; x < x1; ++x) o[x] = h[x];
			}
		}
	if (T.ghostOf.empty()) return;
	for (int y = -kMargin; y < kN + kMargin; ++y)
		for (int x = -kMargin; x < kN + kMargin; ++x)
			if (T.ghostOf[(y + kR) * kPad + x + kR] >= 0) out[(y + kMargin) * kPadStride + x + kMargin] = I.displayAt(tile, x, y);
}

bool Sim::fine(int tile) const { return simulated(tile) && p_->slotOf(tile)->fine; }

float Sim::fineAmplitude(int tile) const { return fine(tile) ? p_->slotOf(tile)->fine->amp : 0.0f; }

void Sim::fineCells(int tile, float* out) const {
	const Impl& I = *p_;
	const Impl::Tile& T = I.tiles[tile];
	for (int dy = -1; dy <= 1; ++dy)
		for (int dx = -1; dx <= 1; ++dx) {
			const int nt = T.nb[(dy + 1) * 3 + dx + 1];
			const Impl::Slot* S = nt >= 0 ? I.slotOf(nt) : nullptr;
			const FineTile* f = S ? S->fine : nullptr;
			const int x0 = dx < 0 ? -1 : (dx ? kF : 0), x1 = dx < 0 ? 0 : (dx ? kF + 2 : kF), y0 = dy < 0 ? -1 : (dy ? kF : 0), y1 = dy < 0 ? 0 : (dy ? kF + 2 : kF);
			for (int y = y0; y < y1; ++y) {
				float* o = out + (y + 1) * kFineStride + 1;
				if (!f) {
					for (int x = x0; x < x1; ++x) o[x] = 0;
					continue;
				}
				const ptrdiff_t row = static_cast<ptrdiff_t>(y - dy * kF) * kF - dx * kF;
				const float *h = f->h + row, *p = f->push + row;
				if (f->pushed)
					for (int x = x0; x < x1; ++x) o[x] = h[x] + p[x];
				else
					for (int x = x0; x < x1; ++x) o[x] = h[x];
			}
		}
}

float Sim::heightAt(int plane, float x, float y) const {
	const Impl& I = *p_;
	const int cx = static_cast<int>(std::floor(x / kCell)), cy = static_cast<int>(std::floor(y / kCell));
	const float fx = x / kCell - cx, fy = y / kCell - cy;
	float v[4] = {};
	for (int q = 0; q < 4; ++q) {
		int lx, ly;
		const int t = I.tileOf(plane, cx + (q & 1), cy + (q >> 1), lx, ly);
		const Impl::Slot* S = t >= 0 ? I.slotOf(t) : nullptr;
		if (S) v[q] = S->h[ly * kN + lx] - (S->hasHead ? S->dip[ly * kN + lx] : 0.0f);
	}
	return (v[0] * (1 - fx) + v[1] * fx) * (1 - fy) + (v[2] * (1 - fx) + v[3] * fx) * fy;
}

bool Sim::wet(int plane, float x, float y) const {
	int lx, ly;
	const int t = p_->tileOf(plane, static_cast<int>(std::floor(x / kCell + 0.5f)), static_cast<int>(std::floor(y / kCell + 0.5f)), lx, ly);
	return t >= 0 && p_->tiles[t].water[ly * kN + lx] > 0;
}

const float* Sim::foam(int tile) const {
	const Impl::Slot* S = simulated(tile) ? p_->slotOf(tile) : nullptr;
	return S && S->hasFoam ? S->foam : nullptr;
}

void Sim::takeFoam(int tile) {
	Impl::Slot* S = simulated(tile) ? p_->slotOf(tile) : nullptr;
	if (!S || !S->hasFoam) return;
	std::memset(S->foam, 0, sizeof S->foam);
	S->hasFoam = false;
	--p_->foamed;
}

void Sim::calm(int body, double until) {
	const auto it = p_->bodies.find(body);
	if (it != p_->bodies.end()) it->second.calmUntil = std::max(it->second.calmUntil, until);
}

void Sim::foamTiles(std::vector<int>& out) const {
	out.clear();
	if (!p_->foamed) return;
	for (const auto* list : { &p_->awake, &p_->asleep })
		for (int tile : *list)
			if (p_->slotOf(tile)->hasFoam) out.push_back(tile);
}

void Sim::bodyWater(std::vector<BodyWater>& out) const {
	out.clear();
	const bool calm = still();
	for (const auto& kv : p_->bodies)
		if (kv.second.wet && kv.second.present) {
			out.push_back(kv.second.water);
			if (calm) out.back().vz = out.back().tiltX = out.back().tiltY = 0;
		}
}

bool Sim::still() const { return p_->idle(p_->simTime) && p_->idle(1e300); }

uint64_t Sim::revision() const { return p_->revision; }

double Sim::time() const { return p_->simTime; }

Stats Sim::stats() const { return p_->stats; }

}  // namespace wave
