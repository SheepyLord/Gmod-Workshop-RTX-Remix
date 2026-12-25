// Offline checks of what Lua throws and lets run off (cards.h, runoff.h); needs no game and no renderer.
//
//     cardtest            runs every check, exit code 1 on a failure
//     cardtest bench      times both, for a quiet machine
#include "../bead.h"
#include "../breath.h"
#include "../cards.h"
#include "../runoff.h"

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <map>
#include <string>
#include <utility>
#include <vector>

using namespace wave;

namespace {

int g_failures = 0;
void expect(bool ok, const char* what) {
	std::printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok) ++g_failures;
}
const auto flat = [](int, float, float) { return 0.0f; };
const Eye kEye { -190, 0, 60 };

Cloud crown(float speed, float seed = 0) {
	Cloud c;
	c.kind = kCrown;
	c.speed = speed;
	c.z = 0.2f;
	c.seed = seed;
	return c;
}

struct Flight {
	float top = 0, out = 0, end = 0, jump = 0;
	int most = 0;
	bool sound = true, follows = true;
};
Flight fly(Cards& cards, float rate, float seconds, const Eye& eye = kEye) {
	Flight f;
	SprayMesh spray, air;
	std::vector<Landing> landings;
	std::vector<float> before;
	for (int i = 1; i <= static_cast<int>(seconds * rate); ++i) {
		const double now = 1 + i / static_cast<double>(rate);
		cards.advance(now, eye, flat, landings);
		cards.build(spray, air);
		f.most = std::max(f.most, cards.count());
		if (cards.flying()) f.end = static_cast<float>(now - 1);
		for (const SprayMesh* m : { &spray, &air }) {
			f.sound = f.sound && m->vertices.size() % 4 == 0 && m->indices.size() == m->vertices.size() / 4 * 6;
			for (const uint32_t k : m->indices) f.sound = f.sound && k < m->vertices.size();
			for (const MeshVertex& v : m->vertices) {
				f.top = std::max(f.top, v.position[2]);
				f.out = std::max(f.out, std::hypot(v.position[0], v.position[1]));
				const float n = std::hypot(std::hypot(v.normal[0], v.normal[1]), v.normal[2]);
				f.sound = f.sound && std::isfinite(v.position[0] + v.position[1] + v.position[2]) && std::fabs(n - 1) < 1e-3f;
				f.sound = f.sound && v.texcoord[0] >= 0 && v.texcoord[0] <= 1 && v.texcoord[1] >= 0 && v.texcoord[1] <= 1;
				f.jump = std::max(f.jump, std::hypot(std::hypot(v.position[0] - v.previous[0], v.position[1] - v.previous[1]), v.position[2] - v.previous[2]));
			}
		}
	}
	return f;
}

void whiteWater() {
	Cards cards;
	const Cloud c = crown(400, 7);
	const int made = cards.add(0, 0, &c, 1, 1, kEye);
	const Flight f = fly(cards, 120, 4);
	expect(made > 120 && made < 230, "a cloud is so many cards");
	expect(f.sound, "every card has four corners, unit normals and its picture");
	expect(f.top > 60 && f.top < 145, "thrown at 400 units a second it rises 60 to 145 units");
	expect(f.end > 0.6f && f.end < 1.7f && !cards.flying(), "and is back after a second or so");
	expect(f.jump < 400 / 120.0f * 1.35f + 2.0f, "each corner knows where it was a picture ago");
	Cards slow;
	slow.add(0, 0, &c, 1, 1, kEye);
	const Flight g = fly(slow, 30, 4);
	expect(std::fabs(g.top - f.top) < 0.08f * f.top && std::fabs(g.end - f.end) < 0.12f, "30 frames a second or 120: the same splash");
	// near the eye more and finer, far away fewer and larger
	Cards near_, far_;
	const int n = near_.add(0, 0, &c, 1, 1, { -60, 0, 20 }), m = far_.add(0, 0, &c, 1, 1, { -900, 0, 200 });
	expect(n > made * 3 / 2 && m < made * 2 / 3, "near the eye more cards, far away fewer");
}

