// The module as Lua calls it, against stand-ins of the game's client.dll and engine.dll and of the renderer (fake_client.cpp, fake_engine.cpp, fake_d3d9.cpp).
#include "fake_lua.h"
#include "blood_lua.h"
#include "fakes.h"
#include "nl_test.h"

#include <net_tables.h>

#include <windows.h>

#include <cmath>
#include <limits>
#include <string>

extern "C" int gmod13_open(lua_State*);
extern "C" int gmod13_close(lua_State*);
using namespace nl::fluid::test;

namespace {
HMODULE load(const wchar_t* path) {
  const auto module = LoadLibraryW((std::wstring(NL_FLUID_FAKES_DIR) + L"\\" + path).c_str());
  if (!module) throw std::runtime_error("a stand-in does not load");
  return module;
}
template <class T>
T get(HMODULE module, const char* name) {
  const auto found = reinterpret_cast<T>(reinterpret_cast<void*>(GetProcAddress(module, name)));
  if (!found) throw std::runtime_error(std::string("a stand-in has no ") + name);
  return found;
}
// Loaded once, before the module asks for them, and never let go: as in the game.
HMODULE game_client() {
  static const HMODULE client = load(L"game\\client.dll");
  static const HMODULE engine = load(L"game\\engine.dll");
  static_cast<void>(engine);
  return client;
}
struct Renderer {
  explicit Renderer(const wchar_t* path) : module(load(path)) {}
  ~Renderer() { FreeLibrary(module); }
  Renderer(const Renderer&) = delete;
  Renderer& operator=(const Renderer&) = delete;
  fake::Calls& calls() { return *get<fake::Calls_>(module, "nl_calls")(); }
  HMODULE module;
};

struct Module {
  Lua lua;
  lua_State state{};
  Value api;
  explicit Module(bool client = true) {
    state.luabase = &lua;
    (*lua.globals.table)["sCLIENT"] = Value::boolean(client);
    if (gmod13_open(&state) != 1) throw std::runtime_error("the module gave nothing");
    api = lua.at(-1);
    lua.stack.clear();
  }
  ~Module() { gmod13_close(&state); }
  std::vector<Value> call(const char* name, const std::vector<Value>& args = {}) {
    lua.stack = args;
    const int returns = api.at(name).f(&state);
    if (lua.Top() != static_cast<int>(args.size()) + returns) throw std::runtime_error("the stack is out of order");
    return {lua.stack.end() - returns, lua.stack.end()};
  }
};
Value num(double n) { return Value::num(n); }
Value vec(float x = 0, float y = 0, float z = 0) { return Value::vec(x, y, z); }
bool good(const std::vector<Value>& v) { return v.size() == 1 && v[0].type == Type::Bool && v[0].b; }
// False and why, and no Lua error.
bool refused(const std::vector<Value>& v, const char* why = nullptr) {
  return v.size() == 2 && v[0].type == Type::Bool && !v[0].b && v[1].type == Type::String && (!why || v[1].s.find(why) != std::string::npos);
}
bool near_to(double a, double b) { return std::abs(a - b) < 1e-4; }
bool is(const Value& v, float x, float y, float z) { return v.type == Type::Vector && near_to(v.v.x, x) && near_to(v.v.y, y) && near_to(v.v.z, z); }

// Stands in for liquid blood (blood_lua.h).
struct {
  int opened = 0, closed = 0;
} blood;

fake::Explosion explosion(float x, float y, float z) {
  fake::Explosion e{};
  e.origin[0] = x, e.origin[1] = y, e.origin[2] = z;
  e.scale = 7.5f, e.flags = 4, e.radius = 250, e.magnitude = 125;
  return e;
}
}  // namespace

namespace nl::fluid {
void open_blood(GarrysMod::Lua::ILuaBase* l) {
  ++blood.opened;
  l->PushString("Blood");
  l->PushBool(true);
  l->RawSet(-3);
}
void close_blood() { ++blood.closed; }
}  // namespace nl::fluid

