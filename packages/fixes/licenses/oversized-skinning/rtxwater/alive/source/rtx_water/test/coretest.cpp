// Offline checks of the native core's parts that need no game: the solver's vector code against
// the plain loops, bodies and tiles at rest, the water under a body, the fine band against deep
// water, the drawn mesh, the water a body throws.
//
//     coretest            runs every check, exit code 1 on a failure
//     coretest bench      times an update of the stress scene (crates into a lake), for a quiet machine
#include "../fineband.h"
#include "../queue_arena.h"
#include "../plunge.h"
#include "../spray.h"
#include "../swirl.h"
#include "../wavemesh.h"
#include "../wavesim.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <memory>
#include <random>
#include <string>
#include <vector>

using namespace wave;

namespace {

int g_failures = 0;
void expect(bool ok, const char* what) {
	std::printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok) ++g_failures;
}

std::vector<float> box(float hx, float hy, float hz, float ox = 0, float oy = 0, float oz = 0) {
	const float c[8][3] = { { -hx, -hy, -hz }, { hx, -hy, -hz }, { hx, hy, -hz }, { -hx, hy, -hz }, { -hx, -hy, hz }, { hx, -hy, hz }, { hx, hy, hz }, { -hx, hy, hz } };
	const int f[12][3] = { { 0, 2, 1 }, { 0, 3, 2 }, { 4, 5, 6 }, { 4, 6, 7 }, { 0, 1, 5 }, { 0, 5, 4 }, { 1, 2, 6 }, { 1, 6, 5 }, { 2, 3, 7 }, { 2, 7, 6 }, { 3, 0, 4 }, { 3, 4, 7 } };
	std::vector<float> v;
	for (const auto& t : f)
		for (int k = 0; k < 3; ++k) {
			v.push_back(c[t[k]][0] + ox);
			v.push_back(c[t[k]][1] + oy);
			v.push_back(c[t[k]][2] + oz);
		}
	return v;
}

Mat34 place(float x, float y, float z, float yaw = 0, float pitch = 0) {
	Mat34 m {};
	const float c = std::cos(yaw), s = std::sin(yaw), cp = std::cos(pitch), sp = std::sin(pitch);
	m.m[0][0] = c * cp; m.m[0][1] = -s; m.m[0][2] = c * sp; m.m[0][3] = x;
	m.m[1][0] = s * cp; m.m[1][1] = c; m.m[1][2] = s * sp; m.m[1][3] = y;
	m.m[2][0] = -sp; m.m[2][2] = cp; m.m[2][3] = z;
	return m;
}

// A lake of side x side open tiles, with a pillar in it when asked.
std::vector<TileDesc> lake(int side, bool pillar = false) {
	std::vector<TileDesc> tiles;
	for (int gy = 0; gy < side; ++gy)
		for (int gx = 0; gx < side; ++gx) {
			TileDesc t;
			t.gx = gx;
			t.gy = gy;
			t.full = true;
			if (pillar) {
				t.water.assign(kN * kN, 1);
				t.full = false;
				for (int j = 0; j < kN; ++j)
					for (int i = 0; i < kN; ++i) {
						const float x = (gx * kN + i) * kCell - side * 32.0f - 90.0f, y = (gy * kN + j) * kCell - side * 32.0f;
						if (x * x + y * y < 30.0f * 30.0f) t.water[j * kN + i] = 0;
					}
			}
			tiles.push_back(std::move(t));
		}
	return tiles;
}

// A person of 18 boxes, each with a matrix of its own.
struct Person {
	struct Limb { float hx, hy, hz, x, y; };
	static const Limb* limbs() {
		static const Limb l[18] = { { 5, 6, 4, 0, 0 }, { 4, 6, 4, 8, 0 }, { 4, 7, 4, 16, 0 }, { 4, 7, 4, 24, 0 }, { 5, 4, 4, 38, 0 }, { 2.5f, 2.5f, 2.5f, 31, 0 },
			{ 6, 2.5f, 2.5f, 24, 13 }, { 6, 2.5f, 2.5f, 24, -13 }, { 6, 2, 2, 24, 25 }, { 6, 2, 2, 24, -25 }, { 3, 2, 1.5f, 24, 34 }, { 3, 2, 1.5f, 24, -34 },
			{ 9, 3.5f, 3.5f, -13, 4 }, { 9, 3.5f, 3.5f, -13, -4 }, { 9, 3, 3, -31, 4 }, { 9, 3, 3, -31, -4 }, { 4, 2, 2, -43, 4 }, { 4, 2, 2, -43, -4 } };
		return l;
	}
	static std::vector<std::vector<float>> shape() {
		std::vector<std::vector<float>> parts;
		for (int k = 0; k < 18; ++k) parts.push_back(box(limbs()[k].hx, limbs()[k].hy, limbs()[k].hz));
		return parts;
	}
	static BodyInput at(int id, float cx, float cy, float cz, float yaw, float t, float moves) {
		BodyInput b;
		b.id = id;
		b.shape = 1;
		for (int k = 0; k < 18; ++k) {
			const float w = moves * 0.35f * std::sin(3 * t + k), c = std::cos(yaw), s = std::sin(yaw);
			b.parts.push_back(place(cx + c * limbs()[k].x - s * limbs()[k].y, cy + s * limbs()[k].x + c * limbs()[k].y, cz + moves * 1.5f * std::sin(2 * t + k * 0.5f), yaw + w * 0.5f, w));
		}
		return b;
	}
};

std::vector<float> drawn(const Sim& sim, int side) {
	std::vector<float> img(static_cast<size_t>(side) * side * kN * kN, 0.0f), h((kN + 1) * (kN + 1)), sx(h.size()), sy(h.size());
	for (int t = 0; t < side * side; ++t) {
		if (!sim.simulated(t)) continue;
		sim.sampleNodes(t, kN, h.data(), sx.data(), sy.data());
		for (int j = 0; j < kN; ++j)
			for (int i = 0; i < kN; ++i) img[static_cast<size_t>((t / side) * kN + j) * side * kN + (t % side) * kN + i] = h[j * (kN + 1) + i];
	}
	return img;
}

// The same busy scene with either code: a person falls in beside a pillar and swims, a crate is
// thrown after, shots land.
std::vector<float> busy(bool vector, double step) {
	setVectorCode(vector);
	const int side = 24;
	Sim sim;
	sim.setSurface({ 0.0f }, lake(side, true));
	sim.setShape(1, Person::shape());
	sim.setShape(2, { box(20, 20, 20) });
	sim.settings.step = step;
	const float c = side * 32.0f;
	for (int i = 0; i <= 4 * 60; ++i) {
		const double t = i / 60.0;
		const float f = static_cast<float>(t);
		std::vector<BodyInput> b;
		b.push_back(Person::at(1, c + 10 * f, c, std::max(40.0f - 300.0f * f * f, -3.0f), 0.6f, f, 1.0f));
		if (t > 1) b.push_back(BodyInput { 2, 2, { place(c - 120, c + 60, std::max(80.0f - 260.0f * (f - 1), -4.0f), 0.3f) } });
		sim.setBodies(t, b);
		if (i % 23 == 5) sim.addImpulse(0, c + 5.0f * (i % 40), c - 70, 2.0f, 3.0f);
		sim.advance(t);
	}
	setVectorCode(true);
	return drawn(sim, side);
}

void sameWater() {
	setVectorCode(true);
	if (!vectorCode()) {
		std::printf("no AVX2 here: only the plain loops run\n");
		return;
	}
	for (double step : { 1.0 / 60, 1.0 / 120 }) {
		const std::vector<float> a = busy(true, step), b = busy(false, step);
		float peak = 0, off = 0;
		for (size_t k = 0; k < a.size(); ++k) {
			peak = std::max(peak, std::fabs(a[k]));
			off = std::max(off, std::fabs(a[k] - b[k]));
		}
		std::printf("step 1/%.0f: waves up to %.3f units; vector code and plain loops differ by %.6f at most\n", 1 / step, peak, off);
		expect(peak > 1 && off < 0.002f, "the plain loops make the same water as the vector code");
	}
}

void atRest() {
	const int side = 60;
	Sim sim;
	sim.setSurface({ 0.0f }, lake(side));
	sim.setShape(1, Person::shape());
	const auto bodies = [&](double t, float lift, bool matrices) {
		std::vector<BodyInput> b;
		for (int i = 0; i < 30; ++i) {
			b.push_back(Person::at(i + 1, 400 + (i % 6) * 430.0f + 17, 400 + (i / 6) * 430.0f + 9, i == 7 ? lift - 2 : -2, i * 0.7f, 0, 0));
			if (!matrices) b.back().parts.clear();
		}
		sim.setBodies(t, b);
	};
	int frame = 0;
	double settled = -1;
	const auto run = [&](double seconds, float lift, bool matrices) {
		for (int i = 0; i < seconds * 60; ++i) {
			++frame;
			bodies(frame / 60.0, lift, matrices || frame == 1);
			sim.advance(frame / 60.0);
			if (settled < 0 && sim.still()) settled = frame / 60.0;
		}
	};
	run(30, 0, true);
	std::printf("30 bodies lying in the water: still after %.1f s; %d tiles kept, %d of them at rest, %d bodies move\n", settled, sim.stats().tiles, sim.stats().resting, sim.stats().moving);
	expect(settled > 0 && settled < 30 && sim.stats().tiles == sim.stats().resting && sim.stats().tiles > 0 && sim.still(), "bodies at rest: no tile is stepped");
	const uint64_t before = sim.revision();
	const std::vector<float> look = drawn(sim, side);
	run(2, 0, false);
	expect(sim.revision() == before && sim.still(), "bodies at rest: nothing changes, told without matrices");
	std::vector<BodyWater> water;
	sim.bodyWater(water);
	bool calm = water.size() == 30;
	for (const BodyWater& w : water) calm = calm && w.vz == 0 && std::fabs(w.level) < 0.02f && w.share > 0.3f && w.share < 1.0f;
	expect(calm, "bodies at rest: the water under them stands still at its rest height");
	// one is lifted a little: its water moves, the others' sleeps on
	run(0.5, 3, true);
	expect(!sim.still() && sim.stats().resting > 0 && sim.stats().moving == 1, "one body moves: only the water around it is stepped");
	sim.addImpulse(0, 400 + 17, 400 + 9 + 80, 2.0f, 6.0f);
	run(0.5, 3, true);
	expect(!sim.resting(6 * side + 6), "a wave wakes the tile of a body at rest");
	settled = -1;
	run(30, 0, true);
	const std::vector<float> after = drawn(sim, side);
	float off = 0;
	for (size_t k = 0; k < look.size(); ++k) off = std::max(off, std::fabs(look[k] - after[k]));
	std::printf("still again after %.1f s more, the surface within %.4f units of what it was\n", settled - 33, off);
	expect(sim.still() && off < 0.02f, "all at rest again, as before");
	sim.setBodies(frame / 60.0 + 0.1, {});
	for (int i = 0; i < 60 * 30; ++i) sim.advance(++frame / 60.0);
	expect(sim.stats().tiles == 0, "bodies gone: no tile is left");
}

