// RTX Water: air that somebody lets go under water. Bubbles leave the mouth one after another, small
// ones and a few large, are blown a little way with the breath, and rise: a small one straight up, a large
// one flattened and on a spiral, as bubbles do. Each ends at the surface with a tiny ring.
//
// Lua asks for it as a cloud (cards.h, kBreath): speed is the length of the string, units: up to 2, one to
// three single bubbles; amount how dense it is, size how large its bubbles are, (dx, dy, dz) how fast the
// breath blows them out, life over how many seconds they come (0: as long as they need to rise that far).
//
// No game or renderer code. test/cardtest.cpp runs it alone.
#pragma once

#include "cards.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>

namespace wave {

class Breaths {
public:
	static constexpr int kMost = 768;          // bubbles at once
	static constexpr int kMostOf = 96;         // of one breath
	static constexpr double kLongest = 30.0;   // s

	void clear() {
		bubbles_.clear();
		time_ = -1;
	}
	bool flying() const { return !bubbles_.empty(); }
	int count() const { return static_cast<int>(bubbles_.size()); }

	// Returns how many bubbles it will have. (Any server's client Lua reaches this: all is bounded.)
	int add(int plane, float level, const Cloud& c, double now) {
		if (!(c.speed > 0) || !(c.z < level)) return 0;
		if (bubbles_.empty()) time_ = now;
		const float length = std::min(c.speed, 60.0f), dense = std::clamp(c.amount, 0.02f, 4.0f), large = std::clamp(c.size, 0.2f, 3.0f);
		const bool few = length <= 2.0f;
		int n = few ? 1 + static_cast<int>(roll() * 1.5f * length) : static_cast<int>(2.2f * length * dense + roll());
		n = std::clamp(n, 0, std::min(kMostOf, kMost - count()));
		const float lasts = c.life > 0 ? std::min(c.life, 10.0f) : length / kUsual, wait = std::clamp(c.delay, 0.0f, 5.0f);
		for (int i = 0; i < n; ++i) {
			Bubble b {};
			b.plane = plane;
			b.level = level;
			b.wait = wait + lasts * (static_cast<float>(i) + roll()) / static_cast<float>(n);
			b.x = c.x + 0.5f * bell(), b.y = c.y + 0.5f * bell(), b.z = c.z + 0.3f * bell();
			b.vx = std::clamp(c.dx, -600.0f, 600.0f) * (0.6f + 0.5f * roll()) + 7 * bell();
			b.vy = std::clamp(c.dy, -600.0f, 600.0f) * (0.6f + 0.5f * roll()) + 7 * bell();
			b.vz = std::clamp(c.dz, -600.0f, 600.0f) * (0.6f + 0.5f * roll()) + 7 * bell();
			const float u = roll();
			b.r = large * (few ? 0.10f + 0.16f * u : 0.06f + 0.22f * u * u * u);  // (the largest a centimetre across)
			b.turn = 6.2831853f * roll();
			// a large one swings slowly, and as far as a third of its way
			b.spin = std::clamp(4.2f / std::sqrt(b.r), 3.5f, 11.0f) * (roll() < 0.5f ? -1.0f : 1.0f) * (0.85f + 0.3f * roll());
			bubbles_.push_back(b);
		}
		return n;
	}

	// Everything rises on to `now`. over(plane, x, y): how far the water stands there over its height at rest
	// (Sim::heightAt).
	template <class Height>
	void advance(double now, const Eye& eye, const Height& over, std::vector<Landing>& landings) {
		eye_ = eye;
		const double since = time_ < 0 ? 0 : now - time_;
		time_ = now;
		if (since < 0 || since > 2) bubbles_.clear();   // another map, a long pause
		if (!(since > 0) || since > 2) return;
		for (size_t i = 0; i < bubbles_.size();) {
			Bubble& b = bubbles_[i];
			float left = static_cast<float>(std::min(since, 0.2));
			if (b.wait > 0) {
				const float w = std::min(b.wait, left);
				b.wait -= w;
				left -= w;
			}
			bool up = false;
			for (; left > 1e-5f && !up; left -= kStep) {
				rise(b, std::min(left, kStep));
				up = b.z + 0.7f * b.r > b.level + (b.level - b.z > 24.0f ? 0.0f : over(b.plane, b.x, b.y)) - 0.1f;
			}
			if (up || b.age > kLongest) {
				if (up && (++ended_ & 1)) landings.push_back({ b.plane, b.x, b.y, b.level, std::min(0.06f + 0.12f * b.r, 0.14f), 80.0f + 60.0f * b.r });
				b = bubbles_.back();
				bubbles_.pop_back();
			} else {
				++i;
			}
		}
	}

