// RTX Water: water in the air. Drops, the crowns a body throws up as it breaks the surface, and
// the jet that rises where the water closes over it.
//
// The simulation tells every step how deep each moving body reaches into the water, sample by
// sample (StepHook::body), so every limb throws its own water, along its own outline, as hard as
// it goes in: there is no event for "a body hit the water" and no list of what may splash.
//   * Where the outline of what has just gone in lies against open water, a crown rises: strands
//     of water that left the outline one after another, each on its own ballistic path, the first
//     fast and low, the later ones slower and steeper, so the curtain curls outwards by itself.
//     The strands are 2 to 7 mm thick and never a closed film. One breaks from its tip down, as
//     soon as surface tension would have pinched it off (the thinner the sooner), into a drop for
//     every nine radii.
//   * The very first contact squeezes out fine drops, low and faster than the body.
//   * Behind a body that has gone under, the hole it left closes after about 1.35 sqrt(D / g) and
//     throws a column up: many short strings, no two alike, in a cloud of drops.
//   * A limb torn out of the water takes water along that drains off its underside.
// All of it is clear water; only beads too small on the screen to be seen as lenses are drawn
// bright. White spray, thousands of drops too fine to draw one by one, is not made here (cards.h).
// Drops fall under the game's gravity with air drag into the real, moving surface. What lands is
// handed on (Landing): rings, foam, the sound of falling water.
//
// No game or renderer code. test/coretest.cpp runs it alone.
#pragma once

#include "wavemesh.h"
#include "wavesim.h"

#include <cstdint>
#include <cstdlib>
#include <new>
#include <unordered_map>
#include <vector>

namespace wave {

struct SpraySettings {
	float strength = 1.0f;            // how much water flies (rtx_water_splash_strength); 0: none
	int drops = 2000;                 // in the air at most
	float randomness = 0.5f;          // how much two splashes differ, 0 to 1
	float gravity = 600.0f;           // units/s^2: the game's own
	bool bodies = true;               // bodies throw water by themselves
	bool foam = true;                 // white water is left lying (how much of it shows is the renderer's)
	bool hits = false;                // somebody wants to hear where something goes in (thrown), also when no water flies
};
constexpr int kMostDrops = 4096;

// A splash the simulation does not know of: a bullet's, an explosion's, a thing without a shape.
struct Burst {
	float x = 0, y = 0;               // the middle of what goes in
	float ux = 1, uy = 0;             // its long axis
	float length = 4, width = 4;
	float speed = 0;                  // down, units/s
	float vx = 0, vy = 0;             // across the water
	float flat = 0;                   // how flat its underside is, 0 to 1
	float amount = 1;
	uint32_t seed = 0;                // 0: another splash every time
};

struct Landing {
	int plane;
	float x, y, z;
	float r, speed;
};

// A list that grows without clearing what it makes room for.
template<class T>
class Pile {
public:
	Pile() = default;
	Pile(const Pile&) = delete;
	Pile& operator=(const Pile&) = delete;
	~Pile() { std::free(data_); }
	size_t size() const { return size_; }
	bool empty() const { return !size_; }
	const T* data() const { return data_; }
	const T* begin() const { return data_; }
	const T* end() const { return data_ + size_; }
	const T& operator[](size_t i) const { return data_[i]; }
	void clear() { size_ = 0; }
	// Room for `count` more, to be written at once.
	T* grow(size_t count) {
		if (size_ + count > room_) {
			const size_t want = (size_ + count) * 3 / 2 + 1024;
			T* more = static_cast<T*>(std::realloc(data_, want * sizeof(T)));
			if (!more) throw std::bad_alloc();
			data_ = more;
			room_ = want;
		}
		T* at = data_ + size_;
		size_ += count;
		return at;
	}
	void push_back(const T& v) { *grow(1) = v; }
private:
	T* data_ = nullptr;
	size_t size_ = 0, room_ = 0;
};

struct SprayMesh {
	Pile<MeshVertex> vertices;
	Pile<uint32_t> indices;
	void clear() {
		vertices.clear();
		indices.clear();
	}
};

struct Eye {
	float x = 0, y = 0, z = 0;
};

enum DropKind : uint8_t { kClearDrop = 0, kWhiteDrop = 1, kDrip = 2 };

class Spray : public StepHook {
public:
	Spray();

	SpraySettings settings;

	void setPlanes(const std::vector<float>& z);
	void clear();

	// Drops from outside, eight numbers each: x, y, z, vx, vy, vz, radius, kind. Returns how many it took.
	int add(int plane, const float* flat, int count);
	bool burst(int plane, const Burst& b, double now);

	void body(const BodyStep& step) override;
	void crest(int plane, float x, float y, float z, float height, float speed, double time, float dt) override;

	// Everything in the air moves to `now`; what falls into the water is added to landings.
	void advance(double now, const Sim& sim, const Eye& eye);
	bool flying() const { return !drops_.empty() || !crowns_.empty() || !jets_.empty(); }
	int count() const { return static_cast<int>(drops_.size()); }
	int crowns() const { return static_cast<int>(crowns_.size()); }
	int jets() const { return static_cast<int>(jets_.size()); }
	// Clear water, and the white drops that were asked for (add), each as one mesh whose
	// vertices know where they were in the mesh built before.
	void build(SprayMesh& clear, SprayMesh& white);