// A crate afloat and a wave: the level and the speed the core tells against the surface beside it.
void carried() {
	const int side = 40;
	Sim sim;
	sim.setSurface({ 0.0f }, lake(side));
	sim.setShape(1, { box(20, 20, 20) });
	const float c = side * 32.0f;
	float most = 0, mostV = 0, level = 0, off = 0, sum = 0;
	int n = 0;
	float last = 0;
	std::vector<BodyWater> w;
	for (int i = 0; i <= 14 * 60; ++i) {
		const double t = i / 60.0;
		sim.setBodies(t, { BodyInput { 7, 1, { place(c, c, 0) } } });
		if (i == 9 * 60) sim.addImpulse(0, c + 160, c, 6.0f, 24.0f);
		sim.advance(t);
		sim.bodyWater(w);
		if (i < 9 * 60) continue;
		if (w.size() != 1) continue;
		// beside the crate, along the wave's front
		const float beside = 0.5f * (sim.heightAt(0, c, c + 34) + sim.heightAt(0, c, c - 34)), v = (w[0].level - last) * 60;
		last = w[0].level;
		if (i > 9 * 60 + 5) {
			off = std::max(off, std::fabs(v - w[0].vz));
			sum += std::fabs(beside - w[0].level);
			++n;
		}
		most = std::max(most, std::fabs(beside));
		level = std::max(level, std::fabs(w[0].level));
		mostV = std::max(mostV, std::fabs(w[0].vz));
	}
	std::printf("a wave %.2f units high passes a crate afloat: level up to %.2f, speed up to %.1f units/s; mean distance %.3f\n", most, level, mostV, sum / std::max(n, 1));
	expect(w.size() == 1 && w[0].id == 7, "the crate is told");
	expect(level > 0.4f * most && level < 1.4f * most, "its water rises about as high as the wave beside it");
	expect(off < 1e-2f, "the speed is the level's own change");
}

struct TileAt { int x, y, n; };
// Tiles of a wavy lake drawn with random details side by side, some left flat.
void seams() {
	const int side = 14;
	Sim sim;
	sim.setSurface({ 0.0f }, lake(side));
	std::mt19937 rng(5);
	for (int i = 0; i <= 90; ++i) {
		if (i % 9 == 1) sim.addImpulse(0, 200.0f + rng() % 500, 200.0f + rng() % 500, 3.0f, 4.0f + rng() % 12);
		sim.advance(i / 60.0);
	}
	std::vector<int> detail(side * side, 0);
	for (int& d : detail) {
		const int pick[8] = { 4, 8, 16, 32, 16, 32, 8, 0 };
		d = pick[rng() % 8];
	}
	std::vector<std::unique_ptr<Nodes>> nodes(side * side);
	alignas(64) float pad[Sim::kPadRows * Sim::kPadStride + 64];
	float plainOff = 0;
	const auto at = [&](int x, int y) { return x < 0 || y < 0 || x >= side || y >= side ? static_cast<uint8_t>(kNoWater) : static_cast<uint8_t>(sim.simulated(y * side + x) ? detail[y * side + x] : kFlat); };
	for (int y = 0; y < side; ++y)
		for (int x = 0; x < side; ++x) {
			const int t = y * side + x, n = at(x, y);
			if (!n) continue;
			uint8_t around[9];
			for (int k = 0; k < 9; ++k) around[k] = at(x + k % 3 - 1, y + k / 3 - 1);
			sim.drawnCells(t, pad);
			runOut(pad, around);
			nodes[t] = std::make_unique<Nodes>();
			meshNodes(pad, nullptr, around, n, *nodes[t]);
			// the plain loops draw the same
			auto plain = std::make_unique<Nodes>();
			std::vector<MeshVertex> a((n + 1) * (n + 1)), b(a.size());
			meshVertices(*nodes[t], x * 64.0f, y * 64.0f, 5, 1 / 256.0f, a.data());
			setVectorCode(false);
			meshNodes(pad, nullptr, around, n, *plain);
			meshVertices(*plain, x * 64.0f, y * 64.0f, 5, 1 / 256.0f, b.data());
			setVectorCode(true);
			for (size_t k = 0; k < a.size(); ++k) {
				for (int q = 0; q < 3; ++q) plainOff = std::max({ plainOff, std::fabs(a[k].position[q] - b[k].position[q]), std::fabs(a[k].normal[q] - b[k].normal[q]) });
				if (a[k].color != b[k].color) plainOff = 1e9f;
			}
		}
	expect(plainOff < 2e-3f, "the mesh: vector code and plain loops draw the same");
	// along every border the finer edge lies on the coarser one, and both have its normals
	float gap = 0, turn = 0, edge = 0;
	int borders = 0;
	const auto value = [&](const Nodes& q, int i, int j, const float* f) { return f[j * Nodes::kRow + i]; };
	for (int y = 0; y < side; ++y)
		for (int x = 0; x < side; ++x)
			for (int way = 0; way < 2; ++way) {
				const int nx = x + (way == 0), ny = y + (way == 1);
				if (nx >= side || ny >= side) continue;
				const Nodes *a = nodes[y * side + x].get(), *b = nodes[ny * side + nx].get();
				if (!a && !b) continue;
				for (int k = 0; k <= kFinest; ++k) {
					// both edges at the same 33 places, straight between their nodes
					float v[2][4] = {};
					for (int s = 0; s < 2; ++s) {
						const Nodes* q = s ? b : a;
						if (!q) {
							v[s][3] = 1;
							continue;
						}
						const float u = k * q->n / static_cast<float>(kFinest);
						const int i = std::min(static_cast<int>(u), q->n - 1);
						const float f = u - i;
						const int e = s ? 0 : q->n;
						const float* from[4] = { q->h, q->nx, q->ny, q->nz };
						for (int c = 0; c < 4; ++c) {
							const float p0 = way == 0 ? value(*q, e, i, from[c]) : value(*q, i, e, from[c]), p1 = way == 0 ? value(*q, e, i + 1, from[c]) : value(*q, i + 1, e, from[c]);
							v[s][c] = p0 + (p1 - p0) * f;
						}
						const float l = 1 / std::sqrt(v[s][1] * v[s][1] + v[s][2] * v[s][2] + v[s][3] * v[s][3]);
						for (int c = 1; c < 4; ++c) v[s][c] *= l;
					}
					float& worst = a && b ? gap : edge;
					worst = std::max(worst, std::fabs(v[0][0] - v[1][0]));
					turn = std::max(turn, std::sqrt((v[0][1] - v[1][1]) * (v[0][1] - v[1][1]) + (v[0][2] - v[1][2]) * (v[0][2] - v[1][2]) + (v[0][3] - v[1][3]) * (v[0][3] - v[1][3])));
				}
				++borders;
			}
	std::printf("%d borders between tiles of 4 to 32 cells and flat ones: gap %.6f, step to flat water %.6f units, normals differ by %.6f at most\n", borders, gap, edge, turn);
	expect(gap < 1e-4f && edge < 1e-6f, "borders: no gap between details, no step to flat water");
	expect(turn < 2e-3f, "borders: the same normals on both sides");
}

// Heights at the nodes 2 units apart of a lake as they are drawn (every tile with 32 cells).
std::vector<float> drawnFine(const Sim& sim, int side) {
	const int row = side * kF;
	std::vector<float> img(static_cast<size_t>(row) * row, 0.0f);
	alignas(64) float pad[Sim::kPadRows * Sim::kPadStride + 64];
	alignas(64) float fine[Sim::kFineRows * Sim::kFineStride];
	auto nodes = std::make_unique<Nodes>();
	const uint8_t around[9] = { 32, 32, 32, 32, 32, 32, 32, 32, 32 };
	for (int t = 0; t < side * side; ++t) {
		if (!sim.simulated(t)) continue;
		sim.drawnCells(t, pad);
		sim.fineCells(t, fine);
		meshNodes(pad, sim.fine(t) ? fine : nullptr, around, kFinest, *nodes);
		for (int j = 0; j < kF; ++j) std::memcpy(img.data() + (static_cast<size_t>(t / side) * kF + j) * row + static_cast<size_t>(t % side) * kF, nodes->h + j * Nodes::kRow, sizeof(float) * kF);
	}
	return img;
}

// Deep water after a push with a bell of `radius` for a moment: the height at distance r after t
// seconds, for a push of 1 (linear theory, the solver's damping of 0.35 1/s).
float exact(float r, float t, float radius) {
	double sum = 0;
	const double most = 6.0 / radius, dk = most / 900;
	for (int i = 0; i < 900; ++i) {
		const double k = (i + 0.5) * dk, w2 = kGravity * k - 0.35 * 0.35 / 4, w = std::sqrt(std::max(w2, 1e-6));
		sum += k * dk * ::_j0(k * r) * -kGravity * k * radius * radius * std::exp(-0.5 * k * k * radius * radius) * std::exp(-0.175 * t) * std::sin(w * t) / w;
	}
	return static_cast<float>(sum);
}

