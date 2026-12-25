#include "runoff.h"

#include "bead.h"

#include <algorithm>
#include <cmath>

namespace wave {
namespace {

constexpr float kTau = 6.2831853f;
constexpr float kLeaves = 14.0f;     // units/s with which water lets go of a body
constexpr float kBlown = 28.0f;      // units/s: faster than its place moves by so much, it is blown out (a cough)
constexpr float kThickestBead = 0.24f;
constexpr float kTears = 2.6f;       // units between two samples of a string over which it has torn (a hand that is flung sheds pieces)
constexpr float kFlecked = 0.36f;    // the share of clear water low on a string: a renderer that can draws white flecks there
constexpr float kBeadClear = 0.45f;   // ... and in a bead
constexpr float kFollows = 0.035f;   // s: the water that hangs on something takes up its speed
constexpr float kHolds = 40.0f;      // 1/s: how fast neighbours in a string take up each other's speed (its tension)
constexpr float kFlung = 60.0f;      // units/s: what hangs on something faster is flung, and breaks into beads at once
constexpr float kBend = 0.21f;       // near the eye a string turns by so much between two rings (12 degrees)...
constexpr int kMostSteps = 4;        // ...in at most so many steps from one sample to the next...
constexpr int kBeadSteps = 6;        // ...and in so many where a bead gathers: fewer make it a diamond
constexpr int kMostRings = 1600;     // of strings that are bent and beaded so finely, in a picture; the others are drawn as from afar
constexpr float kSpark = 4.0f;       // pixels of a 4K picture: a bead is drawn bright while it is no larger, a white ball is no water

struct P3 {
	float x, y, z;
};
P3 operator+(P3 a, P3 b) { return { a.x + b.x, a.y + b.y, a.z + b.z }; }
P3 operator-(P3 a, P3 b) { return { a.x - b.x, a.y - b.y, a.z - b.z }; }
P3 operator*(P3 a, float k) { return { a.x * k, a.y * k, a.z * k }; }
P3 cross(P3 a, P3 b) { return { a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x }; }
float length(P3 a) { return std::sqrt(a.x * a.x + a.y * a.y + a.z * a.z); }
P3 unit(P3 a, P3 otherwise) {
	const float l = length(a);
	return l > 1e-5f ? a * (1.0f / l) : otherwise;
}

MeshVertex vertex(P3 p, P3 n, P3 before, float clear) {
	MeshVertex m {};
	m.position[0] = p.x, m.position[1] = p.y, m.position[2] = p.z;
	m.normal[0] = n.x, m.normal[1] = n.y, m.normal[2] = n.z;
	m.color = static_cast<uint32_t>(std::clamp(clear, 0.0f, 1.0f) * 255.0f + 0.5f) << 24 | 0xffffffu;
	m.previous[0] = before.x, m.previous[1] = before.y, m.previous[2] = before.z;
	return m;
}

float dot(P3 a, P3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
float mix(float a, float b, float t) { return a + (b - a) * t; }
float smooth(float t) { return t = std::clamp(t, 0.0f, 1.0f), t * t * (3 - 2 * t); }

// Rings of `around` vertices from a tip to a foot, closed at both ends, clockwise seen from outside. Each ring lies
// across the string's way there, its sides carried along from ring to ring, so that nothing gets flat or twists.
struct Ring {
	P3 at, back;                      // back: where it was before, seen from here
	float r;
	float clear = 1;                  // 1: clear water, less: that much torn (rtx_water_api.h, the alpha of flying water)
	float neck = 0;                   // how far it has pinched off from the next ring: 0 not at all, 1: it is about to let go
};
constexpr int kSides = 6, kNearSides = 8, kFineSides = 14;  // of a string from afar, from near, and where it is thick on the screen
struct Sides {
	float cosine[kFineSides], sine[kFineSides];
	explicit Sides(int around) {
		for (int q = 0; q < around; ++q) {
			const float t = kTau * static_cast<float>(q) / static_cast<float>(around);
			cosine[q] = std::cos(t), sine[q] = std::sin(t);
		}
	}
};
void tube(SprayMesh& out, const Ring* ring, int n, int around, bool round) {
	static const Sides few(kSides), near_(kNearSides), many(kFineSides);
	const Sides& sides = around == kFineSides ? many : (around == kNearSides ? near_ : few);
	const uint32_t base = static_cast<uint32_t>(out.vertices.size());
	const auto axisAt = [&](int i) { return unit(ring[std::max(i - 1, 0)].at - ring[std::min(i + 1, n - 1)].at, { 0, 0, -1 }); };
	P3 axis = axisAt(0), side = unit(cross(axis, { 0.3f, 0.9f, 0.1f }), { 1, 0, 0 }), other = cross(axis, side);
	// (its ends: seen from near half a ball, from afar a point)
	const int caps = round ? 2 : 0, rings = n + 2 * caps;
	const int count = rings * around + 2;
	MeshVertex* o = out.vertices.grow(static_cast<size_t>(count));
	const auto lay = [&](const Ring& r, float off, float wide, float slope) {
		const P3 middle = r.at + axis * (off * r.r), tilt = axis * slope;
		for (int q = 0; q < around; ++q) {
			const P3 d = side * sides.cosine[q] + other * sides.sine[q], p = middle + d * (wide * r.r);
			*o++ = vertex(p, unit(d + tilt, d), p + r.back, r.clear);
		}
	};
	const P3 tip = ring[0].at + axis * (ring[0].r * (round ? 1.0f : 1.1f));
	*o++ = vertex(tip, axis, tip + ring[0].back, ring[0].clear);
	if (round) lay(ring[0], 0.866f, 0.5f, 1.732f), lay(ring[0], 0.5f, 0.866f, 0.577f);
	for (int i = 0; i < n; ++i) {
		if (i > 0) {
			axis = axisAt(i);
			side = unit(side - axis * dot(side, axis), unit(cross(axis, { 0.3f, 0.9f, 0.1f }), { 1, 0, 0 }));
			other = cross(axis, side);
		}
		const float above = i > 0 ? ring[i - 1].r : ring[i].r * (round ? 1.0f : 0.4f), below = i + 1 < n ? ring[i + 1].r : ring[i].r * (round ? 1.0f : 0.6f);
		lay(ring[i], 0, 1, (below - above) / (length(ring[std::max(i - 1, 0)].at - ring[std::min(i + 1, n - 1)].at) + ring[i].r));
	}
	const Ring& end = ring[n - 1];
	if (round) lay(end, -0.5f, 0.866f, -0.577f), lay(end, -0.866f, 0.5f, -1.732f);
	const P3 foot = end.at - axis * (end.r * (round ? 1.0f : 0.8f));
	*o = vertex(foot, axis * -1.0f, foot + end.back, end.clear);
	const uint32_t last = base + static_cast<uint32_t>(count) - 1;
	uint32_t* x = out.indices.grow(6 * static_cast<size_t>(rings) * static_cast<size_t>(around));
	const auto v = [&](int i, int q) { return base + 1 + static_cast<uint32_t>(i * around + (q < around ? q : 0)); };
	for (int q = 0; q < around; ++q) {
		for (const uint32_t p : { base, v(0, q + 1), v(0, q), last, v(rings - 1, q), v(rings - 1, q + 1) }) *x++ = p;
		for (int i = 0; i + 1 < rings; ++i)
			for (const uint32_t p : { v(i, q), v(i, q + 1), v(i + 1, q + 1), v(i, q), v(i + 1, q + 1), v(i + 1, q) }) *x++ = p;
	}
}

// The way through four samples from the second to the third, t from 0 to 1: a curve that leaves each of the two
// towards its neighbours' line, as strong as they are apart, so that it neither has a corner nor a loop.
P3 curve(P3 before, P3 a, P3 b, P3 after, float t) {
	const P3 way = b - a, in = unit(b - before, { 0, 0, 0 }), out = unit(after - a, { 0, 0, 0 });
	const float l = length(way), u = 1 - t;
	return a * (u * u * (1 + 2 * t)) + b * (t * t * (3 - 2 * t)) + in * (l * t * u * u) - out * (l * t * t * u);
}

// The same string for an eye that is near: led through its samples in a curve, thick where a bead gathers and thin
// where it pinches off. Returns how many rings `out` has, kBeadSteps for each of `ring` at most.
int nearer(const Ring* ring, int n, Ring* out) {
	const auto angle = [](P3 a, P3 b) { return std::acos(std::clamp(dot(a, b), -1.0f, 1.0f)); };
	int m = 0;
	for (int i = 0; i + 1 < n; ++i) {
		const Ring &before = ring[std::max(i - 1, 0)], &a = ring[i], &b = ring[i + 1], &after = ring[std::min(i + 2, n - 1)];
		const P3 way = unit(b.at - a.at, { 0, 0, 1 });
		const float turns = angle(unit(b.at - before.at, way), way) + angle(way, unit(after.at - a.at, way));
		const int steps = a.neck > 0.08f ? kBeadSteps : std::clamp(static_cast<int>(std::ceil(turns / kBend)), 1, kMostSteps);
		for (int k = 0; k < steps; ++k) {
			const float t = static_cast<float>(k) / static_cast<float>(steps), pinched = 4 * t * (1 - t);
			Ring& r = out[m++];
			r.at = curve(before.at, a.at, b.at, after.at, t);
			r.back = curve(before.at + before.back, a.at + a.back, b.at + b.back, after.at + after.back, t) - r.at;
			r.r = mix(a.r, b.r, smooth(t)) * (1 - 0.8f * a.neck * pinched * pinched * pinched);
			r.clear = mix(a.clear, b.clear, t);
		}
	}
	out[m++] = ring[n - 1];
	return m;
}

}  // namespace

float Runoff::roll() {
	dice_ ^= dice_ << 13;
	dice_ ^= dice_ >> 17;
	dice_ ^= dice_ << 5;
	return static_cast<float>(dice_ >> 8) * (1.0f / 16777216.0f);
}

int Runoff::bits() const {
	size_t n = 0;
	for (const String& s : strings_) n += s.bits.size();
	return static_cast<int>(n);
}

void Runoff::feed(int plane, float level, const Foot* feet, int count, double at) {
	for (int k = 0; k < count; ++k) {
		Foot f = feet[k];
		// (any server's client Lua reaches this)
		for (float* v : { &f.vx, &f.vy, &f.vz }) *v = std::clamp(*v, -3000.0f, 3000.0f);
		const uint32_t id = static_cast<uint32_t>(std::clamp(f.id, 0.0f, 16777216.0f));
		String* s = nullptr;
		for (String& have : strings_)
			if (have.id == id && have.plane == plane) s = &have;
		if (!s) {
			if (strings_.size() >= kMostStrings) continue;
			s = &strings_.emplace_back();
			s->id = id;
			s->plane = plane;
		} else if (at <= s->fed) {
			continue;
		}
		const float passed = s->fed > 0 ? static_cast<float>(std::clamp(at - s->fed, 0.0, 0.05)) : 0.0167f;
		// what hangs on a hand goes along with it; what somebody coughs up leaves a mouth that stands still
		float leaves = kLeaves;
		s->mx = f.vx, s->my = f.vy, s->mz = f.vz;
		if (s->fed > 0 && at - s->fed > 1e-3 && at - s->fed < 0.1) {
			const float each = 1.0f / static_cast<float>(at - s->fed), mx = (f.x - s->foot.x) * each, my = (f.y - s->foot.y) * each, mz = (f.z - s->foot.z) * each;
			const float blown = std::sqrt((f.vx - mx) * (f.vx - mx) + (f.vy - my) * (f.vy - my) + (f.vz - mz) * (f.vz - mz));
			if (blown > kBlown) {
				leaves = std::min(blown, 400.0f);
				s->mx = mx, s->my = my, s->mz = mz;
			}
		}
		// (a place that is jerked takes the water along a little later, or the string has a corner for every jerk)
		const float follow = s->fed > 0 && at - s->fed < 0.1 && leaves == kLeaves ? 1 - std::exp(-passed / kFollows) : 1.0f;
		s->wx += (f.vx - s->wx) * follow, s->wy += (f.vy - s->wy) * follow, s->wz += (f.vz - s->wz) * follow;
		s->level = level;
		s->floor = f.floor;
		s->fed = at;
		s->foot = f;
		s->foot.r = std::clamp(f.r, 0.03f, 0.4f);
		if (s->bits.size() >= kMostBits) continue;
		Bit b {};
		b.x = f.x, b.y = f.y, b.z = f.z;
		b.vx = s->wx + 2.0f * (roll() - 0.5f), b.vy = s->wy + 2.0f * (roll() - 0.5f), b.vz = s->wz - kLeaves;
		b.r = s->foot.r * (0.85f + 0.3f * roll());
		b.length = leaves * passed;
		b.leaves = leaves;
		b.flung = s->mx * s->mx + s->my * s->my + s->mz * s->mz > kFlung * kFlung;
		b.t = b.born = at;
		b.seed = dice_;
		s->bits.push_back(b);
	}
}

void Runoff::fall(Bit& b, double now) const {
	const float dt = static_cast<float>(std::clamp(now - b.t, 0.0, 0.1));
	b.t = now;
	// a bead of three millimetres falls at 400 units/s at most
	const float v = std::sqrt(b.vx * b.vx + b.vy * b.vy + b.vz * b.vz), k = 1.0f / (1.0f + gravity * v * (1.0f / (420.0f * 420.0f)) * dt);
	b.vx *= k, b.vy *= k;
	b.vz = (b.vz - gravity * dt) * k;
	b.x += b.vx * dt, b.y += b.vy * dt, b.z += b.vz * dt;
}

// A string holds together: each piece is pulled along by its two neighbours. What all of them do, falling faster the
// longer they fall, stays; what only one does, because the hand was jerked, is gone in a few hundredths of a second.
void Runoff::pull(String& s, float dt) {
	const float share = std::min(kHolds * dt, 0.6f);
	const Bit* last = nullptr;        // the piece before this one, as it was
	Bit then {};
	for (size_t i = 0; i < s.bits.size(); ++i) {
		Bit& b = s.bits[i];
		if (b.loose) continue;
		const Bit was = b;
		if (last && i + 1 < s.bits.size()) {
			const Bit& next = s.bits[i + 1];
			const float gap = std::max({ std::fabs(b.x - then.x), std::fabs(b.y - then.y), std::fabs(b.z - then.z), std::fabs(b.x - next.x), std::fabs(b.y - next.y), std::fabs(b.z - next.z) });
			if (gap < kTears) {
				b.vx += (0.5f * (then.vx + next.vx) - b.vx) * share;
				b.vy += (0.5f * (then.vy + next.vy) - b.vy) * share;
				b.vz += (0.5f * (then.vz + next.vz) - b.vz) * share;
			}
		}
		then = was;
		last = &then;
	}
}

// How long a piece of string holds before it pinches off, s.
float Runoff::holds(const String& s, const Bit& b) {
	const float luck = static_cast<float>(b.seed >> 24) * (1.0f / 255.0f);
	return b.flung ? 0.040f + 0.020f * luck : 0.075f + 0.16f * s.foot.r + 0.035f * luck;
}

// The tip of a string pinches off, bit by bit: each becomes a bead that holds the water of its piece.
void Runoff::loosen(String& s) {
	for (Bit& b : s.bits) {
		if (b.loose) continue;
		if (static_cast<float>(b.t - b.born) < holds(s, b)) break;
		b.loose = true;
		b.r = std::min(std::cbrt(0.75f * b.r * b.r * std::max(b.length, 0.05f)), kThickestBead) * (0.7f + 0.5f * roll());
		// they go on at speeds a little different
		b.vx += 5.0f * (roll() - 0.5f), b.vy += 5.0f * (roll() - 0.5f), b.vz += 16.0f * (roll() - 0.5f);
	}
}

void Runoff::land(const String& s, const Bit& b, float ground, bool dry, std::vector<Landing>& landings, std::vector<Hop>& hops) {
	++landed_;
	// (small enough for a ring without foam: under somebody who drips no white patch grows)
	if (!dry && landed_ % 3 == 0) landings.push_back({ s.plane, b.x, b.y, ground, std::min(b.loose ? b.r : 0.12f, 0.12f), -b.vz });
	if (landed_ % 5 || b.vz > -90.0f) return;
	// two or three clear drops hop up (white water would be a chip of paint there)
	for (int n = roll() < 0.5f ? 2 : 3; n > 0; --n) {
		const float way = kTau * roll(), x = std::cos(way), y = std::sin(way), out = 8.0f + 16.0f * roll();
		hops.push_back({ s.plane, { b.x + 0.2f * x, b.y + 0.2f * y, ground + 0.1f, out * x, out * y, 40.0f + 30.0f * roll(), 0.04f + 0.03f * roll(), static_cast<float>(kClearDrop) } });
	}
}

void Runoff::build(SprayMesh& clear, SprayMesh& white) {
	BeadBudget fine;
	int rings = kMostRings;
	Ring more[(kMostBits + 2) * kBeadSteps];
	static_assert(kBeadSteps >= kMostSteps, "room for the finest");
	for (String& s : strings_) {
		Ring ring[kMostBits + 2];
		int n = 0;
		float thick = 0, nearest = 1e9f;  // of the string on the screen, a radius in pixels; and how near it comes
		const auto hang = [&] {
			if (n >= 2 && length(ring[0].at - ring[n - 1].at) > 0.15f) {
				if (nearest < kDropNoStreaks && rings > 0) {
					const int m = nearer(ring, n, more);
					rings -= m;
					tube(clear, more, m, thick > 5 ? kFineSides : kNearSides, true);
				} else {
					tube(clear, ring, n, kSides, false);
				}
			}
			n = 0;
			thick = 0, nearest = 1e9f;
		};
		// a limb that is flung, or one that is put somewhere else, flings pieces: no string reaches across
		const auto link = [&](const Ring& next, float distance) {
			const float apart = n > 0 ? length(ring[n - 1].at - next.at) : 1e9f;
			if (n > 0 && apart > kTears) hang();
			else if (apart < 0.25f * next.r) --n;  // (between two in one place there is no way: what has just left the foot)
			ring[n++] = next;
			thick = std::max(thick, next.r / std::max(distance, 1.0f) * kDropPixels);
			nearest = std::min(nearest, distance);
		};
		for (Bit& b : s.bits) {
			const P3 at { b.x, b.y, b.z }, back = b.shown ? P3 { b.px, b.py, b.pz } - at : P3 { 0, 0, 0 };
			b.px = b.x, b.py = b.y, b.pz = b.z;
			b.shown = true;
			const float distance = length(at - P3 { eye_.x, eye_.y, eye_.z });
			const float least = distance * 0.00042f, shown = beforeEye(distance);   // drawn at least about a pixel wide
			// (from afar clear water is not seen: there it is flecked; from near that would be paint)
			const float flecks = std::clamp((distance - kDropStreaks) / (kDropNoStreaks - kDropStreaks), 0.0f, 1.0f);
			if (b.loose) {
				const float r = dropRadius(b.r, distance), size = r / std::max(distance, 1.0f) * kDropPixels;
				if (r <= 0) continue;
				const float speed = std::sqrt(b.vx * b.vx + b.vy * b.vy + b.vz * b.vz);
				const float where[3] = { at.x, at.y, at.z }, was[3] = { at.x + back.x, at.y + back.y, at.z + back.z }, way[3] = { b.vx, b.vy, b.vz };
				const DropLook look = dropLook(r, speed, distance, 1.12f);
				bead(look.spark || ((b.seed >> 8 & 3) && size < kSpark) ? white : clear, beadFor(size, fine), where, was, way, r, look.stretch, static_cast<uint32_t>(mix(1, kBeadClear, flecks) * 255.0f + 0.5f) << 24 | 0xffffffu);
				continue;
			}
			if (shown <= 0) {
				hang();
				continue;
			}
			// the string: thinner the faster it falls, and beading as it goes (each piece in its own way as long as it hangs)
			const float age = static_cast<float>(b.t - b.born), thin = std::sqrt(b.leaves / (b.leaves + gravity * age));
			const float own = std::sin(static_cast<float>(b.seed >> 16 & 255) * 0.0246f), ripe = smooth((age / holds(s, b) - 0.35f) / 0.65f);
			const float knot = mix(1 + 0.12f * own + 0.7f * ripe, 1.0f + std::min(age * 5.0f, 0.55f) * own, flecks);
			link({ at, back, std::max(b.r * thin * knot, least * 0.8f) * shown, 1.0f - (1.0f - kFlecked) * flecks * std::clamp((age - 0.01f) * 14.0f, 0.0f, 1.0f), ripe }, distance);
		}
		// up to the body, as long as it still runs
		if (now_ - s.fed < 0.06 && n > 0) {
			const float on = static_cast<float>(std::max(now_ - s.fed, 0.0));
			const P3 at { s.foot.x + s.mx * on, s.foot.y + s.my * on, s.foot.z + s.mz * on }, back = s.hung ? P3 { s.hx, s.hy, s.hz } - at : P3 { 0, 0, 0 };
			s.hx = at.x, s.hy = at.y, s.hz = at.z;
			s.hung = true;
			const float distance = length(at - P3 { eye_.x, eye_.y, eye_.z }), shown = beforeEye(distance);
			if (shown > 0) link({ at, back, s.foot.r * shown }, distance);
		}
		hang();
	}
}

}  // namespace wave
