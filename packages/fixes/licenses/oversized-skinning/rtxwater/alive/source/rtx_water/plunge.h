// RTX Water: what a body that falls in leaves white. A person hits the water with a dozen parts within
// a tenth of a second; told one by one they make a dozen patches on top of each other, and foam that
// looks like a mess. Here all parts of one body and one fall become one cloud of air, in the middle of
// what went in, and a moment later one ring round it, which the push of the water carries outwards. Each
// comes in three steps, so that nothing pops up. (The renderer fills up: an amount is the share of what is
// still clear there that turns white.)
//
// No game or renderer code. test/coretest.cpp runs it alone.
#pragma once

#include "spray.h"

#include <algorithm>
#include <cmath>
#include <vector>

namespace wave {

// White water for the renderer: a disc, or a ring from inner to radius.
struct White {
	int plane = 0;
	float x = 0, y = 0;
	float radius = 0, inner = 0;
	float amount = 0;                 // 0 to 1
	float push = 0, size = 0;         // with the first step of a disc: how the water is pushed away (Swirls::burst)
	int id = 0;                       // the body that made it, 0: nobody's
};

class Plunges {
public:
	static constexpr double kGather = 0.12;   // s from the first touch: what hits until then is one fall
	static constexpr double kRing = 0.20;     // s: the ring round the cloud
	static constexpr double kEvery = 0.04;    // s between two steps
	static constexpr int kSteps = 3;
	static constexpr float kStep = 0.4f;      // of the amount in each
	static constexpr double kOver = 0.50;     // s: what the same body does there until then adds nothing
	static constexpr float kLeastSize = 12.0f; // units: a bottle, a melon, a bullet, a hand leave nothing white
	static constexpr float kLeastSpeed = 150.0f, kFullSpeed = 300.0f;  // units/s
	static constexpr double kCalm = 1.0;      // s after its cloud a body leaves no wake (Sim::calm): the cloud stands for it
	static constexpr size_t kMost = 48;

	void clear() { falls_.clear(); }
	bool any() const { return !falls_.empty(); }

	void hit(const Spray::Thrown& t) {
		if (!(t.x1 >= t.x0 && t.y1 >= t.y0 && t.size > 0)) return;
		// (a rectangle of its area and as long as it is wide: an outline with arms fills little of its box)
		const float area = t.size * t.size, w = std::max(t.x1 - t.x0, 1.0f), h = std::max(t.y1 - t.y0, 1.0f);
		Fall* fall = nullptr;
		for (Fall& f : falls_) {
			if (f.plane != t.plane || t.time < f.first - 1e-3 || t.time > f.first + kOver) continue;
			// (what nobody owns, a bullet's or a blast's from Lua, belongs together when it lies together)
			if (t.id ? f.id == t.id : (!f.id && std::hypot(t.x - f.midX(), t.y - f.midY()) < 0.5f * (t.size + f.size()))) fall = &f;
		}
		if (!fall) {
			if (falls_.size() >= kMost) return;
			fall = &falls_.emplace_back();
			fall->id = t.id, fall->plane = t.plane, fall->first = t.time;
			fall->x = t.x, fall->y = t.y;
		}
		if (fall->made) return;
		const float dx = t.x - fall->x, dy = t.y - fall->y;
		fall->area += area;
		fall->sumX += dx * area, fall->sumY += dy * area;
		fall->sumXX += (dx * dx + area * w / h * (1.0f / 12.0f)) * area;
		fall->sumYY += (dy * dy + area * h / w * (1.0f / 12.0f)) * area;
		fall->sumXY += dx * dy * area;
		// (how fast it goes down: legs that walk through the water hit it as hard, but do not fall in)
		fall->speed += std::hypot(t.down, 0.3f * t.across) * area;
	}

	// Adds what has to be shown by `now`.
	void advance(double now, std::vector<White>& out) {
		for (size_t i = 0; i < falls_.size();) {
			Fall& f = falls_[i];
			const double age = now - f.first;
			if (age < -1 || age > 5) {    // another map, a long pause
				f = falls_.back();
				falls_.pop_back();
				continue;
			}
			if (!f.made && age >= kGather) {
				const float size = f.size(), speed = f.speed / f.area, x = f.midX(), y = f.midY();
				f.made = true;
				f.wide = size;
				f.x = x, f.y = y, f.sumX = f.sumY = 0;
				if (size >= kLeastSize && speed > kLeastSpeed) {
					f.radius = std::min(kRadius * size, 200.0f);
					f.amount = kStep * std::min((speed - kLeastSpeed) / (kFullSpeed - kLeastSpeed), 1.0f);
					f.push = 0.8f * speed * size;
				}
			}
			for (; f.made && f.amount > 0 && f.clouds < kSteps && age >= kGather + kEvery * f.clouds; ++f.clouds) {
				out.push_back({ f.plane, f.x, f.y, f.radius, 0, f.amount, f.push, f.wide, f.id });
				f.push = 0;
			}
			for (; f.made && f.amount > 0 && f.rings < kSteps && age >= kRing + kEvery * f.rings; ++f.rings)
				out.push_back({ f.plane, f.x, f.y, kOut * f.radius, f.radius, 0.5f * f.amount, 0, 0, f.id });
			if (age > kOver) {
				f = falls_.back();
				falls_.pop_back();
			} else {
				++i;
			}
		}
	}

private:
	static constexpr float kRadius = 0.45f;   // of the size: a person leaves a cloud as wide as the shoulders are long
	static constexpr float kOut = 1.30f;      // of the radius: how far the ring reaches
	struct Fall {
		int id = 0, plane = 0;
		double first = 0;
		float x = 0, y = 0;           // of the first hit; once it is made, the middle
		float area = 0, sumX = 0, sumY = 0, sumXX = 0, sumYY = 0, sumXY = 0, speed = 0;  // sums over the hits, weighed by area, round x and y
		bool made = false;
		int clouds = 0, rings = 0;    // steps told
		float wide = 0, radius = 0, amount = 0, push = 0;
		float midX() const { return made ? x : x + sumX / area; }
		float midY() const { return made ? y : y + sumY / area; }
		// How large it is: the side of the square that is spread out as much, both ways taken together. (A
		// box round it would grow with every arm and with the way it is turned, its length alone would make
		// a cloud three times as wide as a person who lies in it.)
		float size() const {
			if (made) return wide;
			const float mx = sumX / area, my = sumY / area, xx = sumXX / area - mx * mx, yy = sumYY / area - my * my, xy = sumXY / area - mx * my;
			return std::sqrt(12.0f * std::sqrt(std::max(xx * yy - xy * xy, 0.0f)));
		}
	};
	std::vector<Fall> falls_;
};

}  // namespace wave