void finerWaves() {
	const int side = 6;
	double with = 0, without = 0;
	bool better = true;
	int cases = 0;
	for (double step : { 1.0 / 60, 1.0 / 120 })
		for (float radius : { 1.5f, 2.5f, 4.0f }) {
			Sim sims[2];
			for (int q = 0; q < 2; ++q) {
				sims[q].setSurface({ 0.0f }, lake(side));
				sims[q].settings.step = step;
				sims[q].settings.fineTiles = q ? 96 : 0;
				sims[q].settings.eye[0] = sims[q].settings.eye[1] = side * 32.0f;
				sims[q].advance(1.0);
				sims[q].addImpulse(0, side * 32.0f + 0.7f, side * 32.0f + 0.3f, 0.05f, radius);  // (small: the theory is for waves that are not steep)
			}
			const double begin = sims[0].time();
			for (float after : { 0.25f, 0.5f, 1.0f }) {
				double error[2] = {}, size = 0;
				for (int q = 0; q < 2; ++q)
					for (double t = sims[q].time(); t < begin + after + step * 0.5; t += step) sims[q].advance(t + step + 1e-6);
				const float t = static_cast<float>(sims[0].time() - begin);
				const std::vector<float> a = drawnFine(sims[0], side), b = drawnFine(sims[1], side);
				const int row = side * kF;
				std::map<int, float> known;  // the exact height by distance, a tenth of a unit apart
				const auto truth = [&](float r) {
					const int k = static_cast<int>(r * 10);
					const auto at = [&](int i) { auto it = known.find(i); return it != known.end() ? it->second : known[i] = 0.05f * 30 / 60 * exact(i * 0.1f, t, radius); };
					return at(k) + (at(k + 1) - at(k)) * (r * 10 - k);
				};
				for (int j = 0; j < row; ++j)
					for (int i = 0; i < row; ++i) {
						const float x = i * 2.0f - side * 32.0f - 0.7f, y = j * 2.0f - side * 32.0f - 0.3f, r = std::sqrt(x * x + y * y);
						if (r > 90) continue;
						const float h = truth(r);
						error[0] += (a[j * row + i] - h) * (a[j * row + i] - h);
						error[1] += (b[j * row + i] - h) * (b[j * row + i] - h);
						size += h * h;
					}
				const double e0 = std::sqrt(error[0] / size), e1 = std::sqrt(error[1] / size);
				std::printf("  dent of radius %.1f after %.2f s, %3.0f steps/s: error %.2f, with the fine band %.2f\n", radius, after, 1 / step, e0, e1);
				better = better && e1 < e0 + 0.02;
				without += e0;
				with += e1;
				++cases;
			}
		}
	std::printf("small dents against deep water: mean error %.2f without the fine band, %.2f with it\n", without / cases, with / cases);
	expect(better && with < 0.7 * without, "the fine band: small rings are much closer to real water, and no ring is farther from it");
}

void fineCosts() {
	const int side = 24;
	const float c = side * 32.0f;
	const auto scene = [&](Sim& sim, float step, float seconds, bool dents) {
		sim.setSurface({ 0.0f }, lake(side, true));
		sim.setShape(1, Person::shape());
		sim.settings.step = step;
		sim.settings.fineTiles = 64;
		sim.settings.eye[0] = c;
		sim.settings.eye[1] = c;
		float most = 0;
		int tiles = 0;
		std::vector<int> list;
		for (int i = 0; i <= seconds * 60; ++i) {
			const float t = i / 60.0f, u = std::min(t, 3.0f);
			sim.setBodies(t, { Person::at(1, c + 40 * u, c, std::max(40.0f - 300.0f * t * t, -3.0f), 0.6f, u, 1.0f) });
			if (dents && i % 7 == 1) sim.addImpulse(0, c + 5.0f * (i % 40), c - 70, 2.0f, 1.0f + (i % 4));
			sim.advance(t);
			sim.simulatedTiles(list);
			for (int ti : list) most = std::max(most, sim.fineAmplitude(ti));
			tiles = std::max(tiles, sim.stats().fine);
		}
		return std::make_pair(most, tiles);
	};
	bool bounded = true;
	for (double step : { 1.0 / 30, 1.0 / 60, 1.0 / 120, 1.0 / 240 }) {
		Sim sim;
		const auto [most, tiles] = scene(sim, static_cast<float>(step), 5, true);
		std::printf("  a swimmer and shots at %.0f steps/s: fine waves of %.2f units at most, on %d tiles\n", 1 / step, most, tiles);
		bounded = bounded && most < 4 && most > 0.05f && tiles <= 64 && tiles > 3;
	}
	expect(bounded, "the fine band: stays small and within its tiles, whatever the step");
	{
		Sim sim;
		scene(sim, 1.0f / 60, 14, false);
		std::printf("  eleven seconds after a swimmer has stopped: %d fine tiles\n", sim.stats().fine);
		expect(sim.stats().fine == 0, "the fine band: gone some seconds after the last thing that moved");
	}
	{
		// both codes
		std::vector<float> img[2];
		for (int q = 0; q < 2; ++q) {
			setVectorCode(q == 0);
			Sim sim;
			scene(sim, 1.0f / 60, 2, true);
			img[q] = drawnFine(sim, side);
		}
		setVectorCode(true);
		float off = 0;
		for (size_t i = 0; i < img[0].size(); ++i) off = std::max(off, std::fabs(img[0][i] - img[1][i]));
		std::printf("  vector code against the plain loops: %.6f units at most\n", off);
		expect(off < 2e-3f, "the fine band: vector code and plain loops make the same water");
	}
	{
		// a tile with fine waves beside one without: they run out, both edges are the same
		Sim sim;
		sim.setSurface({ 0.0f }, lake(8));
		sim.settings.fineTiles = 5;  // too few for all
		sim.settings.eye[0] = sim.settings.eye[1] = 256;
		std::mt19937 rng(3);
		for (int i = 0; i < 40; ++i) {
			sim.addImpulse(0, 180.0f + rng() % 160, 180.0f + rng() % 160, 2.0f, 1.5f);
			sim.advance(i / 60.0);
		}
		std::vector<std::unique_ptr<Nodes>> nodes(64);
		alignas(64) float pad[Sim::kPadRows * Sim::kPadStride + 64], fine[Sim::kFineRows * Sim::kFineStride];
		const auto on = [&](int x, int y) { return x >= 0 && y >= 0 && x < 8 && y < 8 && sim.simulated(y * 8 + x); };
		int fines = 0;
		for (int t = 0; t < 64; ++t) {
			if (!sim.simulated(t)) continue;
			uint8_t around[9];
			bool shown[9];
			for (int k = 0; k < 9; ++k) {
				const int x = t % 8 + k % 3 - 1, y = t / 8 + k / 3 - 1;
				around[k] = x < 0 || y < 0 || x >= 8 || y >= 8 ? kNoWater : (on(x, y) ? 32 : kFlat);
				shown[k] = around[k] == kNoWater || (on(x, y) && sim.fine(y * 8 + x));
			}
			sim.drawnCells(t, pad);
			runOut(pad, around);
			sim.fineCells(t, fine);
			runOutFine(fine, shown);
			nodes[t] = std::make_unique<Nodes>();
			meshNodes(pad, sim.fine(t) ? fine : nullptr, around, 32, *nodes[t]);
			fines += sim.fine(t);
		}
		float gap = 0, turn = 0;
		for (int y = 0; y < 8; ++y)
			for (int x = 0; x < 8; ++x)
				for (int way = 0; way < 2; ++way) {
					const int nx = x + (way == 0), ny = y + (way == 1);
					if (!on(x, y) || !on(nx, ny)) continue;
					const Nodes &a = *nodes[y * 8 + x], &b = *nodes[ny * 8 + nx];
					for (int k = 0; k <= 32; ++k) {
						const int p = way == 0 ? k * Nodes::kRow + 32 : 32 * Nodes::kRow + k, q = way == 0 ? k * Nodes::kRow : k;
						gap = std::max(gap, std::fabs(a.h[p] - b.h[q]));
						turn = std::max({ turn, std::fabs(a.nx[p] - b.nx[q]), std::fabs(a.ny[p] - b.ny[q]) });
					}
				}
		std::printf("  %d fine tiles among others: gap %.6f units, normals differ by %.6f\n", fines, gap, turn);
		expect(fines > 1 && gap < 1e-4f && turn < 2e-3f, "the fine band: no gap and no line at a tile's border");
	}
}

// Every edge of a closed mesh belongs to two triangles, once in each direction. Vertices at the
// same place count as one.
bool closed(const SprayMesh& m, int& loose) {
	std::map<std::pair<uint32_t, uint32_t>, int> edges;
	for (size_t i = 0; i < m.indices.size(); i += 3)
		for (int k = 0; k < 3; ++k) {
			const uint32_t a = m.indices[i + k], b = m.indices[i + (k + 1) % 3];
			if (a < b) ++edges[{ a, b }];
			else --edges[{ b, a }];
		}
	loose = 0;
	for (const auto& e : edges) loose += e.second != 0;
	return loose == 0;
}

