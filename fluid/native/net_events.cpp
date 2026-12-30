// What blows up, as the client's own temporary entities tell it. See net_events.h.
#include "net_events.h"

#include <array>
#include <cmath>
#include <iterator>

namespace nl::fluid::net_events {
namespace {

// The game's object behind ours, for each class that is watched. The engine fills the game's object, not ours: object() is the game's.
class Relay final : public Networkable {
 public:
  void* unknown() override { return game->unknown(); }
  void release() override { game->release(); }
  ClientClass* client_class() override { return game->client_class(); }
  void should_transmit(int state) override { game->should_transmit(state); }
  void before_change(int type) override { game->before_change(type); }
  void after_change(int type) override { game->after_change(type); }
  void before_update(int type) override { game->before_update(type); }
  void after_update(int type) override;
  bool dormant() override { return game->dormant(); }
  int index() const override { return game->index(); }
  void receive(int type, void* message) override { game->receive(type, message); }
  void* object() override { return game->object(); }
  void recreated() override { game->recreated(); }

  Networkable* game = nullptr;
  int which = 0;
};

using Create = Networkable* (*)();
template <int N>
Networkable* create() noexcept;

struct Watched {
  const char* name;
  const char* table;
  Kind kind;
  Create ours;
  ClientClass* c = nullptr;  // while our function stands there, or somebody's who hands on to it
  Create game = nullptr;
  bool looked = false, sound = false;  // the game's object was looked at, and is one
  Variable at[3]{}, place{}, normal{}, scale{}, magnitude{}, radius{}, flags{}, material{};  // (no name: the class has none)
  Relay relay{};
};
// The first is what this is about. The others are puffs and blows that the game sends the same way, taken along where they are there.
Watched watched[]{
    {"CTEExplosion", "DT_TEExplosion", Kind::Explosion, &create<0>},
    {"CTEConcussiveExplosion", "DT_TEConcussiveExplosion", Kind::Concussion, &create<1>},
    {"CTESmoke", "DT_TESmoke", Kind::Smoke, &create<2>},
    {"CTEDust", "DT_TEDust", Kind::Dust, &create<3>},
};
// The client.dll that `watched` was filled from. It stays loaded as long as the game runs.
HMODULE home = nullptr;
bool opened = false;
DWORD thread = 0;
Arrived arrived = nullptr;
std::array<Event, kMostWaiting> waiting;
std::size_t count = 0;
std::uint64_t lost = 0;

float number(const void* object, const Variable& v, float otherwise = 0) noexcept {
  double n = 0;
  return v.name && read(object, v, n) ? static_cast<float>(n) : otherwise;
}
bool sensible(const Vec& v) noexcept {
  constexpr float kFar = 131072;
  return std::abs(v.x) <= kFar && std::abs(v.y) <= kFar && std::abs(v.z) <= kFar;
}
// False: it says of itself that it is nowhere, or there is no more room.
bool note(const Watched& w, const void* object) noexcept {
  Event e;
  e.kind = w.kind;
  if (w.place.name) {
    if (!read(object, w.place, e.origin)) return false;
  } else {
    constexpr float kNowhere = 1e9f;
    e.origin = {number(object, w.at[0], kNowhere), number(object, w.at[1], kNowhere), number(object, w.at[2], kNowhere)};
  }
  if (!sensible(e.origin)) return false;
  if (w.normal.name && (!read(object, w.normal, e.normal) || !sensible(e.normal))) e.normal = {};
  e.scale = number(object, w.scale);
  e.magnitude = number(object, w.magnitude);
  e.radius = number(object, w.radius);
  e.flags = static_cast<int>(number(object, w.flags));
  e.material = static_cast<int>(number(object, w.material));
  if (count == waiting.size()) return ++lost, false;
  waiting[count++] = e;
  return true;
}

void Relay::after_update(int type) {
  const bool noted = opened && GetCurrentThreadId() == thread && note(watched[which], game->object());
  game->after_update(type);
  if (noted && arrived) arrived();
}

template <int N>
Networkable* create() noexcept {
  auto& w = watched[N];
  auto* const game = w.game();
  if (!w.looked) {
    w.looked = true;
    w.sound = is_object(Image(home), game, kNetworkableSlots);
  }
  if (!game || !w.sound) return game;
  w.relay.game = game;
  w.relay.which = N;
  return &w.relay;
}

void take_variable(std::span<const Variable> all, Variable& to, std::initializer_list<const char*> names, bool vector) noexcept {
  for (const auto* name : names) {
    const auto* v = nl::fluid::find(all, name);
    if (v && (v->kind == Variable::Kind::Vector) == vector) return void(to = *v);
  }
}
bool attach(const Image& client, Watched& w, const char*& why) {
  if (w.c) return true;  // (somebody's function came after ours when the last map ended: ours is in the row still)
  auto* const c = find_class(client, w.name, w.table, why);
  if (!c) return false;
  if (c->create || !c->create_event) return why = "the class is not one of a temporary entity", false;
  const auto all = variables(client, c->table);
  take_variable(all, w.place, {"m_vecOrigin"}, true);
  for (int i = 0; i < 3; ++i) {
    static constexpr const char* kPart[]{"m_vecOrigin[0]", "m_vecOrigin[1]", "m_vecOrigin[2]"};
    take_variable(all, w.at[i], {kPart[i]}, false);
  }
  if (!w.place.name && !(w.at[0].name && w.at[1].name && w.at[2].name)) return why = "the class does not say where", false;
  take_variable(all, w.normal, {"m_vecNormal", "m_vecDirection"}, true);
  take_variable(all, w.scale, {"m_fScale", "m_flScale", "m_flSize"}, false);
  take_variable(all, w.magnitude, {"m_nMagnitude", "m_flSpeed"}, false);
  take_variable(all, w.radius, {"m_nRadius"}, false);
  take_variable(all, w.flags, {"m_nFlags"}, false);
  take_variable(all, w.material, {"m_chMaterialType"}, false);
  w.game = reinterpret_cast<Create>(c->create_event);
  w.looked = w.sound = false;
  if (InterlockedCompareExchangePointer(&c->create_event, reinterpret_cast<void*>(w.ours), reinterpret_cast<void*>(w.game)) != reinterpret_cast<void*>(w.game)) {
    return why = "the class changed meanwhile", false;
  }
  w.c = c;
  return true;
}

}  // namespace

bool open(HMODULE client, const char*& why) noexcept {
  if (opened) return true;
  try {
    if (home && client != home) return why = "the game's client is another one than before", false;
    const Image image(client);
    home = client;
    if (!attach(image, watched[0], why)) return false;
    const char* ignored = nullptr;
    for (std::size_t i = 1; i < std::size(watched); ++i) attach(image, watched[i], ignored);
  } catch (...) {
    return why = "out of memory", false;
  }
  thread = GetCurrentThreadId();
  count = 0;
  return opened = true;
}
void close() noexcept {
  opened = false;
  arrived = nullptr;
  count = 0;
  bool stay = false;
  for (auto& w : watched) {
    if (!w.c) continue;
    auto* const ours = reinterpret_cast<void*>(w.ours);
    if (InterlockedCompareExchangePointer(&w.c->create_event, reinterpret_cast<void*>(w.game), ours) == ours) w.c = nullptr;
    else stay = true;
  }
  HMODULE self = nullptr;
  if (stay) GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN, reinterpret_cast<LPCWSTR>(&close), &self);
}
bool is_open() noexcept { return opened; }
void on_arrival(Arrived tell) noexcept { arrived = tell; }
std::size_t take(std::span<Event> out) noexcept {
  const auto n = count < out.size() ? count : out.size();
  for (std::size_t i = 0; i < n; ++i) out[i] = waiting[i];
  for (std::size_t i = n; i < count; ++i) waiting[i - n] = waiting[i];
  count -= n;
  return n;
}
std::uint64_t dropped() noexcept { return lost; }

}  // namespace nl::fluid::net_events