TEST_CASE("fluid: without a renderer every function says so and nothing else happens") {
  game_client();
  Module m;
  auto state = m.call("State");
  REQUIRE(state.size() == 6);
  CHECK(!state[0].b);
  CHECK(state[1].s == "there is no renderer yet");
  CHECK(!state[2].b);
  CHECK(state[3].s == "not asked for");
  CHECK(state[4].b);
  CHECK(state[5].type == Type::Nil);
  for (const auto* name : {"SetSource", "EndSource", "SourceState", "Explode", "SetBodies", "SetSprites", "Clear", "Stats"}) {
    CHECK(refused(m.call(name), "no renderer"));
  }
}
TEST_CASE("fluid: an older renderer, and one that lacks a part") {
  game_client();
  {
    Renderer r(L"older\\d3d9.dll");
    Module m;
    CHECK(refused(m.call("Clear"), "cannot simulate"));
  }
  {
    Renderer r(L"part\\d3d9.dll");
    Module m;
    CHECK(refused(m.call("Clear"), "missing"));
    CHECK(r.calls().sources == 0);
  }
}
TEST_CASE("fluid: only the client's Lua gets it, and one at a time") {
  game_client();
  {
    Module server(false);
    CHECK(server.api.type == Type::Nil);
  }
  CHECK(blood.opened == blood.closed);
  const int before = blood.opened;
  {
    Module m;
    CHECK(m.api.type == Type::Table);
    CHECK(m.lua.globals.at("RTXFluidNative").table == m.api.table);
    // (liquid blood puts its functions into the same table, and is told when the client's Lua goes)
    CHECK(blood.opened == before + 1 && m.api.at("Blood").b);
    Module other;
    CHECK(other.api.type == Type::Nil);
    CHECK(blood.opened == before + 1 && blood.closed == before);
  }
  CHECK(blood.closed == before + 1);
}
TEST_CASE("fluid: sources, blasts, bodies and pictures arrive as they were told") {
  game_client();
  Renderer r(L"renderer\\d3d9.dll");
  Module m;
  auto& c = r.calls();
  CHECK(good(m.call("SetSource", {num(7), num(0), vec(1, 2, 3), vec(4, 5, 6), num(20)})));
  CHECK(c.id == 7 && c.source.kind == RTXFLUID_FIRE && c.source.from[2] == 3 && c.source.to[0] == 4 && c.source.radius == 20);
  CHECK(c.source.strength == 1 && c.source.opacity == 1 && c.source.color[1] == 1 && c.source.hideRadius == 0 && c.source.seconds == 0 && c.source.flags == 0);
  const auto options = Value::object({{"flags", num(3)}, {"velocity", vec(0, 0, 90)}, {"strength", num(.5)}, {"color", vec(1, .5f, .25f)}, {"opacity", num(.75)},
                                      {"seconds", num(2)}, {"hide", num(200)}});
  // (three numbers do for a vector)
  CHECK(good(m.call("SetSource", {num(8), num(2), Value::array({num(1), num(2), num(3)}), vec(4, 5, 6), num(20), options})));
  CHECK(c.source.kind == RTXFLUID_STEAM && c.source.flags == 3 && c.source.velocity[2] == 90 && c.source.strength == .5f && c.source.color[2] == .25f);
  CHECK(c.source.opacity == .75f && c.source.seconds == 2 && c.source.hideRadius == 200 && c.source.from[1] == 2);
  CHECK(m.call("SourceState", {num(8)})[0].n == static_cast<double>(RTXFLUID_STATE_SIMULATED));
  CHECK(m.call("SourceState", {num(9)})[0].n == static_cast<double>(RTXFLUID_STATE_NONE));
  CHECK(good(m.call("EndSource", {num(8)})));
  CHECK(c.ended == 1 && c.id == 8);

  CHECK(good(m.call("Explode", {vec(10, 20, 30)})));
  CHECK(c.blast.position[1] == 20 && c.blast.radius == 130 && c.blast.strength == 1 && c.blast.flags == 0 && c.blast.normal[2] == 0 && c.blast.dustColor[0] == 0);
  CHECK(good(m.call("Explode", {vec(10, 20, 30), Value::object({{"flags", num(16)}, {"normal", vec(0, 0, 1)}, {"radius", num(300)}, {"dust", vec(.3f, .2f, .1f)},
                                                               {"hide", num(900)}, {"strength", num(2)}})})));
  CHECK(c.blast.flags == 16 && c.blast.normal[2] == 1 && c.blast.radius == 300 && c.blast.dustColor[1] == .2f && c.blast.hideRadius == 900 && c.blast.strength == 2);

  std::vector<Value> numbers;
  for (int i = 1; i <= 20; ++i) numbers.push_back(num(i));
  CHECK(good(m.call("SetBodies", {Value::array(numbers), num(2)})));
  CHECK(c.body_count == 2 && c.body[0].from[0] == 1 && c.body[0].to[2] == 6 && c.body[0].radius == 7 && c.body[0].velocity[2] == 10 && c.body[1].from[0] == 11);
  CHECK(good(m.call("SetBodies", {Value::array({}), num(0)})));
  CHECK(c.body_count == 0);
  CHECK(good(m.call("SetSprites", {Value::array({Value::text("0x0fc435c554bdfff1"), Value::text("0X1")})})));
  CHECK(c.sprite_count == 2 && c.sprite[0] == 0x0fc435c554bdfff1ull && c.sprite[1] == 1);
  CHECK(good(m.call("SetSprites", {Value::array({})})));
  CHECK(c.sprite_count == 0);

  const auto stats = m.call("Stats")[0];
  CHECK(stats.at("running").n == 1 && stats.at("volumes").n == 2 && stats.at("sources").n == 3 && stats.at("ms").n == 1.5 && stats.at("memory").n == 300.0 * 1048576);
  CHECK(stats.at("matter").n == 0);  // (which is no number)
  c.answer = RTXFLUID_E_OFF;
  CHECK(refused(m.call("Explode", {vec()}), "off"));
  c.answer = RTXFLUID_E_LIMIT;
  CHECK(refused(m.call("SetSource", {num(1), num(0), vec(), vec(), num(5)}), "full"));
  c.answer = 77;
  CHECK(refused(m.call("EndSource", {num(1)}), "refused"));
}
TEST_CASE("fluid: what makes no sense goes no further") {
  game_client();
  Renderer r(L"renderer\\d3d9.dll");
  Module m;
  const auto nan = num(std::numeric_limits<double>::quiet_NaN()), endless = num(std::numeric_limits<double>::infinity());
  const auto source = [&](std::vector<Value> change) { return m.call("SetSource", change); };
  CHECK(refused(source({})));
  CHECK(refused(source({num(0), num(0), vec(), vec(), num(5)})));                      // no name
  CHECK(refused(source({num(1.5), num(0), vec(), vec(), num(5)}), "whole"));
  CHECK(refused(source({num(1), num(4), vec(), vec(), num(5)})));                      // no such kind
  CHECK(refused(source({num(1), num(0), num(3), vec(), num(5)}), "vector"));
  CHECK(refused(source({num(1), num(0), vec(1e20f), vec(), num(5)}), "range"));
  CHECK(refused(source({num(1), num(0), Value::array({num(1), nan, num(1)}), vec(), num(5)}), "range"));
  CHECK(refused(source({num(1), num(0), Value::array({num(1), num(1)}), vec(), num(5)}), "number"));
  CHECK(refused(source({num(1), num(0), vec(), vec(), num(0)}), "range"));
  CHECK(refused(source({num(1), num(0), vec(), vec(), endless}), "range"));
  CHECK(refused(source({num(1), num(0), vec(), vec(), num(5), num(5)}), "options"));
  CHECK(refused(source({num(1), num(0), vec(), vec(), num(5), Value::object({{"strength", num(-1)}})}), "range"));
  CHECK(refused(source({num(1), num(0), vec(), vec(), num(5), Value::object({{"color", num(1)}})}), "vector"));
  CHECK(refused(m.call("Explode", {vec(), Value::object({{"normal", vec(0, 0, 9)}})}), "range"));
  CHECK(refused(m.call("SetBodies", {Value::array({num(1)}), num(1)}), "number"));
  CHECK(refused(m.call("SetBodies", {Value::array({}), num(49)}), "range"));
  CHECK(refused(m.call("SetSprites", {Value::array({Value::text("12")})}), "hash"));
  CHECK(refused(m.call("SetSprites", {Value::array({Value::text("0x12345678901234567")})}), "hash"));
  CHECK(refused(m.call("SetSprites", {Value::array({Value::text("0xgg")})}), "hash"));
  CHECK(refused(m.call("SetSprites", {Value::array(std::vector<Value>(257, Value::text("0x1")))}), "many"));
  CHECK(refused(m.call("OnEvent", {num(1)}), "function"));
  CHECK(refused(m.call("EntityVars", {num(-1)}), "range"));
  const auto& c = r.calls();
  CHECK(c.sources == 0 && c.blasts == 0 && c.bodies == 0 && c.sprites == 0);
}
TEST_CASE("fluid: the engine's explosion is noticed and goes on as it was") {
  const auto client = game_client();
  const auto fire = get<fake::Fire>(client, "nl_fire");
  const auto drawn = get<fake::Count>(client, "nl_drawn");
  const auto last = get<fake::Last>(client, "nl_last");
  const auto function = get<fake::Function>(client, "nl_function");
  const auto bang = explosion(100, 200, 300);
  auto* const own = function(fake::kExplosion, nullptr);
  {
    Module m;
    // Nobody asked: the class is the game's own.
    CHECK(function(fake::kExplosion, nullptr) == own);
    CHECK(fire(fake::kExplosion, &bang, sizeof(bang)) == 1);
    CHECK(m.call("Events").empty());

    int came = 0;
    CHECK(good(m.call("OnEvent", {Value::function([&] { ++came; })})));
    CHECK(function(fake::kExplosion, nullptr) != own);
    CHECK(m.call("State")[2].b);
    const int before = drawn(fake::kExplosion);
    CHECK(fire(fake::kExplosion, &bang, sizeof(bang)) == 1);
    CHECK(came == 1);
    CHECK(drawn(fake::kExplosion) == before + 1);
    const auto& game = *static_cast<const fake::Explosion*>(last(fake::kExplosion));
    CHECK(game.origin[1] == 200 && game.scale == 7.5f && game.magnitude == 125);

    fake::Concussion blow{};
    blow.origin[0] = -5, blow.normal[2] = 1, blow.scale = 2, blow.radius = 90, blow.magnitude = 30;
    fake::Smoke puff{};
    puff.origin[2] = 64, puff.scale = 12;
    fake::Dust dust{};
    dust.origin[0] = 9, dust.size = 40, dust.speed = 70, dust.direction[0] = 1;
    fire(fake::kConcussion, &blow, sizeof(blow));
    fire(fake::kSmoke, &puff, sizeof(puff));
    fire(fake::kDust, &dust, sizeof(dust));
    CHECK(came == 4);
    const auto events = m.call("Events");
    REQUIRE(events.size() == 1);
    const auto first = events[0].at(1), second = events[0].at(2), third = events[0].at(3), fourth = events[0].at(4);
    CHECK(first.at("kind").s == "explosion" && is(first.at("position"), 100, 200, 300) && is(first.at("normal"), 0, 0, 0));
    CHECK(first.at("scale").n == 7.5 && first.at("magnitude").n == 125 && first.at("radius").n == 250 && first.at("flags").n == 4 && first.at("material").n == 0);
    CHECK(second.at("kind").s == "concussion" && is(second.at("position"), -5, 0, 0) && is(second.at("normal"), 0, 0, 1) && second.at("radius").n == 90);
    CHECK(third.at("kind").s == "smoke" && is(third.at("position"), 0, 0, 64) && third.at("scale").n == 12);
    CHECK(fourth.at("kind").s == "dust" && is(fourth.at("normal"), 1, 0, 0) && fourth.at("scale").n == 40 && fourth.at("magnitude").n == 70);
    CHECK(m.call("Events").empty());

    // A place that is none is no explosion, and a number that is none is nothing.
    auto odd = explosion(std::numeric_limits<float>::quiet_NaN(), 0, 0);
    fire(fake::kExplosion, &odd, sizeof(odd));
    odd = explosion(1e9f, 0, 0);
    fire(fake::kExplosion, &odd, sizeof(odd));
    CHECK(m.call("Events").empty());
    odd = explosion(1, 2, 3);
    odd.scale = std::numeric_limits<float>::infinity();
    fire(fake::kExplosion, &odd, sizeof(odd));
    CHECK(m.call("Events")[0].at(1).at("scale").n == 0);
    // More than there is room for: the first ones stay.
    for (int i = 0; i < 40; ++i) {
      const auto one = explosion(static_cast<float>(i), 0, 0);
      fire(fake::kExplosion, &one, sizeof(one));
    }
    const auto many = m.call("Events")[0];
    CHECK(many.at(32).at("position").v.x == 31 && many.at(33).type == Type::Nil);

    CHECK(good(m.call("OnEvent")));
    CHECK(function(fake::kExplosion, nullptr) == own);
    CHECK(!m.call("State")[2].b);
    CHECK(m.lua.references.empty());
    CHECK(good(m.call("OnEvent", {Value::function([] {})})));
  }
  // The map ends: the pointer goes back by itself.
  CHECK(function(fake::kExplosion, nullptr) == own);
  CHECK(fire(fake::kExplosion, &bang, sizeof(bang)) == 1);
}
TEST_CASE("fluid: a Lua error in the function that is called ends there") {
  const auto client = game_client();
  const auto fire = get<fake::Fire>(client, "nl_fire");
  const auto drawn = get<fake::Count>(client, "nl_drawn");
  Module m;
  m.call("OnEvent", {Value::function([]() -> void { throw std::runtime_error("a Lua error"); })});
  m.lua.stack.clear();
  const auto bang = explosion(1, 2, 3);
  const int before = drawn(fake::kExplosion);
  CHECK(fire(fake::kExplosion, &bang, sizeof(bang)) == 1);
  CHECK(m.lua.failed_calls == 1 && m.lua.stack.empty());
  CHECK(drawn(fake::kExplosion) == before + 1);
  CHECK(m.call("Events").size() == 1);
}
TEST_CASE("world blood and blast listeners coexist in either order and leave unknown material names alone") {
  const auto client = game_client();
  const auto fire = get<fake::Fire>(client, "nl_fire");
  const auto drawn = get<fake::Count>(client, "nl_drawn");
  const auto function = get<fake::Function>(client, "nl_function");
  auto* const original = function(fake::kWorldDecal, nullptr);
  auto* const blast = function(fake::kExplosion, nullptr);
  const auto bang = explosion(10, 20, 30);
  for (bool first : {false, true}) {
    Module m;
    int marks = 0, blasts = 0;
    const auto events = Value::function([&] { ++blasts; });
    const auto listener = Value::function([&] {
      ++marks;
      CHECK(is(m.lua.at(-3), 12, 23, 34));
      CHECK((m.lua.at(-2).n == 0 && m.lua.at(-1).n == 4) || (m.lua.at(-2).n == 1 && m.lua.at(-1).n == 6));
      m.lua.PushBool(true);
    });
    CHECK(refused(m.call("OnBloodDecal", {num(1)}), "function"));
    if (first) REQUIRE(good(m.call("OnBloodDecal", {listener})));
    REQUIRE(good(m.call("OnEvent", {events})));
    REQUIRE(fire(fake::kExplosion, &bang, sizeof(bang)) == 1);
    if (!first) REQUIRE(good(m.call("OnBloodDecal", {listener})));
    CHECK(m.call("Events").size() == 1);  // attaching never discards a pending event
    REQUIRE(fire(fake::kExplosion, &bang, sizeof(bang)) == 1);
    CHECK(blasts == 2 && function(fake::kExplosion, nullptr) != blast);
    const int before = drawn(fake::kWorldDecal);
    fake::WorldDecal d{{}, {12, 23, 34}, 0};
    for (int i = 0; i < 10; ++i) {
      d.index = i;
      CHECK(fire(fake::kWorldDecal, &d, sizeof(d)) == 1);
    }
    CHECK(marks == 2 && drawn(fake::kWorldDecal) == before + 8);
    d.index = 1;
    d.origin[2] = std::numeric_limits<float>::infinity();
    CHECK(fire(fake::kWorldDecal, &d, sizeof(d)) == 1);
    CHECK(marks == 2 && drawn(fake::kWorldDecal) == before + 9);
    d.origin[2] = 34;
    CHECK(good(m.call("OnEvent")));
    CHECK(function(fake::kExplosion, nullptr) == blast);
    CHECK(fire(fake::kWorldDecal, &d, sizeof(d)) == 1 && marks == 3);
    for (const auto& refusal : {Value::function([&] { m.lua.PushBool(false); }), Value::function([&] { m.lua.PushNumber(1); }),
                                 Value::function([] { throw std::runtime_error("callback failed"); })}) {
      CHECK(good(m.call("OnBloodDecal", {refusal})));
      CHECK(fire(fake::kWorldDecal, &d, sizeof(d)) == 1);
    }
    CHECK(m.lua.failed_calls == 1 && drawn(fake::kWorldDecal) == before + 12);
    CHECK(good(m.call("OnBloodDecal")));
    CHECK(function(fake::kWorldDecal, nullptr) == original && m.lua.references.empty());
  }
}