void flyingWater() {
	const int side = 20;
	const float c = side * 32.0f;
	struct Result { int drops = 0, crowns = 0, jets = 0, loose = 0, landed = 0; size_t vertices = 0; float jump = 0, thick = 0; bool sound = true, budget = true, over = true; };
	const auto fall = [&](int people, float speed, int budget, float seconds) {
		Sim sim;
		Spray spray;
		sim.setSurface({ 0.0f }, lake(side));
		spray.setPlanes({ 0.0f });
		spray.settings.drops = budget;
		sim.hook = &spray;
		sim.setShape(1, Person::shape());
		SprayMesh clear, white;
		Result r;
		for (int i = 0; i <= seconds * 60; ++i) {
			const float t = i / 60.0f;
			std::vector<BodyInput> b;
			for (int p = 0; p < people; ++p) {
				// down at `speed`, slowing under water
				const float hit = 0.5f, z = t < hit ? (hit - t) * speed + 4 : 4 - 30 * (1 - std::exp(-(t - hit) * speed / 30));
				b.push_back(Person::at(p + 1, c - 400 + 110.0f * p, c - 40.0f * (p % 2), z, 0.6f, 0, 0));
			}
			sim.setBodies(t, b);
			sim.advance(t);
			spray.advance(t, sim, Eye { c, c - 200, 64 });
			spray.build(clear, white);
			r.drops = std::max(r.drops, spray.count());
			r.crowns = std::max(r.crowns, spray.crowns());
			r.jets = std::max(r.jets, spray.jets());
			r.vertices = std::max(r.vertices, clear.vertices.size() + white.vertices.size());
			r.budget = r.budget && spray.count() <= budget;
			int loose = 0;
			closed(clear, loose);
			r.loose = std::max(r.loose, loose);
			for (const SprayMesh* m : { &clear, &white }) {
				for (uint32_t v : m->indices) r.sound = r.sound && v < m->vertices.size();
				for (const MeshVertex& v : m->vertices) {
					for (int k = 0; k < 3; ++k) {
						r.sound = r.sound && std::fabs(v.position[k]) < 5000 && std::fabs(v.normal[k]) <= 1.001f;
						r.jump = std::max(r.jump, std::fabs(v.position[k] - v.previous[k]));
					}
				}
			}
			for (const Landing& l : spray.landings) r.sound = r.sound && l.speed >= 0 && l.r > 0;
			r.landed += static_cast<int>(spray.landings.size());
			spray.landings.clear();
		}
		r.over = !spray.flying();
		return r;
	};
	const Result hard = fall(1, 450, 2000, 6), slow = fall(1, 30, 2000, 4), many = fall(8, 450, 2000, 6), none = fall(1, 450, 0, 2);
	for (const auto& [name, r] : { std::make_pair("one body at 450 units/s", hard), std::make_pair("one lowered at 30", slow), std::make_pair("eight at 450", many), std::make_pair("no drops wanted", none) })
		std::printf("  %-24s %4d drops, %2d crowns, %d jets, %6zu vertices, %4d landed; farthest move of a vertex %.1f units\n", name, r.drops, r.crowns, r.jets, r.vertices, r.landed, r.jump);
	{
		// what looks like a hit and is none: a body that turns up in the water, one that bobs with its
		// legs at the surface; and what is one without falling: a hand swept through it
		int found = 0, bobbed = 0, swept = 0;
		for (int which = 0; which < 3; ++which) {
			Sim sim;
			Spray spray;
			sim.setSurface({ 0.0f }, lake(side));
			spray.setPlanes({ 0.0f });
			sim.hook = &spray;
			sim.setShape(1, Person::shape());
			sim.setShape(2, { box(4, 2, 5) });
			for (int i = 0; i <= 240; ++i) {
				const float t = i / 60.0f;
				std::vector<BodyInput> b;
				if (which == 0 && t > 1) b.push_back(Person::at(1, c, c, -4, 0.6f, 0, 0));
				if (which == 1) b.push_back(Person::at(1, c, c, 2.6f + 0.5f * std::sin(9 * t), 0.6f, 0, 0));
				if (which == 2) b.push_back(BodyInput { 2, 2, { place(c - 100 + 260 * std::clamp(t - 1, 0.0f, 0.8f), c, 1) } });
				sim.setBodies(t, b);
				sim.advance(t);
				spray.advance(t, sim, Eye { c, c - 200, 64 });
				(which == 0 ? found : (which == 1 ? bobbed : swept)) += spray.count() + 100 * spray.crowns();
			}
		}
		std::printf("  a body that turns up in the water: %d, one that bobs at it: %d, a hand swept through it: %d drops seen\n", found, bobbed, swept);
		expect(found == 0 && bobbed == 0, "flying water: none from a body that has not moved fast itself");
		expect(swept > 50, "flying water: a hand swept through the surface throws some");
	}
	expect(hard.drops > 300 && hard.crowns > 0 && hard.jets > 0, "flying water: a hard fall throws a crown, drops and a jet");
	expect(slow.drops == 0 && slow.crowns == 0 && slow.jets == 0, "flying water: a body lowered slowly throws none");
	expect(hard.budget && many.budget && none.drops == 0 && many.drops > 800, "flying water: never more drops than wanted");
	expect(hard.sound && many.sound, "flying water: every vertex and index is sound");
	expect(hard.loose == 0 && many.loose == 0, "flying water: clear water is always closed");
	expect(hard.jump < 14 && many.jump < 14, "flying water: every vertex knows where it was");
	expect(hard.over && many.over, "flying water: all of it has come down after a few seconds");
}

// Somebody walks into a lake until the water closes over the eyes, or stops with the eyes at the surface.
void wadesIn() {
	const int side = 24;
	const float c = side * 32.0f, tall = 64;
	const std::vector<std::vector<float>> upright = { box(4, 4, 18), box(4, 4, 18), box(6, 9, 13), box(5, 7, 5), box(4, 4, 5) };  // legs, trunk, shoulders, head
	const float middle[5][3] = { { 0, 5, 18 }, { 0, -5, 18 }, { 0, 0, 48 }, { 0, 0, 52 }, { 0, 0, 65 } };
	struct Seen { float steepest = 0, wrong = 0, white = 0, flank = 0; int turns = 0; };
	std::vector<int> foaming;
	const auto play = [&](float speed, bool rule, bool stops, bool looks = true, float strength = 1) {
		Sim sim;
		sim.setSurface({ 0.0f }, lake(side));
		sim.setShape(1, upright);
		sim.settings.strength = strength;
		Seen seen;
		int before = 0;
		alignas(64) float pad[Sim::kPadRows * Sim::kPadStride + 64];
		const float ground = 0.21f;                 // the bank falls by so much a unit (gm_construct)
		float way = -150;                           // the eyes reach the water at 0
		for (int i = 0; i < 1400 && way < 60; ++i) {
			const double now = 1 + i / 60.0;
			const float goes = stops && way > -4 ? 0.0f : speed;
			way += goes / 60;
			const float x = c + way, eye = -ground * way, feet = eye - tall;
			BodyInput b;
			b.id = 1, b.shape = 1;
			for (int k = 0; k < 5; ++k) b.parts.push_back(place(x + middle[k][0] + (k < 2 ? (k ? -9 : 9) * std::sin(way * 0.09f) : 0), c + middle[k][1], feet + middle[k][2]));
			sim.setBodies(now, { b });
			// (the eye of somebody who looks on from the bank instead: its white is not held back)
			sim.settings.eye[0] = looks ? x : c - 400, sim.settings.eye[1] = c, sim.settings.eye[2] = looks ? eye : 80;
			sim.advance(now);
			// white water made within half a metre of the walker's eyes
			foaming.clear();
			sim.foamTiles(foaming);
			for (const int t : foaming) {
				const float* f = sim.foam(t);
				for (int k = 0; k < kN * kN; ++k)
					if (std::hypot(std::hypot((t % side) * kTile + k % kN * kCell - x, (t / side) * kTile + k / kN * kCell - c), eye) < 26) seen.white = std::max(seen.white, f[k]);
			}
			// what is drawn round the eye, which has gone on for a picture since it was told
			const float ex = x + goes / 60, ey = c;
			float under = 0;
			for (int gy = static_cast<int>(ey / kTile) - 1; gy <= static_cast<int>(ey / kTile) + 1; ++gy)
				for (int gx = static_cast<int>(ex / kTile) - 1; gx <= static_cast<int>(ex / kTile) + 1; ++gx) {
					const int t = gy * side + gx;
					if (!sim.simulated(t)) continue;
					sim.drawnCells(t, pad);
					if (rule) passEye(pad, nullptr, EyeAt { x - gx * kTile, c - gy * kTile, eye });
					for (int j = 0; j < kN; ++j)
						for (int k = 0; k < kN; ++k) {
							const float h = pad[(j + Sim::kMargin) * Sim::kPadStride + k + Sim::kMargin], d = std::hypot(gx * kTile + k * kCell - ex, gy * kTile + j * kCell - ey);
							if (d < 3) under = std::fabs(h) > std::fabs(under) ? h : under;
							// over an eye in the air, or below one in the water
							if (d > 6 && d < 60) seen.steepest = std::max(seen.steepest, eye > 0 ? (h - eye) / d : (eye - h) / d);
							const float* p = pad + (j + Sim::kMargin) * Sim::kPadStride + k + Sim::kMargin;
							if (d < 60 && std::fabs(eye) < 4) seen.flank = std::max(seen.flank, std::hypot(p[1] - p[-1], p[Sim::kPadStride] - p[-Sim::kPadStride]) / (2 * kCell));
						}
				}
			if (std::fabs(eye) > 0.35f) {
				const int side_ = under > eye ? 1 : -1;     // the eye is under the drawn surface, or over it
				if ((side_ > 0) != (eye < 0)) seen.wrong += 1 / 60.0f;
				seen.turns += before && side_ != before;
				before = side_;
			}
		}
		return seen;
	};
	for (const float speed : { 60.0f, 190.0f }) {
		const Seen raw = play(speed, false, false), ruled = play(speed, true, false);
		std::printf("  wading in at %.0f units/s: water %.0f degrees over the eye, the eye on the wrong side of it for %.2f s, %d passes; with the rule %.0f degrees, %.2f s, %d passes\n", speed, std::atan(raw.steepest) * 57.3f, raw.wrong, raw.turns,
			std::atan(ruled.steepest) * 57.3f, ruled.wrong, ruled.turns);
		expect(ruled.steepest < 0.055f && ruled.wrong < 0.02f && ruled.turns == 1, "no wave stands over the eye, and the surface passes it once");
		if (speed > 100) expect(raw.steepest > 0.16f && raw.wrong > 0.05f, "(without the rule it does)");
	}
	const Seen own = play(200, true, false), others = play(200, true, false, false);
	std::printf("  the white somebody leaves who runs in, within half a metre of their eyes: %.2f a node for themselves, %.2f for somebody else\n", own.white, others.white);
	expect(own.white == 0 && others.white > 0.1f, "no white sheet right before one's own eyes");
	// waves two and a half times as strong: no flank near the eye that would bend a look into the water level
	const Seen usual = play(64, true, false), strong = play(64, true, false, true, 2.5f), wild = play(64, false, false, true, 2.5f);
	std::printf("  flanks round the eye: %.0f degrees at most, %.0f where the waves are two and a half times as strong, %.0f there without the rule\n", std::atan(usual.flank) * 57.3f, std::atan(strong.flank) * 57.3f, std::atan(wild.flank) * 57.3f);
	expect(usual.flank < 0.47f && strong.flank < 0.47f && wild.flank > 0.7f && strong.turns == 1, "no flank near the eye is steep, before, while and after it goes under");
	const Seen still = play(120, true, true);
	expect(still.wrong < 0.02f && still.steepest < 0.055f, "nor when somebody stops with the eyes at the surface");
	// two tiles that share a border come to the same there, and waves far from the eye stay as they are
	alignas(64) float left[Sim::kPadRows * Sim::kPadStride + 64], right[Sim::kPadRows * Sim::kPadStride + 64];
	float apart = 0, changed = 0;
	const auto wavy = [](float x, float y) { return 5 * std::sin(0.13f * x) * std::cos(0.11f * y); };
	const auto fill = [&](float* pad, float x0) {
		for (int y = 0; y < Sim::kPadRows; ++y)
			for (int x = 0; x < Sim::kPadRows; ++x) pad[y * Sim::kPadStride + x] = wavy(x0 + (x - Sim::kMargin) * kCell, (y - Sim::kMargin) * kCell);
	};
	for (const float above : { -30.0f, -3.0f, -0.4f, 0.0f, 0.4f, 3.0f, 30.0f }) {
		fill(left, 0), fill(right, kTile);
		passEye(left, nullptr, EyeAt { 50, 20, above });
		passEye(right, nullptr, EyeAt { 50 - kTile, 20, above });
		for (int y = 0; y < Sim::kPadRows; ++y)
			for (int x = 0; x < 2 * Sim::kMargin; ++x) apart = std::max(apart, std::fabs(left[y * Sim::kPadStride + x + kN] - right[y * Sim::kPadStride + x]));
		fill(right, 0);
		passEye(right, nullptr, EyeAt { -260, 20, above });
		for (int y = 0; y < Sim::kPadRows; ++y)
			for (int x = 0; x < Sim::kPadRows; ++x) changed = std::max(changed, std::fabs(right[y * Sim::kPadStride + x] - wavy((x - Sim::kMargin) * kCell, (y - Sim::kMargin) * kCell)));
	}
	std::printf("  the rule at a border of two tiles: %.5f units apart; 240 units from the eye it changes a wave of 5 units by %.4f\n", apart, changed);
	expect(apart < 0.002f && changed < 0.02f, "the rule leaves no crack, and far waves alone");
}

