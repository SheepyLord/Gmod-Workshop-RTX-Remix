// The module as Garry's Mod loads it: gmcl_nlaudio_win64.dll, `require("nlaudio")` on the client. A thin layer: every function checks what it is given
// and answers nil and a reason instead of raising an error; nothing here is called from another thread. The table of functions is in README.md.
#include "mapjob.h"
#include "tap.h"

#include <GarrysMod/Lua/Interface.h>

#include <map>
#include <memory>
#include <string>
#include <string_view>

using namespace nl::audio;
using GarrysMod::Lua::ILuaBase;
namespace Type = GarrysMod::Lua::Type;

namespace {

struct Module {
  Tap tap;
  std::unique_ptr<MapJob> job;
  std::map<std::string, std::shared_ptr<const Bodies>, std::less<>> shapes;  // of things that move, by model
  std::string heads = "not loaded";
};
std::unique_ptr<Module> g;

int no(ILuaBase* LUA, const char* why) {
  LUA->PushNil();
  LUA->PushString(why);
  return 2;
}
int yes(ILuaBase* LUA) {
  LUA->PushBool(true);
  return 1;
}
std::string_view text(ILuaBase* LUA, int at) {
  if (!LUA->IsType(at, Type::String)) return {};
  unsigned n = 0;
  const char* const s = LUA->GetString(at, &n);
  return s ? std::string_view(s, n) : std::string_view();
}
std::span<const std::uint8_t> bytes(std::string_view s) { return {reinterpret_cast<const std::uint8_t*>(s.data()), s.size()}; }
void number(ILuaBase* LUA, const char* key, double value) {
  LUA->PushNumber(value);
  LUA->SetField(-2, key);
}
void word(ILuaBase* LUA, const char* key, std::string_view value) {
  LUA->PushString(value.data(), static_cast<unsigned>(value.size()));
  LUA->SetField(-2, key);
}
void flag(ILuaBase* LUA, const char* key, bool value) {
  LUA->PushBool(value);
  LUA->SetField(-2, key);
}
// The i-th entry of the table at the top; the caller pops it.
void entry(ILuaBase* LUA, int i) {
  LUA->PushNumber(i);
  LUA->RawGet(-2);
}
double number_in(ILuaBase* LUA, int i) {
  entry(LUA, i);
  const double v = LUA->IsType(-1, Type::Number) ? LUA->GetNumber(-1) : 0;
  LUA->Pop();
  return v;
}
// A whole number that fits, whatever the script says.
int whole_in(ILuaBase* LUA, int i) {
  const double v = number_in(LUA, i);
  return v > -1e6 && v < 1e6 ? static_cast<int>(v) : 0;
}
bool near_by(V3 p) { return std::abs(p.x) < 1e6f && std::abs(p.y) < 1e6f && std::abs(p.z) < 1e6f; }
V3 vector_in(ILuaBase* LUA, int i) {
  return {static_cast<float>(number_in(LUA, i)), static_cast<float>(number_in(LUA, i + 1)), static_cast<float>(number_in(LUA, i + 2))};
}
template <class Row>
void rows(ILuaBase* LUA, int at, int most, Row&& row) {
  if (!LUA->IsType(at, Type::Table)) return;
  LUA->Push(at);
  for (int i = 1; i <= most; ++i) {
    entry(LUA, i);
    const bool table = LUA->IsType(-1, Type::Table);
    if (table) row();
    LUA->Pop();
    if (!table) break;
  }
  LUA->Pop();
}
template <class List, class Push>
void list(ILuaBase* LUA, const List& items, Push&& push) {
  LUA->CreateTable();
  int i = 0;
  for (const auto& item : items) {
    LUA->PushNumber(++i);
    push(item);
    LUA->SetTable(-3);
  }
}
int ranges(ILuaBase* LUA, const std::vector<MapFile::Range>& stretches) {
  std::vector<double> flat;
  for (const auto& r : stretches) flat.push_back(static_cast<double>(r.offset)), flat.push_back(static_cast<double>(r.length));
  list(LUA, flat, [&](double v) { LUA->PushNumber(v); });
  return 1;
}

LUA_FUNCTION_STATIC(Version) {
  LUA->PushNumber(1);
  return 1;
}
LUA_FUNCTION_STATIC(Open) {
  try {
    if (!g) g = std::make_unique<Module>();
    std::string reason;
    if (const auto table = text(LUA, 1); !table.empty()) {
      if (auto heads = Heads::load(bytes(table), reason)) g->tap.heads(heads), g->heads = "loaded";
      else g->heads = reason;
    }
    device::Device device;
    if (!g->tap.installed() && (!device::find(GetModuleHandleW(L"engine.dll"), device, reason) || !g->tap.install(device, reason)))
      return no(LUA, reason.c_str());
    return yes(LUA);
  } catch (const std::exception& e) {
    return no(LUA, e.what());
  }
}
LUA_FUNCTION_STATIC(Close) {
  g.reset();
  return yes(LUA);
}
LUA_FUNCTION_STATIC(Set) {
  if (!g || !LUA->IsType(1, Type::Table)) return no(LUA, "not open");
  const auto field = [&](const char* key, double otherwise, double least, double most) {
    LUA->GetField(1, key);
    const double v = LUA->IsType(-1, Type::Number) ? LUA->GetNumber(-1) : LUA->IsType(-1, Type::Bool) ? (LUA->GetBool(-1) ? 1 : 0) : otherwise;
    LUA->Pop();
    return v == v ? std::clamp(v, least, most) : otherwise;
  };
  Options o;
  o.on = field("on", 0, 0, 1) != 0;
  o.output = static_cast<int>(field("output", 0, 0, 2));
  o.head = static_cast<int>(field("head", 0, 0, 15));
  o.size = static_cast<float>(field("size", 1, .7, 1.3));
  o.room = static_cast<float>(field("room", 1, 0, 2));
  o.walls = static_cast<float>(field("walls", 1, 0, 2));
  o.quality = static_cast<int>(field("quality", 1, 0, 2));
  o.kinds = static_cast<unsigned>(field("kinds", kAllKinds, 0, kAllKinds));
  g->tap.options(o);
  return yes(LUA);
}

LUA_FUNCTION_STATIC(MapOpen) {
  if (!g || !LUA->IsType(1, Type::Number)) return no(LUA, "not open");
  try {
    g->tap.acoustics().world(nullptr);
    g->shapes.clear();
    g->job = std::make_unique<MapJob>(static_cast<std::size_t>(std::max(LUA->GetNumber(1), 0.0)));
    return ranges(LUA, g->job->needs());
  } catch (const std::exception& e) {
    g->job.reset();
    return no(LUA, e.what());
  }
}
LUA_FUNCTION_STATIC(MapFeed) {
  if (!g || !g->job || !LUA->IsType(1, Type::Number)) return no(LUA, "no map");
  g->job->feed(static_cast<std::size_t>(std::max(LUA->GetNumber(1), 0.0)), bytes(text(LUA, 2)));
  return yes(LUA);
}
LUA_FUNCTION_STATIC(MapNext) {
  if (!g || !g->job) return no(LUA, "no map");
  try {
    return ranges(LUA, g->job->needs());
  } catch (const std::exception& e) {
    g->job.reset();
    return no(LUA, e.what());
  }
}
LUA_FUNCTION_STATIC(MapState) {
  if (!g || !g->job) return no(LUA, "no map");
  static constexpr const char* names[] = {"reading", "parsing", "asking", "building", "ready", "failed"};
  const auto state = g->job->state();
  LUA->PushString(names[static_cast<int>(state)]);
  if (state != MapJob::State::failed) return 1;
  LUA->PushString(g->job->reason().c_str());
  return 2;
}
LUA_FUNCTION_STATIC(MapNames) {
  if (!g || !g->job || g->job->state() != MapJob::State::asking) return no(LUA, "no map asks");
  const auto push = [&](const std::string& name) { LUA->PushString(name.c_str()); };
  list(LUA, g->job->geometry().textures, push);
  list(LUA, g->job->geometry().prop_models, push);
  return 2;
}
LUA_FUNCTION_STATIC(MapSurface) {
  if (g && g->job && LUA->IsType(1, Type::Number)) g->job->surface(static_cast<std::size_t>(LUA->GetNumber(1)) - 1, text(LUA, 2));
  return 0;
}
LUA_FUNCTION_STATIC(MapHulls) {
  if (g && g->job && LUA->IsType(1, Type::Number)) g->job->hulls(static_cast<std::size_t>(LUA->GetNumber(1)) - 1, bytes(text(LUA, 2)));
  return 0;
}
LUA_FUNCTION_STATIC(MapBuild) {
  if (!g || !g->job) return no(LUA, "no map");
  g->job->build();
  return yes(LUA);
}
LUA_FUNCTION_STATIC(MapUse) {
  if (!g || !g->job || g->job->state() != MapJob::State::ready) return no(LUA, "no finished map");
  const auto scene = g->job->scene();
  g->tap.acoustics().world(scene);
  LUA->PushNumber(scene->bodies());
  LUA->PushNumber(scene->triangles());
  LUA->PushNumber(static_cast<double>(scene->bytes()));
  return 3;
}

LUA_FUNCTION_STATIC(Shape) {
  if (!g) return no(LUA, "not open");
  const auto name = text(LUA, 1);
  if (name.empty() || g->shapes.size() > 4096) return no(LUA, "no name");
  std::shared_ptr<const Bodies> shape;
  if (name[0] == '*') {
    if (!g->job || g->job->state() != MapJob::State::ready) return no(LUA, "the map is not ready");
    shape = g->job->brushes(std::strtoul(std::string(name.substr(1)).c_str(), nullptr, 10));
  } else if (const auto phy = text(LUA, 2); !phy.empty()) {
    const Hulls hulls = read_hulls(bytes(phy));
    if (matter_of_surface(hulls.surface) != Matter::grate) shape = shape_of(hulls);
  }
  if (shape && shape->size() == 0) shape = nullptr;
  g->shapes.insert_or_assign(std::string(name), shape);
  LUA->PushBool(shape != nullptr);
  return 1;
}
LUA_FUNCTION_STATIC(SetThings) {
  if (!g) return no(LUA, "not open");
  std::vector<Thing> things;
  rows(LUA, 1, 256, [&] {
    entry(LUA, 2);
    const auto shape = g->shapes.find(text(LUA, -1));
    LUA->Pop();
    if (shape == g->shapes.end() || !shape->second) return;
    Thing t;
    t.id = static_cast<unsigned>(std::max(whole_in(LUA, 1), 0));
    t.shape = shape->second;
    t.origin = vector_in(LUA, 3);
    axes_of(vector_in(LUA, 6), t.axis);
    if (t.id && near_by(t.origin) && t.axis[0].finite() && t.axis[1].finite() && t.axis[2].finite()) things.push_back(std::move(t));
  });
  g->tap.acoustics().things(std::make_shared<Things>(std::move(things)));
  return yes(LUA);
}
LUA_FUNCTION_STATIC(Own) {
  if (!g || !LUA->IsType(1, Type::Table)) return no(LUA, "not open");
  std::vector<int> own;
  LUA->Push(1);
  for (int i = 1; i <= 16; ++i) {
    const int entity = whole_in(LUA, i);
    if (!entity) break;
    own.push_back(entity);
  }
  LUA->Pop();
  g->tap.own(std::move(own), LUA->GetBool(2));
  return yes(LUA);
}
LUA_FUNCTION_STATIC(Places) {
  if (!g) return no(LUA, "not open");
  std::vector<Place> places;
  rows(LUA, 1, 256, [&] {
    const Place p{whole_in(LUA, 1), whole_in(LUA, 2), vector_in(LUA, 3)};
    if (near_by(p.offset) && p.offset.length() < 2048) places.push_back(p);
  });
  g->tap.places(std::move(places));
  return yes(LUA);
}
LUA_FUNCTION_STATIC(PlayingNow) {
  if (!g) return no(LUA, "not open");
  list(LUA, g->tap.playing(), [&](const nl::audio::Playing& p) {
    LUA->CreateTable();
    word(LUA, "name", p.name);
    number(LUA, "entity", p.entity);
    number(LUA, "channel", p.entity_channel);
    number(LUA, "x", p.position.x);
    number(LUA, "y", p.position.y);
    number(LUA, "z", p.position.z);
    number(LUA, "gain", p.gain);
    number(LUA, "seen", p.seen);
    flag(LUA, "own", p.own);
  });
  return 1;
}
LUA_FUNCTION_STATIC(Stats) {
  if (!g) return no(LUA, "not open");
  const Counts& c = g->tap.counts();
  const auto a = g->tap.answers();
  static constexpr const char* outputs[] = {"headphones", "stereo", "quad", "five"};
  LUA->CreateTable();
  flag(LUA, "installed", g->tap.installed());
  flag(LUA, "broken", g->tap.broken());
  flag(LUA, "proven", g->tap.proven());
  word(LUA, "output", outputs[static_cast<int>(g->tap.output())]);
  word(LUA, "heads", g->heads);
  word(LUA, "kernels", kernels().name);
  const std::pair<const char*, std::uint64_t> counts[] = {{"sounds", c.sounds}, {"taken", c.taken}, {"own", c.own}, {"everywhere", c.everywhere}, {"music", c.music},
    {"chat", c.chat}, {"effect", c.effect}, {"kept", c.kept}, {"odd", c.odd}, {"full", c.full}, {"blocks", c.blocks},
    {"cleared", c.cleared}};
  for (const auto& [key, value] : counts) number(LUA, key, static_cast<double>(value));
  const std::pair<const char*, double> numbers[] = {{"block_ms", g->tap.milliseconds()}, {"block_most_ms", g->tap.longest()}, {"round_ms", a->milliseconds}, {"rounds", a->rounds}, {"rays", a->rays},
    {"decay_low", a->room.decay[0]}, {"decay", a->room.decay[1]}, {"decay_high", a->room.decay[2]}, {"open", a->room.open}, {"echoes", a->room.echoes},
    {"bytes", static_cast<double>(g->tap.bytes())}, {"test", g->tap.test_angle()}};
  for (const auto& [key, value] : numbers) number(LUA, key, value);
  return 1;
}
LUA_FUNCTION_STATIC(Test) {
  if (!g) return no(LUA, "not open");
  g->tap.test(LUA->GetBool(1));
  return yes(LUA);
}

// The finished mix holds everything the player hears, other people's voices too, and any server's script could ask for it: only a start of the game that
// says so has it.
LUA_FUNCTION_STATIC(Record) {
  static const bool allowed = std::wstring_view(GetCommandLineW()).find(L"-nlaudio_record") != std::wstring_view::npos;
  if (!allowed) return no(LUA, "start the game with -nlaudio_record");
  if (!g || !LUA->IsType(1, Type::Number)) return no(LUA, "not open");
  g->tap.record(static_cast<float>(LUA->GetNumber(1)));
  return yes(LUA);
}
LUA_FUNCTION_STATIC(Recorded) {
  if (!g) return no(LUA, "not open");
  const auto& r = g->tap.recorded();
  LUA->PushString(r.empty() ? "" : reinterpret_cast<const char*>(r.data()), static_cast<unsigned>(r.size() * 2));
  return 1;
}

// Whatever the C++ side throws ends here: an answer, never the game.
template <GarrysMod::Lua::CFunc function>
int safe(lua_State* state) {
  try {
    return function(state);
  } catch (const std::exception& e) {
    return no(state->luabase, e.what());
  }
}

}  // namespace

