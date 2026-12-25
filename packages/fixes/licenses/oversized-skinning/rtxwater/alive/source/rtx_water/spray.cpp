// RTX Water: water in the air (see spray.h).

#include "bead.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace wave {
namespace {

constexpr float kPi = 3.14159265f, kTau = 6.2831853f;

// How a splash looks. Lengths in units (1.9 cm), times in seconds, speeds in units a second.
constexpr float kFastSample = 38.0f;      // a column of water pushed aside slower than this throws nothing
constexpr float kContact = 0.05f;         // a contact builds its crown for this long
constexpr float kDragDrop = 0.0015f;      // air drag of a drop over its radius: fine spray slows down at once
constexpr float kFarthest = 3000.0f;      // from the eye: nothing flies beyond
constexpr float kFullTo = 700.0f;         // as many drops as wanted up to here, fewer beyond
constexpr int kMostCrowns = 24, kMostJets = 12, kStrandsMost = 130, kStrandsAll = 900;
constexpr float kColumn = 1.5f;           // units between two points of an outline
constexpr float kThickest = 0.24f;        // radius of a drop at most (4.5 mm): larger ones fall apart, and look like marbles
constexpr float kSpark = 3.2f;           // pixels: a bead that is smaller may be drawn as a spark
constexpr float kBeadEvery = 9.0f;        // a string breaks into a drop for every so many radii of its length (Rayleigh)
constexpr float kLeastCrown = 3.0f;       // one lower than this is only drops
constexpr double kOnce = 0.28;            // s: an outline throws one crown, not one a step
constexpr float kLongestLife = 7.0f;

// How much water a hit at `speed` throws: q^2 / (1 + q), q = speed / 300.
float amount(float speed) {
	const float q = speed / 300.0f;
	return q * q / (1.0f + q);
}
float smooth(float t) {
	t = t < 0 ? 0 : (t > 1 ? 1 : t);
	return t * t * (3 - 2 * t);
}
float mix(float a, float b, float t) { return a + (b - a) * t; }

uint32_t hashed(uint32_t a, uint32_t b, uint32_t c) {
	uint32_t h = a * 0x8DA6B343u ^ b * 0xD8163841u ^ c * 0xCB1AB31Fu;
	h ^= h >> 13;
	h *= 0x5BD1E995u;
	return h ^ (h >> 15);
}
// How long a string of water of radius r holds before surface tension has pinched it off: 2.6
// times the root of density r^3 over tension (a unit is 19 mm); a flat one has to grow round
// before that.
float holds(float r, float flat) { return 0.80f * r * std::sqrt(r) * (1.0f + 1.2f * flat) + 0.022f * flat; }

// Smooth noise in [0, 1], x repeating after `period` lattice steps (0: never).
float noise(uint32_t seed, float x, float y, int period) {
	const float fx = std::floor(x), fy = std::floor(y);
	int x0 = static_cast<int>(fx), x1 = x0 + 1;
	const int y0 = static_cast<int>(fy);
	if (period > 0) {
		x0 = ((x0 % period) + period) % period;
		x1 = ((x1 % period) + period) % period;
	}
	const auto at = [&](int i, int j) { return hashed(static_cast<uint32_t>(i), static_cast<uint32_t>(j), seed) * (1.0f / 4294967296.0f); };
	const float u = smooth(x - fx), v = smooth(y - fy);
	return mix(mix(at(x0, y0), at(x1, y0), u), mix(at(x0, y0 + 1), at(x1, y0 + 1), u), v);
}
struct V3 { float x, y, z; };
V3 operator+(V3 a, V3 b) { return { a.x + b.x, a.y + b.y, a.z + b.z }; }
V3 operator-(V3 a, V3 b) { return { a.x - b.x, a.y - b.y, a.z - b.z }; }
V3 operator*(V3 a, float s) { return { a.x * s, a.y * s, a.z * s }; }
float dot(V3 a, V3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
V3 cross(V3 a, V3 b) { return { a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x }; }
float length(V3 a) { return std::sqrt(dot(a, a)); }
V3 unitOf(V3 a, V3 other) {
	const float l = length(a);
	return l > 1e-6f ? a * (1.0f / l) : other;
}

uint32_t colour(float white) {
	const float a = 255.0f * (1.0f - std::clamp(white, 0.0f, 1.0f));
	return 0x00FFFFFFu | static_cast<uint32_t>(a + 0.5f) << 24;
}

MeshVertex vertex(V3 p, V3 n, V3 before, uint32_t c) {
	return MeshVertex { { p.x, p.y, p.z }, { n.x, n.y, n.z }, { p.x * (1.0f / 64.0f), (p.y + p.z) * (1.0f / 64.0f) }, c, {}, { before.x, before.y, before.z }, 0 };
}

// ---------------------------------------------------------------- outlines

// The outlines of the samples where `inside` holds, as loops of points with the inside to their
// left (counter-clockwise), in sample coordinates.
std::vector<std::vector<float>> outlines(const std::vector<float>& field, int w, int h, float level) {
	std::unordered_map<int, int> next;
	const auto in = [&](int i, int j) { return field[static_cast<size_t>(j) * w + i] > level; };
	// edges: 2 (j w + i) from sample (i, j) to (i + 1, j), one more from (i, j) to (i, j + 1)
	for (int j = 0; j + 1 < h; ++j)
		for (int i = 0; i + 1 < w; ++i) {
			const int k = (in(i, j) ? 1 : 0) | (in(i + 1, j) ? 2 : 0) | (in(i + 1, j + 1) ? 4 : 0) | (in(i, j + 1) ? 8 : 0);
			if (k == 0 || k == 15) continue;
			const int low = 2 * (j * w + i), right = 2 * (j * w + i + 1) + 1, high = 2 * ((j + 1) * w + i), left = 2 * (j * w + i) + 1;
			switch (k) {
			case 1: next[low] = left; break;
			case 2: next[right] = low; break;
			case 3: next[right] = left; break;
			case 4: next[high] = right; break;
			case 5: next[low] = left; next[high] = right; break;
			case 6: next[high] = low; break;
			case 7: next[high] = left; break;
			case 8: next[left] = high; break;
			case 9: next[low] = high; break;
			case 10: next[right] = low; next[left] = high; break;
			case 11: next[right] = high; break;
			case 12: next[left] = right; break;
			case 13: next[low] = right; break;
			case 14: next[left] = low; break;
			}
		}
	std::vector<std::vector<float>> loops;
	while (!next.empty()) {
		std::vector<float> loop;
		const int first = next.begin()->first;
		int at = first;
		while (true) {
			auto it = next.find(at);
			if (it == next.end()) break;
			const int cell = at / 2, i = cell % w, j = cell / w;
			const float a = field[cell], b = field[(at & 1) ? cell + w : cell + 1], t = std::clamp((level - a) / (b - a), 0.0f, 1.0f);
			loop.push_back(i + ((at & 1) ? 0.0f : t));
			loop.push_back(j + ((at & 1) ? t : 0.0f));
			at = it->second;
			next.erase(it);
		}
		if (loop.size() >= 8) loops.push_back(std::move(loop));
	}
	return loops;
}

void soften(std::vector<float>& f, int w, int h) {
	std::vector<float> t(f.size(), 0.0f);
	for (int j = 0; j < h; ++j)
		for (int i = 1; i + 1 < w; ++i) t[j * w + i] = 0.25f * (f[j * w + i - 1] + 2 * f[j * w + i] + f[j * w + i + 1]);
	std::fill(f.begin(), f.end(), 0.0f);
	for (int j = 1; j + 1 < h; ++j)
		for (int i = 0; i < w; ++i) f[j * w + i] = 0.25f * (t[(j - 1) * w + i] + 2 * t[j * w + i] + t[(j + 1) * w + i]);
}

}  // namespace

Spray::Spray() {
	crestSpeed = 75.0f;
	drops_.reserve(kMostDrops);
}

void Spray::setPlanes(const std::vector<float>& z) {
	clear();
	planes_ = z;
}

void Spray::clear() {
	drops_.clear();
	crowns_.clear();
	jets_.clear();
	tracks_.clear();
	landings.clear();
	thrown.clear();
	now_ = drawn_ = -1;
}

uint32_t Spray::random() {
	state_ ^= state_ << 13;
	state_ ^= state_ >> 17;
	state_ ^= state_ << 5;
	return state_;
}
float Spray::normal() {
	const float a = std::max(unit(), 1e-7f);
	return std::sqrt(-2.0f * std::log(a)) * std::cos(kTau * unit());
}

// How many of the drops an event wants it gets: no single one takes everything that is left.
int Spray::spare(int wanted) const {
	const int left = std::clamp(settings.drops, 0, kMostDrops) - static_cast<int>(drops_.size());
	return std::max(0, std::min(wanted, left * 3 / 5));
}
// The share of its drops a splash at this place gets, by its distance from the eye.
float Spray::reach(float x, float y, float z) const {
	const float dx = x - eye_.x, dy = y - eye_.y, dz = z - eye_.z, d = std::sqrt(dx * dx + dy * dy + dz * dz);
	if (d >= kFarthest) return 0;
	return d <= kFullTo ? 1.0f : kFullTo / d;
}

// Many small ones, few large.
float Spray::dropSize(float least, float most) {
	const float u = unit();
	return least + (most - least) * u * u * u;
}

void Spray::drop(int plane, float x, float y, float z, float vx, float vy, float vz, float r, DropKind kind, float age) {
	if (static_cast<int>(drops_.size()) >= std::min(settings.drops + (kind == kDrip ? 256 : 0), kMostDrops)) return;
	Drop d {};
	d.x = d.px = x;
	d.y = d.py = y;
	d.z = d.pz = z;
	d.vx = vx;
	d.vy = vy;
	d.vz = vz;
	d.r = r;
	d.plane = plane;
	d.kind = kind;
	d.seed = static_cast<uint8_t>(random() >> 24);
	d.cluster = kind == kWhiteDrop ? static_cast<uint8_t>(r < 0.16f ? 2 + (d.seed & 1) : (d.seed & 1)) : 0;
	// A clear bead a pixel or two wide sparkles in life; in a picture its sparks are lost and a grey dot
	// is left. So most of those are drawn bright, and all larger ones as the lenses they are.
	const float dx = x - eye_.x, dy = y - eye_.y, dz = z - eye_.z;
	const float size = r / std::max(std::sqrt(dx * dx + dy * dy + dz * dz), 1.0f) * kDropPixels;
	d.bright = unit() < 0.85f * (1 - smooth((size - 1.2f) / 2.0f));
	d.age = -age;  // (it is `age` old already: advance catches up)
	drops_.push_back(d);
}

int Spray::add(int plane, const float* flat, int count) {
	int took = 0;
	for (int i = 0; i < count; ++i, flat += 8) {
		const size_t before = drops_.size();
		const int kind = static_cast<int>(flat[7]);
		drop(plane, flat[0], flat[1], flat[2], flat[3], flat[4], flat[5], std::clamp(flat[6], 0.03f, 1.4f * kThickest), kind == 1 ? kWhiteDrop : (kind == 2 ? kDrip : kClearDrop), 0);
		took += drops_.size() > before ? 1 : 0;
	}
	return took;
}

bool Spray::Track::pierces(float x, float y) const {
	const int i = static_cast<int>(std::floor((x + 1) / kSample + 0.5f)) - dx0, j = static_cast<int>(std::floor((y + 1) / kSample + 0.5f)) - dy0;
	return i >= 0 && j >= 0 && i < dw && j < dh && depth[static_cast<size_t>(j) * dw + i] > 0;
}

bool Spray::Track::thrown(float x, float y, double now) const {
	for (const Foot& f : feet)
		if (f.until > now && (f.x - x) * (f.x - x) + (f.y - y) * (f.y - y) < 3.2f * 3.2f) return true;
	return false;
}

// ---------------------------------------------------------------- what a body throws

void Spray::body(const BodyStep& s) {
	const bool flies = settings.bodies && settings.strength > 0;
	if (!(flies || settings.hits) || s.dt <= 0 || s.w <= 0 || s.h <= 0) return;
	const float midX = s.x0 + s.w * 0.5f * kSample, midY = s.y0 + s.h * 0.5f * kSample;
	if (reach(midX, midY, s.z) <= 0) return;
	Track& t = tracks_[s.id];
	t.seen = s.time;
	// the samples of the world: sample 2 c + i lies at 4 c - 1 + 2 i units
	const int sx = static_cast<int>(std::floor((s.x0 + 1) / kSample + 0.5f)), sy = static_cast<int>(std::floor((s.y0 + 1) / kSample + 0.5f));
	t.dx0 = sx;
	t.dy0 = sy;
	t.dw = s.w;
	t.dh = s.h;
	t.depth.assign(s.depth, s.depth + static_cast<size_t>(s.w) * s.h);

	const float inv = 1.0f / s.dt;
	// how fast the part that covers a sample moves there
	const auto moves = [&](int part, float x, float y) {
		const int k = std::min(part, s.parts - 1);
		const Mat34 &a = s.then[k], &b = s.now[k];
		const float q[3] = { x - b.m[0][3], y - b.m[1][3], s.z - b.m[2][3] };
		float v[3];
		float l[3];
		// (a model of another size has that size in its matrix)
		for (int c = 0; c < 3; ++c) {
			const float size2 = b.m[0][c] * b.m[0][c] + b.m[1][c] * b.m[1][c] + b.m[2][c] * b.m[2][c];
			l[c] = (b.m[0][c] * q[0] + b.m[1][c] * q[1] + b.m[2][c] * q[2]) / std::max(size2, 1e-6f);
		}
		for (int r = 0; r < 3; ++r) {
			v[r] = b.m[r][3] - a.m[r][3];
			for (int c = 0; c < 3; ++c) v[r] += (b.m[r][c] - a.m[r][c]) * l[c];
			v[r] = std::clamp(v[r] * inv, -2000.0f, 2000.0f);
		}
		return V3 { v[0], v[1], v[2] };
	};

	// What goes in fast, and what is torn out. Nothing hits the water faster than it moves itself: a
	// body that turns up in it (a new one, or one that was out of reach) has not fallen in.
	float volume = 0, area = 0, torn = 0;
	const size_t samples = static_cast<size_t>(s.w) * s.h;
	// (after a long frame a step is as long as the frame: then no body is thick enough to gain that much)
	const float fastGain = kFastSample * std::min(s.dt, 0.1f);
	speeds_.assign(samples, 0.0f);
	for (int j = 0; j < s.h; ++j)
		for (int i = 0; i < s.w; ++i) {
			const size_t k = static_cast<size_t>(j) * s.w + i;
			const float g = s.depth[k] - s.before[k];
			if (g > fastGain) {
				const V3 v = moves(std::max<int>(s.part[k], 0), s.x0 + i * kSample, s.y0 + j * kSample);
				const float fast = std::min(std::max(g * inv, -v.z), 1.15f * length(v));
				if (fast <= kFastSample) continue;
				speeds_[k] = fast;
				volume += std::min(g, fast * s.dt);
				area += 1;
			} else if (g < -fastGain && s.depth[k] <= 0) {
				torn += -g;
			}
		}
	constexpr float kCellArea = kSample * kSample;
	const float rate = volume * kCellArea * inv;

	if (torn > 0 && flies) {
		// water that a limb takes along as it leaves: from where it left, with its own speed
		const float share = reach(midX, midY, s.z) * settings.strength;
		int left = spare(400);
		for (int j = 0; j < s.h && left > 0; ++j)
			for (int i = 0; i < s.w && left > 0; ++i) {
				const size_t k = static_cast<size_t>(j) * s.w + i;
				if (s.depth[k] > 0 || s.before[k] <= fastGain || s.partBefore[k] < 0) continue;
				const float x = s.x0 + i * kSample, y = s.y0 + j * kSample;
				const V3 v = moves(s.partBefore[k], x, y);
				if (v.z < 40) continue;
				const float expect = 0.55f * amount(v.z * 1.6f) * share;
				if (unit() >= expect) continue;
				const float f = between(0.25f, 0.95f);
				const bool fine = unit() < 0.55f;
				drop(s.plane, x + between(-1, 1), y + between(-1, 1), s.z + 0.5f + between(0, 2), v.x * f * 0.8f + normal() * 14, v.y * f * 0.8f + normal() * 14, v.z * f,
				     fine ? dropSize(0.05f, 0.13f) : dropSize(0.09f, 0.23f), kClearDrop, 0);
				--left;
			}
	}

	if (t.opened < 0) {
		if (area < 2) return;
		// (when in a long step it went in nobody saw: as far as anyone can see, just now)
		t.opened = s.time - std::min(s.dt, 1.0f / 30.0f);
		t.contact = ++contacts_;
		t.seed = random();
		t.sprayed = 0;
		t.peak = 0;
		t.x0 = sx;
		t.y0 = sy;
		t.w = s.w;
		t.h = s.h;
		t.gain.assign(samples, 0.0f);
		t.rate.assign(samples, 0.0f);
		t.vx.assign(samples, 0.0f);
		t.vy.assign(samples, 0.0f);
		t.vz.assign(samples, 0.0f);
	} else if (sx < t.x0 || sy < t.y0 || sx + s.w > t.x0 + t.w || sy + s.h > t.y0 + t.h) {
		// the box grows with the body
		const int x0 = std::min(sx, t.x0), y0 = std::min(sy, t.y0), x1 = std::max(sx + s.w, t.x0 + t.w), y1 = std::max(sy + s.h, t.y0 + t.h);
		if (x1 - x0 > 512 || y1 - y0 > 512) {
			t.opened = -1;
			return;
		}
		for (std::vector<float>* f : { &t.gain, &t.rate, &t.vx, &t.vy, &t.vz }) {
			std::vector<float> n(static_cast<size_t>(x1 - x0) * (y1 - y0), 0.0f);
			for (int j = 0; j < t.h; ++j) std::memcpy(n.data() + static_cast<size_t>(j + t.y0 - y0) * (x1 - x0) + (t.x0 - x0), f->data() + static_cast<size_t>(j) * t.w, sizeof(float) * t.w);
			f->swap(n);
		}
		t.x0 = x0;
		t.y0 = y0;
		t.w = x1 - x0;
		t.h = y1 - y0;
	}
	for (int j = 0; j < s.h; ++j)
		for (int i = 0; i < s.w; ++i) {
			const size_t k = static_cast<size_t>(j) * s.w + i;
			if (speeds_[k] <= 0) continue;
			const float g = s.depth[k] - s.before[k];
			const size_t q = static_cast<size_t>(j + sy - t.y0) * t.w + (i + sx - t.x0);
			const V3 v = moves(std::max<int>(s.part[k], 0), s.x0 + i * kSample, s.y0 + j * kSample);
			t.gain[q] += g;
			t.rate[q] = std::max(t.rate[q], speeds_[k]);
			t.vx[q] = v.x;
			t.vy[q] = v.y;
			t.vz[q] = std::min(t.vz[q], v.z);  // (before the water has slowed it down)
		}
	t.peak = std::max(t.peak, rate);
	throwContact(t, s.id, s.plane, s.z, s.time, s.time - t.opened >= kContact - 1e-4 || rate < 0.35f * t.peak);
}

// What has gone in since a contact began throws its water: a crown along each outline that lies
// against open water, fine spray, and later the jet. Done again at every step of the contact, so
// the crown grows with the hole from the first moment; its chances are drawn from the contact's
// own seed and stay the same.
void Spray::throwContact(Track& t, int id, int plane, float z, double now, bool last) {
	const bool flies = settings.bodies && settings.strength > 0;  // (otherwise only what is told of it)
	crowns_.erase(std::remove_if(crowns_.begin(), crowns_.end(), [&t](const Crown& s) { return s.contact == t.contact; }), crowns_.end());
	const double opened = t.opened;
	const uint32_t kept = state_;
	const int w = t.w, h = t.h;
	std::vector<float> field(static_cast<size_t>(w) * h);
	for (size_t k = 0; k < field.size(); ++k) field[k] = t.gain[k] > 0.8f ? 1.0f : 0.0f;
	soften(field, w, h);
	const float s = settings.strength, age = static_cast<float>(now - opened);

	struct Part {
		std::vector<float> loop;
		float area, per, cx, cy;
	};
	std::vector<Part> parts;
	for (std::vector<float>& loop : outlines(field, w, h, 0.4f)) {
		const int n = static_cast<int>(loop.size() / 2);
		float area = 0, per = 0, mx = 0, my = 0;
		for (int i = 0; i < n; ++i) {
			const int j = (i + 1) % n;
			const float ax = loop[2 * i], ay = loop[2 * i + 1], bx = loop[2 * j], by = loop[2 * j + 1];
			area += ax * by - bx * ay;
			per += std::hypot(bx - ax, by - ay);
			mx += ax;
			my += ay;
		}
		area *= 0.5f * kSample * kSample;
		per *= kSample;
		if (area < 5 || per < 7) continue;  // (a hole in the region turns the other way: negative)
		parts.push_back({ std::move(loop), area, per, (mx / n + t.x0) * kSample - 1, (my / n + t.y0) * kSample - 1 });
	}
	std::sort(parts.begin(), parts.end(), [](const Part& a, const Part& b) { return a.area > b.area; });

	float sprays = 0;
	std::vector<Track::Foot> feet;
	for (size_t part = 0; part < parts.size(); ++part) {
		const std::vector<float>& loop = parts[part].loop;
		const int n = static_cast<int>(loop.size() / 2);
		const float cx = parts[part].cx, cy = parts[part].cy, share = reach(cx, cy, z);
		if (share <= 0) continue;
		// how fast it went in, and how the body moved across the water
		int i0 = w, i1 = 0, j0 = h, j1 = 0;
		for (int i = 0; i < n; ++i) {
			i0 = std::min(i0, static_cast<int>(loop[2 * i]));
			i1 = std::max(i1, static_cast<int>(loop[2 * i]) + 1);
			j0 = std::min(j0, static_cast<int>(loop[2 * i + 1]));
			j1 = std::max(j1, static_cast<int>(loop[2 * i + 1]) + 1);
		}
		double sum = 0, speed = 0, dx = 0, dy = 0, dz = 0, deep = 0;
		for (int j = std::max(j0, 0); j <= std::min(j1, h - 1); ++j)
			for (int i = std::max(i0, 0); i <= std::min(i1, w - 1); ++i) {
				const size_t k = static_cast<size_t>(j) * w + i;
				if (t.gain[k] <= 0) continue;
				sum += 1;
				speed += t.rate[k];
				dx += t.vx[k];
				dy += t.vy[k];
				dz += t.vz[k];
				deep += t.gain[k];
			}
		if (sum < 1) continue;
		const float V = static_cast<float>(speed / sum), driftX = static_cast<float>(dx / sum), driftY = static_cast<float>(dy / sum);
		// a flat underside is in the water all at once
		const float flat = std::clamp(static_cast<float>(deep / sum) / std::max(V * age * 0.5f, 1.0f), 0.0f, 1.0f);
		const float D = 4 * parts[part].area / parts[part].per, E = amount(V) * s;

		// the points of the outline that lie against open water
		std::vector<float> run, points;
		std::vector<char> open(n);
		int opens = 0;
		for (int i = 0; i < n; ++i) {
			const int a = (i + n - 1) % n, b = (i + 1) % n;
			const float ex = loop[2 * b] - loop[2 * a], ey = loop[2 * b + 1] - loop[2 * a + 1], l = std::max(std::hypot(ex, ey), 1e-6f);
			const float x = (loop[2 * i] + t.x0) * kSample - 1, y = (loop[2 * i + 1] + t.y0) * kSample - 1;
			points.push_back(x);
			points.push_back(y);
			open[i] = !t.pierces(x + ey / l * 3.5f, y - ex / l * 3.5f) && !t.thrown(x, y, now);
			opens += open[i];
		}
		if (opens == 0) continue;
		if (last)
			for (int i = 0; i < n; ++i)
				if (open[i]) feet.push_back({ points[2 * i], points[2 * i + 1], now + kOnce });
		int runs = 0;
		const auto throwFrom = [&](const std::vector<float>& line, bool closed) {
			state_ = hashed(t.seed, static_cast<uint32_t>(part), static_cast<uint32_t>(runs++)) | 1;
			if (Crown* made = crown(plane, z, line, closed, V, flat, D, driftX, driftY, opened)) made->contact = last ? 0 : t.contact;
			// fine spray, low and fast, from all along: as much as has not flown yet
			state_ = random() ^ hashed(contacts_, static_cast<uint32_t>(now * 1000), kept) | 1;
			const int m = static_cast<int>(line.size() / 2);
			float len = 0;
			for (int i = 0; i + 1 < m + (closed ? 1 : 0); ++i) len += std::hypot(line[2 * ((i + 1) % m)] - line[2 * i], line[2 * ((i + 1) % m) + 1] - line[2 * i + 1]);
			sprays += len * 1.7f * E * (0.55f + 0.75f * flat) * share;
			const int count = spare(static_cast<int>(sprays - t.sprayed));
			for (int q = 0; q < count; ++q) {
				const int i = std::min(static_cast<int>(unit() * (closed ? m : m - 1)), m - 1), j = (i + 1) % m;
				const float f = unit(), ex = line[2 * j] - line[2 * i], ey = line[2 * j + 1] - line[2 * i + 1], l = std::max(std::hypot(ex, ey), 1e-6f);
				const float nx = ey / l, ny = -ex / l, fast = between(0.25f, 1.0f), sp = V * (0.50f + 0.95f * fast * fast) * std::sqrt(std::min(s, 2.0f));
				const float up = mix(1.05f, 0.30f, fast) + 0.18f * normal(), side = 0.26f * normal();
				const float c = std::cos(up), ox = nx * std::cos(side) - ny * std::sin(side), oy = ny * std::cos(side) + nx * std::sin(side);
				drop(plane, line[2 * i] + ex * f + nx, line[2 * i + 1] + ey * f + ny, z + 0.3f, ox * c * sp + driftX * 0.45f, oy * c * sp + driftY * 0.45f, std::max(std::sin(up), 0.05f) * sp, dropSize(0.05f, 0.16f), kClearDrop, age * unit());
			}
			t.sprayed += static_cast<float>(count);
		};
		if (!flies) {
		} else if (opens == n) {
			throwFrom(points, true);
		} else {
			// runs of open water between stretches where more of the body lies
			int start = 0;
			while (open[start]) ++start;
			for (int q = 1; q <= n; ++q) {
				const int i = (start + q) % n;
				if (open[i]) {
					run.push_back(points[2 * i]);
					run.push_back(points[2 * i + 1]);
				}
				if (!open[i] || q == n) {
					if (run.size() >= 6) throwFrom(run, false);
					run.clear();
				}
			}
		}

		if (!last) continue;
		if (settings.hits && amount(V) > 0.08f && thrown.size() < 64)
			thrown.push_back({ plane, cx, cy, std::sqrt(parts[part].area), V, id, (i0 + t.x0) * kSample - 1, (j0 + t.y0) * kSample - 1, (i1 + t.x0) * kSample - 1, (j1 + t.y0) * kSample - 1, opened,
			                   static_cast<float>(std::max(-dz / sum, 0.0)), std::hypot(driftX, driftY) });
		if (!flies) continue;
		// the hole closes and throws a jet; the slower and slimmer the hit, the less
		const float froude = V * V / (settings.gravity * std::max(D, 1.0f));
		const float strong = smooth((froude - 2.0f) / 10.0f) * smooth((D - 5.0f) / 4.0f);
		if (strong > 0.06f && parts[part].area > 0.3f * parts[0].area) jet(plane, z, cx + driftX * 0.05f, cy + driftY * 0.05f, D, V * std::sqrt(strong), driftX, driftY, opened + 1.35 * std::sqrt(D / settings.gravity));
	}
	state_ = kept;
	random();
	if (!last) return;
	t.opened = -1;
	if (t.feet.size() < 4096) t.feet.insert(t.feet.end(), feet.begin(), feet.end());
}

bool Spray::burst(int plane, const Burst& b, double now) {
	const bool flies = settings.strength > 0;
	if (!(flies || settings.hits) || b.amount <= 0 || b.speed <= 0) return false;
	const float share = reach(b.x, b.y, plane < static_cast<int>(planes_.size()) ? planes_[plane] : 0);
	if (share <= 0) return false;
	const uint32_t kept = state_;
	if (b.seed) state_ = b.seed;
	const float z = planes_[plane], a = std::max(b.length * 0.5f, 1.0f), c = std::max(b.width * 0.5f, 1.0f), l = std::max(std::hypot(b.ux, b.uy), 1e-6f), ux = b.ux / l, uy = b.uy / l;
	if (settings.hits && thrown.size() < 64) {
		const float wide = std::hypot(a * ux, c * uy), deep = std::hypot(a * uy, c * ux);
		thrown.push_back({ plane, b.x, b.y, std::sqrt(4 * a * c), b.speed, 0, b.x - wide, b.y - deep, b.x + wide, b.y + deep, now, b.speed, 0 });
	}
	if (!flies) {
		state_ = kept;
		return true;
	}
	std::vector<float> line;
	const int n = std::clamp(static_cast<int>(kPi * (a + c) / kColumn), 10, 256);
	for (int i = 0; i < n; ++i) {
		const float t = kTau * i / n, x = a * std::cos(t), y = c * std::sin(t);
		line.push_back(b.x + ux * x - uy * y);
		line.push_back(b.y + uy * x + ux * y);
	}
	const float D = 4 * kPi * a * c / (kPi * (a + c)), E = amount(b.speed) * settings.strength * b.amount;
	crown(plane, z, line, true, b.speed * std::sqrt(b.amount), b.flat, D, b.vx, b.vy, now);
	const int count = spare(static_cast<int>(kPi * (a + c) * 1.4f * E * share + unit()));
	for (int q = 0; q < count; ++q) {
		const float t = kTau * unit(), nx = ux * std::cos(t) - uy * std::sin(t), ny = uy * std::cos(t) + ux * std::sin(t), up = mix(1.35f, 0.5f, b.flat) + 0.25f * normal(), sp = b.speed * between(0.3f, 1.1f);
		const float r = dropSize(0.05f, 0.20f);
		drop(plane, b.x + nx * a, b.y + ny * c, z + 0.3f, nx * std::cos(up) * sp + b.vx * 0.5f, ny * std::cos(up) * sp + b.vy * 0.5f, std::fabs(std::sin(up)) * sp, r, kClearDrop, 0);
	}
	const float froude = b.speed * b.speed / (settings.gravity * std::max(D, 1.0f)), strong = smooth((froude - 2.0f) / 10.0f);
	if (strong > 0.06f) jet(plane, z, b.x, b.y, D, b.speed * std::sqrt(strong * b.amount), b.vx, b.vy, now + 1.35 * std::sqrt(D / settings.gravity));
	if (b.seed) state_ = kept;
	return true;
}

// Water that rises fast by itself throws its crest off.
void Spray::crest(int plane, float x, float y, float z, float height, float speed, double time, float dt) {
	(void)time;
	if (!settings.bodies || settings.strength <= 0) return;
	const float share = reach(x, y, z);
	const float expect = kCell * kCell * 0.055f * (speed / crestSpeed - 1.0f) * dt * 60.0f * settings.strength * share;
	int n = static_cast<int>(std::min(expect, 6.0f) + unit());
	for (n = spare(n); n > 0; --n) {
		const float up = speed * between(0.9f, 1.8f);
		drop(plane, x + between(-2, 2), y + between(-2, 2), z + height + 0.3f, normal() * up * 0.16f, normal() * up * 0.16f, up, dropSize(0.05f, 0.20f), kClearDrop, 0);
	}
}

// ---------------------------------------------------------------- crowns and jets

// Where the water of a crown is: what left after `share` of the outflow, `a` seconds ago.
namespace {
struct Way {
	float out, up;      // how far it has come across and up, for a column of force 1
	float vOut, vUp;
};
constexpr float kDragCrown = 0.9f;        // 1/s
Way flown(float speed, float slope, float share, float a, float g) {
	// later water leaves slower and steeper
	const float u = speed * (1.0f - 0.74f * std::pow(share, 0.62f)), angle = mix(slope, 1.36f, share);
	const float e = std::exp(-kDragCrown * a), d = (1.0f - e) / kDragCrown;
	return { u * std::cos(angle) * d, u * std::sin(angle) * d - 0.5f * g * a * a, u * std::cos(angle) * e, u * std::sin(angle) * e - g * a };
}
// The hole grows quickly at first: how far its rim has gone out.
float opened(float widen, float age) { return widen * (1.0f - std::exp(-age * 14.0f)); }
// Where a strand has the water that left after `share` of its own stretch of the outflow, `a`
// seconds ago.
template<class Crown, class Strand>
V3 onCrown(const Crown& s, const Strand& q, float share, float a, float g) {
	const float ox = q.nx - q.ny * q.side, oy = q.ny + q.nx * q.side, of = mix(q.from, q.to, share);
	const Way way = flown(s.speed, s.slope, of, a, g);
	const float out = way.out * q.force + opened(s.widen, of * s.emit);
	return { q.x + ox * out + s.driftX * a, q.y + oy * out + s.driftY * a, s.z + way.up * q.force * q.force };
}
// The same for a string of a jet.
template<class Jet, class String>
V3 onJet(const Jet& j, const String& s, float share, float a, float g) {
	const float v = s.speed * (1.0f - 0.86f * std::pow(mix(s.from, s.to, share), 0.75f));
	return { s.x + s.leanX * v * a, s.y + s.leanY * v * a, j.z + v * a - 0.5f * g * a * a };
}
}  // namespace

// The curtain of water that rises along an outline: many separate strands, flat where they leave
// the water, round as they break. Never a closed film: behind a clear thing the renderer shows no
// reflections, so a film over a lake looks like a pane of dark glass, however thin.
Spray::Crown* Spray::crown(int plane, float z, const std::vector<float>& outline, bool closed, float speed, float flat, float size, float driftX, float driftY, double t0) {
	if (crowns_.size() >= static_cast<size_t>(kMostCrowns)) return nullptr;
	const float g = settings.gravity, share = reach(outline[0], outline[1], z);
	if (share < 0.35f) return nullptr;
	// as high as the hit is hard for its size
	const float top = size * std::min(3.0f, 0.60f * std::sqrt(speed * speed / (g * std::max(size, 0.5f)))) * std::sqrt(settings.strength) * vary(0.15f);
	if (top < kLeastCrown) return nullptr;
	const int n = static_cast<int>(outline.size() / 2);
	std::vector<float> at(1, 0.0f);
	for (int i = 0; i + 1 < n + (closed ? 1 : 0); ++i) {
		const int j = (i + 1) % n;
		at.push_back(at.back() + std::hypot(outline[2 * j] - outline[2 * i], outline[2 * j + 1] - outline[2 * i + 1]));
	}
	const float len = at.back();
	size_t used = 0;
	for (const Crown& o : crowns_) used += o.strands.size();
	const int count = std::min(std::clamp(static_cast<int>(len * 1.3f * share), 10, kStrandsMost), kStrandsAll - static_cast<int>(used));
	if (count < 4) return nullptr;
	Crown s;
	s.plane = plane;
	s.t0 = t0;
	s.z = z;
	const uint32_t seed = random();
	const float up = std::sqrt(2 * g * top);
	s.slope = mix(1.13f, 0.80f, flat);
	s.speed = up / std::sin(s.slope);
	s.emit = std::clamp(0.38f * std::sqrt(size / g), 0.03f, 0.14f);
	s.widen = 0.22f * size;
	s.driftX = driftX * 0.45f;
	s.driftY = driftY * 0.45f;
	// points evenly along the outline, rounder than the samples it came from, and the way out
	const int m = std::clamp(static_cast<int>(len / kColumn), 6, 256);
	std::vector<float> px, py, nx, ny, force;
	int seg = 0;
	for (int c = 0; c < m; ++c) {
		const float want = len * c / (closed ? m : m - 1);
		while (seg + 2 < static_cast<int>(at.size()) && at[seg + 1] < want) ++seg;
		const int a = seg % n, b = (seg + 1) % n;
		const float f = std::clamp((want - at[seg]) / std::max(at[seg + 1] - at[seg], 1e-6f), 0.0f, 1.0f);
		px.push_back(mix(outline[2 * a], outline[2 * b], f));
		py.push_back(mix(outline[2 * a + 1], outline[2 * b + 1], f));
	}
	const auto turn = [&](int c) { return closed ? (c + m) % m : std::clamp(c, 0, m - 1); };
	for (int pass = 0; pass < 3; ++pass) {
		const std::vector<float> x(px), y(py);
		for (int c = 0; c < m; ++c) {
			if (!closed && (c == 0 || c == m - 1)) continue;
			px[c] = 0.25f * (x[turn(c - 1)] + 2 * x[c] + x[turn(c + 1)]);
			py[c] = 0.25f * (y[turn(c - 1)] + 2 * y[c] + y[turn(c + 1)]);
		}
	}
	// no two places with the same force, and a side that is a little weaker
	const float r = settings.randomness, lean = kTau * unit(), drift = std::hypot(driftX, driftY);
	const int broad = std::max(2, static_cast<int>(len / 26 + 0.5f)), narrow = std::max(3, static_cast<int>(len / 6.0f + 0.5f));
	for (int c = 0; c < m; ++c) {
		const int a = turn(c - 2), b = turn(c + 2);
		const float ex = px[b] - px[a], ey = py[b] - py[a], l = std::max(std::hypot(ex, ey), 1e-6f), u = static_cast<float>(c) / m;
		nx.push_back(ey / l);
		ny.push_back(-ex / l);
		float f = 1 + (0.24f * r + 0.05f) * (2 * noise(seed, u * broad, 0.5f, closed ? broad : 0) - 1) + (0.22f * r + 0.10f) * (2 * noise(seed + 1, u * narrow, 0.5f, closed ? narrow : 0) - 1);
		f *= 1 + 0.14f * r * std::cos(kTau * u + lean);
		// ahead of the body's way the water is thrown farther
		if (drift > 20) f *= 1 + 0.45f * std::min(drift / (speed + 1), 1.0f) * (nx[c] * driftX + ny[c] * driftY) / drift;
		if (!closed) f *= 0.35f + 0.65f * smooth(std::min(c, m - 1 - c) / 3.0f);
		force.push_back(std::clamp(f, 0.25f, 1.8f));
	}
	for (int i = 0; i < count; ++i) {
		const float place = (i + unit()) / count * (closed ? m : m - 1);
		const int c = std::min(static_cast<int>(place), m - 1), d = turn(c + 1);
		const float f = place - c;
		Strand q;
		q.x = mix(px[c], px[d], f);
		q.y = mix(py[c], py[d], f);
		const float ox = mix(nx[c], nx[d], f), oy = mix(ny[c], ny[d], f), l = std::max(std::hypot(ox, oy), 1e-6f);
		q.nx = ox / l;
		q.ny = oy / l;
		// a stretch of the outflow each: most of them early, high up; long ones low in the wall
		q.from = 0.88f * std::pow(unit(), 1.5f);
		q.to = std::min(q.from + between(0.06f, 0.14f + 0.12f * q.from), 1.0f);
		q.force = mix(force[c], force[d], f) * between(0.80f, 1.0f + 0.32f * unit());
		q.side = 0.22f * normal();
		q.r = 0.05f + 0.13f * unit() * unit();
		q.flat = unit();
		q.seed = random();
		s.strands.push_back(q);
	}
	crowns_.push_back(std::move(s));
	return &crowns_.back();
}

void Spray::jet(int plane, float z, float x, float y, float size, float speed, float vx, float vy, double at) {
	if (jets_.size() >= static_cast<size_t>(kMostJets)) return;
	Jet j;
	j.plane = plane;
	j.t0 = at;
	j.x = x;
	j.y = y;
	j.z = z;
	j.r = std::clamp(0.17f * size, 0.8f, 5.0f) * vary(0.15f);
	j.speed = std::min(0.62f * speed, 430.0f) * std::sqrt(settings.strength) * vary(0.2f);
	j.emit = std::clamp(0.62f * std::sqrt(size / settings.gravity), 0.05f, 0.18f);
	// the hole runs along the body's path, so the jet leans back up it, and a little anywhere
	const float l = std::sqrt(vx * vx + vy * vy + speed * speed) + 1;
	j.leanX = -0.55f * vx / l + 0.10f * normal() * settings.randomness;
	j.leanY = -0.55f * vy / l + 0.10f * normal() * settings.randomness;
	if (j.speed < 60) return;
	// A rough column of short strings: each is a stretch of the water that comes up, the first of it
	// fast and thin, the later slow and thick; no two lean alike, so it comes apart as it rises.
	const int count = std::clamp(static_cast<int>(16 + 11.0f * j.r), 20, 64);
	for (int i = 0; i < count; ++i) {
		const float place = (i + unit()) / count, a = kTau * unit(), away = std::sqrt(unit());
		Jet::String q {};
		q.from = 0.92f * place;
		q.to = std::min(q.from + between(0.10f, 0.26f), 1.0f);
		q.x = j.x + std::cos(a) * away * j.r;
		q.y = j.y + std::sin(a) * away * j.r;
		q.speed = j.speed * between(0.72f, 1.08f);
		const float lean = between(0.04f, 0.30f) * away;
		q.leanX = j.leanX + std::cos(a) * lean + 0.06f * normal();
		q.leanY = j.leanY + std::sin(a) * lean + 0.06f * normal();
		q.r = std::clamp((0.07f + 0.045f * j.r) * between(0.7f, 1.3f) * (0.6f + 0.9f * place), 0.06f, 0.32f);
		q.flat = 0.6f * unit();
		q.seed = random();
		j.strings.push_back(q);
	}
	jets_.push_back(std::move(j));
}

void Spray::stepCrown(Crown& s, double now) {
	const float age = static_cast<float>(now - s.t0), g = settings.gravity;
	if (s.contact) return;  // (it is made anew with the next step)
	int left = spare(400);
	for (size_t i = 0; i < s.strands.size();) {
		Strand& q = s.strands[i];
		breakUp(s.plane, s.z, q.r, q.flat, (q.to - q.from) * s.emit, age - q.from * s.emit, q.broken, left, [&](float share, float a) { return onCrown(s, q, share, a, g); });
		if (q.broken < 1.0f) {
			++i;
			continue;
		}
		s.strands[i] = s.strands.back();
		s.strands.pop_back();
	}
}

// The part of a string that is old enough to have pinched off goes on as drops, one for every
// kBeadEvery radii, with as much water in them, from where they are and with their speed.
template<class Place>
void Spray::breakUp(int plane, float level, float r, float flat, float emit, float age, float& broken, int& left, const Place& place) {
	const float to = std::clamp((age - holds(r, flat)) / emit, 0.0f, 1.0f);
	if (to <= broken) return;
	const V3 a = place(broken, age - broken * emit), b = place(to, age - to * emit);
	const float long_ = length(a - b), every = std::max(kBeadEvery * r, 1.1f), want = long_ / every;
	const int count = std::min(left, static_cast<int>(want + unit()));
	for (int i = 0; i < count; ++i) {
		const float share = mix(broken, to, (i + unit()) / count), old = std::max(age - share * emit, 0.004f);
		const V3 at = place(share, old), before = place(share, old - 0.004f), v = (at - before) * 250.0f;
		if (at.z < level + 0.5f) continue;
		const float size = std::min(r * std::cbrt(0.75f * every / r) * between(0.7f, 1.15f), kThickest);
		drop(plane, at.x, at.y, at.z, v.x + normal() * 7, v.y + normal() * 7, v.z + normal() * 7, size, kClearDrop, 0);
		--left;
	}
	broken = to;
}

// ---------------------------------------------------------------- flight

void Spray::advance(double now, const Sim& sim, const Eye& eye) {
	eye_ = eye;
	const float dt = now_ < 0 ? 0.0f : static_cast<float>(std::clamp(now - now_, 0.0, 0.1));
	now_ = now;
	const float g = settings.gravity;
	for (size_t i = 0; i < drops_.size();) {
		Drop& d = drops_[i];
		// one that was made late has some of its way behind it
		float left = dt;
		if (d.age < 0) {
			left = -d.age;
			d.age = 0;
		}
		d.age += left;
		bool gone = d.age > kLongestLife;
		while (left > 0 && !gone) {
			const float h = std::min(left, 0.02f);
			left -= h;
			const float speed = std::sqrt(d.vx * d.vx + d.vy * d.vy + d.vz * d.vz), k = 1.0f / (1.0f + kDragDrop / d.r * speed * h);
			d.vx *= k;
			d.vy *= k;
			d.vz = (d.vz - g * h) * k;
			d.x += d.vx * h;
			d.y += d.vy * h;
			d.z += d.vz * h;
			if (d.vz >= 0) continue;
			const float rest = planes_[d.plane];
			if (d.z > rest + 14) continue;
			if (!sim.wet(d.plane, d.x, d.y)) {
				gone = d.z < rest - 4;  // beside the water: under its floor
				continue;
			}
			const float level = rest + sim.heightAt(d.plane, d.x, d.y);
			if (d.z > level) continue;
			gone = true;
			if (d.kind != kWhiteDrop || d.r > 0.12f) landings.push_back({ d.plane, d.x, d.y, rest, d.r, -d.vz });
			++landed[d.r < 0.10f ? 0 : (d.r < 0.18f ? 1 : 2)];
		}
		if (gone) {
			drops_[i] = drops_.back();
			drops_.pop_back();
		} else {
			++i;
		}
	}
	for (size_t i = 0; i < crowns_.size();) {
		Crown& s = crowns_[i];
		const float age = static_cast<float>(now - s.t0);
		stepCrown(s, now);
		if (s.strands.empty() || age > s.emit + 1.5f || age < -1) {
			std::swap(crowns_[i], crowns_.back());
			crowns_.pop_back();
		} else {
			++i;
		}
	}
	for (size_t i = 0; i < jets_.size();) {
		Jet& j = jets_[i];
		const float age = static_cast<float>(now - j.t0);
		if (age >= 0 && !j.thrown) {
			j.thrown = true;
			// not out of a body that still lies there
			for (const auto& kv : tracks_)
				if (kv.second.seen > now - 0.2 && kv.second.pierces(j.x, j.y)) j.speed *= 0.35f;
			const float share = reach(j.x, j.y, j.z);
			const int count = spare(static_cast<int>((16 + 60 * j.r) * amount(j.speed * 1.5f) * share));
			for (int q = 0; q < count; ++q) {
				// (few of them go as high as the column)
				const float chance = unit(), f = 0.20f + 0.75f * chance * std::sqrt(chance), up = j.speed * f, wide = (0.10f + 0.16f * (1 - f)) * up;
				const float r = dropSize(0.06f, 0.23f);
				drop(j.plane, j.x + normal() * j.r * 0.9f, j.y + normal() * j.r * 0.9f, j.z + 0.5f, j.leanX * up + normal() * wide, j.leanY * up + normal() * wide, up, r, kClearDrop, age * unit());
			}
		}
		for (size_t k = 0; k < j.strings.size();) {
			Jet::String& q = j.strings[k];
			int left = spare(200);
			breakUp(j.plane, j.z, q.r, q.flat, (q.to - q.from) * j.emit, age - q.from * j.emit, q.broken, left, [&](float share, float a) { return onJet(j, q, share, a, g); });
			if (q.broken < 1.0f) {
				++k;
				continue;
			}
			j.strings[k] = j.strings.back();
			j.strings.pop_back();
		}
		if (j.speed < 45 || age > j.emit + 0.5f) {
			std::swap(jets_[i], jets_.back());
			jets_.pop_back();
		} else {
			++i;
		}
	}
	for (auto it = tracks_.begin(); it != tracks_.end();) {
		auto& feet = it->second.feet;
		feet.erase(std::remove_if(feet.begin(), feet.end(), [now](const Track::Foot& f) { return f.until < now; }), feet.end());
		it = it->second.seen < now - 1.0 ? tracks_.erase(it) : std::next(it);
	}
}

// ---------------------------------------------------------------- meshes

namespace {

// A string of water, `age` old, that leaves its foot for `emit` seconds: rings from its tip (what
// is `broken` off already is drops) to its foot, each where place(share, its own age) says. Flat
// (0 to 1) across `wide` where it is young, round where it is about to break; a small knob at its
// tip; it swells and thins the more the nearer it is to pinching off.
template<class Place>
void tube(SprayMesh& out, float age, float since, float emit, float broken, float radius, float flat, V3 wide, uint32_t seed, float level, const Eye& eye, const Place& place) {
	constexpr int kRings = 6, kAround = 6;
	const float end = std::min(age / emit, 1.0f);
	if (age <= 0.004f || end <= broken + 1e-3f) return;
	V3 at[kRings], back[kRings];
	float r[kRings], across[kRings];
	const auto chance = [seed](int a, int b) { return (hashed(seed, static_cast<uint32_t>(a), static_cast<uint32_t>(b)) >> 8) * (1.0f / 16777216.0f); };
	const float turnX = kTau * chance(1, 1), turnY = kTau * chance(2, 1), beads = kTau * chance(3, 1), held = holds(radius, flat);
	for (int i = 0; i < kRings; ++i) {
		const float share = mix(broken, end, static_cast<float>(i) / (kRings - 1)), a = std::max(age - share * emit, 0.0f);
		at[i] = place(share, a);
		back[i] = place(share, std::max(a - since, 0.0f)) - at[i];
		// no string is straight
		const float free = std::min(0.012f * std::max(at[i].z - level, 0.0f) + 0.04f, 0.35f);  // (more, and its six rings make corners)
		at[i] = at[i] + V3 { free * std::sin(share * 5.5f + turnX), free * std::sin(share * 4.3f + turnY), 0.6f * free * std::sin(share * 6.7f + beads) };
		const float ripe = std::min(a / held, 1.0f);
		// (none right before the eye)
		const float shown = beforeEye(length(at[i] - V3 { eye.x, eye.y, eye.z }));
		r[i] = at[i].z < level - 1.5f ? 0.0f : shown * radius * (0.62f + 0.55f * share + (i == 0 ? 0.55f : 0.0f)) * (1.0f + 0.55f * ripe * ripe * std::cos(i * 2.3f + beads));
		across[i] = 1.0f + 1.5f * flat * (1.0f - ripe * ripe);
	}
	static const struct Round {
		float cosine[2][kAround], sine[2][kAround];
		Round() {
			for (int h = 0; h < 2; ++h)
				for (int q = 0; q < kAround; ++q) {
					cosine[h][q] = std::cos(kTau * (q + 0.5f * h) / kAround);
					sine[h][q] = std::sin(kTau * (q + 0.5f * h) / kAround);
				}
		}
	} round;
	const auto piece = [&](int from, int to) {
		const int rings = to - from + 1, count = rings * kAround;
		const uint32_t base = static_cast<uint32_t>(out.vertices.size());
		const V3 axis = unitOf(at[std::max(from - 1, 0)] - at[std::min(to + 1, kRings - 1)], { 0, 0, 1 });
		const V3 side = unitOf(wide - axis * dot(wide, axis), unitOf(cross(axis, { 0.3f, 0.9f, 0.1f }), { 1, 0, 0 })), other = cross(axis, side);
		MeshVertex* o = out.vertices.grow(count + 2);
		const V3 tip = at[from] + axis * (r[from] * 1.1f), foot = at[to] - axis * (r[to] * 1.1f);
		*o++ = vertex(tip, axis, tip + back[from], 0xFFFFFFFFu);
		for (int i = from; i <= to; ++i) {
			const float above = i > from ? r[i - 1] : r[i] * 0.5f, below = i < to ? r[i + 1] : r[i] * 0.5f;
			const float slope = (below - above) / (length(at[std::max(i - 1, from)] - at[std::min(i + 1, to)]) + r[i]);
			const float k = across[i], thin = 1.0f / k;
			for (int q = 0; q < kAround; ++q) {
				const float c = round.cosine[i & 1][q], e = round.sine[i & 1][q], rough = r[i] * (0.85f + 0.30f * chance(q + 8, i + 4));
				const V3 p = at[i] + side * (c * k * rough) + other * (e * thin * rough);
				const V3 n = side * (c * thin) + other * (e * k) + axis * slope;
				*o++ = vertex(p, unitOf(n, side), p + back[i], 0xFFFFFFFFu);
			}
		}
		*o = vertex(foot, axis * -1.0f, foot + back[to], 0xFFFFFFFFu);
		const uint32_t last = base + 1 + static_cast<uint32_t>(count);
		uint32_t* x = out.indices.grow(6 * static_cast<size_t>(count));
		const auto v = [&](int i, int q) { return base + 1 + static_cast<uint32_t>((i - from) * kAround + q % kAround); };
		const auto tri = [&](uint32_t a, uint32_t b, uint32_t c) {
			*x++ = a;
			*x++ = b;
			*x++ = c;
		};
		for (int q = 0; q < kAround; ++q) {
			tri(base, v(from, q + 1), v(from, q));
			tri(last, v(to, q), v(to, q + 1));
			for (int i = from; i < to; ++i) {
				tri(v(i, q), v(i, q + 1), v(i + 1, q + 1));
				tri(v(i, q), v(i + 1, q + 1), v(i + 1, q));
			}
		}
	};
	int start = -1;
	for (int i = 0; i <= kRings; ++i) {
		const bool there = i < kRings && r[i] > 0;
		if (there && start < 0) start = i;
		if (!there && start >= 0) {
			piece(start, i - 1);
			start = -1;
		}
	}
}

}  // namespace

void Spray::build(SprayMesh& clear, SprayMesh& white) {
	clear.clear();
	white.clear();
	BeadBudget fine;
	for (Drop& d : drops_) {
		const float dx = d.x - eye_.x, dy = d.y - eye_.y, dz = d.z - eye_.z, distance = std::sqrt(dx * dx + dy * dy + dz * dz);
		const float speed = std::sqrt(d.vx * d.vx + d.vy * d.vy + d.vz * d.vz), r = dropRadius(d.r, distance);
		if (r > 0) {
			const float at[3] = { d.x, d.y, d.z }, way[3] = { d.vx, d.vy, d.vz }, before[3] = { d.shown ? d.px : d.x, d.shown ? d.py : d.y, d.shown ? d.pz : d.z };
			// farther away a fast one is only a little longer along its way, or it looks like a tear of glass
			const DropLook look = dropLook(r, speed, distance, std::min(1.0f + speed * 0.0011f / std::max(r, 0.10f) * 0.35f, d.kind == kWhiteDrop ? 2.0f : 1.35f));
			const float size = r / std::max(distance, 1.0f) * kDropPixels;
			// (one that comes near turns clear: a white ball is no water)
			const float stretch = look.stretch;
			SprayMesh& out = d.kind == kWhiteDrop || look.spark || (d.bright && size < kSpark) ? white : clear;
			for (int q = 0; q < d.cluster && size > 0.8f; ++q) {
				// (they drift apart as they fly)
				const uint32_t h = hashed(d.seed, static_cast<uint32_t>(q), 77);
				const float wide = 0.5f + 5.5f * std::min(d.age, 0.8f), off[3] = { ((h & 1023) / 1023.0f - 0.5f) * wide, ((h >> 10 & 1023) / 1023.0f - 0.5f) * wide, ((h >> 20 & 1023) / 1023.0f - 0.5f) * wide };
				const float there[3] = { at[0] + off[0], at[1] + off[1], at[2] + off[2] }, was[3] = { before[0] + off[0], before[1] + off[1], before[2] + off[2] };
				bead(out, fine.shapes.speck, there, was, way, r * (0.55f + (h >> 30) * 0.12f), stretch, 0xFFFFFFFFu);
			}
			bead(out, beadFor(size, fine), at, before, way, r, stretch, 0xFFFFFFFFu);
		}
		d.px = d.x;
		d.py = d.y;
		d.pz = d.z;
		d.shown = true;
	}
	const float since = drawn_ < 0 ? 0.0f : static_cast<float>(std::clamp(now_ - drawn_, 0.0, 0.1)), g = settings.gravity;
	for (const Crown& s : crowns_) {
		const float age = static_cast<float>(now_ - s.t0);
		for (const Strand& q : s.strands)
			tube(clear, age - q.from * s.emit, since, (q.to - q.from) * s.emit, q.broken, q.r, q.flat, { -q.ny, q.nx, 0 }, q.seed, s.z, eye_, [&](float share, float a) { return onCrown(s, q, share, a, g); });
	}
	for (const Jet& j : jets_)
		for (const Jet::String& s : j.strings)
			tube(clear, static_cast<float>(now_ - j.t0) - s.from * j.emit, since, (s.to - s.from) * j.emit, s.broken, s.r, s.flat, { s.leanY + 0.01f, -s.leanX, 0 }, s.seed, j.z, eye_, [&](float share, float a) { return onJet(j, s, share, a, g); });
	drawn_ = now_;
}

}  // namespace wave