// Neighbours of the fine band that go up and down in turn: they must die at once, and not stand as a lattice.
void lattice() {
	const int side = 8;
	const float c = side * 32.0f;
	Sim sim;
	sim.setSurface({ 0.0f }, lake(side));
	sim.settings.fineTiles = 96;
	sim.settings.fineRange = 900;
	sim.settings.eye[0] = c, sim.settings.eye[1] = c, sim.settings.eye[2] = 60;
	sim.setShape(1, { box(1, 1, 3) });
	// how much of the drawn short waves is such a pattern: 0.8 of the turn across, all of it along, as the slowest was
	const auto of = [&] {
		alignas(64) static float fine[Sim::kFineRows * Sim::kFineStride];
		double most = 0;
		for (int t = 0; t < side * side; ++t) {
			if (!sim.fine(t)) continue;
			sim.fineCells(t, fine);
			for (int j = 3; j + 3 < Sim::kFineRows; ++j)
				for (int k = 3; k + 3 < Sim::kFineRows; ++k) {
					const float w[5] = { 0.0625f, -0.25f, 0.375f, -0.25f, 0.0625f };
					double v = 0;
					for (int y = 0; y < 5; ++y)
						for (int x = 0; x < 5; ++x) v += w[y] * w[x] * fine[(j + y - 2) * Sim::kFineStride + k + x - 2];
					most = std::max(most, std::fabs(v));
				}
		}
		return most;
	};
	double now = 1;
	// a hand that is drawn through the water again and again, as a swimmer's along a wall
	for (int i = 0; i < 180; ++i) {
		const float t = i / 60.0f;
		BodyInput b;
		b.id = 1, b.shape = 1, b.parts = { place(c - 60 + 40 * t, c + 6 * std::sin(9 * t), 1 + 3 * std::sin(7 * t)) };
		sim.setBodies(now, { b });
		sim.advance(now += 1 / 60.0);
	}
	const double stirred = of();
	sim.setBodies(now, {});
	for (int i = 0; i < 60; ++i) sim.advance(now += 1 / 60.0);
	const double after1 = of();
	for (int i = 0; i < 240; ++i) sim.advance(now += 1 / 60.0);
	const double after5 = of();
	std::printf("  neighbours of the fine band in turn: %.4f units while stirred, %.4f a second later, %.4f after five\n", stirred, after1, after5);
	expect(stirred > 0.002 && after1 < 0.0006 && after5 < 0.0002, "no lattice stands in the water");
}

// Drops and strands seen from close by.
void beforeTheEye() {
	Spray spray;
	spray.setPlanes({ 0.0f });
	Sim sim;
	sim.setSurface({ 0.0f }, lake(8));
	const float c = 8 * 32.0f;
	const Eye eye { c, c, 50 };
	std::vector<float> flat;
	for (int i = 0; i < 400; ++i) {
		const float d = 4 + 0.35f * i, a = i * 2.4f;
		for (const float v : { c + d * std::cos(a), c + d * std::sin(a), 60.0f, 0.0f, 0.0f, -60.0f, i % 2 ? 0.05f : 0.30f, static_cast<float>(i % 3) }) flat.push_back(v);
	}
	spray.advance(1, sim, eye);
	spray.add(0, flat.data(), 400);
	Burst b;
	b.x = c + 15, b.y = c, b.length = 20, b.width = 20, b.speed = 400, b.seed = 5;
	spray.burst(0, b, 1);
	float nearest = 1e9f;
	size_t most = 0;
	SprayMesh clear, white;
	for (int i = 1; i < 30; ++i) {
		spray.advance(1 + i / 60.0, sim, eye);
		spray.build(clear, white);
		most = std::max(most, clear.vertices.size() + white.vertices.size());
		for (const SprayMesh* m : { &clear, &white })
			for (const MeshVertex& v : m->vertices) nearest = std::min(nearest, std::hypot(std::hypot(v.position[0] - eye.x, v.position[1] - eye.y), v.position[2] - eye.z));
	}
	std::printf("  spray round the eye: none nearer than %.1f units, %zu vertices at most\n", nearest, most);
	expect(nearest > 21 && nearest < 30, "nothing flies within half a metre of the eye, and no farther off either");
	// a script that fills the view with drops gets only a few fine ones
	Spray full;
	full.setPlanes({ 0.0f });
	full.settings.drops = kMostDrops;
	full.advance(1, sim, eye);
	flat.clear();
	for (int i = 0; i < 512; ++i)
		for (const float v : { c + 33.0f + 0.01f * i, c, 55.0f, 0.0f, 0.0f, 0.0f, 0.9f, 0.0f }) flat.push_back(v);
	for (int k = 0; k < 8; ++k) full.add(0, flat.data(), 512);
	full.advance(1.001, sim, eye);
	full.build(clear, white);
	expect(clear.vertices.size() < static_cast<size_t>(full.count()) * 62 + 48 * 218 + 200 * 114, "a script cannot fill the view with the finest of them");
}

