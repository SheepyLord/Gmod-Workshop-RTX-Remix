// RTXFluidNative: what the add-on's Lua needs of the renderer and of the game's client (README.md). For the client's Lua only, on its main thread.
//
// No function holds anything of this module's while Lua may run, and any push of a value may run some (ADR 0454): what goes back is copied into plain numbers
// first, nothing that a Lua error on its way out would leave behind is alive then, and there is no lock.
#include "blood_lua.h"
#include "entity_vars.h"
#include "net_events.h"
#include "renderer.h"

#include <GarrysMod/Lua/Interface.h>

#include <array>
#include <cmath>
#include <cstring>
#include <utility>

namespace {
using GarrysMod::Lua::ILuaBase;
namespace Type = GarrysMod::Lua::Type;
using namespace nl::fluid;

ILuaBase* owner = nullptr;
lua_State* state = nullptr;  // the client's own, not one of its coroutines
Renderer renderer;
int told = -1;  // the function that is called when something blew up
int mark = -1;  // optional confirmation of an owned world blood decal
const char* events_why = "not asked for";
const char* entities_why = nullptr;

// Why a call did nothing. Only texts that stand in this file: no memory goes with them.
struct Refused {
  const char* why;
};
void need(bool fine, const char* why) {
  if (!fine) throw Refused{why};
}

int absolute(ILuaBase* l, int index) { return index > 0 ? index : l->Top() + index + 1; }
void get(ILuaBase* l, int index, int key) {
  index = absolute(l, index);
  l->PushNumber(key);
  l->RawGet(index);
}
// Pushes table[key] and says whether there is anything.
bool get(ILuaBase* l, int index, const char* key) {
  index = absolute(l, index);
  l->PushString(key);
  l->RawGet(index);
  if (!l->IsType(-1, Type::Nil)) return true;
  l->Pop();
  return false;
}
void set(ILuaBase* l, const char* key) {  // the table below the top gets what is on it
  l->PushString(key);
  l->Insert(-2);
  l->RawSet(-3);
}
void set(ILuaBase* l, int key) {
  l->PushNumber(key);
  l->Insert(-2);
  l->RawSet(-3);
}
void push(ILuaBase* l, const Vec& v) {
  Vector out;
  out.x = v.x;
  out.y = v.y;
  out.z = v.z;
  l->PushVector(out);
}

double number(ILuaBase* l, int index, double low, double high) {
  need(l->IsType(index, Type::Number), "expected a number");
  const double n = l->GetNumber(index);
  need(std::isfinite(n) && n >= low && n <= high, "a number is out of its range");
  return n;
}
std::uint32_t whole(ILuaBase* l, int index, double low, double high) {
  const double n = number(l, index, low, high);
  need(n == std::floor(n), "expected a whole number");
  return static_cast<std::uint32_t>(n);
}
void vector(ILuaBase* l, int index, double low, double high, float (&out)[3]) {
  if (l->IsType(index, Type::Vector)) {
    const auto& v = l->GetVector(index);
    out[0] = v.x;
    out[1] = v.y;
    out[2] = v.z;
  } else {
    need(l->IsType(index, Type::Table), "expected a vector");
    index = absolute(l, index);
    for (int i = 0; i < 3; ++i) {
      get(l, index, i + 1);
      out[i] = static_cast<float>(number(l, -1, low, high));
      l->Pop();
    }
  }
  for (const float n : out) need(std::isfinite(n) && n >= low && n <= high, "a vector is out of its range");
}
constexpr double kFar = RTXFLUID_MAX_COORDINATE, kFast = 20000, kLarge = 8192;
void place(ILuaBase* l, int index, float (&out)[3]) { vector(l, index, -kFar, kFar, out); }
void option(ILuaBase* l, int table, const char* key, double low, double high, float& out) {
  if (!get(l, table, key)) return;
  out = static_cast<float>(number(l, -1, low, high));
  l->Pop();
}
void option(ILuaBase* l, int table, const char* key, double low, double high, float (&out)[3]) {
  if (!get(l, table, key)) return;
  vector(l, -1, low, high, out);
  l->Pop();
}
void option(ILuaBase* l, int table, const char* key, std::uint32_t& out) {
  if (!get(l, table, key)) return;
  out = whole(l, -1, 0, 0xffffffffu);
  l->Pop();
}
bool options(ILuaBase* l, int index) {
  if (l->Top() < index || l->IsType(index, Type::Nil)) return false;
  need(l->IsType(index, Type::Table), "expected a table of options");
  return true;
}

int refused(ILuaBase* l, const char* why) {
  l->PushBool(false);
  l->PushString(why);
  return 2;
}
int answer(ILuaBase* l, int result) {
  if (result != RTXFLUID_OK) return refused(l, reason(result));
  l->PushBool(true);
  return 1;
}
// Runs a function of the table. One that does not get what it needs answers false and why, and no Lua error is raised here.
template <class F>
int guarded(ILuaBase* l, F&& run) {
  const int top = l->Top();
  const char* why = nullptr;
  try {
    if (l != owner) why = "RTXFluidNative is the client's";
    else return run();
  } catch (const Refused& r) {
    why = r.why;
  }
  if (l->Top() > top) l->Pop(l->Top() - top);
  return refused(l, why);
}
template <class F>
int with_renderer(ILuaBase* l, F&& run) {
  return guarded(l, [&] {
    const char* why = nullptr;
    if (!renderer.open(why)) return refused(l, why);
    return run();
  });
}

// Whether the renderer can, whether explosions are noticed, whether entities can be asked: each true, or false; and each time why not.
LUA_FUNCTION_STATIC(State) {
  return guarded(LUA, [&] {
    const char* why = nullptr;
    const bool can = renderer.open(why);
    const auto say = [&](bool fine, const char* why_not) {
      LUA->PushBool(fine);
      if (fine || !why_not) LUA->PushNil();
      else LUA->PushString(why_not);
    };
    say(can, why);
    say(net_events::is_open(), events_why);
    say(entity_vars::is_open(), entities_why);
    return 6;
  });
}
// (id, kind, from, to, radius, {flags, velocity, strength, color, opacity, seconds, hide})
LUA_FUNCTION_STATIC(SetSource) {
  return with_renderer(LUA, [&] {
    rtxfluid_Source s{};
    s.structSize = sizeof(s);
    s.strength = s.opacity = s.color[0] = s.color[1] = s.color[2] = 1;
    const auto id = whole(LUA, 1, 1, 0xffffffffu);
    s.kind = whole(LUA, 2, 0, RTXFLUID_KINDS - 1);
    place(LUA, 3, s.from);
    place(LUA, 4, s.to);
    s.radius = static_cast<float>(number(LUA, 5, .1, kLarge));
    if (options(LUA, 6)) {
      option(LUA, 6, "flags", s.flags);
      option(LUA, 6, "velocity", -kFast, kFast, s.velocity);
      option(LUA, 6, "strength", 0, 16, s.strength);
      option(LUA, 6, "color", 0, 16, s.color);
      option(LUA, 6, "opacity", 0, 16, s.opacity);
      option(LUA, 6, "seconds", 0, 86400, s.seconds);
      option(LUA, 6, "hide", 0, kLarge, s.hideRadius);
    }
    return answer(LUA, renderer.set_source(id, &s));
  });
}
LUA_FUNCTION_STATIC(EndSource) {
  return with_renderer(LUA, [&] { return answer(LUA, renderer.set_source(whole(LUA, 1, 1, 0xffffffffu), nullptr)); });
}
// 0 not known, 1 waits for a picture, 2 is simulated, 3 there is no room for it.
LUA_FUNCTION_STATIC(SourceState) {
  return with_renderer(LUA, [&] {
    LUA->PushNumber(renderer.source_state(whole(LUA, 1, 1, 0xffffffffu)));
    return 1;
  });
}
// (position, {flags, normal, radius, strength, dust, hide})
LUA_FUNCTION_STATIC(Explode) {
  return with_renderer(LUA, [&] {
    rtxfluid_Blast b{};
    b.structSize = sizeof(b);
    b.radius = 130;
    b.strength = 1;
    place(LUA, 1, b.position);
    if (options(LUA, 2)) {
      option(LUA, 2, "flags", b.flags);
      option(LUA, 2, "normal", -1.01, 1.01, b.normal);
      option(LUA, 2, "radius", 1, kLarge, b.radius);
      option(LUA, 2, "strength", 0, 16, b.strength);
      option(LUA, 2, "dust", 0, 16, b.dustColor);
      option(LUA, 2, "hide", 0, kLarge, b.hideRadius);
    }
    return answer(LUA, renderer.explode(&b));
  });
}
// (numbers, count): ten numbers a body, its two ends, its radius and its speed. At most RTXFLUID_MAX_BODIES.
LUA_FUNCTION_STATIC(SetBodies) {
  return with_renderer(LUA, [&] {
    need(LUA->IsType(1, Type::Table), "expected the bodies' numbers");
    const auto count = whole(LUA, 2, 0, RTXFLUID_MAX_BODIES);
    rtxfluid_Body bodies[RTXFLUID_MAX_BODIES]{};
    static_assert(sizeof(rtxfluid_Body) == 10 * sizeof(float));
    for (std::uint32_t i = 0; i < count; ++i) {
      float n[10];
      for (int k = 0; k < 10; ++k) {
        get(LUA, 1, static_cast<int>(i) * 10 + k + 1);
        n[k] = static_cast<float>(k == 6 ? number(LUA, -1, .1, kLarge) : number(LUA, -1, -kFar, kFar));
        LUA->Pop();
      }
      std::memcpy(&bodies[i], n, sizeof(n));
    }
    return answer(LUA, renderer.set_bodies(count ? bodies : nullptr, count, sizeof(rtxfluid_Body)));
  });
}
std::uint64_t hash(ILuaBase* l, int index) {
  need(l->IsType(index, Type::String), "expected a texture's hash as text");
  unsigned length = 0;
  const auto* text = l->GetString(index, &length);
  need(text && length > 2 && length <= 18 && text[0] == '0' && (text[1] == 'x' || text[1] == 'X'), "a texture's hash is 0x and up to sixteen digits");
  std::uint64_t value = 0;
  for (unsigned i = 2; i < length; ++i) {
    const char c = text[i];
    const int digit = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
    need(digit >= 0, "a texture's hash is 0x and up to sixteen digits");
    value = value << 4 | static_cast<unsigned>(digit);
  }
  return value;
}
// ({"0x...", ...}): the pictures that sources and blasts may take the place of. At most RTXFLUID_MAX_SPRITES.
LUA_FUNCTION_STATIC(SetSprites) {
  return with_renderer(LUA, [&] {
    need(LUA->IsType(1, Type::Table), "expected a list of hashes");
    const int count = LUA->ObjLen(1);
    need(count >= 0 && count <= static_cast<int>(RTXFLUID_MAX_SPRITES), "too many hashes");
    std::uint64_t hashes[RTXFLUID_MAX_SPRITES]{};
    for (int i = 0; i < count; ++i) {
      get(LUA, 1, i + 1);
      hashes[i] = hash(LUA, -1);
      LUA->Pop();
    }
    return answer(LUA, renderer.set_sprites(count ? hashes : nullptr, static_cast<std::uint32_t>(count)));
  });
}
LUA_FUNCTION_STATIC(Clear) {
  return with_renderer(LUA, [&] { return answer(LUA, renderer.clear()); });
}
// (how fast the game's time goes: 1, 0 while it stands still). For a second; then the matter's own time goes on.
LUA_FUNCTION_STATIC(TimeScale) {
  return with_renderer(LUA, [&] {
    const double scale = LUA->CheckNumber(1);
    need(scale >= 0 && scale <= 10, "a speed from 0 to 10");
    return answer(LUA, renderer.time_scale(static_cast<float>(scale)));
  });
}
LUA_FUNCTION_STATIC(Stats) {
  return with_renderer(LUA, [&] {
    rtxfluid_Stats s{};
    s.structSize = sizeof(s);
    if (const int result = renderer.stats(&s); result != RTXFLUID_OK) return refused(LUA, reason(result));
    const std::pair<const char*, double> all[]{
        {"running", s.running}, {"volumes", s.volumes}, {"cells", s.cells}, {"sources", s.sources}, {"lights", s.lights}, {"hidden", s.hiddenSprites},
        {"lowered", s.lowered}, {"memory", static_cast<double>(s.memoryBytes)}, {"ms", s.gpuMilliseconds}, {"view", s.viewMilliseconds}, {"matter", s.matter},
        {"refused", static_cast<double>(s.refused)}, {"dropped", static_cast<double>(net_events::dropped())}};
    LUA->CreateTable();
    for (const auto& [name, value] : all) {
      LUA->PushNumber(std::isfinite(value) ? value : 0);
      set(LUA, name);
    }
    return 1;
  });
}

// Only a recognised blood material reaches Lua. An error, absent listener or anything but
// an explicit true leaves this decal to the game. No engine or Lua table pointer crosses the call.
bool world_blood(Vec at, int index) noexcept {
  auto* const l = owner;
  if (!l || mark < 0) return false;
  const int ordinal = entity_vars::blood_decal(index);
  if (!ordinal) return false;
  auto* const before = l->GetState();
  l->SetState(state);
  l->ReferencePush(mark);
  push(l, at);
  l->PushNumber(ordinal < 0 ? 1 : 0);
  l->PushNumber(std::abs(ordinal));
  const bool placed = l->PCall(3, 1, 0) == 0 && l->IsType(-1, Type::Bool) && l->GetBool(-1);
  l->Pop();
  l->SetState(before);
  return placed;
}
void stop_world_blood() {
  const char* why = nullptr;
  net_events::on_world_blood(nullptr, nullptr, why);
  if (mark >= 0 && owner) owner->ReferenceFree(mark);
  mark = -1;
}
LUA_FUNCTION_STATIC(OnBloodDecal) {
  return guarded(LUA, [&] {
    const bool wanted = LUA->Top() >= 1 && !LUA->IsType(1, Type::Nil);
    need(!wanted || LUA->IsType(1, Type::Function), "expected a function");
    if (!wanted) stop_world_blood();
    else {
      const char* why = nullptr;
      if (mark < 0 && !net_events::on_world_blood(GetModuleHandleW(L"client.dll"), &world_blood, why))
        return refused(LUA, why ? why : "world decals unavailable");
      LUA->Push(1);
      const int ref = LUA->ReferenceCreate();
      if (mark >= 0) owner->ReferenceFree(mark);
      mark = ref;
    }
    LUA->PushBool(true);
    return 1;
  });
}

// Something blew up: the function that Lua gave is called now, from within the engine's handling of it, as Lua's own effects are.
void arrived() noexcept {
  auto* const l = owner;
  if (!l || told < 0) return;
  auto* const before = l->GetState();
  l->SetState(state);
  l->ReferencePush(told);
  if (l->PCall(0, 0, 0)) l->Pop();
  l->SetState(before);
}
void quiet() {
  net_events::close();
  events_why = "not asked for";
  if (told >= 0 && owner) owner->ReferenceFree(told);
  told = -1;
}
// (function or nothing): from now on it is called when something blew up, and asks Events() what; nothing: the game's explosions are left alone.
LUA_FUNCTION_STATIC(OnEvent) {
  return guarded(LUA, [&] {
    const bool wanted = LUA->Top() >= 1 && !LUA->IsType(1, Type::Nil);
    need(!wanted || LUA->IsType(1, Type::Function), "expected a function");
    quiet();
    if (wanted) {
      events_why = nullptr;
      if (!net_events::open(GetModuleHandleW(L"client.dll"), events_why)) return refused(LUA, events_why ? events_why : "not possible");
      LUA->Push(1);
      told = LUA->ReferenceCreate();
      net_events::on_arrival(&arrived);
    }
    LUA->PushBool(true);
    return 1;
  });
}
// What blew up since the last time, or nothing: a list of {kind, position, normal, scale, magnitude, radius, flags, material}.
LUA_FUNCTION_STATIC(Events) {
  return guarded(LUA, [&] {
    std::array<net_events::Event, net_events::kMostWaiting> events;
    const auto count = net_events::take(events);
    if (!count) return 0;
    LUA->CreateTable();
    for (std::size_t i = 0; i < count; ++i) {
      static constexpr const char* kKinds[]{"explosion", "concussion", "smoke", "dust"};
      const auto& e = events[i];
      LUA->CreateTable();
      LUA->PushString(kKinds[static_cast<std::size_t>(e.kind)]);
      set(LUA, "kind");
      push(LUA, e.origin);
      set(LUA, "position");
      push(LUA, e.normal);
      set(LUA, "normal");
      const std::pair<const char*, double> numbers[]{
          {"scale", e.scale}, {"magnitude", e.magnitude}, {"radius", e.radius}, {"flags", e.flags}, {"material", e.material}};
      for (const auto& [name, value] : numbers) {
        LUA->PushNumber(value);
        set(LUA, name);
      }
      set(LUA, static_cast<int>(i) + 1);
    }
    return 1;
  });
}
// (entity's index): a table of the variables that the server sends for it, by name: numbers, vectors, colours as vectors from 0 to 1, entities as their index
// (-1 for none); .class the network's name of its class, .effect what a particle system shows.
LUA_FUNCTION_STATIC(EntityVars) {
  return guarded(LUA, [&] {
    const auto index = static_cast<int>(whole(LUA, 1, 0, 8191));
    entity_vars::Found found;
    const char* why = nullptr;
    if (!entity_vars::look(index, found, why)) return refused(LUA, why);
    struct Copy {
      const char* name;
      bool is_vector;
      double number;
      Vec vector;
    };
    std::array<Copy, 192> copies;
    std::size_t count = 0;
    for (const auto& v : found.variables) {
      if (count == copies.size()) break;
      auto& c = copies[count];
      c = {v.name, v.kind == Variable::Kind::Vector || v.kind == Variable::Kind::Colour, 0, {}};
      if (c.is_vector ? read(found.object, v, c.vector) : read(found.object, v, c.number)) ++count;
    }
    // (the class's name and the effect's are the game's own constants; an effect's name may go with its table)
    char effect[128]{};
    if (found.effect) strncpy_s(effect, found.effect, _TRUNCATE);
    const auto* const name = found.class_name.data();
    LUA->CreateTable();
    // From the last to the first: a class's own variable stands before one of the same name in its base class, and has the last word.
    for (auto i = count; i-- > 0;) {
      if (copies[i].is_vector) push(LUA, copies[i].vector);
      else LUA->PushNumber(copies[i].number);
      set(LUA, copies[i].name);
    }
    LUA->PushString(name);
    set(LUA, "class");
    if (effect[0]) {
      LUA->PushString(effect);
      set(LUA, "effect");
    }
    return 1;
  });
}
}  // namespace

