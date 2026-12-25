// RTX Water: how the water runs along the surface (see swirl.h).

#include "swirl.h"

#include <algorithm>
#include <cmath>

namespace wave {
namespace {

constexpr float kLeastSpeed = 22.0f;       // units/s: a limb slower than this sheds nothing
constexpr float kSpin = 0.068f;            // of an eddy: this times the limb's speed and width
constexpr float kKept = 0.088f;            // of the limb's speed: how fast an eddy follows it
constexpr float kLife = 2.4f;              // s
constexpr float kWiden = 26.0f;            // units^2/s
constexpr float kLeastWidth = 3.0f, kMostWidth = 40.0f;

float strength(float age, float life) {
	const float t = age / life;
	return t >= 1 ? 0.0f : (1 - t) * (1 - t);
}

}  // namespace

void Swirls::clear() {
	points_.clear();
	trails_.clear();
	now_ = -1;
}

void Swirls::add(const Point& p) {
	if (points_.size() < static_cast<size_t>(kMost)) {
		points_.push_back(p);
		return;
	}
	// the one nearest to its end makes room
	auto old = std::max_element(points_.begin(), points_.end(), [](const Point& a, const Point& b) { return a.age / a.life < b.age / b.life; });
	*old = p;
}

void Swirls::body(const BodyStep& s) {
	if (!s.part || s.parts <= 0 || s.dt <= 0) return;
	struct Seen {
		int part, count;
		float x, y;
	};
	static thread_local std::vector<Seen> seen;
	static thread_local std::vector<int> at;
	seen.clear();
	at.assign(static_cast<size_t>(s.parts), -1);
	const auto each = [&](auto&& what) {
		for (int j = 0; j < s.h; ++j)
			for (int i = 0; i < s.w; ++i) {
				const int p = s.part[static_cast<size_t>(j) * s.w + i];
				if (p >= 0) what(std::min(p, s.parts - 1), s.x0 + i * kSample, s.y0 + j * kSample);
			}
	};
	each([&](int p, float x, float y) {
		if (at[p] < 0) {
			at[p] = static_cast<int>(seen.size());
			seen.push_back({ p, 0, 0, 0 });
		}
		Seen& q = seen[at[p]];
		++q.count;
		q.x += x;
		q.y += y;
	});
	struct Moves {
		float x, y, ux, uy, v, side0, side1, back;
	};
	static thread_local std::vector<Moves> moves;
	moves.assign(seen.size(), Moves {});
	bool any = false;
	for (size_t k = 0; k < seen.size(); ++k) {
		const Seen& q = seen[k];
		Moves& m = moves[k];
		m.x = q.x / q.count;
		m.y = q.y / q.count;
		m.side0 = m.back = 1e9f;
		m.side1 = -1e9f;
		if (q.count < 3) continue;
		// how the part moves across the water there
		const Mat34 &a = s.then[q.part], &b = s.now[q.part];
		const float d[3] = { m.x - b.m[0][3], m.y - b.m[1][3], s.z - b.m[2][3] };
		float l[3], v[2];
		for (int c = 0; c < 3; ++c) {
			const float size2 = b.m[0][c] * b.m[0][c] + b.m[1][c] * b.m[1][c] + b.m[2][c] * b.m[2][c];
			l[c] = (b.m[0][c] * d[0] + b.m[1][c] * d[1] + b.m[2][c] * d[2]) / std::max(size2, 1e-6f);
		}
		for (int r = 0; r < 2; ++r) {
			v[r] = b.m[r][3] - a.m[r][3];
			for (int c = 0; c < 3; ++c) v[r] += (b.m[r][c] - a.m[r][c]) * l[c];
			v[r] /= s.dt;
		}
		const float speed = std::sqrt(v[0] * v[0] + v[1] * v[1]);
		if (!(speed > kLeastSpeed) || speed > 1500) continue;
		m.v = speed;
		m.ux = v[0] / speed;
		m.uy = v[1] / speed;
		any = true;
	}
	if (!any) return;
	each([&](int p, float x, float y) {
		Moves& m = moves[at[p]];
		if (m.v <= 0) return;
		const float along = (x - m.x) * m.ux + (y - m.y) * m.uy, side = (y - m.y) * m.ux - (x - m.x) * m.uy;
		m.side0 = std::min(m.side0, side);
		m.side1 = std::max(m.side1, side);
		m.back = std::min(m.back, along);
	});
	for (size_t k = 0; k < seen.size(); ++k) {
		const Moves& m = moves[k];
		if (m.v <= 0) continue;
		const float width = std::clamp(m.side1 - m.side0 + kSample, kLeastWidth, kMostWidth);
		Trail& t = trails_[static_cast<int64_t>(s.id) << 20 | seen[k].part];
		if (t.seen < s.time - 0.4) {
			t.x = m.x;
			t.y = m.y;
		}
		t.seen = s.time;
		if (std::hypot(m.x - t.x, m.y - t.y) < width * 1.1f + 2.0f) continue;
		t.x = m.x;
		t.y = m.y;
		t.left = !t.left;
		const float side = (t.left ? 0.42f : -0.42f) * width, back = m.back - 1.0f;
		Point p {};
		p.plane = s.plane;
		p.x = m.x + m.ux * back - m.uy * side;
		p.y = m.y + m.uy * back + m.ux * side;
		// (counter-clockwise on the left: the stream between the two rows follows the limb)
		p.spin = (t.left ? kSpin : -kSpin) * m.v * width;
		p.core = width * width * 0.12f + 4.0f;
		p.drift[0] = kKept * m.ux * m.v;
		p.drift[1] = kKept * m.uy * m.v;
		p.life = kLife;
		add(p);
	}
}

void Swirls::burst(int plane, float x, float y, float size, float push) {
	Point p {};
	p.plane = plane;
	p.x = x;
	p.y = y;
	p.push = push * (1.0f / 6.2831853f);
	p.core = size * size * 0.25f + 9.0f;
	p.life = 0.80f;
	add(p);
}

void Swirls::advance(double now) {
	const float dt = now_ < 0 ? 0.0f : static_cast<float>(std::clamp(now - now_, 0.0, 0.1));
	now_ = now;
	for (auto it = trails_.begin(); it != trails_.end();) it = it->second.seen < now - 1.0 ? trails_.erase(it) : std::next(it);
	if (points_.empty()) return;
	for (Point& p : points_) {
		p.age += dt;
		p.core += kWiden * dt;
	}
	points_.erase(std::remove_if(points_.begin(), points_.end(), [](const Point& p) { return p.age >= p.life; }), points_.end());
	std::vector<std::pair<float, float>> ways(points_.size());
	for (size_t i = 0; i < points_.size(); ++i) {
		const Point& p = points_[i];
		const float own = std::exp(-1.4f * p.age);
		float vx = p.drift[0] * own, vy = p.drift[1] * own;
		for (size_t j = 0; j < points_.size(); ++j) {
			const Point& q = points_[j];
			if (i == j || q.plane != p.plane) continue;
			const float dx = p.x - q.x, dy = p.y - q.y, d2 = dx * dx + dy * dy;
			if (d2 > kReach * kReach) continue;
			const float f = strength(q.age, q.life) / (d2 + q.core);
			vx += (q.push * dx - q.spin * dy) * f;
			vy += (q.push * dy + q.spin * dx) * f;
		}
		ways[i] = { std::clamp(vx, -300.0f, 300.0f), std::clamp(vy, -300.0f, 300.0f) };
	}
	for (size_t i = 0; i < points_.size(); ++i) {
		points_[i].x += ways[i].first * dt;
		points_[i].y += ways[i].second * dt;
	}
}

bool Swirls::reaches(int plane, float x0, float y0) const {
	for (const Point& p : points_) {
		if (p.plane != plane) continue;
		const float dx = std::max({ x0 - p.x, 0.0f, p.x - x0 - kTile }), dy = std::max({ y0 - p.y, 0.0f, p.y - y0 - kTile });
		if (dx * dx + dy * dy < kReach * kReach) return true;
	}
	return false;
}

void Swirls::sample(int plane, float x0, float y0, float* out) const {
	float vx[kN * kN] = {}, vy[kN * kN] = {};
	for (const Point& p : points_) {
		if (p.plane != plane) continue;
		const float ex = std::max({ x0 - p.x, 0.0f, p.x - x0 - kTile }), ey = std::max({ y0 - p.y, 0.0f, p.y - y0 - kTile });
		if (ex * ex + ey * ey >= kReach * kReach) continue;
		const float s = strength(p.age, p.life), spin = p.spin * s, push = p.push * s;
		constexpr float inv = 1.0f / (kReach * kReach);
		for (int j = 0; j < kN; ++j) {
			const float dy = y0 + j * kCell - p.y;
			float *ox = vx + j * kN, *oy = vy + j * kN;
			for (int i = 0; i < kN; ++i) {
				const float dx = x0 + i * kCell - p.x, d2 = dx * dx + dy * dy;
				// (to nothing at its reach, so that no tile's border shows)
				const float w = std::max(1.0f - d2 * inv, 0.0f), f = w * w / (d2 + p.core);
				ox[i] += (push * dx - spin * dy) * f;
				oy[i] += (push * dy + spin * dx) * f;
			}
		}
	}
	for (int k = 0; k < kN * kN; ++k) {
		out[2 * k] = vx[k];
		out[2 * k + 1] = vy[k];
	}
}

}  // namespace wave