// What looks like water thrown hard and is none: legs on the dry floor beside a raised pool, a frame
// that took half a second, a model whose size is in its matrices, a crate noticed late.
void falseHits() {
	const int side = 20;
	const float c = side * 32.0f;
	struct Seen { int drops = 0, crowns = 0; float hardest = 0; };
	const auto play = [&](const std::vector<TileDesc>& water, const std::vector<std::vector<float>>& shape, const std::vector<double>& frames, const auto& where) {
		Sim sim;
		Spray spray;
		Seen seen;
		sim.setSurface({ 0.0f }, water);
		spray.setPlanes({ 0.0f });
		sim.hook = &spray;
		spray.settings.hits = true;
		sim.setShape(1, shape);
		for (const double t : frames) {
			sim.setBodies(t, { BodyInput { 1, 1, where(t) } });
			sim.advance(t);
			spray.advance(t, sim, Eye { c, c - 200, 64 });
			seen.drops = std::max(seen.drops, spray.count());
			seen.crowns = std::max(seen.crowns, spray.crowns());
			for (const Spray::Thrown& q : spray.thrown) seen.hardest = std::max(seen.hardest, q.speed);
			spray.thrown.clear();
		}
		return seen;
	};
	const auto smooth60 = [](double end) { std::vector<double> t; for (int i = 0; i <= end * 60; ++i) t.push_back(i / 60.0); return t; };
	{
		// a pool that ends in the middle of a tile; its floor lies 30 units under its surface, and so does the one beside it
		std::vector<TileDesc> pool;
		for (int gy = 0; gy < side; ++gy)
			for (int gx = 0; gx <= side / 2; ++gx) {
				TileDesc t;
				t.gx = gx;
				t.gy = gy;
				t.full = gx < side / 2;
				if (!t.full) {
					t.water.assign(kN * kN, 0);
					for (int j = 0; j < kN; ++j) for (int i = 0; i < kN / 2; ++i) t.water[j * kN + i] = 1;
				}
				pool.push_back(std::move(t));
			}
		const float edge = c + 32;
		const auto walk = [&](float x) {
			return play(pool, { box(5, 6, 18), box(5, 6, 18) }, smooth60(3), [&, x](double t) {
				const float y = 300 + 200 * static_cast<float>(t), leg = 12 * std::sin(9 * static_cast<float>(t));
				return std::vector<Mat34> { place(x - 6, y + leg, -10), place(x + 6, y - leg, -10) };
			});
		};
		const Seen in = walk(edge - 100), beside = walk(edge + 20), far_ = walk(edge + 30);
		std::printf("  legs that run in the pool: %d crowns, %d drops; on the dry floor beside it: %d, %d\n", in.crowns, in.drops, beside.crowns + far_.crowns, beside.drops + far_.drops);
		expect(in.drops > 60 && beside.drops + beside.crowns + far_.drops + far_.crowns == 0, "no hit: a dry floor lower than the water beside it");
	}
	{
		std::vector<double> hitch = smooth60(2);
		for (double t = 2.4; t < 5; t += 1 / 60.0) hitch.push_back(t);
		std::vector<double> slow;
		for (double t = 0; t < 5; t += 0.15) slow.push_back(t);
		const auto swim = [&](double t) { return std::vector<Mat34> { place(300 + 60 * static_cast<float>(t), c, -6) }; };
		const Seen even = play(lake(side), { box(18, 10, 10) }, smooth60(5), swim), once = play(lake(side), { box(18, 10, 10) }, hitch, swim), always = play(lake(side), { box(18, 10, 10) }, slow, swim);
		std::printf("  a swimmer at 60 units/s: %d drops; after a frame of 0.4 s: %d; at 7 frames a second: %d\n", even.drops, once.drops, always.drops);
		expect(once.drops <= even.drops + 40 && always.drops <= even.drops + 100, "no hit: what moves on through a long frame");  // (it was 1,000 and more)
		// but a plank that falls in while a frame takes half a second has fallen in
		std::vector<double> gap = smooth60(1);
		for (double t = 1.5; t < 3; t += 1 / 60.0) gap.push_back(t);
		const auto fall = [&](double t) { return std::vector<Mat34> { place(c, c, std::max(-2.0f, 100 - 300 * std::max(0.0f, static_cast<float>(t) - 0.9f))) }; };
		const Seen seen = play(lake(side), { box(24, 16, 5) }, smooth60(3), fall), fell = play(lake(side), { box(24, 16, 5) }, gap, fall);
		std::printf("  a plank that falls in: %d crowns, %d drops; during a frame of half a second: %d, %d\n", seen.crowns, seen.drops, fell.crowns, fell.drops);
		expect(fell.crowns > 0 && fell.drops > seen.drops / 4 && fell.drops <= seen.drops * 3 / 2, "a hit: what falls in during a long frame");
	}
	{
		int drops[2] = {};
		for (int which = 0; which < 2; ++which) {
			const float size = which ? 4.0f : 1.0f;
			drops[which] = play(lake(side), { box(14 / size, 3 / size, 3 / size) }, smooth60(6), [&](double t) {
				Mat34 m = place(c, c, 3, 0.0f, 0.9f * std::sin(9 * static_cast<float>(t)));
				for (int r = 0; r < 3; ++r) for (int k = 0; k < 3; ++k) m.m[r][k] *= size;
				return std::vector<Mat34> { m };
			}).drops;
		}
		std::printf("  an arm that beats the water: %d drops, with its size in its matrix: %d\n", drops[0], drops[1]);
		expect(drops[0] > 20 && std::abs(drops[0] - drops[1]) <= drops[0] / 10 + 2, "no hit: a model of another size");
	}
	{
		const auto drawn = [&](int late) {
			return play(lake(side), { box(16, 16, 16) }, smooth60(3.5), [&, late](double t) {
				const double begin = 2.0;
				return std::vector<Mat34> { place(400 + 90 * static_cast<float>(t < begin + late / 60.0 ? 0.0 : t - begin), c, -4) };
			});
		};
		const Seen now = drawn(0), later = drawn(5);
		std::printf("  a crate drawn away at 90 units/s: %d drops at most, noticed five frames late %d\n", now.drops, later.drops);
		expect(later.drops <= now.drops + now.drops / 4 + 20, "no hit: a crate that is noticed late");
	}
}

void eddies() {
	const int side = 14;
	const float c = side * 32.0f;
	struct Ears : StepHook {
		Swirls swirls;
		void body(const BodyStep& s) override { swirls.body(s); }
		void crest(int, float, float, float, float, float, double, float) override {}
	} ears;
	Sim sim;
	sim.setSurface({ 0.0f }, lake(side));
	sim.setShape(1, { box(3, 6, 12) });
	sim.hook = &ears;
	float stream = 0, most = 0, apart = 0, before = 0;
	bool still = true;
	std::vector<float> a(2 * kN * kN), b(a.size());
	for (int i = 0; i <= 5 * 60; ++i) {
		const float t = i / 60.0f, x = c - 150 + 120 * std::clamp(t - 0.5f, 0.0f, 1.5f);
		sim.setBodies(t, { BodyInput { 1, 1, { place(x, c + 20, -4) } } });
		sim.advance(t);
		ears.swirls.advance(sim.time());
		if (t < 0.5f) still = still && !ears.swirls.any();
		if (i == 110) {
			// behind it the water follows, and turns on either side
			for (int gx = 3; gx < 11; ++gx) {
				ears.swirls.sample(0, gx * kTile, 7 * kTile, a.data());
				ears.swirls.sample(0, (gx + 1) * kTile, 7 * kTile, b.data());
				for (int j = 0; j < kN; ++j)
					for (int q = 0; q < 2; ++q) apart = std::max(apart, std::fabs(a[2 * (j * kN + 15) + q] - b[2 * j * kN + q]) - 1.5f * std::max(std::fabs(a[2 * (j * kN + 15) + q] - a[2 * (j * kN + 14) + q]), std::fabs(b[2 * j * kN + q] - b[2 * (j * kN + 1) + q])));
				for (int k = 0; k < kN * kN; ++k) {
					const float px = gx * kTile + (k % kN) * kCell, py = 7 * kTile + (k / kN) * kCell;
					most = std::max(most, std::hypot(a[2 * k], a[2 * k + 1]));
					if (px > x - 70 && px < x - 20 && std::fabs(py - c - 20) < 3) { stream += a[2 * k]; before += 1; }
				}
			}
		}
	}
	std::printf("  a paddle drawn at 120 units/s: the water behind it follows at %.0f, %.0f units/s at most; %.2f units/s of a step at tiles' borders\n", stream / std::max(before, 1.0f), most, std::max(apart, 0.0f));
	expect(still, "eddies: none round what lies still");
	expect(stream / std::max(before, 1.0f) > 4 && most < 120, "eddies: the water behind a limb follows it, gently");
	expect(apart < 6, "eddies: no step in the flow from tile to tile");
	expect(!ears.swirls.any(), "eddies: gone a few seconds later");
}

