#pragma once
// A small map for blood's tests and pictures: solid boxes, and what the add-on's Lua does with the simulation's questions (nlfluid/blood.lua).
#include "blood.h"

#include <algorithm>
#include <vector>

namespace nl::fluid::blood::test {

struct Box {
  Vec lo, hi;
  std::uint32_t thing = 0;
};
struct Trace {
  bool hit = false, solid = false;  // solid: it began in one
  float share = 1;
  Vec normal, at;
  std::uint32_t thing = 0;
};
struct Room {
  std::vector<Box> boxes;
  unsigned traces = 0;
  std::vector<Landing> drops, runs;  // what came down, and the runs that ended, as Lua would leave marks for them

  Trace trace(Vec from, Vec to) {
    ++traces;
    Trace out;
    const Vec d = to - from;
    for (const auto& b : boxes) {
      float in = -1e9f, away = 1e9f;
      Vec n;
      bool past = false;
      const float f[3] = {from.x, from.y, from.z}, g[3] = {d.x, d.y, d.z}, lo[3] = {b.lo.x, b.lo.y, b.lo.z}, hi[3] = {b.hi.x, b.hi.y, b.hi.z};
      for (int k = 0; k < 3 && !past; ++k) {
        if (std::abs(g[k]) < 1e-9f) {
          past = f[k] <= lo[k] || f[k] >= hi[k];
          continue;
        }
        float a = (lo[k] - f[k]) / g[k], c = (hi[k] - f[k]) / g[k];
        const float sign = a <= c ? -1.f : 1.f;
        if (a > c) std::swap(a, c);
        if (a > in) in = a, n = {k == 0 ? sign : 0, k == 1 ? sign : 0, k == 2 ? sign : 0};
        away = std::min(away, c);
      }
      if (past || in >= away || away <= 0 || in >= 1) continue;
      if (in < 0) {
        out.hit = out.solid = true;
        out.share = 0;
        out.at = from;
        out.thing = b.thing;
        return out;
      }
      if (in < out.share) out = {true, false, in, n, from + d * in, b.thing};
    }
    return out;
  }

  // What a drop comes down on, as the add-on looks for it.
  Trace under(const Landing& l) {
    const Vec v = l.velocity;
    const Trace t = trace(l.at - v * l.since, l.at + v * (3 / std::max(-v.dot(l.normal), 60.f)));
    return t.solid ? trace(l.at + l.normal * 2, l.at - l.normal * 3) : t;
  }

  // One picture, as the add-on does it.
  void picture(Blood& blood, float seconds, unsigned most = 40) {
    blood.step(seconds);
    serve(blood, most);
  }
  void serve(Blood& blood, unsigned most = 40) {
    for (unsigned i = 0; i < blood.landings(); ++i) {
      const Landing l = blood.landing(i);
      if (l.kind == Landing::Run) {
        runs.push_back(l);
        continue;
      }
      const Trace t = under(l);
      if (!t.hit || t.solid) {
        blood.missed(i);
        continue;
      }
      drops.push_back(l);
      drops.back().at = t.at;
      drops.back().normal = t.normal;
      blood.landed(i, t.at, t.normal, t.thing, true);
    }
    const unsigned asks = blood.plan(most);
    for (unsigned i = 0; i < asks; ++i) {
      const Trace t = trace(blood.ask(i).from, blood.ask(i).to);
      blood.answer(i, t.solid ? -1 : t.share, t.normal);
    }
  }
};

}  // namespace nl::fluid::blood::test