void budget() {
	Cards cards;
	cards.most = 3000;
	std::vector<Cloud> many;
	for (int i = 0; i < 200; ++i) many.push_back(crown(300));
	cards.add(0, 0, many.data(), 200, 1, kEye);
	expect(cards.count() > 2700 && cards.count() <= 3000, "a full air stays within its budget");
	cards.most = 1000000;
	cards.clear();
	cards.add(0, 0, many.data(), 200, 1, kEye);
	expect(cards.count() <= kMostCards, "and never holds more than the most");
	cards.strength = 0;
	cards.clear();
	expect(cards.add(0, 0, many.data(), 200, 1, kEye) == 0 && !cards.flying(), "splashes off: none");
	Cloud plume;
	plume.kind = kPlume;
	plume.speed = 30, plume.wide = 20;
	expect(cards.add(0, 0, &plume, 1, 1, kEye) > 0, "air under water is no splash: it stays");
	cards.shows = false;
	expect(cards.add(0, 0, &plume, 1, 1, kEye) == 0, "without their pictures: nothing at all");
	// nonsense is left out, too much is made less
	Cards odd;
	Cloud bad[5] = { crown(300), crown(0), crown(-5), crown(300), crown(1e9f) };
	bad[0].kind = 0;
	bad[3].kind = 99;
	bad[4].size = 1e9f, bad[4].amount = 1e9f, bad[4].delay = 1e9f, bad[4].dx = 1e9f, bad[4].wide = 1e9f;
	const int made = odd.add(0, 0, bad, 5, 1, kEye);
	const Flight f = fly(odd, 60, 14);
	expect(made > 0 && made < 1000 && f.sound && !odd.flying(), "whatever is asked for stays a splash");
}

void underWater() {
	Cards cards;
	Cloud c;
	c.kind = kPlume;
	c.speed = 40;
	c.wide = 30;
	c.life = 2;
	cards.add(0, 0, &c, 1, 1, kEye);
	const Flight f = fly(cards, 60, 6);
	std::printf("  a plume of air: %.1f units over the water at most, %.2f s\n", f.top, f.end);
	expect(f.top <= 0 && f.sound, "a plume of air stays under water");
	expect(f.end > 1.2f && f.end < 3.2f, "for as long as it was given");
	c = Cloud();
	c.kind = kBreath;
	c.speed = 6;
	expect(cards.add(0, 0, &c, 1, 1, kEye) == 0, "a breath is no card");
}

// Every edge of a closed mesh belongs to two triangles, once in each direction.
bool closed(const SprayMesh& m) {
	std::map<std::pair<uint32_t, uint32_t>, int> edges;
	for (size_t i = 0; i + 2 < m.indices.size(); i += 3)
		for (int k = 0; k < 3; ++k) ++edges[{ m.indices[i + k], m.indices[i + (k + 1) % 3] }];
	for (const auto& e : edges) {
		const auto back = edges.find({ e.first.second, e.first.first });
		if (e.second != 1 || back == edges.end() || back->second != 1) return false;
	}
	return !m.indices.empty();
}

// The volume a closed mesh holds: its sign tells which way the triangles turn.
double volume(const SprayMesh& m) {
	double sum = 0;
	for (size_t i = 0; i + 2 < m.indices.size(); i += 3) {
		const float *a = m.vertices[m.indices[i]].position, *b = m.vertices[m.indices[i + 1]].position, *c = m.vertices[m.indices[i + 2]].position;
		sum += (a[0] * (b[1] * c[2] - b[2] * c[1]) - a[1] * (b[0] * c[2] - b[2] * c[0]) + a[2] * (b[0] * c[1] - b[1] * c[0])) / 6.0;
	}
	return sum;
}

