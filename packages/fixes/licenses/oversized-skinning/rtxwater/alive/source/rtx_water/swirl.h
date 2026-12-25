// RTX Water: how the water runs along the surface behind what moves through it. It moves
// nothing but the foam that lies there (the renderer's; rtxwater_WaveTile::flow).
//
// A limb that is drawn through the water sheds eddies, now on its left, now on its right, each
// turning the other way: the street of whirls behind an oar or a swimmer's arm, with a stream
// between the two rows that follows the limb. A splash pushes the water away from its middle for
// a moment. Both are kept as a few dozen points; the flow at a place is the sum of what turns
// and what pushes round it. The points drift with the flow they make together, widen and die
// away in some two seconds.
//
// No game or renderer code. test/coretest.cpp runs it alone.
#pragma once

#include "wavesim.h"

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace wave {

class Swirls {
public:
	static constexpr int kMost = 96;
	static constexpr float kReach = 96.0f;     // units: nobody feels one from farther away

	void clear();
	// One step of a body in the water (StepHook::body).
	void body(const BodyStep& step);
	// Water thrown aside round a point: `push` units^2 a second.
	void burst(int plane, float x, float y, float size, float push);
	void advance(double now);
	bool any() const { return !points_.empty(); }
	// Whether any of them reaches a square of kTile units.
	bool reaches(int plane, float x0, float y0) const;
	// The flow at the kN x kN cells of a tile, x and y in turn, units a second.
	void sample(int plane, float x0, float y0, float* out) const;

private:
	struct Point {
		int plane;
		float x, y;
		float spin, push;                      // units^2/s, over 2 pi: counter-clockwise, and outwards
		float core;                            // square of the radius within which it turns as one
		float drift[2];                        // what it kept of the limb's own way, units/s
		float age, life;
	};
	struct Trail {                             // of one part of a body
		float x = 0, y = 0;                    // where it shed the last one
		bool left = false;
		double seen = -1;
	};
	void add(const Point& p);
	std::vector<Point> points_;
	std::unordered_map<int64_t, Trail> trails_;
	double now_ = -1;
};

}  // namespace wave