TEST_CASE("a later world decal owner keeps the mark while the explosion callback stays active") {
  const auto client = game_client();
  const auto fire = get<fake::Fire>(client, "nl_fire");
  const auto drawn = get<fake::Count>(client, "nl_drawn");
  const auto function = get<fake::Function>(client, "nl_function");
  auto* const original = function(fake::kWorldDecal, nullptr);
  auto* const blast = function(fake::kExplosion, nullptr);
  const auto bang = explosion(4, 5, 6);
  const fake::WorldDecal decal{{}, {12, 23, 34}, 1};
  using Create = nl::fluid::Networkable* (*)();
  static Create delegate = nullptr;
  struct Other {
    static nl::fluid::Networkable* create() { return delegate(); }
  };
  auto* const other = reinterpret_cast<void*>(&Other::create);
  Module m;
  int marks = 0, blasts = 0;
  const auto listener = Value::function([&] { ++marks; m.lua.PushBool(true); });
  REQUIRE(good(m.call("OnEvent", {Value::function([&] { ++blasts; })})));
  REQUIRE(good(m.call("OnBloodDecal", {listener})));
  const int before = drawn(fake::kWorldDecal);
  REQUIRE(fire(fake::kWorldDecal, &decal, sizeof(decal)) == 1);
  REQUIRE(marks == 1 && drawn(fake::kWorldDecal) == before);
  delegate = reinterpret_cast<Create>(function(fake::kWorldDecal, other));
  CHECK(fire(fake::kWorldDecal, &decal, sizeof(decal)) == 1);
  CHECK(marks == 1 && drawn(fake::kWorldDecal) == before + 1);
  CHECK(fire(fake::kExplosion, &bang, sizeof(bang)) == 1 && blasts == 1);
  CHECK(good(m.call("OnBloodDecal")));
  CHECK(function(fake::kWorldDecal, nullptr) == other);
  CHECK(fire(fake::kWorldDecal, &decal, sizeof(decal)) == 1);
  CHECK(marks == 1 && drawn(fake::kWorldDecal) == before + 2);
  CHECK(fire(fake::kExplosion, &bang, sizeof(bang)) == 1 && blasts == 2);
  CHECK(function(fake::kWorldDecal, reinterpret_cast<void*>(delegate)) == other);
  CHECK(good(m.call("OnBloodDecal", {listener})));
  CHECK(fire(fake::kWorldDecal, &decal, sizeof(decal)) == 1);
  CHECK(marks == 2 && drawn(fake::kWorldDecal) == before + 2);
  const auto events = m.call("Events");
  REQUIRE(events.size() == 1);
  CHECK(is(events[0].at(1).at("position"), 4, 5, 6));
  CHECK(is(events[0].at(2).at("position"), 4, 5, 6));
  CHECK(events[0].at(3).type == Type::Nil);
  CHECK(good(m.call("OnBloodDecal")));
  CHECK(function(fake::kWorldDecal, nullptr) == original);
  CHECK(good(m.call("OnEvent")));
  CHECK(function(fake::kExplosion, nullptr) == blast);
}