GMOD_MODULE_OPEN() {
  LUA->PushSpecial(GarrysMod::Lua::SPECIAL_GLOB);
  LUA->PushString("CLIENT");
  LUA->RawGet(-2);
  const bool client = LUA->IsType(-1, Type::Bool) && LUA->GetBool(-1);
  LUA->Pop(2);
  if (!client || (owner && owner != LUA)) {
    LUA->PushNil();
    return 1;
  }
  owner = LUA;
  state = LUA->GetState();
  entity_vars::open(GetModuleHandleW(L"client.dll"), GetModuleHandleW(L"engine.dll"), entities_why);
  LUA->CreateTable();
  const std::pair<const char*, GarrysMod::Lua::CFunc> functions[]{
      {"State", State},           {"SetSource", SetSource}, {"EndSource", EndSource}, {"SourceState", SourceState}, {"Explode", Explode},
      {"SetBodies", SetBodies},   {"SetSprites", SetSprites}, {"Clear", Clear}, {"TimeScale", TimeScale},       {"Stats", Stats},             {"OnEvent", OnEvent},
      {"Events", Events},         {"EntityVars", EntityVars}, {"OnBloodDecal", OnBloodDecal}};
  for (const auto& [name, function] : functions) {
    LUA->PushCFunction(function);
    set(LUA, name);
  }
  open_blood(LUA);
  LUA->PushSpecial(GarrysMod::Lua::SPECIAL_GLOB);
  LUA->PushString("RTXFluidNative");
  LUA->Push(-3);
  LUA->RawSet(-3);
  LUA->Pop();
  return 1;
}
GMOD_MODULE_CLOSE() {
  if (LUA != owner) return 0;
  close_blood();
  stop_world_blood();
  quiet();
  entity_vars::close();
  if (renderer.clear) renderer.clear();
  renderer.close();
  owner = nullptr;
  state = nullptr;
  return 0;
}