// A drop, near and far.
void drops() {
	const float at[3] = { 1, 2, 3 }, before[3] = { 0, 2, 4 };
	bool sound = true, round = true;
	for (float size = 0.5f; size < 45; size += 0.5f) {
		BeadBudget budget;
		const BeadShape& shape = beadFor(size, budget);
		if (size > 7) round = round && size * (1 - std::cos(3.14159265f / shape.around)) < 0.51f;
		for (const float stretch : { 1.0f, 3.3f })
			for (const auto& way : { std::array<float, 3> { 0, 0, -1 }, std::array<float, 3> { 1, 0, 0 }, std::array<float, 3> { 0.3f, -0.5f, 0.9f }, std::array<float, 3> { 0, 0, 0 } }) {
				SprayMesh m;
				bead(m, shape, at, before, way.data(), 0.2f, stretch, 0xffffffffu);
				const double full = -volume(m), ball = 4.18879 * 0.008;
				sound = sound && closed(m) && full > (size > 7 ? 0.85 : 0.3) * ball && full < 1.01 * ball;
				float longest = 0;
				for (const MeshVertex& v : m.vertices) {
					sound = sound && std::fabs(std::hypot(std::hypot(v.normal[0], v.normal[1]), v.normal[2]) - 1) < 1e-3f;
					sound = sound && std::fabs(v.position[0] - v.previous[0] - 1) < 1e-3f && std::fabs(v.position[2] - v.previous[2] + 1) < 1e-3f;
					longest = std::max(longest, std::hypot(std::hypot(v.position[0] - at[0], v.position[1] - at[1]), v.position[2] - at[2]));
				}
				sound = sound && std::fabs(longest - 0.2f * stretch) < 1e-3f;
			}
	}
	expect(sound, "a drop is a closed ball, or as long as it was asked, that knows where it was");
	expect(round, "its corners are half a pixel off the circle at most");
	// far from the map's middle it still knows where it was
	{
		const float there[3] = { 12000.3f, -15000.7f, 9000.2f }, was[3] = { there[0] + 0.61f, there[1] - 0.37f, there[2] + 2.43f }, way[3] = { 0.2f, -0.1f, -1 };
		BeadBudget budget;
		SprayMesh m;
		bead(m, beadFor(30, budget), there, was, way, 0.2f, 1.5f, 0xffffffffu);
		float off = 0;
		for (const MeshVertex& v : m.vertices)
			for (int k = 0; k < 3; ++k) off = std::max(off, std::fabs(v.previous[k] - v.position[k] - (was[k] - there[k])));
		std::printf("  a drop at the edge of a map: where it was is right to %.5f units\n", off);
		expect(off < 0.00052f, "a drop at the edge of a map knows where it was as well as one in its middle");
	}
	BeadBudget few;
	int finest = 0;
	for (int i = 0; i < 5000; ++i) finest += beadFor(30, few).around > 12;
	expect(finest == 248, "only a few are that fine, whatever is asked for");
	expect(dropRadius(0.2f, 21.9f) == 0 && dropRadius(0.2f, 27) > 0.09f && dropRadius(0.2f, 27) < 0.11f && dropRadius(0.2f, 33) == 0.2f, "none right before the eye, and none pops up");
	expect(dropRadius(0.6f, 50) == kDropLargest && dropRadius(0.6f, 101) == 0.6f, "eight millimetres at most near the eye");
	const auto wide = [](const DropLook& l) { return std::pow(l.stretch, 1.5f); };  // (times its width)
	const DropLook slow = dropLook(0.2f, 25, 60, 1.3f), large = dropLook(0.2f, 300, 40, 1.3f), small = dropLook(0.06f, 300, 45, 1.3f), away = dropLook(0.06f, 900, 200, 1.3f);
	expect(!slow.spark && std::fabs(0.4f * slow.stretch - (0.4f + 25 / 90.0f)) < 1e-3f, "near the eye it is as long as it moves in a ninetieth of a second");
	expect(!large.spark && std::fabs(wide(large) - kDropLongest) < 1e-2f, "a large clear one no longer than two and a half times its width");
	expect(small.spark && std::fabs(wide(small) - kSparkLongest) < 1e-2f, "a small fast one is a line of light");
	expect(!away.spark && std::fabs(away.stretch - 1.3f) < 1e-5f, "farther away as before");
	// strings and beads that run off a hand held before one's own eyes
	Runoff runoff;
	SprayMesh clear, white;
	std::vector<Landing> landings;
	std::vector<Hop> hops;
	float nearest = 1e9f, thickest = 0;
	bool whole = true;
	for (const float away : { 10.0f, 21.0f, 24.0f, 34.0f, 60.0f }) {
		runoff.clear();
		for (int i = 0; i < 90; ++i) {
			const double now = 1 + i / 60.0;
			Foot f;
			f.id = 3, f.x = away, f.z = 60, f.r = 0.4f;
			runoff.feed(0, 0, &f, 1, now);
			runoff.advance(now, Eye { 0, 0, 60 }, flat, landings, hops);
			clear.clear(), white.clear();
			runoff.build(clear, white);
			for (const SprayMesh* m : { &clear, &white }) {
				whole = whole && (m->indices.empty() || closed(*m));
				for (const MeshVertex& v : m->vertices) {
					const float d = std::hypot(std::hypot(v.position[0], v.position[1]), v.position[2] - 60);
					nearest = std::min(nearest, d);
					if (away == 34) thickest = std::max(thickest, std::fabs(v.position[1]));
				}
			}
		}
	}
	std::printf("  water that runs off a hand: none nearer than %.1f units to the eye, %.2f thick from 34 units\n", nearest, thickest);
	expect(nearest > 21 && whole && thickest > 0.1f, "strings begin half a metre from the eye, too");
}