// White water behind a body that is drawn along lies evenly, whatever its speed and the step: it
// once lay in ribs across the way, where the cells and the steps came into beat.
// What a fall leaves white: one cloud and one ring for each body, however many of its parts hit, and
// nothing from what is small, slow, or only swings over the water.
void plunges() {
	const int side = 20;
	const float c = side * 32.0f;
	struct Seen {
		std::vector<std::pair<double, White>> told;
		int hits = 0;
		double tiles = 0;            // the most a node was whitened by the simulation
		double first = -1;           // the first touch
	};
	const auto play = [&](const std::vector<std::vector<float>>& shape, const auto& where, double seconds, float strength, bool foam, bool bodies = true) {
		Sim sim;
		Spray spray;
		Plunges falls;
		Seen seen;
		sim.setSurface({ 0.0f }, lake(side));
		spray.setPlanes({ 0.0f });
		spray.settings.strength = strength;
		spray.settings.bodies = bodies;
		spray.settings.hits = foam;
		sim.settings.foam = foam;
		sim.hook = &spray;
		sim.setShape(1, shape);
		std::vector<White> now;
		std::vector<int> foaming;
		for (int i = 0; i <= static_cast<int>(seconds * 120); ++i) {
			const double t = i / 120.0;
			sim.setBodies(t, { BodyInput { 1, 1, where(static_cast<float>(t)) } });
			sim.advance(t);
			spray.advance(t, sim, Eye { c, c - 200, 64 });
			for (const Spray::Thrown& q : spray.thrown) {
				falls.hit(q);
				++seen.hits;
				if (seen.first < 0) seen.first = q.time;
			}
			spray.thrown.clear();
			now.clear();
			falls.advance(sim.time(), now);
			for (const White& w : now) {
				seen.told.push_back({ sim.time(), w });
				if (w.push > 0 && w.id) sim.calm(w.id, sim.time() + Plunges::kCalm);
			}
			sim.foamTiles(foaming);
			for (int ti : foaming)
				for (int k = 0; k < kN * kN; ++k) seen.tiles = std::max<double>(seen.tiles, sim.foam(ti)[k]);
		}
		return seen;
	};
	const auto person = [&](float speed) {
		return [=](float t) {
			// down from two metres and more; the water stops it within a tenth of a second or so
			const float hit = 0.3f, z = t < hit ? 8 + speed * (hit - t) : 8 - speed * 0.12f * (1 - std::exp(-(t - hit) / 0.12f));
			return Person::at(1, c, c, z, 0.6f, t, 1).parts;
		};
	};
	const Seen fall = play(Person::shape(), person(355), 1.5, 1, true);
	double white = 0;
	for (const auto& q : fall.told) {
		std::printf("  a person falls in: %.2f s after the touch %s of %.1f units, %.2f of what is clear\n", q.first - fall.first, q.second.inner > 0 ? "a ring" : "a cloud", q.second.radius, q.second.amount);
		if (q.second.inner <= 0) white = 1 - (1 - white) * (1 - q.second.amount);
	}
	std::printf("  %d parts hit; the simulation whitens %.2f at most\n", fall.hits, fall.tiles);
	const auto alike = [&](size_t a, size_t b) { return fall.told[a].second.x == fall.told[b].second.x && fall.told[a].second.radius == fall.told[b].second.radius; };
	expect(fall.hits > 3 && fall.told.size() == 6 && alike(0, 1) && alike(0, 2), "a fall: one cloud and one ring, in three steps each");
	int clouds = 0, pushes = 0;
	for (const auto& q : fall.told) clouds += q.second.inner <= 0, pushes += q.second.push > 0;
	expect(clouds == 3 && pushes == 1 && white > 0.7 && white < 0.8, "the cloud ends at three quarters white, and pushes the water once");
	const White& cloud = fall.told[0].second;
	expect(cloud.radius > 13 && cloud.radius < 26 && std::hypot(cloud.x - c, cloud.y - c) < 16, "as large as the person, where they went in");
	expect(fall.told[0].first - fall.first > 0.1 && fall.told[0].first - fall.first < 0.16 && fall.told.back().first - fall.first < 0.35, "after the crown has risen, and soon over");
	expect(fall.tiles < 0.05, "what falls straight down whitens nothing else");
	const Seen quiet = play(Person::shape(), person(355), 1.5, 0, true), off = play(Person::shape(), person(355), 1.5, 1, false), older = play(Person::shape(), person(355), 1.5, 1, true, false);
	expect(quiet.told.size() == 6, "splashes off: the foam stays");
	expect(off.told.empty() && off.hits == 0 && off.tiles == 0, "foam off: nothing is asked and nothing told");
	expect(older.told.size() == 6 || older.told.empty(), "an older add-on's bodies: all or nothing");
	const Seen step = play(Person::shape(), person(120), 1.5, 1, true), bottle = play({ box(3, 1.6f, 1.6f) }, [&](float t) { return std::vector<Mat34> { place(c, c, std::max(-6.0f, 90 - 350 * t)) }; }, 1, 1, true);
	expect(step.told.empty(), "none from somebody who steps in");
	expect(bottle.told.empty(), "none from a bottle");
	const Seen crate = play({ box(20, 20, 20) }, [&](float t) { return std::vector<Mat34> { place(c, c, std::max(-4.0f, 100 - 330 * t)) }; }, 1.5, 1, true);
	expect(crate.told.size() == 6 && std::fabs(crate.told[0].second.radius - 18) < 3 && std::fabs(crate.told.back().second.radius - 1.3f * crate.told[0].second.radius) < 0.1f, "a crate: a cloud and a ring of its size");
	// somebody stands in the water and swings their arms over it; then runs through it
	const auto stands = [&](float run) {
		return [=](float t) {
			const float swing = 26 * std::sin(8 * t), y = c + run * std::max(t - 0.3f, 0.0f);
			return std::vector<Mat34> { place(c - 5, y - 0.4f * run / 200 * swing, -10), place(c + 5, y + 0.4f * run / 200 * swing, -10), place(c - 9, y + swing, 40), place(c + 9, y - swing, 40) };
		};
	};
	const std::vector<std::vector<float>> stander = { box(4, 4, 18), box(4, 4, 18), box(3, 3, 10), box(3, 3, 10) };
	const Seen still = play(stander, stands(0), 2, 1, true), walks = play(stander, stands(140), 2, 1, true), runs = play(stander, stands(200), 2, 1, true);
	std::printf("  arms that swing over the water whiten %.3f, legs that walk through it %.3f, that run %.3f\n", still.tiles, walks.tiles, runs.tiles);
	expect(walks.tiles == 0 && walks.told.empty(), "who walks through it leaves only waves");
	expect(still.tiles == 0, "arms that swing over the water whiten nothing");
	expect(runs.tiles > 0.25 && runs.tiles < 0.95 && runs.told.empty(), "legs that run through it leave a little, and are no fall");
	// somebody is thrown in at an angle and goes on through the water: the cloud stands for them for a second
	const auto thrownIn = [&](float t) {
		const float hit = 0.3f, z = t < hit ? 300 * (hit - t) : -6 * (1 - std::exp(-(t - hit) / 0.05f)) + std::min(5.0f, 10 * std::max(t - 0.6f, 0.0f));  // (and floats up)
		return Person::at(1, c - 200 + 210 * t, c, z, 0, t, 0).parts;
	};
	const Seen slides = play(Person::shape(), thrownIn, 1.3, 1, true), later = play(Person::shape(), thrownIn, 2.0, 1, true);
	std::printf("  thrown in at an angle: the wake whitens %.3f within a second, %.3f after it\n", slides.tiles, later.tiles);
	expect(slides.told.size() == 6 && slides.tiles < 0.03 && later.tiles > 0.1, "whoever has just fallen in leaves no wake for a second");
	// a blast from Lua is one fall, too
	Plunges falls;
	std::vector<White> out;
	for (int k = 0; k < 9; ++k) falls.hit({ 0, 5.0f * k, 0, 30, 400, 0, 5.0f * k - 15, -15, 5.0f * k + 15, 15, 1, 400, 0 });
	for (int k = 0; k < 100; ++k) falls.hit({ 0, 1000.0f * (k + 1), 0, 30, 400, 0, 0, 0, 30, 30, 1, 400, 0 });
	for (int i = 0; i < 100; ++i) falls.advance(1 + i / 100.0, out);
	std::printf("  nine hits side by side and a hundred far apart: %zu told, the first at %.1f\n", out.size(), out.empty() ? 0.0f : out[0].x);
	expect(out.size() == 6 * Plunges::kMost && !falls.any() && std::fabs(out[0].x - 20) < 1, "what lies together is one; and never more than the most");
}

void foamTrail() {
	const int side = 20, wide = side * kN;
	const float c = side * 32.0f;
	float worst = 0, slow = 0, fast = 0;
	for (const float speed : { 45.0f, 110.0f, 137.0f, 190.0f })
		for (const float rate : { 60.0f, 120.0f }) {
			Sim sim;
			sim.setSurface({ 0.0f }, lake(side));
			sim.settings.step = 1.0f / rate;
			sim.setShape(1, { box(10, 20, 8) });
			std::vector<float> white(static_cast<size_t>(wide) * wide);
			std::vector<int> foaming;
			float x = 0;
			for (int i = 0; i <= 480; ++i) {
				const float t = i / 120.0f;
				x = 200 + speed * std::max(t - 0.5f, 0.0f);
				sim.setBodies(t, { BodyInput { 1, 1, { place(x, c, -2) } } });
				sim.advance(t);
				foaming.clear();
				sim.foamTiles(foaming);
				for (int ti : foaming) {
					const float* f = sim.foam(ti);
					for (int k = 0; k < kN * kN; ++k) white[static_cast<size_t>(ti / side * kN + k / kN) * wide + ti % side * kN + k % kN] += f[k];
					sim.takeFoam(ti);
				}
			}
			// along its middle, from where it was under way to a length behind it
			const float* row = white.data() + static_cast<size_t>(c / kCell) * wide;
			double sum = 0, square = 0;
			int n = 0;
			for (int k = static_cast<int>((200 + 1.2f * speed) / kCell); k * kCell < x - 60; ++k, ++n) {
				sum += row[k];
				square += row[k] * row[k];
			}
			const double mean = sum / std::max(n, 1), spread = std::sqrt(std::max(square / std::max(n, 1) - mean * mean, 0.0));
			std::printf("  drawn along at %3.0f units/s, %3.0f steps/s: white water of %.3f behind it, give or take %.3f\n", speed, rate, mean, spread);
			if (speed < 150) slow = std::max(slow, static_cast<float>(mean));
			else worst = std::max(worst, static_cast<float>(spread / std::max(mean, 1e-3)));
			if (speed > 180) fast = static_cast<float>(mean);
		}
	expect(worst < 0.15f, "white water: even behind a body, no ribs");
	expect(slow == 0 && fast > 0.28f && fast < 0.5f, "white water: none behind a slow one, a little behind a fast one");
}

// The render queue's check: the ends alone refuse what the whole walk refuses there, and are
// trusted only after whole walks.
void queues() {
	using namespace WaterArena;
	alignas(16) static Node nodes[64];
	const auto first = reinterpret_cast<uintptr_t>(nodes);
	const auto list = [&](int n) {
		for (int i = 0; i < 64; ++i) nodes[i] = { i + 1 < n ? nodes + i + 1 : nullptr, nullptr };
		return n ? Header { nodes, nodes + n - 1, nodes + n } : Header { nullptr, nullptr, nodes };
	};
	bool same = true;
	const auto both = [&](const Header& h, Space want) { same = same && Inspect(h, first, sizeof nodes) == want && InspectEnds(h, first, sizeof nodes) == want; };
	both(list(0), Space::Ready);
	both(list(1), Space::Ready);
	both(list(40), Space::Ready);
	both(list(64), Space::Full);
	Header h = list(9); h.cursor = nodes + 8; both(h, Space::Invalid);
	h = list(9); h.tail = nullptr; both(h, Space::Invalid);
	h = list(9); h.head = nullptr; h.tail = nullptr; both(h, Space::Invalid);
	h = list(9); nodes[8].next = nodes; both(h, Space::Invalid);
	h = list(9); nodes[0].next = nodes; both(h, Space::Invalid);
	h = list(1); nodes[0].next = nodes + 1; both(h, Space::Invalid);
	h = list(9); h.cursor = reinterpret_cast<Node*>(first + 9 * sizeof(Node) + 4); both(h, Space::Invalid);
	h = list(9); h.cursor = nodes + 65; both(h, Space::Invalid);
	expect(same, "the render queue: its ends and its whole list say the same");
	Known known;
	const Header a = list(3), b = list(3);
	bool trusted = false;
	for (int i = 0; i < Known::Walks; ++i) {
		trusted = trusted || known.proven(&a);
		known.walked(&a, true, false, 1000);
		known.walked(&b, true, true, 1000);
	}
	expect(!trusted && known.proven(&a) == 1000 && !known.proven(&b), "the render queue: trusted after whole walks of a filled list only");
	known.walked(&a, false, false, 1000);
	const bool refused = !known.proven(&a);
	for (int i = 0; i < Known::Walks; ++i) known.walked(&a, true, false, 1000);
	const bool again = known.proven(&a) == 1000;
	known.walked(&a, true, false, 900);
	expect(refused && again && !known.proven(&a), "the render queue: walked again after a refusal, or when its memory has changed");
}