TEST_CASE("a foreign class in the chain rejects world registration without losing an explosion relay") {
  const auto client = game_client();
  const auto function = get<fake::Function>(client, "nl_function");
  const auto fire = get<fake::Fire>(client, "nl_fire");
  Module m;
  int blasts = 0;
  REQUIRE(good(m.call("OnEvent", {Value::function([&] { ++blasts; })})));
  auto* const own = function(fake::kExplosion, nullptr);
  auto* const world = function(fake::kWorldDecal, nullptr);
  auto* const other = reinterpret_cast<void*>(&game_client);
  auto* const dust = function(fake::kDust, other);
  const auto result = m.call("OnBloodDecal", {Value::function([] {})});
  CHECK(function(fake::kDust, dust) == other);
  CHECK(refused(result, "list of classes"));
  CHECK(function(fake::kWorldDecal, nullptr) == world && function(fake::kExplosion, nullptr) == own);
  const auto bang = explosion(0, 0, 0);
  CHECK(fire(fake::kExplosion, &bang, sizeof(bang)) == 1 && blasts == 1);
}
TEST_CASE("fluid: somebody who puts his own function after ours keeps it, and ours hands on") {
  const auto client = game_client();
  const auto fire = get<fake::Fire>(client, "nl_fire");
  const auto drawn = get<fake::Count>(client, "nl_drawn");
  const auto function = get<fake::Function>(client, "nl_function");
  using Create = nl::fluid::Networkable* (*)();
  static Create ours = nullptr;
  struct Other {
    static nl::fluid::Networkable* create() { return ours(); }
  };
  auto* const own = function(fake::kExplosion, nullptr);
  auto* const other = reinterpret_cast<void*>(&Other::create);
  const auto bang = explosion(4, 5, 6);
  {
    Module m;
    m.call("OnEvent", {Value::function([] {})});
    ours = reinterpret_cast<Create>(function(fake::kExplosion, other));
  }
  CHECK(function(fake::kExplosion, nullptr) == other);
  const int before = drawn(fake::kExplosion);
  CHECK(fire(fake::kExplosion, &bang, sizeof(bang)) == 1);  // (through him and through ours, which notes nothing now)
  CHECK(drawn(fake::kExplosion) == before + 1);
  {
    // The next map: ours is in the row still.
    Module m;
    int came = 0;
    CHECK(good(m.call("OnEvent", {Value::function([&] { ++came; })})));
    fire(fake::kExplosion, &bang, sizeof(bang));
    CHECK(came == 1);
    CHECK(is(m.call("Events")[0].at(1).at("position"), 4, 5, 6));
    // He goes, and leaves what he found.
    function(fake::kExplosion, reinterpret_cast<void*>(ours));
  }
  CHECK(function(fake::kExplosion, nullptr) == own);
}
TEST_CASE("fluid: the variables of an entity by name") {
  const auto client = game_client();
  Module m;
  const auto fire = m.call("EntityVars", {num(fake::kFire)});
  REQUIRE(fire.size() == 1);
  const auto& v = fire[0];
  CHECK(v.at("class").s == "CFireSmoke");
  CHECK(v.at("m_flScale").n == 96);        // (written by a function that does more, and a fraction all the same)
  CHECK(v.at("m_nFlags").n == 3);          // its own, not its base class's
  CHECK(is(v.at("m_vecOrigin"), 100, 200, -300));
  CHECK(v.at("m_bEmit").n == 1);           // one byte: its neighbour is not in it
  CHECK(v.at("m_nSmall").n == -5);
  CHECK(v.at("m_hEntAttached").n == 1234);
  CHECK(v.at("m_hNothing").n == -1);
  CHECK(is(v.at("m_clrRender"), 1, .2f, 0));
  CHECK(v.at("m_flInner").n == 96);        // of a table within the table
  for (const auto* name : {"m_nSecret", "m_flBroken", "m_flWhen", "m_szText", "m_flSimulationTime", "effect"}) CHECK(v.at(name).type == Type::Nil);
  const auto system = m.call("EntityVars", {num(fake::kParticles)})[0];
  CHECK(system.at("class").s == "CParticleSystem" && system.at("effect").s == "fire_large_01" && system.at("m_bActive").n == 1);

  CHECK(refused(m.call("EntityVars", {num(5)}), "no such entity"));
  CHECK(refused(m.call("EntityVars", {num(fake::kStrange)}), "class looks different"));
  // An object whose functions are somebody else's: none of them is called.
  struct Foreign {
    const void* table;
  } foreign{&foreign};
  get<fake::Put>(client, "nl_put")(fake::kForeign, &foreign);
  CHECK(refused(m.call("EntityVars", {num(fake::kForeign)}), "looks different"));
  get<fake::Put>(client, "nl_put")(fake::kForeign, reinterpret_cast<void*>(std::uintptr_t{0x10}));
  CHECK(refused(m.call("EntityVars", {num(fake::kForeign)}), "looks different"));
  get<fake::Put>(client, "nl_put")(fake::kForeign, nullptr);
}
TEST_CASE("fluid: Lua that runs in the middle of an answer changes nothing of it") {
  const auto client = game_client();
  const auto fire = get<fake::Fire>(client, "nl_fire");
  Renderer r(L"renderer\\d3d9.dll");
  Module m;
  const auto bang = explosion(7, 8, 9);
  m.call("OnEvent", {Value::function([] {})});
  fire(fake::kExplosion, &bang, sizeof(bang));
  fire(fake::kExplosion, &bang, sizeof(bang));
  // The collector runs a finalizer at every push: it asks for the events itself, for another entity, and turns the noticing off.
  int ran = 0;
  m.lua.collect = [&] {
    ++ran;
    const auto kept = m.lua.stack;
    for (const auto* name : {"Events", "Stats"}) m.call(name);
    m.call("EntityVars", {num(fake::kParticles)});
    m.call("OnEvent");
    m.lua.stack = kept;
  };
  const auto events = m.call("Events");
  REQUIRE(events.size() == 1);
  CHECK(is(events[0].at(2).at("position"), 7, 8, 9));
  const auto v = m.call("EntityVars", {num(fake::kFire)})[0];
  CHECK(v.at("class").s == "CFireSmoke" && v.at("m_flScale").n == 96);
  CHECK(m.call("Stats")[0].at("volumes").n == 2);
  CHECK(ran > 20);
  m.lua.collect = nullptr;
}
TEST_CASE("fluid: a client that looks different is left alone") {
  using namespace nl::fluid;
  const auto search = [](const wchar_t* path, const char* table) {
    const Image image(load(path));
    const char* why = nullptr;
    const auto* c = find_class(image, "CTEExplosion", table, why);
    return c ? std::string("found") : std::string(why);
  };
  CHECK(search(L"game\\client.dll", "DT_TEExplosion") == "found");
  CHECK(search(L"other_shape\\client.dll", "DT_TEExplosion") == "the class has another table");
  CHECK(search(L"two_names\\client.dll", "DT_TEExplosion").find("exactly once") != std::string::npos);
  // (found, but it says nowhere where it is: net_events.cpp refuses it)
  {
    const Image image(load(L"no_place\\client.dll"));
    const char* why = nullptr;
    const auto* c = find_class(image, "CTEExplosion", "DT_TEExplosion", why);
    REQUIRE(c != nullptr);
    const auto all = variables(image, c->table);
    CHECK(find(all, "m_fScale") && !find(all, "m_vecOrigin[0]") && !find(all, "m_vecOrigin"));
  }
  const Image nothing(nullptr);
  const char* why = nullptr;
  CHECK(!nothing.valid() && !find_class(nothing, "CTEExplosion", "DT_TEExplosion", why) && why);
  // This program has no such class.
  const Image self(GetModuleHandleW(nullptr));
  CHECK(self.valid() && !find_class(self, "CTENothingOfTheKind", "DT_Nothing", why));
}