	// Adds the bubbles to `out`: balls, finer near the eye, whose vertices know where they were.
	void build(SprayMesh& out) {
		for (Bubble& b : bubbles_) {
			if (b.wait > 0) continue;
			const float ex = b.x - eye_.x, ey = b.y - eye_.y, ez = b.z - eye_.z, d = std::sqrt(ex * ex + ey * ey + ez * ez);
			const float near_ = std::clamp((d - 22.0f) / 10.0f, 0.0f, 1.0f);   // (none before one's own eyes, as for drops: bead.h)
			// (no corner shows: a side of the ball stays under some four pixels of a 4K picture)
			const float wide = b.r / std::max(d, 1.0f);
			if (near_ > 0) ball(b, out, b.r * near_ * std::min(1.0f, 0.4f + 12.0f * b.age), wide > 0.006f ? 2 : (wide > 0.0015f ? 1 : 0));
			b.px = b.x, b.py = b.y, b.pz = b.z;
			b.shown = true;
		}
	}

private:
	static constexpr float kUsual = 34.0f;     // units/s: how fast most of them rise
	static constexpr float kStep = 1.0f / 60;
	struct Bubble {
		float x, y, z, vx, vy, vz;
		float wait, age;
		float r;                      // of the ball it would be, units
		float turn, spin;             // where on its spiral it is, and how fast it goes round, 1/s
		float sx, sy;                 // how it swings, units/s
		float px, py, pz;             // where it was drawn last
		float level;
		int plane;
		bool shown;
	};
	std::vector<Bubble> bubbles_;
	Eye eye_;
	double time_ = -1;
	uint32_t dice_ = 0x1b873593u, ended_ = 0;

	float roll() {
		dice_ ^= dice_ << 13;
		dice_ ^= dice_ >> 17;
		dice_ ^= dice_ << 5;
		return static_cast<float>(dice_ >> 8) * (1.0f / 16777216.0f);
	}
	float bell() { return std::clamp(2.0f * (roll() + roll() + roll() - 1.5f), -1.8f, 1.8f); }
	static float smooth(float x, float a, float b) {
		const float t = std::clamp((x - a) / (b - a), 0.0f, 1.0f);
		return t * t * (3 - 2 * t);
	}

	static void rise(Bubble& b, float dt) {
		b.age += dt;
		// the breath is spent within a fifth of a second; then each has the speed of its size
		const float w = 20.0f + 31.0f * std::sqrt(b.r), stop = std::min(dt / 0.09f, 1.0f);
		b.vx -= b.vx * stop, b.vy -= b.vy * stop, b.vz += (w - b.vz) * stop;
		b.turn += b.spin * dt;
		const float swing = 0.32f * w * smooth(b.r, 0.12f, 0.26f) * std::min(b.age * 4.0f, 1.0f);
		b.sx = swing * std::cos(b.turn), b.sy = swing * std::sin(b.turn);
		b.x += (b.vx + b.sx) * dt, b.y += (b.vy + b.sy) * dt, b.z += b.vz * dt;
	}