// Spray, bubbles and strings over water that lies elsewhere than at 0 behave as there. (gm_construct's lake lies at -160.)
void elsewhere() {
	struct Seen { double spray = 0, sprayLow = 0, bubbles = 0, bubblesHigh = -1e9, strings = 0, stringsLow = 1e9, splash = 0; size_t rings = 0, hops = 0; };
	const auto swell = [](int, float x, float) { return 1.5f * std::sin(x * 0.05f); };   // over the water at rest
	const auto play = [&](float level) {
		Seen seen;
		Cards cards;
		Breaths air;
		Runoff runoff;
		SprayMesh a, b;
		std::vector<Landing> landings;
		std::vector<Hop> hops;
		const Eye eye { 150, 0, level + 40 };
		Cloud crown, breath;
		crown.kind = kCrown, crown.x = 0, crown.y = 0, crown.z = level, crown.nx = 1, crown.speed = 260, crown.wide = 20, crown.seed = 3;
		breath.kind = kBreath, breath.x = 10, breath.z = level - 60, breath.speed = 1, breath.wide = 4, breath.seed = 4;
		cards.add(0, level, &crown, 1, 1, eye);
		seen.sprayLow = 1e9;
		for (int i = 0; i < 300; ++i) {
			const double now = 1 + i / 60.0;
			if (i % 40 == 0) air.add(0, level, breath, now);
			Foot f;
			f.id = 1, f.x = 30, f.z = level + 45, f.r = 0.25f;
			if (i < 200) runoff.feed(0, level, &f, 1, now);
			landings.clear(), hops.clear();
			cards.advance(now, eye, swell, landings);
			air.advance(now, eye, swell, landings);
			runoff.advance(now, eye, swell, landings, hops);
			seen.rings += landings.size(), seen.hops += hops.size();
			for (const Landing& l : landings) seen.splash = std::max(seen.splash, std::fabs(static_cast<double>(l.z) - level));
			for (const Hop& h : hops) seen.splash = std::max(seen.splash, std::fabs(static_cast<double>(h.drop[2]) - level));
			a.clear(), b.clear();
			cards.build(a, b);
			for (const MeshVertex& v : a.vertices) seen.sprayLow = std::min(seen.sprayLow, static_cast<double>(v.position[2]) - level);
			seen.spray += cards.count();
			a.clear(), b.clear();
			air.build(a);
			for (const MeshVertex& v : a.vertices) seen.bubblesHigh = std::max(seen.bubblesHigh, static_cast<double>(v.position[2]) - level);
			seen.bubbles += air.count();
			a.clear(), b.clear();
			runoff.build(a, b);
			for (const SprayMesh* m : { &a, &b })
				for (const MeshVertex& v : m->vertices) seen.stringsLow = std::min(seen.stringsLow, static_cast<double>(v.position[2]) - level);
			seen.strings += runoff.bits();
		}
		std::printf("  water at %4.0f: spray %.0f cards down to %.1f, bubbles %.0f up to %.1f, strings %.0f pieces down to %.1f, %zu rings and %zu hops within %.1f of the surface\n", level, seen.spray / 300, seen.sprayLow, seen.bubbles / 300,
			seen.bubblesHigh, seen.strings / 300, seen.stringsLow, seen.rings, seen.hops, seen.splash);
		return seen;
	};
	const Seen here = play(0);
	expect(here.spray > 0 && here.bubblesHigh < 2.5 && here.bubblesHigh > -2 && here.stringsLow > -8 && here.stringsLow < 2 && here.splash < 2.5, "spray, bubbles and strings end at the surface");
	const auto same = [](double a, double b, double by) { return std::fabs(a - b) <= by; };
	for (const float level : { -160.0f, 200.0f, 5000.0f }) {
		const Seen there = play(level);
		expect(same(there.spray, here.spray, 0.03 * here.spray) && same(there.sprayLow, here.sprayLow, 1) && same(there.bubbles, here.bubbles, 0.03 * here.bubbles) && same(there.bubblesHigh, here.bubblesHigh, 0.5) &&
			same(there.strings, here.strings, 0.03 * here.strings) && same(there.stringsLow, here.stringsLow, 1) && there.splash < 2.5, "and at any other height just the same");
	}
	// somebody lies on a floor beside a pool, lower than its water, and coughs it up
	Runoff runoff;
	SprayMesh a, b;
	std::vector<Landing> landings;
	std::vector<Hop> hops;
	int drawn = 0;
	float lowest = 1e9f, highest = -1e9f;
	for (int i = 0; i < 60; ++i) {
		const double now = 1 + i / 60.0;
		Foot f;
		f.id = 1, f.z = -32, f.vx = 50, f.r = 0.25f, f.floor = -40;
		runoff.feed(0, 0, &f, 1, now);
		runoff.advance(now, kEye, flat, landings, hops);
		a.clear(), b.clear();
		runoff.build(a, b);
		drawn += !a.vertices.empty();
		for (const SprayMesh* m : { &a, &b })
			for (const MeshVertex& v : m->vertices) lowest = std::min(lowest, v.position[2]), highest = std::max(highest, v.position[2]);
	}
	expect(drawn > 50 && lowest > -42 && lowest < -38 && highest < -30 && landings.empty(), "beside a raised pool water falls to the floor there");
}

