// RTX Water: waves too short for the simulation's cells.
//
// The grid of wavesim.h has 4-unit cells and carries waves from about 12 units of length on.
// What a finger, a small splash or the edge of a hand makes is shorter. Those waves live in a
// second height field of 2-unit cells, laid over the first where something small has stirred
// the water near the eye, 32 x 32 cells a tile. It carries only what the first cannot: it is
// pushed with the difference between the outline of a body at 2 units and the picture the first
// grid has of it. The two are added when drawn; the first stays exactly as it is, and water that
// nothing small has touched has no second one.
//
// The scheme is the first grid's; the filter (69 taps, radius 4) is fitted to deep water from 5
// to 24 units of wavelength.
//
// No game or renderer code; wavesim.cpp keeps the tiles.
#pragma once

#include "wavesim.h"

#include <cstdint>
#include <vector>

namespace wave {

constexpr int kF = 2 * kN;                 // cells a side of a tile; cell (i, j) lies 2 i, 2 j units into it
constexpr int kFineCells = kF * kF;
constexpr float kFineCell = kCell * 0.5f;
constexpr int kFineR = 4;                  // the filter's radius, cells

struct FineTile {
	alignas(64) float surface[3][kFineCells];
	alignas(64) float push[kFineCells];    // what bodies press on it with this step
	alignas(64) float kick[kFineCells];    // what dents do, for this one step: it is not drawn
	float* h = surface[0];
	float* hp = surface[1];                // a step ago
	float* next = surface[2];              // as the step under way leaves it
	int tile = -1;
	int quiet = 0;                         // steps without anything to see
	bool pushed = false, kicked = false;   // `push`, `kick` hold something
	bool stirred = false;                  // something moved in it this step
	bool young = false;                    // made in this step
	float amp = 0;                         // largest h + push, which is what is drawn
	float calm = 0;                        // s since something stirred the water it comes from

	void clear();
};

// Factors of one step, from its length.
struct FineStep {
	float c2, cg, cs, cv;
	float keep = 1.0f;                     // less than 1: it is running out
};

// One step of a tile, into `next`. around: the 3 x 3 tiles round it (null: flat); water: the mask
// of its kN x kN cells, or null when all of it is water. Dry cells stay flat (so a small wave
// turns over at a wall instead of climbing it, which nobody sees, and no corner can feed one).
// edge: the largest free height within the filter's reach of each neighbour.
void stepFine(const FineTile* const around[9], const float* water, const FineStep& s, FineTile& t, float edge[9]);
// Takes what presses on dry cells away, before the step.
void keepWet(FineTile& t, const float* water);

// What a body presses on the fine grid. depth: 2 w x 2 h samples, how deep it reaches at each
// (wavesim.h, kSample); out: as many cells of the fine grid, cell (0, 0) lying half a sample after
// sample (0, 0). Returns the largest value.
float finePush(const float* depth, int w, int h, float strength, std::vector<float>& out);

// The push of a small dent, a bell of radius `radius`, shared by the two grids: the first takes
// what is left of the bell when it is blurred over its cells (dentShare), the second the bell
// less that. Cells (x0 + i, y0 + j), i < n, j < n, of the plane's fine grid; value = ax[i] ay[j]
// - bx[i] by[j].
struct FineDent {
	static constexpr int kMost = 40;
	int x0 = 0, y0 = 0, n = 0;
	float ax[kMost], ay[kMost], bx[kMost], by[kMost];
};
void fineDent(float x, float y, float radius, FineDent& out);
// The first grid's bell: its radius, and its height as a share of the dent's.
void dentShare(float radius, float& wide, float& high);

}  // namespace wave
