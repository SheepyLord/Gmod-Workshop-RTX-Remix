// RTX Water: water that runs off a body. It gathers at the lowest points (fingertips, elbows, a hem,
// a chin) and lets go there in thin strings of clear water, which gravity draws out until they pinch
// off into beads, a hand's breadth further down. What reaches the water or the floor splashes a little.
//
// Lua says, sample by sample, where each string hangs on the body and how that place moves
// (cl_contacts.lua); what has let go falls by itself. So a string begins on the body wherever that
// goes, and is never longer than the way its water has really fallen.
//
// No game or renderer code. test/coretest.cpp runs it alone.
#pragma once

#include "spray.h"
#include "wavemesh.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>

namespace wave {

// Where one string hangs now, nine numbers in this order.
struct Foot {
	float id = 0;                     // the same number for as long as this string runs
	float x = 0, y = 0, z = 0;
	float vx = 0, vy = 0, vz = 0;     // how that place moves, units/s; or how fast the water is blown out of it
	float r = 0.2f;                   // how thick the water leaves (its radius, units)
	float floor = -1e6f;              // the ground it falls to; none (under kNoFloor): it falls into the water
};
constexpr int kFootNumbers = 9;
static_assert(sizeof(Foot) == kFootNumbers * sizeof(float), "as Lua writes it");

// A small clear drop that hops up where a bead lands, as Spray::add takes it.
struct Hop {
	int plane;
	float drop[8];
};

constexpr float kNoFloor = -1e5f;     // (no map goes so deep)
constexpr int kMostStrings = 96;
constexpr int kMostBits = 72;         // of a string
constexpr double kLongestFall = 7.0;  // s; what has not come down by then is far out of sight

class Runoff {
public:
	float gravity = 600.0f;

	void clear() { strings_.clear(); }
	void feed(int plane, float level, const Foot* feet, int count, double at);
	// Everything falls on to `now`. over(plane, x, y): how far the water stands there over its height at rest
	// (Sim::heightAt). What reaches it is added to landings, a few of many; what hops up there, on water and
	// floor alike, to `hops`.
	template <class Height>
	void advance(double now, const Eye& eye, const Height& over, std::vector<Landing>& landings, std::vector<Hop>& hops) {
		const float passed = static_cast<float>(std::clamp(now - now_, 0.0, 0.1));
		eye_ = eye;
		now_ = now;
		for (size_t i = 0; i < strings_.size();) {
			String& s = strings_[i];
			// (a floor beside a raised pool lies lower than its water)
			const bool dry = s.floor > kNoFloor;
			for (size_t k = 0; k < s.bits.size();) {
				Bit& b = s.bits[k];
				fall(b, now);
				const float ground = dry ? s.floor : s.level + (std::fabs(b.z - s.level) < 24.0f ? over(s.plane, b.x, b.y) : 0.0f);
				if (b.z < ground) {
					land(s, b, ground, dry, landings, hops);
					s.bits.erase(s.bits.begin() + static_cast<std::ptrdiff_t>(k));
				} else if (now - b.born > kLongestFall) {
					s.bits.erase(s.bits.begin() + static_cast<std::ptrdiff_t>(k));
				} else {
					++k;
				}
			}
			pull(s, passed);
			loosen(s);
			if (s.bits.empty() && now - s.fed > 0.1) {
				if (&s != &strings_.back()) s = std::move(strings_.back());
				strings_.pop_back();
			} else {
				++i;
			}
		}
	}
	bool flying() const { return !strings_.empty(); }
	int count() const { return static_cast<int>(strings_.size()); }
	int bits() const;
	// Adds the strings and half of their beads to the clear water, the other half to the white.
	void build(SprayMesh& clear, SprayMesh& white);

private:
	struct Bit {
		float x, y, z, vx, vy, vz;
		float r;                      // of the string where it left; once loose, of the bead
		float length;                 // of string it stands for, when it left
		float leaves;                 // how fast it left the place it hung on, units/s
		double t;                     // when it was here
		double born;
		float px, py, pz;             // where it was drawn last
		uint32_t seed;
		bool loose, shown, flung;
	};
	struct String {
		uint32_t id = 0;
		int plane = 0;
		float level = 0, floor = 0;
		double fed = 0;               // when Lua spoke of it last
		Foot foot;
		float hx = 0, hy = 0, hz = 0; // where its foot was drawn last
		bool hung = false;
		float mx = 0, my = 0, mz = 0; // how its foot moves, units/s
		float wx = 0, wy = 0, wz = 0; // how the water on it moves, a little behind
		std::vector<Bit> bits;        // the oldest first
	};
	std::vector<String> strings_;
	Eye eye_;
	double now_ = 0;
	uint32_t dice_ = 0x2545f491u;
	int landed_ = 0;

	void fall(Bit& b, double now) const;
	static float holds(const String& s, const Bit& b);
	static void pull(String& s, float dt);
	void loosen(String& s);
	void land(const String& s, const Bit& b, float ground, bool dry, std::vector<Landing>& landings, std::vector<Hop>& hops);
	float roll();
};

}  // namespace wave
