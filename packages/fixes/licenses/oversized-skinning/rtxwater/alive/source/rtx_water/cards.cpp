#include "cards.h"

#include <algorithm>
#include <cmath>

namespace wave {
namespace {

constexpr float kTau = 6.2831853f;
// A kind of cloud: how many cards, how large a card is (half its length, units) and how the water
// leaves: along the way out, along the outline and up, as shares of the cloud's speed; the spread of
// each; how many strings run ahead in it.
struct Kind {
	int cards;
	float size;
	float out, side, up;
	float outSpread, sideSpread, upSpread;
	int fingers;
};
constexpr Kind kKinds[kCloudKinds] = {
	{},
	{ 170, 3.3f, 0.27f, 0.0f, 0.93f, 0.13f, 0.22f, 0.07f, 7 },   // crown
	{ 150, 3.2f, 0.95f, 0.0f, 0.33f, 0.11f, 0.27f, 0.11f, 7 },   // skirt
	{ 160, 3.1f, 0.0f, 0.0f, 1.0f, 0.065f, 0.065f, 0.05f, 5 },   // column
	{ 170, 3.6f, 0, 0, 0, 0, 0, 0, 0 },                           // plume
	{},                                                          // breath: breath.h
	{ 16, 1.9f, 0, 0, 0, 0, 0, 0, 0 },                            // spill
};
constexpr int kMostFingers = 8;
constexpr float kOpen = 0.07f;       // s until a clump has opened to its size
constexpr float kNearest = 5.0f;     // units from the eye within which no air is shown...
constexpr float kArm = 30.0f;        // ...and no spray: at arm's length one card is a white sheet; all of it at twice that
constexpr float kUsual = 190.0f;     // units from the eye at which a card has its usual size
constexpr float kFan = 0.6f;         // how far the normals at a card's corners lean outwards
constexpr int kSprayRows = 8, kSprayColumns = 4;
constexpr int kAirRows = 4, kAirColumns = 4;
constexpr int kLandEvery = 14;       // of so many cards one makes a ring where it lands
constexpr float kRise = 13.0f;       // units/s: how fast small bubbles rise; clusters of large ones three times that

float smooth(float x, float a, float b) {
	const float t = std::clamp((x - a) / (b - a), 0.0f, 1.0f);
	return t * t * (3 - 2 * t);
}
// Any server's client Lua reaches this: whatever it asks for stays a splash.
Cloud bounded(Cloud c, int kind) {
	const bool spray = kind <= kColumn;
	c.speed = std::min(c.speed, spray ? 2500.0f : 400.0f);
	c.wide = std::clamp(c.wide, 0.0f, spray ? 8.0f : 800.0f);
	for (float* v : { &c.dx, &c.dy, &c.dz }) *v = std::clamp(*v, -3000.0f, 3000.0f);
	c.nx = std::clamp(c.nx, -2.0f, 2.0f);
	c.ny = std::clamp(c.ny, -2.0f, 2.0f);
	c.delay = std::clamp(c.delay, 0.0f, 5.0f);
	c.size = std::clamp(c.size, 0.05f, 6.0f);
	c.amount = std::clamp(c.amount, 0.02f, 4.0f);
	c.life = std::clamp(c.life, 0.0f, 20.0f);
	return c;
}
uint32_t next(uint32_t& s) {
	s ^= s << 13;
	s ^= s >> 17;
	s ^= s << 5;
	return s;
}

}  // namespace

float Cards::roll() { return static_cast<float>(next(dice_) >> 8) * (1.0f / 16777216.0f); }

// Around 0 with a spread of 1, never past 1.8: no drop flies off alone.
float Cards::bell() { return std::clamp(2.0f * (roll() + roll() + roll() - 1.5f), -1.8f, 1.8f); }

void Cards::clear() {
	cards_.clear();
	time_ = -1;
}

// Gives a card its two sides: the long one along (ux, uy, uz), its face as far towards the eye as that
// leaves it, give or take.
void Cards::face(Card& c, float ux, float uy, float uz, const Eye& eye) {
	const float l = 1.0f / std::max(std::sqrt(ux * ux + uy * uy + uz * uz), 1e-3f);
	ux *= l, uy *= l, uz *= l;
	float ex = eye.x - c.x, ey = eye.y - c.y, ez = eye.z - c.z;
	const float e = 1.0f / std::max(std::sqrt(ex * ex + ey * ey + ez * ez), 1.0f);
	ex = ex * e + 0.55f * bell(), ey = ey * e + 0.55f * bell(), ez = ez * e + 0.55f * bell();
	float rx = uy * ez - uz * ey, ry = uz * ex - ux * ez, rz = ux * ey - uy * ex;
	float r = std::sqrt(rx * rx + ry * ry + rz * rz);
	if (r < 1e-2f) {
		rx = uy + 0.3f * uz, ry = -ux, rz = -0.3f * ux;
		if (std::fabs(ux) + std::fabs(uy) < 1e-2f) rx = 1, ry = 0, rz = 0;
		r = std::max(std::sqrt(rx * rx + ry * ry + rz * rz), 1e-3f);
	}
	c.ux = ux, c.uy = uy, c.uz = uz;
	c.rx = rx / r, c.ry = ry / r, c.rz = rz / r;
}

int Cards::add(int plane, float level, const Cloud* clouds, int count, double now, const Eye& eye) {
	if (!shows) return 0;
	if (cards_.empty()) time_ = now;
	const size_t before = cards_.size();
	const size_t room = static_cast<size_t>(std::clamp(most, 0, kMostCards));
	for (int k = 0; k < count; ++k) {
		const float which = clouds[k].kind;
		if (!(which >= 1 && which < kCloudKinds) || !(clouds[k].speed > 0) || cards_.size() >= room) continue;
		const int kind = static_cast<int>(which);
		if (kind == kBreath || (strength <= 0 && kind != kPlume)) continue;
		const Cloud c = bounded(clouds[k], kind);
		if (c.seed > 0) dice_ = 0x9e3779b9u ^ static_cast<uint32_t>(c.seed) * 2654435761u;
		if (!dice_) dice_ = 1;
		const Kind& s = kKinds[kind];
		// near the eye more and finer cards, far away fewer and larger ones: they cover the same
		const float ex = eye.x - c.x, ey = eye.y - c.y, ez = eye.z - c.z;
		const float scale = std::clamp(std::sqrt(std::sqrt(ex * ex + ey * ey + ez * ez) / kUsual), 0.62f, 2.0f);
		// a full air takes fewer cards of each cloud rather than none of the last
		const float left = 1.0f - static_cast<float>(cards_.size()) / static_cast<float>(room);
		int n = static_cast<int>(s.cards * c.amount / (scale * scale) * std::min(1.0f, 0.25f + 1.5f * left) + roll());
		n = std::min<int>(n, static_cast<int>(room - cards_.size()));
		// strings of water run ahead together: each has a way of its own, and most cards belong to one
		float finger[kMostFingers][3];
		for (int f = 0; f < s.fingers; ++f) {
			finger[f][0] = s.out + s.outSpread * bell();
			finger[f][1] = s.side + s.sideSpread * bell() * 1.15f;
			finger[f][2] = s.up + s.upSpread * bell();
		}
		for (int i = 0; i < n; ++i) {
			Card p {};
			p.plane = plane;
			p.level = level;
			p.kind = static_cast<uint8_t>(kind);
			p.wait = c.delay;
			p.turned = roll() < 0.5f;
			p.x = c.x, p.y = c.y, p.z = c.z;
			p.size = s.size * scale * c.size * (0.55f + 0.95f * roll() * roll() + 0.25f * roll());
			float ux = 0, uy = 0, uz = 1;
			const float turn = roll();
			if (kind <= kColumn) {
				// most of the water is slow, little of it flies high; the fast leaves first
				const float q = 0.08f + 0.92f * std::pow((static_cast<float>(i) + roll()) / static_cast<float>(n), 0.8f);
				float o, w, u;
				if (roll() < 0.70f) {
					const float* f = finger[static_cast<int>(roll() * s.fingers) % s.fingers];
					o = f[0] + 0.026f * bell(), w = f[1] + 0.026f * bell(), u = f[2] + 0.018f * bell();
				} else {
					o = s.out + s.outSpread * bell(), w = s.side + s.sideSpread * bell(), u = s.up + s.upSpread * bell();
				}
				const float v = c.speed * q * (1.0f + 0.05f * bell());
				o *= c.wide;
				u = std::max(u, 0.02f);
				ux = (c.nx * o - c.ny * w), uy = (c.ny * o + c.nx * w), uz = u;
				p.vx = ux * v + c.dx, p.vy = uy * v + c.dy, p.vz = uz * v + c.dz;
				ux += 0.10f * bell(), uy += 0.10f * bell(), uz += 0.05f * bell();
				// (not all from one point, nor all at once)
				const float a = 1.6f * c.size * bell(), b = 1.6f * c.size * bell();
				p.x += c.nx * a - c.ny * b, p.y += c.ny * a + c.nx * b;
				p.wait += 0.012f * roll() + 0.11f * (1.0f - q) * roll();
				p.size *= 1.12f - 0.36f * q;      // the fastest is the finest
				// fine spray is held by the air at 250 units/s, large drops at 800
				p.air = 250.0f + 550.0f * roll() * roll();
				p.life = std::max(1.75f * p.vz / std::max(gravity, 1.0f), 0.08f);
				// the furthest is torn the most
				p.late = static_cast<uint8_t>(std::clamp(60.0f * (q - 0.25f) + 40.0f * roll(), 0.0f, 110.0f));
				p.column = static_cast<uint8_t>(turn * kSprayColumns) % kSprayColumns;
			} else if (kind == kSpill) {
				const float along = (static_cast<float>(i) + roll()) / static_cast<float>(n);
				p.x += 0.42f * c.speed * bell(), p.y += 0.42f * c.speed * bell();
				p.z += c.speed * (0.4f * roll());
				p.vx = c.dx + 7 * bell(), p.vy = c.dy + 7 * bell(), p.vz = c.dz - 12 * roll();
				ux = 0.10f * bell(), uy = 0.10f * bell();
				p.wait += 0.10f * along;
				p.air = 700.0f;
				p.life = 0.45f;
				p.late = static_cast<uint8_t>(30.0f * roll());
				p.column = static_cast<uint8_t>(turn * kSprayColumns) % kSprayColumns;
			} else {
				// thickest near the top, narrowing down
				const float down = std::pow(roll(), 1.5f), half = 0.5f * c.wide * (1.0f - 0.45f * down);
				const float a = kTau * roll(), r = half * std::pow(roll(), 0.8f);
				// (few large clusters, many small ones)
				p.size *= 0.55f + 1.25f * roll() * roll();
				p.ax = c.x + r * std::cos(a), p.ay = c.y + r * std::sin(a), p.az = c.z - 1.0f - c.speed * down;
				p.x += 0.35f * (p.ax - p.x), p.y += 0.35f * (p.ay - p.y), p.z -= 0.8f * p.size;
				// (the clusters drift apart as they rise)
				p.vx = c.dx + 9.0f * bell(), p.vy = c.dy + 9.0f * bell();
				p.vz = kRise * (0.7f + 2.3f * roll() * roll());
				ux = bell(), uy = bell(), uz = bell();
				p.life = (c.life > 0 ? c.life : 1.2f + 0.035f * c.speed) * (0.55f + 0.7f * roll());
				p.column = static_cast<uint8_t>(turn * kAirColumns) % kAirColumns;
				// the deeper, the fewer bubbles there are together
				p.late = static_cast<uint8_t>(80.0f * down + 45.0f * roll());
			}
			face(p, ux, uy, uz, eye);
			cards_.push_back(p);
		}
	}
	return static_cast<int>(cards_.size() - before);
}

float Cards::begin(double now) {
	if (time_ < 0) time_ = now;
	const double dt = now - time_;
	time_ = now;
	if (dt < 0 || dt > 2) {           // another map, a long pause
		if (dt < 0) cards_.clear();
		return 0;
	}
	return static_cast<float>(std::min(dt, 0.1));
}

bool Cards::move(Card& c, float dt, float surface, std::vector<Landing>& landings) {
	if (c.wait > 0) {
		c.wait -= dt;
		if (c.wait > 0) return true;
		dt = -c.wait;
		c.wait = 0;
	}
	c.age += dt;
	if (c.kind == kPlume) {
		// pulled down in a tenth of a second; then it hangs, spreads a little and rises
		const float pull = 1.0f - std::exp(-dt / 0.055f);
		const float hang = smooth(c.age, 0.06f, 0.35f);
		c.az += c.vz * hang * dt;
		c.ax += c.vx * dt, c.ay += c.vy * dt;
		c.vx *= 1 - 1.8f * dt, c.vy *= 1 - 1.8f * dt;
		c.x += (c.ax - c.x) * pull, c.y += (c.ay - c.y) * pull, c.z += (c.az - c.z) * pull;
		return c.age < c.life && c.z < surface - 0.35f * c.size;
	}
	// the air holds back with the square of the speed: as much as gravity pulls at the speed c.air
	const float v = std::sqrt(c.vx * c.vx + c.vy * c.vy + c.vz * c.vz);
	const float k = 1.0f / (1.0f + gravity * v / (c.air * c.air) * dt);
	c.vx *= k, c.vy *= k;
	c.vz = (c.vz - gravity * dt) * k;
	c.x += c.vx * dt, c.y += c.vy * dt, c.z += c.vz * dt;
	if (c.vz < 0 && c.z < surface - 0.4f * c.size) {
		if (next(dice_) % kLandEvery == 0) landings.push_back({ c.plane, c.x, c.y, surface, 0.05f + 0.11f * c.size, -c.vz });
		return false;
	}
	return c.age < 6.0f;
}

void Cards::quad(Card& c, SprayMesh& out, int rows, int columns) const {
	const bool air = c.kind == kPlume;
	const float torn = std::clamp(c.age / std::max(c.life, 0.05f), 0.0f, 1.2f);
	float along = c.size, across = c.size;
	if (!air) {
		// it opens at once; then its drops draw apart, along its way more than across it
		const float open = 0.62f + 0.38f * smooth(c.age, 0, kOpen);
		along *= open * (1.15f + 1.35f * torn);
		across *= open * (0.80f + 0.45f * torn);
	} else {
		along = across = c.size * (0.5f + 0.5f * smooth(c.age, 0, 0.12f)) * (1.0f + 0.7f * torn);
	}
	// nothing right before the eye
	const float ex = c.x - eye_.x, ey = c.y - eye_.y, ez = c.z - eye_.z;
	// (a cluster of bubbles is a white blot from close by: those of a diver's own plunge open only some way off)
	const float near_ = smooth(std::sqrt(ex * ex + ey * ey + ez * ez), air ? kNearest : kArm, air ? kNearest + 75.0f : 2 * kArm);
	along *= near_, across *= near_;
	const float rx = c.rx, ry = c.ry, rz = c.rz, ux = c.ux, uy = c.uy, uz = c.uz;
	const float nx = ry * uz - rz * uy, ny = rz * ux - rx * uz, nz = rx * uy - ry * ux;
	if (air) {
		// bubbles end at the surface: none of a cluster stands out of the water
		const float room = std::max(c.level - 0.3f - c.z, 0.0f), up = std::fabs(rz) * across + std::fabs(uz) * along;
		if (up > room) along *= room / up, across *= room / up;
	}
	// the picture: how far it is torn
	const float how = (air ? 0.85f * c.age / std::max(c.life, 0.1f) : torn * (0.90f - 0.12f * torn)) + c.late * (1.0f / 255.0f);
	const int row = std::clamp(static_cast<int>(how * static_cast<float>(rows)), 0, rows - 1);
	const float du = 1.0f / static_cast<float>(columns), dv = 1.0f / static_cast<float>(rows), e = 0.5f / 256.0f;
	const float u0 = (static_cast<float>(c.column) + e) * du, u1 = (static_cast<float>(c.column) + 1 - e) * du;
	const float v0 = (static_cast<float>(row) + e) * dv, v1 = (static_cast<float>(row) + 1 - e) * dv;
	const uint32_t base = static_cast<uint32_t>(out.vertices.size());
	MeshVertex* m = out.vertices.grow(4);
	// (all four normals are as long: the fan leans them by the same amount)
	static const float upright = 1.0f / std::sqrt(1.0f + 2.0f * kFan * kFan), lean = upright * kFan;
	const float sx = rx * across, sy = ry * across, sz = rz * across, lx = ux * along, ly = uy * along, lz = uz * along;
	for (int k = 0; k < 4; ++k, ++m) {
		const float a = k == 0 || k == 3 ? -1.0f : 1.0f, b = k < 2 ? -1.0f : 1.0f;
		const float at[3] = { c.x + sx * a + lx * b, c.y + sy * a + ly * b, c.z + sz * a + lz * b };
		float* corner = c.corner + k * 3;
		const float* was = c.shown ? corner : at;
		// the normals fan out: a card is lit as a round clump, not as a sheet of paper
		*m = MeshVertex { { at[0], at[1], at[2] },
		                  { nx * upright + (rx * a + ux * b) * lean, ny * upright + (ry * a + uy * b) * lean, nz * upright + (rz * a + uz * b) * lean },
		                  { (a > 0) != c.turned ? u1 : u0, b > 0 ? v0 : v1 }, 0xffffffffu, {}, { was[0], was[1], was[2] }, 0 };
		corner[0] = at[0], corner[1] = at[1], corner[2] = at[2];
	}
	uint32_t* o = out.indices.grow(6);
	for (const uint32_t i : { 0u, 1u, 2u, 0u, 2u, 3u }) *o++ = base + i;
	c.shown = true;
}

void Cards::build(SprayMesh& spray, SprayMesh& air) {
	spray.clear();
	air.clear();
	for (Card& c : cards_) {
		if (c.wait > 0) continue;
		if (c.kind == kPlume) quad(c, air, kAirRows, kAirColumns);
		else quad(c, spray, kSprayRows, kSprayColumns);
	}
}

}  // namespace wave
