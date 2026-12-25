// RTX Water wave simulation.
//
// The water surface is a height field (displacement from rest) on a grid of 4-unit
// cells, advanced with Tessendorf's iWave scheme ("Interactive Water Surfaces", Game
// Programming Gems 4), its damping acting on the velocity only:
//
//     d2h/dt2 + a dh/dt = -(g sqrt(-laplacian) + spring) (h + head)
//
// sqrt(-laplacian) is a convolution with a radial kernel; kernel and spring together are
// fitted to deep-water dispersion, omega^2 = g k (tools/fit_wave_kernel.py), so waves keep
// the speeds of real water: a splash spreads into a train of rings with the long waves
// ahead, and anything moving leaves a Kelvin wake. Bodies push the water as a pressure
// patch whose head is the submerged depth of each column under them, as in linear
// ship-wave theory; the depths are rasterised from their actual shapes (physics meshes,
// hitboxes), so a plank pushed lengthwise and the same plank pushed sideways make
// different waves. A body at rest settles into its dip, drawn inside its waterline, with
// the water flat around it. The water's outline reflects waves as a vertical wall does:
// cells past it mirror the water, so the surface rises and falls freely against the wall.
//
// The grid only exists where there are waves: each 64-unit tile of the water surface is
// simulated while it carries any and dropped when it settles. A tile that a body lies still
// in keeps its shape but is not stepped (it rests) until a wave or a moving body wakes it.
//
// Waves shorter than the cells can carry (a finger's, a small splash's) live in a second,
// finer grid laid over the first where something small has stirred the water (fineband.h).
#pragma once

#include <cstddef>
#include <cstdint>
#include <memory>
#include <vector>

namespace wave {

constexpr int kN = 16;                  // cells per tile side
constexpr float kTile = 64.0f;          // units; must match the water layout
constexpr float kCell = kTile / kN;     // 4 units (the kernel is fitted for this)
constexpr float kSample = kCell * 0.5f; // bodies are rasterised at 2 x 2 samples a cell
constexpr int kR = 6;                   // kernel radius, cells
constexpr float kGravity = 386.0f;      // units/s^2 (1 unit = 1 inch)
constexpr double kStep = 1.0 / 60.0;    // default simulation time step, s (the kernel is fitted for it)
constexpr double kStepMin = 1.0 / 240.0; // Settings::step is kept within these
constexpr double kStepMax = 1.0 / 30.0;

// Row-major 3x4 transform: world = m * (x, y, z, 1).
struct Mat34 {
	float m[3][4];
};

struct TileDesc {
	int plane = 0;
	int gx = 0, gy = 0;                 // tile coordinates (x0 = gx * kTile)
	// Every node on the water; `water` may then be empty. Such tiles share one mask, and one with
	// such tiles all around has no walls, so open water costs a few bytes a tile.
	bool full = false;
	std::vector<uint8_t> water;         // kN * kN nodes, 1 where the node is on the water
};

// One sample of a body: its shape and where each part of it is.
struct BodyInput {
	int id = 0;
	int shape = 0;
	std::vector<Mat34> parts;           // one matrix for all parts, or one per part; none: where it was
};

struct Settings {
	float damping = 0.35f;              // 1/s
	float strength = 1.0f;              // head multiplier (rtx_water_interaction_strength)
	float headMax = 12.0f;              // largest head of a column, units
	float depthMax = 48.0f;             // submerged depth that counts towards the head, units
	float tau = 0.5f;                   // s; heads of parts wholly under water are high-passed with this
	int maxTiles = 1500;                // simulated tiles at most
	// Time step, s, within [kStepMin, kStepMax] (other values are clamped when used). Per-step
	// quantities (viscosity, breaking, impulses, the quiet test, the steps an advance may take)
	// are scaled so the water behaves the same per second; a change mid-run keeps the surface's
	// velocity.
	double step = kStep;
	// The fine band (fineband.h): tiles that may carry it at most, 0 for none, and how far from
	// the eye.
	int fineTiles = 0;
	float fineRange = 900.0f;
	bool foam = true;                   // bodies that go fast through the water leave a white wake (Sim::foam)
	float eye[3] = { 0, 0, 0 };
};

// Settings::step as the simulation uses it.
double stepOf(const Settings& s);

struct Stats {
	int tiles = 0;                      // simulated tiles
	int resting = 0;                    // of them at rest: kept, but not stepped
	int bodies = 0;                     // bodies pushing the water
	int moving = 0;                     // of them not at rest
	int fine = 0;                       // tiles with a fine band
	int steps = 0;                      // steps in the last advance
	double ms = 0;                      // time of the last advance
};

// The water that carries a body.
struct BodyWater {
	int id = 0, plane = 0;
	float level = 0, vz = 0;            // the free water under it over the plane's rest height, and its speed
	float slopeX = 0, slopeY = 0;       // how the water leans there...
	float tiltX = 0, tiltY = 0;         // ...and how fast that changes, 1/s
	float share = 0;                    // how much of the body is under water, 0 to 1
};

// A body that moved in one step, for the water it throws: how deep it reaches into the water in
// each sample it pierces, after the step and before it. The arrays live until the hook returns.
struct BodyStep {
	int id = 0, plane = 0;
	double time = 0;                    // simulated time after the step
	float dt = 0;
	float z = 0;                        // the plane's rest height
	float x0 = 0, y0 = 0;               // where sample (0, 0) lies; samples are kSample apart
	int w = 0, h = 0;                   // samples
	const float* depth = nullptr;       // units, 0 where the body does not pierce the surface
	const float* before = nullptr;
	const int16_t* part = nullptr;      // the part that reaches deepest there, or -1
	const int16_t* partBefore = nullptr;
	const Mat34* now = nullptr;         // where each part is, and was before the step (one entry a part)
	const Mat34* then = nullptr;
	int parts = 0;
	bool first = false;                 // it was not in the water before the step
};

// What the simulation tells of itself while it steps (on the caller's thread).
class StepHook {
public:
	virtual ~StepHook() = default;
	virtual void body(const BodyStep& step) = 0;
	// Water that rises by itself faster than crestSpeed, away from bodies: a cavity closing, waves
	// meeting. (x, y): the cell, height over the plane at z, speed upwards.
	virtual void crest(int plane, float x, float y, float z, float height, float speed, double time, float dt) = 0;
	float crestSpeed = 0;               // units/s; 0: crests are not looked for
};

class Sim {
public:
	Sim();
	~Sim();