// Strings that run off a hand which swings and is jerked, from near and from afar.
void strings() {
	Runoff runoff;
	SprayMesh clear, white;
	std::vector<Landing> landings;
	std::vector<Hop> hops;
	const auto minus = [](const std::array<float, 3>& a, const std::array<float, 3>& b) { return std::array<float, 3> { a[0] - b[0], a[1] - b[1], a[2] - b[2] }; };
	const auto cosine = [](const std::array<float, 3>& a, const std::array<float, 3>& b) {
		const float l = std::sqrt((a[0] * a[0] + a[1] * a[1] + a[2] * a[2]) * (b[0] * b[0] + b[1] * b[1] + b[2] * b[2]));
		return l > 1e-9f ? std::min((a[0] * b[0] + a[1] * b[1] + a[2] * b[2]) / l, 1.0f) : 1.0f;
	};
	bool whole = true;
	for (const float away : { 36.0f, 70.0f, 200.0f }) {
		runoff.clear();
		float sharpest = 1, flattest = 1;
		uint32_t torn = 255;
		int pieces = 0, bends = 0, corners = 0;
		for (int i = 0; i < 240; ++i) {
			const float t = i / 60.0f;
			Foot f;
			f.id = 3, f.r = 0.3f;
			f.x = away + 4 * std::sin(7 * t), f.y = 9 * std::sin(5 * t), f.z = 60 + 3 * std::sin(11 * t);
			f.vx = 28 * std::cos(7 * t), f.vy = 45 * std::cos(5 * t) + (i % 7 == 0 ? 22 : 0), f.vz = 33 * std::cos(11 * t);
			runoff.feed(0, 0, &f, 1, 1 + t);
			runoff.advance(1 + t, Eye { 0, 0, 60 }, flat, landings, hops);
			clear.clear(), white.clear();
			runoff.build(clear, white);
			whole = whole && (clear.indices.empty() || closed(clear)) && (white.indices.empty() || closed(white)) && volume(clear) <= 0;
			for (const MeshVertex& v : clear.vertices) torn = std::min(torn, v.color >> 24);
			// string by string (a string's first triangle goes round the other way than a bead's: tube)
			for (size_t k = 0; k + 5 < clear.indices.size();) {
				const uint32_t base = clear.indices[k];
				const bool string = clear.indices[k + 1] == base + 2;
				const uint32_t last = clear.indices[k + 3], around = last - clear.indices[k + 4];
				size_t end = k;
				while (end < clear.indices.size() && clear.indices[end] <= last && clear.indices[end] >= base) ++end;
				k = end;
				if (!string) continue;
				++pieces;
				std::vector<std::array<float, 3>> middle, across;
				for (uint32_t r = base + 1; r < last; r += around) {
					std::array<float, 3> m {};
					for (uint32_t q = r; q < r + around; ++q)
						for (int c = 0; c < 3; ++c) m[c] += clear.vertices[q].position[c] / static_cast<float>(around);
					const auto at = [&](uint32_t q) { return std::array<float, 3> { clear.vertices[q].position[0], clear.vertices[q].position[1], clear.vertices[q].position[2] }; };
					const auto a = minus(at(r), m), b = minus(at(r + around / 4), m);
					middle.push_back(m);
					across.push_back({ a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0] });
				}
				for (size_t j = 1; j + 1 < middle.size(); ++j) {
					const float turn = cosine(minus(middle[j + 1], middle[j]), minus(middle[j], middle[j - 1]));
					sharpest = std::min(sharpest, turn);
					corners += turn < std::cos(0.30f);
					flattest = std::min(flattest, std::fabs(cosine(across[j], minus(middle[j + 1], middle[j - 1]))));
					++bends;
				}
			}
		}
		std::printf("  strings off a hand that swings, %.0f units away: %d pieces, two rings turn by %.0f degrees at most (%d of %d by more than 17), a ring stands %.0f degrees askew at most, clear to %.2f\n", away, pieces, std::acos(sharpest) * 57.3f, corners, bends,
			std::acos(flattest) * 57.3f, torn / 255.0f);
		if (away < 100) expect(pieces > 60 && bends > 500 && sharpest > std::cos(0.9f) && corners * 50 < bends && torn == 255, "from near a string is a curve of clear water");
		else expect(torn < 130, "from afar it is flecked, or nobody sees it");
		expect(flattest > 0.93f, "no string is flat");
	}
	expect(whole, "and all of it is closed");
	// a script that hangs its strings right before the eye
	runoff.clear();
	size_t most = 0;
	for (int i = 0; i < 60; ++i) {
		std::vector<Foot> feet(kMostStrings);
		for (int k = 0; k < kMostStrings; ++k) {
			Foot& f = feet[k];
			f.id = static_cast<float>(k + 1), f.r = 0.4f, f.x = 34 + 0.3f * k, f.z = 60, f.vy = i % 2 ? 40.0f : -40.0f, f.y = i % 2 ? 0.4f : 0.0f;
		}
		runoff.feed(0, 0, feet.data(), kMostStrings, 1 + i / 240.0);
		runoff.advance(1 + i / 240.0, Eye { 0, 0, 60 }, flat, landings, hops);
		clear.clear(), white.clear();
		runoff.build(clear, white);
		most = std::max(most, clear.vertices.size() + white.vertices.size());
	}
	std::printf("  %d strings right before the eye: %zu vertices at most\n", kMostStrings, most);
	expect(most < 260000, "a script cannot fill the view with the finest strings");
}