TEST_CASE("fluid: the classes of explosions in a real client.dll") {
  // Where the environment names one (NL_CLIENT_DLL): mapped as an image, never run. Its own code fills the tables and links the list when the game starts, so
  // this sees what stands in the file: each name once, one class to it, and that class one of a temporary entity.
  wchar_t path[MAX_PATH]{};
  if (!GetEnvironmentVariableW(L"NL_CLIENT_DLL", path, MAX_PATH)) return;
  const auto handle = LoadLibraryExW(path, nullptr, LOAD_LIBRARY_AS_IMAGE_RESOURCE);
  REQUIRE(handle != nullptr);
  const auto base = reinterpret_cast<std::uintptr_t>(handle) & ~std::uintptr_t{3};
  const nl::fluid::Image client(reinterpret_cast<HMODULE>(base));
  REQUIRE(client.valid());
  // Its own pointers count from the base that its header names. A module that runs lies there; such a mapping does not.
  const auto away = static_cast<std::uintptr_t>(
      reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + static_cast<std::uintptr_t>(reinterpret_cast<const IMAGE_DOS_HEADER*>(base)->e_lfanew))->OptionalHeader.ImageBase) - base;
  const auto there = [&](const void* p) { return reinterpret_cast<const void*>(reinterpret_cast<std::uintptr_t>(p) + away); };
  const auto here = [&](const void* p) { return reinterpret_cast<const void*>(reinterpret_cast<std::uintptr_t>(p) - away); };
  for (const char* one : {"CTEExplosion", "CTEConcussiveExplosion", "CTESmoke", "CTEDust"}) {
    const auto* const text = client.only_text(one);
    REQUIRE(text != nullptr);
    auto* const* const pointer = client.only_pointer(there(text));
    REQUIRE(pointer != nullptr);
    const auto* const c = reinterpret_cast<const nl::fluid::ClientClass*>(reinterpret_cast<std::uintptr_t>(pointer) - offsetof(nl::fluid::ClientClass, name));
    CHECK(client.data(c, sizeof(*c)) && !c->create && client.code(here(c->create_event)) && client.data(here(c->table), sizeof(nl::fluid::RecvTable)));
  }
  CHECK(client.only_text("VClientEntityList003") != nullptr);
  FreeLibrary(handle);
}
