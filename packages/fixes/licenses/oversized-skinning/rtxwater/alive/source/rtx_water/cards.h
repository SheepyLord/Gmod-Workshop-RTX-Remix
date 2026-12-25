// RTX Water: white water. Torn water throws back all light; clear geometry never looks white in a
// path tracer. So the spray is made of cards, a few centimetres across, each a drawn picture of a
// clump of strings and fine drops (tools/water_textures.py), cut out and solid: they get full
// light, shadow and reflections under every sky.
//
// Lua says where water is thrown (cl_white.lua): clouds, each from one place at one moment, with
// the way and the speed of its fastest water. Here every card of a cloud flies by itself, under
// the game's gravity and against the air (the finer its drops, the sooner that stops them), until
// it is back in the water. What leaves one place at one moment with one direction stays on a
// straight line, so a card keeps its long side along the way it was thrown, and is drawn out along
// it as its picture tears. The same cards show clusters of air bubbles under the surface: a plume
// behind what fell in. (What somebody breathes out is single bubbles: breath.h.)
//
// All cards of a kind are one mesh, written anew for each picture. Each vertex knows where it was
// in the one before, so moving water stays sharp.
//
// No game or renderer code. test/coretest.cpp runs it alone.
#pragma once

#include "spray.h"
#include "wavemesh.h"

#include <cmath>
#include <cstdint>
#include <vector>

namespace wave {

enum CloudKind : uint8_t {
	kCrown = 1,                       // up and a little out, along an outline
	kSkirt = 2,                       // low and far out
	kColumn = 3,                      // straight up: a jet, a bullet's plume
	kPlume = 4,                       // air dragged under water
	kBreath = 5,                      // air let go under water: Breaths (breath.h), not a card
	kSpill = 6,                       // water that runs off something and falls
	kCloudKinds = 7
};

// What Lua asks for, sixteen numbers in this order.
struct Cloud {
	float kind = kCrown;
	float x = 0, y = 0, z = 0;
	float nx = 1, ny = 0;             // its way out, across the water
	float speed = 0;                  // units/s of its fastest water; a plume: how deep it reaches, units; a breath, a spill: its length
	float wide = 1;                   // how much further out than usual; a plume: how wide it is, units
	float dx = 0, dy = 0, dz = 0;     // what all of it moves with, units/s
	float delay = 0;                  // s
	float size = 1;                   // of its clumps, against the usual (a bottle's splash 0.4, a blast's 2)
	float amount = 1;                 // of its cards, against the usual
	float life = 0;                   // s; a plume, 0: by its depth
	float seed = 0;                   // 0: another cloud every time
};
constexpr int kCloudNumbers = 16;
static_assert(sizeof(Cloud) == kCloudNumbers * sizeof(float), "as Lua writes it");

constexpr int kMostCards = 12288;

class Cards {
public:
	bool shows = true;                // false: nothing at all (their pictures are not there)
	int most = 6000;                  // in the air at once
	float strength = 1.0f;            // 0: no spray (a plume is no spray)
	float gravity = 600.0f;

	void clear();
	// Takes `count` clouds over the water that rests at the height `level`; returns the cards they will make.
	int add(int plane, float level, const Cloud* clouds, int count, double now, const Eye& eye);
	// Everything moves to `now`. over(plane, x, y): how far the water stands there over its height at rest
	// (Sim::heightAt; asked only for what is near it). What comes down on it is added to landings, a few of many.
	template <class Height>
	void advance(double now, const Eye& eye, const Height& over, std::vector<Landing>& landings) {
		eye_ = eye;
		const float dt = begin(now);
		if (dt <= 0) return;
		for (size_t i = 0; i < cards_.size();) {
			Card& c = cards_[i];
			const float surface = c.wait > dt || std::fabs(c.z - c.level) > 24.0f ? c.level : c.level + over(c.plane, c.x, c.y);
			if (move(c, dt, surface, landings)) {
				++i;
			} else {
				c = cards_.back();
				cards_.pop_back();
			}
		}
	}
	bool flying() const { return !cards_.empty(); }
	int count() const { return static_cast<int>(cards_.size()); }
	// Spray, and air under the water: a mesh each, four vertices a card.
	void build(SprayMesh& spray, SprayMesh& air);

private:
	struct Card {
		float x, y, z, vx, vy, vz;
		float wait;                   // s until it is thrown
		float age, life;              // s; life: when it should be back
		float size;                   // half its length once it has opened, units
		float air;                    // the speed at which the air holds its drops, units/s
		float ux, uy, uz;             // its long side: the way it was thrown
		float rx, ry, rz;             // its other side
		float ax, ay, az;             // a plume's: where it is pulled to
		float corner[12];             // its corners in the picture before
		float level;                  // the height its water rests at
		int plane;
		uint8_t kind, column, late;   // late: how much further its picture is torn than the others'
		bool turned, shown;
	};
	std::vector<Card> cards_;
	Eye eye_;
	double time_ = -1;
	uint32_t dice_ = 0x9e3779b9u;

	float begin(double now);
	bool move(Card& c, float dt, float surface, std::vector<Landing>& landings);
	void face(Card& c, float ux, float uy, float uz, const Eye& eye);
	void quad(Card& c, SprayMesh& out, int rows, int columns) const;
	float roll();
	float bell();
};

}  // namespace wave