// Air somebody lets go under water.
void breathes() {
	const Eye near_ { -60, 0, -30 };
	struct Seen {
		int made = 0, most = 0, rings = 0;
		float first = 0, last = 0, wide = 0, top = -1e9f, jump = 0;
		bool sound = true;
	};
	const auto let = [&](Breaths& air, const Cloud& c, float rate, float seconds) {
		Seen s;
		std::vector<Landing> landings;
		SprayMesh balls;
		s.made = air.add(0, 0, c, 1);
		for (int i = 1; i <= static_cast<int>(seconds * rate); ++i) {
			const double now = 1 + i / static_cast<double>(rate);
			air.advance(now, near_, flat, landings);
			balls.clear();
			air.build(balls);
			s.most = std::max(s.most, air.count());
			if (!balls.vertices.empty() && s.first == 0) s.first = static_cast<float>(now - 1);
			if (air.flying()) s.last = static_cast<float>(now - 1);
			s.sound = s.sound && (balls.vertices.empty() || (closed(balls) && volume(balls) < 0));
			for (const MeshVertex& v : balls.vertices) {
				s.wide = std::max(s.wide, std::hypot(v.position[0] - c.x, v.position[1] - c.y));
				s.top = std::max(s.top, v.position[2]);
				s.jump = std::max(s.jump, std::hypot(std::hypot(v.position[0] - v.previous[0], v.position[1] - v.previous[1]), v.position[2] - v.previous[2]));
				const float n = std::hypot(std::hypot(v.normal[0], v.normal[1]), v.normal[2]);
				s.sound = s.sound && std::fabs(n - 1) < 1e-3f && std::isfinite(v.position[0] + v.position[1] + v.position[2]);
			}
		}
		s.rings = static_cast<int>(landings.size());
		return s;
	};
	Cloud c;
	c.kind = kBreath;
	c.z = -40;
	c.speed = 2;
	int least = 99, most = 0;
	for (int k = 0; k < 40; ++k) {
		Breaths air;
		for (int skip = 0; skip < k; ++skip) air.add(0, 0, c, 1);  // (another place in its dice)
		const int n = air.add(0, 0, c, 1);
		least = std::min(least, n), most = std::max(most, n);
	}
	expect(least == 1 && most == 3, "a breath of two units is one to three bubbles");
	c.speed = 7;
	Breaths air;
	const Seen s = let(air, c, 120, 6);
	std::printf("  a breath 40 units down: %d bubbles, the first seen after %.2f s, the last up after %.2f s, %.1f units wide, %d rings\n", s.made, s.first, s.last, s.wide, s.rings);
	expect(s.made > 10 && s.made < 22 && s.sound, "a string is closed balls that turn the right way");
	expect(s.last > 1.0f && s.last < 2.2f && !air.flying(), "it is up after a second or two");
	expect(s.top <= 0.2f, "no bubble leaves the water");
	expect(s.wide > 1.5f && s.wide < 14, "large ones swing on their way");
	expect(s.rings > 3 && s.rings <= s.made, "they end in small rings");
	expect(s.jump < 1.2f, "each knows where it was a picture ago");
	Breaths slow;
	const Seen t = let(slow, c, 25, 6);
	expect(std::fabs(t.last - s.last) < 0.15f && std::fabs(t.wide - s.wide) < 3.0f, "25 frames a second or 120: the same breath");
	// over a second and a half, one after another
	c.life = 1.5f, c.speed = 10, c.amount = 0.6f;
	Breaths last;
	const Seen u = let(last, c, 60, 8);
	expect(u.made > 8 && u.last > s.last + 1.0f, "a long one comes out bit by bit");
	// whatever is asked for
	Breaths odd;
	c.speed = 1e9f, c.amount = 1e9f, c.size = 1e9f, c.dx = 1e9f, c.dz = -1e9f, c.life = 1e9f, c.delay = 1e9f;
	int all = 0;
	for (int k = 0; k < 100; ++k) all += odd.add(0, 0, c, 1);
	const Seen v = let(odd, c, 30, 40);
	expect(all <= Breaths::kMost && v.sound, "never more than the most, whatever is asked for");
	c.z = 5;
	expect(odd.add(0, 0, c, 60) == 0, "none over the water");
	c.z = -1e6f;
	Breaths deep;
	deep.add(0, 0, c, 1);
	std::vector<Landing> none;
	for (int i = 0; i < 55 * 10; ++i) deep.advance(1 + i / 10.0, near_, flat, none);
	expect(!deep.flying(), "and none that rises for ever");
}