GMOD_MODULE_OPEN() {
  LUA->PushSpecial(GarrysMod::Lua::SPECIAL_GLOB);
  LUA->CreateTable();
  const std::pair<const char*, GarrysMod::Lua::CFunc> functions[] = {{"Version", safe<Version>}, {"Open", safe<Open>}, {"Close", safe<Close>},
    {"Set", safe<Set>}, {"MapOpen", safe<MapOpen>}, {"MapFeed", safe<MapFeed>}, {"MapNext", safe<MapNext>}, {"MapState", safe<MapState>},
    {"MapNames", safe<MapNames>}, {"MapSurface", safe<MapSurface>}, {"MapHulls", safe<MapHulls>}, {"MapBuild", safe<MapBuild>},
    {"MapUse", safe<MapUse>}, {"Shape", safe<Shape>}, {"Things", safe<SetThings>}, {"Own", safe<Own>}, {"Places", safe<Places>},
    {"Playing", safe<PlayingNow>}, {"Stats", safe<Stats>}, {"Test", safe<Test>}, {"Record", safe<Record>}, {"Recorded", safe<Recorded>}};
  for (const auto& [name, function] : functions) {
    LUA->PushCFunction(function);
    LUA->SetField(-2, name);
  }
  LUA->SetField(-2, "nlaudio");
  LUA->Pop();
  return 0;
}
GMOD_MODULE_CLOSE() {
  g.reset();
  return 0;
}