void budgets() {
	std::mt19937 rng(9);
	bool all = true, kept = true, order = true;
	for (int count : { 3, 40, 269, 700, 1500 })
		for (int most : { 8, 16, 32 })
			for (size_t budget : { size_t(50000), size_t(100000), size_t(150000) }) {
				std::vector<Wanted> w(count);
				for (int i = 0; i < count; ++i) {
					w[i].tile = i;
					w[i].distance = static_cast<float>(rng() % 2200);
					w[i].weight = 1 / (w[i].distance + 150) * (rng() % 1000 + 1);
				}
				const size_t used = shareDetail(w, most, budget, 900, [](int, int n) { return static_cast<size_t>(n + 1) * (n + 1); });
				size_t sum = 0;
				for (const Wanted& q : w) {
					all = all && q.n >= 4 && q.n <= most;
					sum += static_cast<size_t>(q.n + 1) * (q.n + 1);
				}
				kept = kept && sum == used && used <= budget;
				if (count == 3) for (const Wanted& q : w) order = order && (q.distance >= 405 || q.n == most);
			}
	{
		// waves that die away: fewer and fewer cells, never back and forth, and all of them while they are high
		std::vector<Wanted> w(200);
		size_t first = 0, last = 0;
		int turns = 0;
		std::vector<int> had(w.size(), 0);
		for (int step = 0; step <= 1200; ++step) {
			const float high = 3.0f * std::exp(-0.35f * step / 40.0f) * (1 + 0.1f * std::sin(step * 1.7f));
			for (size_t i = 0; i < w.size(); ++i) {
				w[i] = Wanted {};
				w[i].tile = static_cast<int>(i);
				w[i].distance = 60 + 4.0f * i;
				w[i].weight = 1 / (w[i].distance + 150);
				w[i].had = had[i];
				w[i].high = high;
			}
			last = shareDetail(w, 32, 150000, 900, [](int, int n) { return static_cast<size_t>(n + 1) * (n + 1); });
			if (!step) first = last;
			for (const Wanted& q : w) {
				turns += q.n > had[q.tile] && had[q.tile] > 0;
				had[q.tile] = q.n;
			}
		}
		std::printf("  200 tiles of waves 3 units high take %zu vertices, %zu when they have died\n", first, last);
		expect(first > 100000 && last < 20000 && turns == 0, "detail: low waves take fewer cells, and no tile goes back and forth");
	}
	expect(all, "detail: every tile is drawn, whatever the budget");
	expect(kept, "detail: the budget holds");
	expect(order, "detail: few tiles near the eye get all of it");
}

void bench() {
	struct Quality { const char* name; int most; size_t budget; float full, far; double step; };
	for (const Quality& q : { Quality { "High", 32, 100000, 900, 2200, 1.0 / 60 }, Quality { "Ultra", 32, 150000, 1400, 3200, 1.0 / 120 } }) {
		const int side = 73;
		Sim sim;
		sim.setSurface({ 0.0f }, lake(side));
		sim.setShape(1, { box(20, 20, 20) });
		sim.settings.step = q.step;
		struct Crate { double t0; float x, y, yaw; };
		std::vector<Crate> crates;
		std::mt19937 rng(7);
		const auto between = [&](float a, float b) { return a + (b - a) * (rng() / 4294967295.0f); };
		double now = 1, next = 1, simMs = 0, meshMs = 0;
		long long tiles = 0, drawnTiles = 0, vertices = 0;
		int updates = 0;
		std::vector<int> list;
		std::vector<MeshVertex> v(q.budget + 4096);
		std::vector<uint32_t> idx(v.size() * 6);
		std::vector<int> detail(side * side, 0);
		std::vector<Wanted> wanted;
		alignas(64) float pad[Sim::kPadRows * Sim::kPadStride + 64];
		auto nodes = std::make_unique<Nodes>();
		while (now < 13) {
			now += 1.0 / 60;
			if (now >= next) {
				crates.push_back({ now, between(1800, 2900), between(1800, 2900), between(0, 6.28f) });
				next += 0.6;
			}
			std::vector<BodyInput> b;
			for (size_t i = 0; i < crates.size(); ++i) {
				const double a = now - crates[i].t0;
				float z = 80 - 300 * static_cast<float>(a * a);
				if (z < -8) {
					const float a2 = static_cast<float>(a) - std::sqrt(88 / 300.f);
					z = -8 + 10 * std::sin(5 * a2) * std::exp(-1.2f * a2);
				}
				b.push_back(BodyInput { static_cast<int>(i) + 1, 1, { place(crates[i].x, crates[i].y, z, crates[i].yaw) } });
			}
			sim.setBodies(now, b);
			const auto t0 = std::chrono::steady_clock::now();
			sim.advance(now);
			const auto t1 = std::chrono::steady_clock::now();
			sim.simulatedTiles(list);
			wanted.clear();
			for (int t : list) {
				const float amp = sim.amplitude(t);
				if (amp < (detail[t] ? 0.003f : 0.005f)) continue;
				const float dx = (t % side) * 64 + 32 - 1700.0f, dy = (t / side) * 64 + 32 - 1700.0f, d = std::sqrt(dx * dx + dy * dy + 64 * 64);
				if (d < q.far) wanted.push_back({ t, d, amp / (d + 150), detail[t] });
			}
			shareDetail(wanted, q.most, q.budget, q.full, [](int, int n) { return static_cast<size_t>(n + 1) * (n + 1); });
			std::fill(detail.begin(), detail.end(), 0);
			for (const Wanted& w : wanted) detail[w.tile] = w.n;
			size_t at = 0, ia = 0;
			for (const Wanted& w : wanted) {
				uint8_t around[9];
				const int x = w.tile % side, y = w.tile / side;
				for (int k = 0; k < 9; ++k) {
					const int nx = x + k % 3 - 1, ny = y + k / 3 - 1;
					around[k] = nx < 0 || ny < 0 || nx >= side || ny >= side ? kNoWater : static_cast<uint8_t>(detail[ny * side + nx]);
				}
				sim.drawnCells(w.tile, pad);
				runOut(pad, around);
				meshNodes(pad, nullptr, around, w.n, *nodes);
				meshVertices(*nodes, x * 64.0f, y * 64.0f, 0, 1 / 256.0f, v.data() + at);
				meshIndices(w.n, static_cast<uint32_t>(at), idx.data() + ia);
				at += static_cast<size_t>(w.n + 1) * (w.n + 1);
				ia += static_cast<size_t>(w.n) * w.n * 6;
			}
			const auto t2 = std::chrono::steady_clock::now();
			if (now < 4) continue;
			simMs += std::chrono::duration<double, std::milli>(t1 - t0).count();
			meshMs += std::chrono::duration<double, std::milli>(t2 - t1).count();
			tiles += static_cast<long long>(list.size());
			drawnTiles += static_cast<long long>(wanted.size());
			vertices += static_cast<long long>(at);
			++updates;
		}
		std::printf("%-6s %4lld tiles simulated, %4lld drawn, %6lld vertices: simulation %.3f ms, mesh %.3f ms an update\n", q.name, tiles / updates, drawnTiles / updates, vertices / updates, simMs / updates, meshMs / updates);
	}
	const auto ms = [](auto&& what) {
		const auto a = std::chrono::steady_clock::now();
		what();
		return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - a).count();
	};
	{
		// 64 tiles of the fine band, all in use
		double t[2] = {};
		for (int fine = 0; fine < 2; ++fine) {
			Sim sim;
			sim.setSurface({ 0.0f }, lake(12));
			sim.settings.fineTiles = fine ? 64 : 0;
			sim.settings.eye[0] = sim.settings.eye[1] = 384;
			std::mt19937 rng(2);
			int n = 0;
			for (int i = 0; i < 400; ++i) {
				if (i % 2) sim.addImpulse(0, 200.0f + rng() % 360, 200.0f + rng() % 360, 2.0f, 1.5f);
				const double one = ms([&] { sim.advance(i / 60.0); });
				if (i < 200) continue;
				t[fine] += one;
				++n;
			}
			t[fine] /= n;
			if (fine) std::printf("fine band: %d tiles, %.3f ms an update on top of %.3f\n", sim.stats().fine, t[1] - t[0], t[0]);
		}
	}
	{
		// the water eight people throw who fall in together, and 4,000 drops alone
		const int side = 24;
		const float c = side * 32.0f;
		Sim sim;
		Spray spray;
		sim.setSurface({ 0.0f }, lake(side));
		sim.setShape(1, Person::shape());
		sim.hook = &spray;
		spray.setPlanes({ 0.0f });
		SprayMesh clear, white;
		double worst = 0, sum = 0, with = 0;
		int n = 0;
		for (int i = 0; i <= 150; ++i) {
			const float t = i / 60.0f, z = t < 0.5f ? (0.5f - t) * 450 + 4 : 4 - 30 * (1 - std::exp(-(t - 0.5f) * 15));
			std::vector<BodyInput> b;
			for (int p = 0; p < 8; ++p) b.push_back(Person::at(p + 1, c - 400 + 110.0f * p, c - 40.0f * (p % 2), z, 0.6f, 0, 0));
			sim.setBodies(t, b);
			with += ms([&] { sim.advance(t); });
			const double one = ms([&] {
				spray.advance(t, sim, Eye { c, c - 200, 64 });
				spray.build(clear, white);
			});
			spray.landings.clear();
			worst = std::max(worst, one);
			if (t > 0.5f && t < 1.5f) {
				sum += one;
				++n;
			}
		}
		std::printf("flying water of eight bodies: %.3f ms an update in its first second, %.3f at most\n", sum / n, worst);
		spray.clear();
		spray.settings.drops = 4000;
		std::mt19937 rng(4);
		std::vector<float> flat;
		for (int i = 0; i < 4000; ++i)
			for (float v : { c + rng() % 300, c + rng() % 300, 200.0f + rng() % 200, 50.0f - rng() % 100, 50.0f - rng() % 100, 100.0f + rng() % 100, 0.1f + (rng() % 40) * 0.01f, static_cast<float>(rng() % 2) }) flat.push_back(v);
		double drops = 0;
		for (int i = 0; i < 40; ++i) {
			if (!i) spray.add(0, flat.data(), 4000);
			const double one = ms([&] {
				spray.advance(10 + i / 60.0, sim, Eye { c, c - 200, 64 });
				spray.build(clear, white);
			});
			if (i > 4) drops += one / 35;
		}
		std::printf("%d drops: %.3f ms an update, %zu vertices\n", spray.count(), drops, clear.vertices.size() + white.vertices.size());
	}
}

}  // namespace

int main(int argc, char** argv) {
	if (argc > 1 && std::string(argv[1]) == "bench") {
		bench();
		return 0;
	}
	sameWater();
	atRest();
	carried();
	seams();
	finerWaves();
	fineCosts();
	flyingWater();
	beforeTheEye();
	wadesIn();
	lattice();
	falseHits();
	eddies();
	plunges();
	foamTrail();
	queues();
	budgets();
	std::printf("%s: %d failure(s)\n", g_failures ? "FAIL" : "PASS", g_failures);
	return g_failures ? 1 : 0;
}