void runsOff() {
	Runoff runoff;
	SprayMesh clear, white;
	std::vector<Landing> landings;
	std::vector<Hop> hops;
	bool holds = true, short_ = true, whole = true, thin = true;
	int most = 0, seen = 0;
	float down = 0;
	const auto step = [&](double now) {
		runoff.advance(now, kEye, flat, landings, hops);
		clear.clear();
		white.clear();
		runoff.build(clear, white);
		most = std::max(most, runoff.bits());
	};
	// a hand that moves along at 80 units a second and lets water go for a second, 50 units over the water
	double now = 1;
	for (int i = 0; i < 120; ++i) {
		now = 1 + i / 120.0;
		const float t = static_cast<float>(now - 1), x = 80 * t;
		if (i % 2 == 0) {
			Foot f;
			f.id = 5, f.x = x, f.y = 0, f.z = 50, f.vx = 80, f.r = 0.25f;
			runoff.feed(0, 0, &f, 1, now);
		}
		step(now);
		if (i < 4) continue;
		// the string's vertices are the ones that hang together from the foot: the highest is on it
		float top = -1e9f, topX = 0;
		for (const MeshVertex& v : clear.vertices)
			if (v.position[2] > top) top = v.position[2], topX = v.position[0];
		holds = holds && std::fabs(top - 50) < 0.6f && std::fabs(topX - x) < 1.2f;
		whole = whole && closed(clear) && (white.indices.empty() || closed(white));
		for (const SprayMesh* m : { &clear, &white })
			for (const MeshVertex& v : m->vertices) {
				// nothing is lower than water can have fallen since the first moment
				short_ = short_ && 50 - v.position[2] <= 24 * t + 300 * t * t + 1.0f;
				thin = thin && std::isfinite(v.position[0]) && std::fabs(v.position[1]) < 4;
			}
		if (white.vertices.size()) {
			float highest = -1e9f;
			for (const MeshVertex& v : white.vertices) highest = std::max(highest, v.position[2]);
			down += 50 - highest, ++seen;
		}
	}
	expect(holds, "a string hangs on the place that moves");
	expect(short_ && thin, "and is no longer than its water has fallen");
	expect(whole, "strings and beads are closed");
	// (every other bead is a white one: it is those that are found)
	down /= static_cast<float>(std::max(seen, 1));
	std::printf("  a string breaks into beads %.1f units below the hand\n", down);
	expect(down > 1.5f && down < 14, "it breaks into beads a hand's breadth further down");
	bool clear_ = true;
	for (const Hop& h : hops) clear_ = clear_ && h.drop[7] == kClearDrop && h.drop[6] < 0.08f && h.drop[5] > 0 && h.drop[5] < 90;
	expect(!landings.empty() && !hops.empty() && hops.size() < 100 && clear_, "it makes rings where it lands, and small clear drops hop up, nothing white");
	for (int i = 0; i < 90; ++i) step(now += 1 / 60.0);
	expect(!runoff.flying() && clear.vertices.empty(), "and is gone when it stops");
	// over a floor it ends there
	Foot f;
	f.id = 9, f.z = 60, f.floor = 20;
	landings.clear();
	float lowest = 1e9f;
	for (int i = 0; i < 90; ++i) {
		runoff.feed(0, 0, &f, 1, now += 1 / 60.0);
		step(now);
		for (const SprayMesh* m : { &clear, &white })
			for (const MeshVertex& v : m->vertices) lowest = std::min(lowest, v.position[2]);
	}
	expect(lowest > 19 && lowest < 24 && landings.empty(), "over a floor it falls no further, and makes no ring");
	// somebody coughs up water: the mouth stands still, the water does not
	const auto cough = [&](float speed) {
		runoff.clear();
		Foot m;
		m.id = 12, m.z = 50, m.vx = speed, m.r = 0.3f;
		float root = 0, far_ = 0;
		double water = 0;
		int n = 0;
		for (int i = 0; i < 60; ++i) {
			if (i % 3 == 0) runoff.feed(0, 0, &m, 1, now);
			step(now += 1 / 120.0);
			if (i < 6) continue;
			float nearest = 1e9f;
			for (const MeshVertex& v : clear.vertices) nearest = std::min(nearest, v.position[0]);
			root = std::max(root, std::fabs(nearest));
			for (const SprayMesh* m2 : { &clear, &white })
				for (const MeshVertex& v : m2->vertices) far_ = std::max(far_, v.position[0]);
			water += std::fabs(volume(clear)) + std::fabs(volume(white)), ++n;
			whole = whole && closed(clear) && (white.indices.empty() || closed(white));
		}
		std::printf("  water coughed up at %.0f units/s: %.1f units far, its root within %.2f of the lips, %.2f units^3 in the air\n", speed, far_, root, water / n);
		return std::array<double, 3> { root, far_, water / n };
	};
	const auto drip = cough(0), spit = cough(60);
	expect(spit[0] < 0.6 && whole, "coughed up: it leaves the lips and does not tremble there");
	expect(spit[1] > 14 && spit[1] < 34 && spit[2] > 2 * drip[2], "as far as it was blown, and more of it than what drips");
	// what a script hangs up a million units high does not fall for an hour
	runoff.clear();
	f.id = 11, f.z = 1e6f, f.floor = -1e6f;
	runoff.feed(0, 0, &f, 1, now);
	for (int i = 0; i < 6 * 60; ++i) step(now += 1 / 60.0);
	const bool falls = runoff.flying();
	for (int i = 0; i < 2 * 60; ++i) step(now += 1 / 60.0);
	expect(falls && !runoff.flying(), "nothing falls for longer than seven seconds");
	// a limb that is somewhere else at once, again and again: no string reaches across
	runoff.clear();
	float reach = 0;
	for (int i = 0; i < 240; ++i) {
		Foot g;
		g.id = 11, g.x = 900.0f * static_cast<float>(i / 7 % 5), g.y = 40.0f * static_cast<float>(i % 7), g.z = 60, g.r = 0.25f;
		runoff.feed(0, 0, &g, 1, now += 1 / 60.0);
		step(now);
		for (const SprayMesh* m : { &clear, &white })
			for (size_t k = 0; k + 2 < m->indices.size(); k += 3)
				for (int e = 0; e < 3; ++e) {
					const float *a = m->vertices[m->indices[k + e]].position, *b = m->vertices[m->indices[k + (e + 1) % 3]].position;
					reach = std::max(reach, std::hypot(std::hypot(a[0] - b[0], a[1] - b[1]), a[2] - b[2]));
				}
	}
	std::printf("  a hand that jumps 40 and 900 units: the longest edge of its strings is %.1f units\n", reach);
	expect(reach > 0 && reach < 8, "no string reaches across a jump");
	// no more than the most, whatever is asked for
	runoff.clear();
	std::vector<Foot> many(500);
	for (int k = 0; k < 500; ++k) many[k].id = static_cast<float>(k + 1), many[k].z = 1e5f, many[k].vx = 1e9f, many[k].r = 1e9f;
	for (int i = 0; i < 200; ++i) {
		runoff.feed(0, 0, many.data(), 500, now += 1 / 60.0);
		step(now);
	}
	expect(runoff.count() <= kMostStrings && runoff.bits() <= kMostStrings * kMostBits, "strings and what falls from them are bounded");
}

