// RTX Water: the drawn surface of simulated tiles, from the simulation's heights to vertices.
//
// A tile is drawn with n x n cells (n = 4 to 32). Every tile with waves is drawn, whatever the
// vertex budget: detail goes down before a tile is left out (shareDetail). Where a tile meets a
// coarser one, the nodes between the coarser tile's lie on its straight edges and take its
// normals, so no crack and no line shows; where it meets water that is drawn flat, its waves run
// out over the last kRunOut units, so the mirror has no step at the border.
//
// No game or renderer code: test/coretest.cpp runs it alone.
#pragma once

#include <cstddef>
#include <cstdint>
#include <functional>
#include <vector>

namespace wave {

// Laid out like remixapi_HardcodedVertex.
struct MeshVertex {
	float position[3];
	float normal[3];
	float texcoord[2];
	uint32_t color;
	uint32_t spare[3];
	float previous[3];       // where the vertex was a picture before (rtxwater_CreateMovingMesh)
	uint32_t spare2;
};
static_assert(sizeof(MeshVertex) == 64 && offsetof(MeshVertex, color) == 32 && offsetof(MeshVertex, previous) == 48, "the renderer's vertex");

constexpr int kFinest = 32;           // cells a side at most
constexpr float kRunOut = 16.0f;      // units

// Heights and normals at the (n + 1)^2 nodes of a tile, rows kRow apart.
struct Nodes {
	static constexpr int kRow = 40;
	int n = 0;
	alignas(64) float h[(kFinest + 1) * kRow];
	alignas(64) float nx[(kFinest + 1) * kRow];
	alignas(64) float ny[(kFinest + 1) * kRow];
	alignas(64) float nz[(kFinest + 1) * kRow];
};

// What lies around a tile, (dy + 1) * 3 + dx + 1: the cells a side it is drawn with, or one of these.
constexpr uint8_t kFlat = 0;          // water drawn without waves
constexpr uint8_t kNoWater = 255;     // a wall, or no water at all

// Lets the waves run out towards flat neighbours: scales a Sim::drawnCells pad in place.
void runOut(float* cells, const uint8_t around[9]);
// The same for the fine band (Sim::fineCells), over kFineRunOut units, towards tiles that are
// drawn without it. shown: which of the 3 x 3 tiles are drawn with it, or have no water.
constexpr float kFineRunOut = 8.0f;
void runOutFine(float* fine, const bool shown[9]);
// The water near the eye. The view changes from air to water where the eye passes the height of the water at rest, but
// one's own bow wave stands some units higher there: the eye would look out of a hill of water as if it were air. So the
// closer a wave is to an eye that is nearly level with the water, the lower it is drawn: it never stands more than some
// two degrees over an eye above the water, nor dips under one below it, no flank near it is steep, and the surface passes the eye once.
struct EyeAt {
	float x, y;                       // from the tile's corner
	float above;                      // over the water at rest, under it negative
};
// How high (and how deep, the second) a wave may be drawn `away` units from the eye.
void eyeAllows(float above, float away, float& up, float& down);
// Bends a pad and, if there is one, its fine band (after runOut, runOutFine) to that. False: nothing to do, all its waves
// are much lower than what is allowed.
bool passEye(float* cells, float* fine, const EyeAt& eye);
// The nodes of a tile drawn with n cells a side from its pad (after runOut). fine: the finer
// grid's part of a tile drawn with 32 cells (Sim::fineCells, after runOutFine), or null.
void meshNodes(const float* cells, const float* fine, const uint8_t around[9], int n, Nodes& out);
// (n + 1)^2 vertices, rows of n + 1.
void meshVertices(const Nodes& nodes, float x0, float y0, float z, float repeatInv, MeshVertex* out);
// The indices of a whole tile with n cells a side (6 n^2), its first vertex being `base`:
// clockwise from above.
void meshIndices(int n, uint32_t base, uint32_t* out);

// A tile that wants to be drawn.
struct Wanted {
	int tile = 0;
	float distance = 0;               // from the eye, units
	float weight = 0;                 // how much it matters (largest first)
	int had = 0;                      // cells a side it was drawn with last, 0: flat
	bool fine = false;                // it carries waves only 32 cells show
	float high = 1e6f;                // how high its waves are, units: low ones need fewer cells
	int n = 0;                        // out: cells a side it gets
};
// Gives every tile its detail within a budget of vertices. cost(tile, n): the vertices it takes;
// most: cells a side at most; full: distance to which that detail is wanted. Returns the
// vertices given out; the list is left sorted by weight, tiles that got nothing (only when the
// budget cannot hold them all at their coarsest) at its end with n = 0.
size_t shareDetail(std::vector<Wanted>& tiles, int most, size_t budget, float full,
                   const std::function<size_t(int tile, int n)>& cost);

}  // namespace wave
