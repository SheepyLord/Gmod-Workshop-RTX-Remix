// Liquid blood for Lua: functions in the module's table, all of them named Blood... (README.md; the add-on's nlfluid/blood.lua calls them).
//
// The work is done beside the game (blood_flow.h). Numbers go in and out, one after the other, so that a picture makes no garbage. A function that does not get what it needs answers false and why, and
// raises no Lua error. Nothing of the simulation is held while a string or a table is pushed, for that may run Lua (ADR 0454).
#include "blood_lua.h"

#include "blood_flow.h"

#include <GarrysMod/Lua/Interface.h>

#include <cmath>
#include <new>
#include <system_error>
#include <utility>

namespace {

using GarrysMod::Lua::ILuaBase;
namespace Type = GarrysMod::Lua::Type;
using namespace nl::fluid::blood;

Flow* made = nullptr;       // with the first blood. Given back in close_blood alone: at the end of the process its thread is gone already
ILuaBase* owner = nullptr;

// Why a call did nothing. Only texts that stand in this file: no memory goes with them.
struct Refused {
  const char* why;
};
void need(bool fine, const char* why) {
  if (!fine) throw Refused{why};
}
double number(ILuaBase* l, int index, double low, double high) {
  need(l->IsType(index, Type::Number), "expected a number");
  const double n = l->GetNumber(index);
  need(std::isfinite(n) && n >= low && n <= high, "a number is out of its range");
  return n;
}
unsigned whole(ILuaBase* l, int index, double low, double high) {
  const double n = number(l, index, low, high);
  need(n == std::floor(n), "expected a whole number");
  return static_cast<unsigned>(n);
}
float real(ILuaBase* l, int index, double low, double high) { return static_cast<float>(number(l, index, low, high)); }
Vec vector(ILuaBase* l, int first, double most) { return {real(l, first, -most, most), real(l, first + 1, -most, most), real(l, first + 2, -most, most)}; }
Vec place(ILuaBase* l, int first) { return vector(l, first, kMostCoordinate); }
void push(ILuaBase* l, Vec v) {
  l->PushNumber(v.x);
  l->PushNumber(v.y);
  l->PushNumber(v.z);
}
Flow& flow() {
  if (!made) made = new Flow;
  return *made;
}

template <class F>
int guarded(ILuaBase* l, F&& run) {
  const int top = l->Top();
  const char* why = nullptr;
  try {
    if (l == owner) return run();
    why = "RTXFluidNative is the client's";
  } catch (const Refused& r) {
    why = r.why;
  } catch (const std::bad_alloc&) {
    why = "no memory";
  } catch (const std::system_error&) {
    why = "no thread";
  }
  if (l->Top() > top) l->Pop(l->Top() - top);
  l->PushBool(false);
  l->PushString(why);
  return 2;
}
int fine(ILuaBase* l) {
  l->PushBool(true);
  return 1;
}

// Whether the renderer can show it: true, or false and why not.
LUA_FUNCTION_STATIC(BloodOpen) {
  return guarded(LUA, [&] {
    const char* why = "the path tracer cannot show it";
    const bool can = flow().open(why);
    need(can, why);
    return fine(LUA);
  });
}
// (number, r, g, b): thin blood of that number has this colour, linear light. Drops in the air change with it.
LUA_FUNCTION_STATIC(BloodColour) {
  return guarded(LUA, [&] {
    const auto which = whole(LUA, 1, 0, kMostColours - 1);
    need(flow().colour(which, {real(LUA, 2, 0, 1), real(LUA, 3, 0, 1), real(LUA, 4, 0, 1)}), "the colour queue is full");
    return fine(LUA);
  });
}
// (rough, deep, through): how wet blood looks, for whoever tunes it (blood_view.h).
LUA_FUNCTION_STATIC(BloodStyle) {
  return guarded(LUA, [&] {
    flow().style(real(LUA, 1, 0, 1), real(LUA, 2, 0, 1.5), real(LUA, 3, 0, 1.5));
    return fine(LUA);
  });
}
// (x, y, z, wayX, wayY, wayZ, gain, drops, colour, seed) -> how many drops it made; 0: there is no room.
LUA_FUNCTION_STATIC(BloodHit) {
  return guarded(LUA, [&] {
    Hit h;
    h.at = place(LUA, 1);
    h.way = vector(LUA, 4, 1.01);
    h.gain = real(LUA, 7, 0, 100);
    h.drops = whole(LUA, 8, 0, kMostDrops);
    h.colour = static_cast<std::uint8_t>(whole(LUA, 9, 0, kMostColours - 1));
    h.seed = whole(LUA, 10, 0, 4294967295.0);
    LUA->PushNumber(flow().hit(h));
    return 1;
  });
}
// (x, y, z, velocityX, velocityY, velocityZ, radius, colour) -> boolean: one drop.
LUA_FUNCTION_STATIC(BloodDrop) {
  return guarded(LUA, [&] {
    const Vec at = place(LUA, 1), velocity = vector(LUA, 4, 1e5);
    const float radius = real(LUA, 7, .01, 2);
    LUA->PushBool(flow().fling(at, velocity, radius, static_cast<std::uint8_t>(whole(LUA, 8, 0, kMostColours - 1))));
    return 1;
  });
}
// (id, x, y, z, wayX, wayY, wayZ, strength, seconds, beat, colour, seed) -> boolean: a hit that goes on. Told again under its id it goes on from there.
LUA_FUNCTION_STATIC(BloodStream) {
  return guarded(LUA, [&] {
    const auto id = whole(LUA, 1, 1, 4294967295.0);
    Stream s;
    s.at = place(LUA, 2);
    s.way = vector(LUA, 5, 1.01);
    s.strength = real(LUA, 8, 0, 2);
    s.seconds = real(LUA, 9, 0, 600);
    s.beat = real(LUA, 10, 0, 20);
    s.colour = static_cast<std::uint8_t>(whole(LUA, 11, 0, kMostColours - 1));
    s.seed = whole(LUA, 12, 0, 4294967295.0);
    LUA->PushBool(flow().stream(id, s));
    return 1;
  });
}
LUA_FUNCTION_STATIC(BloodEnd) {
  return guarded(LUA, [&] {
    flow().end(whole(LUA, 1, 1, 4294967295.0));
    return fine(LUA);
  });
}
// () -> what the picture before left: whether another one is wanted, how many landings and questions there are, and in how many seconds something will stir if no
// other is wanted. The fifth result is a bit per live colour slot. Earlier Lua uses only the first four.
LUA_FUNCTION_STATIC(BloodStep) {
  return guarded(LUA, [&] {
    const auto& r = flow().report();
    LUA->PushBool(r.busy);
    LUA->PushNumber(static_cast<double>(r.landings.size()));
    LUA->PushNumber(static_cast<double>(r.asks.size()));
    LUA->PushNumber(r.rests);
    LUA->PushNumber(static_cast<double>(r.colours));
    return 5;
  });
}
// (seconds, eyeX, eyeY, eyeZ, pixels, asks): the next picture, beside the game. pixels: how many a unit takes one unit away; asks: how many questions it may have.
LUA_FUNCTION_STATIC(BloodGo) {
  return guarded(LUA, [&] {
    const float seconds = real(LUA, 1, 0, 1e6);
    Look look;
    look.eye = place(LUA, 2);
    look.pixels = real(LUA, 5, 1, 1e6);
    flow().go(seconds, look, whole(LUA, 6, 0, 256));
    return fine(LUA);
  });
}
// (i) -> from where and to where: six numbers.
LUA_FUNCTION_STATIC(BloodAsk) {
  return guarded(LUA, [&] {
    const auto& asks = flow().report().asks;
    const auto i = whole(LUA, 1, 1, 65535);
    need(i <= asks.size(), "there is no such question");
    const Ask a = asks[i - 1];
    push(LUA, a.from);
    push(LUA, a.to);
    return 6;
  });
}
// (i, share, normalX, normalY, normalZ): how much of that way is free, 1 all of it, less than 0 when it lies in something solid.
LUA_FUNCTION_STATIC(BloodAnswer) {
  return guarded(LUA, [&] {
    const auto i = whole(LUA, 1, 1, 65535);
    const float share = real(LUA, 2, -1, 1);
    const Vec normal = LUA->Top() >= 5 ? vector(LUA, 3, 1.01) : Vec{};
    flow().answer(i - 1, share, normal);
    return fine(LUA);
  });
}
// (i) -> kind (1 a drop, 2 a run that has come to its end), colour, radius, place, normal, velocity (of a run: from its upper end to its lower), thing, and for how many seconds it was
// surely in the air before.
LUA_FUNCTION_STATIC(BloodLanding) {
  return guarded(LUA, [&] {
    const auto& landings = flow().report().landings;
    const auto i = whole(LUA, 1, 1, kMostLandings);
    need(i <= landings.size(), "nothing came down there");
    const Landing w = landings[i - 1];
    LUA->PushNumber(w.kind);
    LUA->PushNumber(w.colour);
    LUA->PushNumber(w.radius);
    push(LUA, w.at);
    push(LUA, w.normal);
    push(LUA, w.velocity);
    LUA->PushNumber(w.thing);
    LUA->PushNumber(w.since);
    return 14;
  });
}
// (i, x, y, z, normalX, normalY, normalZ, thing, stays): there is a surface. thing: a number of whatever it belongs to, 0 for the map. stays: blood lies on it.
LUA_FUNCTION_STATIC(BloodLanded) {
  return guarded(LUA, [&] {
    const auto i = whole(LUA, 1, 1, kMostLandings);
    const Vec at = place(LUA, 2), normal = vector(LUA, 5, 1.01);
    const auto thing = whole(LUA, 8, 0, 4294967295.0);
    need(LUA->IsType(9, Type::Bool), "expected whether it stays");
    flow().landed(i - 1, at, normal, thing, LUA->GetBool(9));
    return fine(LUA);
  });
}
// (i): there is nothing where it was thought to come down; it flies on.
LUA_FUNCTION_STATIC(BloodMissed) {
  return guarded(LUA, [&] {
    flow().missed(whole(LUA, 1, 1, kMostLandings) - 1);
    return fine(LUA);
  });
}
// (thing, velocityX, velocityY, velocityZ): it moved, or it is gone; what lies on it comes off.
LUA_FUNCTION_STATIC(BloodLetGo) {
  return guarded(LUA, [&] {
    flow().let_go(whole(LUA, 1, 1, 4294967295.0), vector(LUA, 2, 1e5));
    return fine(LUA);
  });
}
// Stop selected palette slots after the worker consumes earlier replies.
LUA_FUNCTION_STATIC(BloodRetire) {
  return guarded(LUA, [&] {
    const auto mask = whole(LUA, 1, 0, 4294967295.0);
    if (made) made->retire(mask);
    return fine(LUA);
  });
}
// Nothing of it is left, in the picture neither.
LUA_FUNCTION_STATIC(BloodClear) {
  return guarded(LUA, [&] {
    if (made) made->clear();
    return fine(LUA);
  });
}
LUA_FUNCTION_STATIC(BloodStats) {
  return guarded(LUA, [&] {
    const Stats s = flow().stats();
    const View::Stats v = flow().view_stats();
    const auto& r = flow().report();
    const double triangles = r.triangles, lying = r.lying, ms = r.ms;
    const std::pair<const char*, double> rows[]{{"drops", s.drops},
                                                {"threads", s.threads},
                                                {"ways", s.ways},
                                                {"pools", s.pools},
                                                {"running", s.running},
                                                {"hits", static_cast<double>(s.hits)},
                                                {"refused", static_cast<double>(s.refused)},
                                                {"tears", static_cast<double>(s.tears)},
                                                {"landings", static_cast<double>(s.landings)},
                                                {"splashes", static_cast<double>(s.splashes)},
                                                {"drips", static_cast<double>(s.drips)},
                                                {"blind", static_cast<double>(s.blind)}, {"lost", static_cast<double>(s.lost)},
                                                {"triangles", triangles},
                                                {"lying", lying},
                                                {"meshes", static_cast<double>(v.meshes)},
                                                {"materials", v.materials},
                                                {"refused_meshes", static_cast<double>(v.refused)},
                                                {"ms", ms}};
    LUA->CreateTable();
    for (const auto& [name, value] : rows) {
      LUA->PushString(name);
      LUA->PushNumber(value);
      LUA->RawSet(-3);
    }
    return 1;
  });
}

}  // namespace

namespace nl::fluid {

void open_blood(ILuaBase* LUA) {
  owner = LUA;
  const std::pair<const char*, GarrysMod::Lua::CFunc> functions[]{
    {"BloodOpen", BloodOpen},     {"BloodColour", BloodColour}, {"BloodStyle", BloodStyle},     {"BloodHit", BloodHit},         {"BloodStream", BloodStream},
    {"BloodDrop", BloodDrop},
    {"BloodEnd", BloodEnd},       {"BloodStep", BloodStep},     {"BloodGo", BloodGo},         {"BloodAsk", BloodAsk},         {"BloodAnswer", BloodAnswer},   {"BloodLanding", BloodLanding},
    {"BloodLanded", BloodLanded}, {"BloodMissed", BloodMissed}, {"BloodLetGo", BloodLetGo},     {"BloodClear", BloodClear},     {"BloodStats", BloodStats},
    {"BloodRetire", BloodRetire}};
  for (const auto& [name, function] : functions) {
    LUA->PushString(name);
    LUA->PushCFunction(function);
    LUA->RawSet(-3);
  }
}

void close_blood() {
  delete made;  // (its meshes go out of the picture)
  made = nullptr;
  owner = nullptr;
}

}  // namespace nl::fluid