	// planeZ: rest height of each water plane; tiles: in the caller's tile order. A tile's walls
	// (the mirror images of the land its kernel reads) are worked out when it starts to be
	// simulated and dropped when it settles, so a sea of hundreds of thousands of tiles costs no
	// more to set up than its tile list. ghostSteps is kept for callers of the earlier interface
	// and not used.
	bool setSurface(const std::vector<float>& planeZ, const std::vector<TileDesc>& tiles,
	                size_t ghostSteps = static_cast<size_t>(-1));
	void inheritShapes(Sim& previous) noexcept;
	// Convex parts, each a triangle soup (x, y, z per vertex, three vertices a triangle) in
	// the space of the matrix that will place it.
	void setShape(int key, const std::vector<std::vector<float>>& parts);
	// Every body in or near the water at `time`; bodies left out are gone. One without matrices
	// is where it was.
	void setBodies(double time, std::vector<BodyInput> bodies);
	// A dent in the surface (bullets, small splashes).
	void addImpulse(int plane, float x, float y, float depth, float radius);
	void clear();
	// Runs simulation steps up to `now` (a step behind it, so body samples interpolate).
	void advance(double now);

	Settings settings;
	StepHook* hook = nullptr;

	bool simulated(int tile) const;
	bool resting(int tile) const;       // simulated, but at rest
	float amplitude(int tile) const;    // largest drawn height on the tile after the last step
	void simulatedTiles(std::vector<int>& out) const;
	// Drawn heights and slopes at the (n + 1)^2 nodes of a tile (n = 32, 16, 8, 4 or 2). For
	// n <= kN the nodes are cells; for n = 32 every other node is a cell (with the same values as
	// n = 16) and the nodes between them are a bicubic (Catmull-Rom) interpolation of the drawn
	// heights, their slopes its derivative.
	void sampleNodes(int tile, int n, float* h, float* sx, float* sy) const;
	// The drawn heights of a simulated tile's cells and of kMargin cells around them, walls
	// mirrored: rows -kMargin .. kN + kMargin - 1, kPadStride values apart, cell -kMargin first.
	static constexpr int kMargin = 5, kPadRows = kN + 2 * kMargin, kPadStride = 32;
	void drawnCells(int tile, float* out) const;
	// The fine band of a simulated tile: whether it has one, its largest height, and its heights at
	// the nodes -1 .. 2 kN + 1 of a grid of half cells (rows kFineStride apart, node -1 first), to
	// be added to what the cells give there. 0 where a neighbour has none.
	static constexpr int kFineStride = 40, kFineRows = 2 * kN + 3;
	bool fine(int tile) const;
	float fineAmplitude(int tile) const;
	void fineCells(int tile, float* out) const;
	// How far the drawn surface stands over its height at rest at a point; 0 where the water is flat or there is none.
	float heightAt(int plane, float x, float y) const;
	bool wet(int plane, float x, float y) const;   // is there water at this point of the plane?

	// White water made on a tile's cells since the last take (0 none, 1 white all over); null when
	// there is none.
	const float* foam(int tile) const;
	void takeFoam(int tile);
	void foamTiles(std::vector<int>& out) const;   // simulated tiles with any
	void calm(int body, double until);             // this body leaves none until then: it has just fallen in

	// The water at each body in it, after the last step.
	void bodyWater(std::vector<BodyWater>& out) const;

	bool still() const;                 // nothing moves and nothing waits to
	uint64_t revision() const;          // changes with every step that may have changed what is drawn
	double time() const;                // simulated time
	Stats stats() const;

private:
	struct Impl;
	std::unique_ptr<Impl> p_;
};

// Whether the simulation uses AVX2 and FMA (it does where the processor has them) or the plain
// loops kept beside that code; a test runs both.
bool vectorCode();
void setVectorCode(bool on);

}  // namespace wave