void bench() {
	using clock = std::chrono::steady_clock;
	const auto ms = [](clock::duration d) { return std::chrono::duration<double, std::milli>(d).count(); };
	Cards cards;
	cards.most = 6000;
	std::vector<Cloud> many;
	for (int i = 0; i < 40; ++i) many.push_back(crown(400));
	auto t = clock::now();
	cards.add(0, 0, many.data(), 40, 1, kEye);
	std::printf("%d cards thrown in %.3f ms\n", cards.count(), ms(clock::now() - t));
	std::vector<Landing> landings;
	SprayMesh spray, air;
	double sum = 0;
	for (int i = 1; i <= 20; ++i) {
		t = clock::now();
		cards.advance(1 + i / 60.0, kEye, flat, landings);
		cards.build(spray, air);
		if (i > 5) sum += ms(clock::now() - t) / 15;
	}
	std::printf("moved and built: %.3f ms a picture, %zu vertices\n", sum, spray.vertices.size());
	Runoff runoff;
	std::vector<Hop> hops;
	std::vector<Foot> feet(18);
	for (int k = 0; k < 18; ++k) feet[k].id = static_cast<float>(k + 1), feet[k].z = 60, feet[k].x = static_cast<float>(k);
	sum = 0;
	for (int i = 1; i <= 80; ++i) {
		runoff.feed(0, 0, feet.data(), 18, 1 + i / 60.0);
		t = clock::now();
		runoff.advance(1 + i / 60.0, kEye, flat, landings, hops);
		spray.clear();
		air.clear();
		runoff.build(spray, air);
		if (i > 40) sum += ms(clock::now() - t) / 40;
	}
	std::printf("18 strings: %.3f ms a picture, %d pieces, %zu vertices\n", sum, runoff.bits(), spray.vertices.size() + air.vertices.size());
}

}  // namespace

int main(int argc, char** argv) {
	if (argc > 1 && std::string(argv[1]) == "bench") {
		bench();
		return 0;
	}
	whiteWater();
	budget();
	underWater();
	drops();
	elsewhere();
	strings();
	breathes();
	runsOff();
	std::printf("%s: %d failure(s)\n", g_failures ? "FAIL" : "PASS", g_failures);
	return g_failures ? 1 : 0;
}