	struct Shape {
		std::vector<float> at;        // unit vectors
		std::vector<uint32_t> index;
	};
	// An icosahedron, its sides divided in four `finer` times; clockwise from outside, as every mesh here.
	static const Shape& shape(int finer) {
		static const Shape shapes[3] = { make(0), make(1), make(2) };
		return shapes[std::clamp(finer, 0, 2)];
	}
	static Shape make(int finer) {
		Shape s;
		const float t = 0.5257311f, u = 0.8506508f;
		for (const float v : { -t, u, 0.f, t, u, 0.f, -t, -u, 0.f, t, -u, 0.f, 0.f, -t, u, 0.f, t, u, 0.f, -t, -u, 0.f, t, -u, u, 0.f, -t, u, 0.f, t, -u, 0.f, -t, -u, 0.f, t }) s.at.push_back(v);
		for (const uint32_t v : { 0u, 11u, 5u, 0u, 5u, 1u, 0u, 1u, 7u, 0u, 7u, 10u, 0u, 10u, 11u, 1u, 5u, 9u, 5u, 11u, 4u, 11u, 10u, 2u, 10u, 7u, 6u, 7u, 1u, 8u,
		                          3u, 9u, 4u, 3u, 4u, 2u, 3u, 2u, 6u, 3u, 6u, 8u, 3u, 8u, 9u, 4u, 9u, 5u, 2u, 4u, 11u, 6u, 2u, 10u, 8u, 6u, 7u, 9u, 8u, 1u }) s.index.push_back(v);
		for (int step = 0; step < finer; ++step) {
			std::vector<uint32_t> old;
			old.swap(s.index);
			std::vector<std::pair<uint64_t, uint32_t>> middles;
			const auto middle = [&](uint32_t a, uint32_t b) {
				const uint64_t key = static_cast<uint64_t>(std::min(a, b)) << 32 | std::max(a, b);
				for (const auto& m : middles)
					if (m.first == key) return m.second;
				float v[3], l = 0;
				for (int k = 0; k < 3; ++k) v[k] = s.at[3 * a + k] + s.at[3 * b + k], l += v[k] * v[k];
				for (int k = 0; k < 3; ++k) s.at.push_back(v[k] / std::sqrt(l));
				middles.push_back({ key, static_cast<uint32_t>(s.at.size() / 3) - 1 });
				return middles.back().second;
			};
			for (size_t i = 0; i < old.size(); i += 3) {
				const uint32_t a = old[i], b = old[i + 1], c = old[i + 2], ab = middle(a, b), bc = middle(b, c), ca = middle(c, a);
				for (const uint32_t v : { a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca }) s.index.push_back(v);
			}
		}
		// (the list above turns the other way)
		for (size_t i = 0; i < s.index.size(); i += 3) std::swap(s.index[i + 1], s.index[i + 2]);
		return s;
	}

	static void ball(const Bubble& b, SprayMesh& out, float r, int finer) {
		// flattened along its way, the more the larger; it wobbles as it swings
		float way[3] = { b.vx + b.sx, b.vy + b.sy, b.vz }, l = std::sqrt(way[0] * way[0] + way[1] * way[1] + way[2] * way[2]);
		if (l < 1.0f) way[0] = way[1] = 0, way[2] = l = 1.0f;
		for (float& v : way) v /= l;
		const float flat = (1.0f - 0.34f * smooth(b.r, 0.12f, 0.55f)) * (1.0f + 0.10f * smooth(b.r, 0.12f, 0.4f) * std::sin(2.0f * b.turn));
		const float wide = r / std::cbrt(flat), high = wide * flat;
		float side[3] = { way[2], 0, -way[0] };
		if (std::fabs(way[1]) > 0.9f) side[0] = way[1], side[1] = -way[0], side[2] = 0;
		const float sl = 1.0f / std::sqrt(side[0] * side[0] + side[1] * side[1] + side[2] * side[2]);
		for (float& v : side) v *= sl;
		const float over[3] = { way[1] * side[2] - way[2] * side[1], way[2] * side[0] - way[0] * side[2], way[0] * side[1] - way[1] * side[0] };
		const float back[3] = { b.shown ? b.px - b.x : 0.0f, b.shown ? b.py - b.y : 0.0f, b.shown ? b.pz - b.z : 0.0f };
		const Shape& s = shape(finer);
		const uint32_t base = static_cast<uint32_t>(out.vertices.size());
		const size_t n = s.at.size() / 3;
		MeshVertex* m = out.vertices.grow(n);
		for (size_t i = 0; i < n; ++i, ++m) {
			const float p = s.at[3 * i], q = s.at[3 * i + 1], o = s.at[3 * i + 2];
			float at[3], normal[3], nl = 0;
			for (int k = 0; k < 3; ++k) {
				at[k] = wide * (side[k] * p + over[k] * q) + high * way[k] * o;
				normal[k] = (side[k] * p + over[k] * q) * flat + way[k] * o;
				nl += normal[k] * normal[k];
			}
			nl = 1.0f / std::sqrt(nl);
			const float x = b.x + at[0], y = b.y + at[1], z = b.z + at[2];
			*m = MeshVertex { { x, y, z }, { normal[0] * nl, normal[1] * nl, normal[2] * nl }, { 0.5f + 0.5f * p, 0.5f + 0.5f * q }, 0xffffffffu, {}, { x + back[0], y + back[1], z + back[2] }, 0 };
		}
		uint32_t* o = out.indices.grow(s.index.size());
		for (const uint32_t i : s.index) *o++ = base + i;
	}
};

}  // namespace wave