	std::vector<Landing> landings;    // since the owner last emptied it
	// Where something has gone in hard, once each time (settings.hits): each part of a body by itself.
	struct Thrown {
		int plane;
		float x, y, size, speed;      // the middle, the root of the area, units/s
		int id;                       // of the body; 0: nobody's, asked for by burst
		float x0, y0, x1, y1;         // the box it lies in
		double time;                  // when it touched the water
		float down, across;           // how fast it went down and across the water, units/s
	};
	std::vector<Thrown> thrown;       // the same
	uint32_t landed[3] = {};          // drops under 0.10 units, under 0.18, above, since the owner last read it

private:
	struct Drop {
		float x, y, z, vx, vy, vz, r;
		float age;
		float px, py, pz;             // where it was drawn last
		int plane;
		uint8_t kind;
		uint8_t cluster;              // fine spray: this many more little ones fly with it
		uint8_t seed;
		bool bright;                  // drawn as a spark while it is small on the screen
		bool shown;
	};
	// A strand of a crown, until it breaks into drops: a stretch of the outflow.
	struct Strand {
		float x, y, nx, ny;           // its foot and its way out
		float force, side;            // its share of the crown's speed, and how it leans along the outline
		float from, to;               // its stretch, shares of the crown's outflow
		float r, flat;                // how thick, and how flat it is where it leaves the water
		float broken = 0;             // of the stretch, how much has gone over into drops
		uint32_t seed;
	};
	// The curtain of strands along an outline.
	struct Crown {
		int plane = 0;
		double t0 = 0;
		uint32_t contact = 0;         // the contact that is still making it, 0: made
		float z = 0;                  // the plane's rest height
		float speed = 0, slope = 0;   // of the first water, and its angle over the surface
		float emit = 0;               // s for which water leaves
		float widen = 0;              // units its foot moves out while the hole grows
		float driftX = 0, driftY = 0; // of the body, across the water
		std::vector<Strand> strands;
	};
	// A jet: a rough column of short strings, each a stretch of the water that comes up, with a
	// speed and a lean of its own.
	struct Jet {
		struct String {
			float from, to;               // its share of the outflow (0: the first water)
			float x, y, speed, leanX, leanY, r, flat;
			float broken = 0;
			uint32_t seed;
		};
		int plane = 0;
		double t0 = 0;
		float x = 0, y = 0, z = 0, r = 0, speed = 0, emit = 0, leanX = 0, leanY = 0;
		bool thrown = false;          // its cloud of drops is out
		std::vector<String> strings;
	};
	// What a body has pushed aside lately, in the samples of the world.
	struct Track {
		double seen = 0;
		double opened = -1;           // when the contact under way began
		uint32_t contact = 0, seed = 0;
		float sprayed = 0;            // drops of fine spray it has thrown so far
		float peak = 0;               // its largest rate, units^3/s
		int x0 = 0, y0 = 0, w = 0, h = 0;
		std::vector<float> gain, rate, vx, vy, vz;
		std::vector<float> depth;
		int dx0 = 0, dy0 = 0, dw = 0, dh = 0;
		struct Foot { float x, y; double until; };
		std::vector<Foot> feet;       // where it has thrown a crown just now: no second one from there
		bool pierces(float x, float y) const;
		bool thrown(float x, float y, double now) const;
	};

	uint32_t random();
	float unit() { return random() * (1.0f / 4294967296.0f); }
	float between(float a, float b) { return a + (b - a) * unit(); }
	float normal();
	float vary(float spread) { return 1.0f + spread * settings.randomness * 2.0f * (2.0f * unit() - 1.0f); }
	float dropSize(float least, float most);
	int spare(int wanted) const;
	float reach(float x, float y, float z) const;
	void drop(int plane, float x, float y, float z, float vx, float vy, float vz, float r, DropKind kind, float age);
	void throwContact(Track& t, int id, int plane, float z, double now, bool last);
	Crown* crown(int plane, float z, const std::vector<float>& outline, bool closed, float speed, float flat, float size, float driftX, float driftY, double t0);
	void jet(int plane, float z, float x, float y, float size, float speed, float vx, float vy, double at);
	void stepCrown(Crown& s, double now);
	template<class Place> void breakUp(int plane, float level, float r, float flat, float emit, float age, float& broken, int& left, const Place& place);

	std::vector<float> planes_;
	std::vector<float> speeds_;       // of the step under way: how fast each sample goes in
	std::vector<Drop> drops_;
	std::vector<Crown> crowns_;
	std::vector<Jet> jets_;
	std::unordered_map<int, Track> tracks_;
	Eye eye_;
	double now_ = -1;
	double drawn_ = -1;               // the moment of the mesh built before
	uint32_t state_ = 0x9E3779B9u;
	uint32_t contacts_ = 0;
};

}  // namespace wave
