// A stand-in client.dll: classes with their tables of variables, temporary entities, a list of entities, in the shape of the game's (net_tables.h). The
// variants: NL_FAKE_TWO names two classes alike, NL_FAKE_OTHER has another table for the explosion, NL_FAKE_NO_PLACE does not say where it is.
#include "fakes.h"

#include <net_tables.h>

#include <cstring>
#include <iterator>

#define EXPORT extern "C" __declspec(dllexport)
using namespace nl::fluid;

// The game's own functions that write a number into an object, byte for byte; those of the last line are none that anybody knows.
#pragma section(".nlcode", read, execute)
#define CODE __declspec(allocate(".nlcode")) const unsigned char
CODE copy_int[]{0x8b, 0x41, 0x08, 0x41, 0x89, 0x00, 0xc3, 0xcc};
CODE copy_short[]{0x0f, 0xb7, 0x41, 0x08, 0x66, 0x41, 0x89, 0x00, 0xc3, 0xcc};
CODE copy_byte[]{0x0f, 0xb6, 0x41, 0x08, 0x41, 0x88, 0x00, 0xc3, 0xcc};
CODE copy_colour[]{0x8b, 0x51, 0x08, 0x8b, 0xc2, 0xc1, 0xe8, 0x18, 0x41, 0x88, 0x00, 0x8b, 0xc2, 0xc1, 0xe8, 0x10, 0x41, 0x88,
                   0x40, 0x01, 0x8b, 0xc2, 0xc1, 0xe8, 0x08, 0x41, 0x88, 0x40, 0x02, 0x41, 0x88, 0x50, 0x03, 0xc3, 0xcc};
CODE copy_handle[]{0x48, 0x83, 0xec, 0x38, 0x4d, 0x8b, 0xc8, 0x44, 0x8b, 0x41, 0x08, 0x41, 0x81, 0xf8, 0xff, 0xff, 0x7f, 0x00, 0x75, 0x0c,
                   0x41, 0xc7, 0x01, 0xff, 0xff, 0xff, 0xff, 0x48, 0x83, 0xc4, 0x38, 0xc3, 0x41, 0x8b, 0xd0, 0x41, 0xc1, 0xf8, 0x0d, 0x81,
                   0xe2, 0xff, 0x1f, 0x00, 0x00, 0x41, 0x8b, 0xc0, 0xc1, 0xe0, 0x0e, 0x0b, 0xc2, 0x41, 0x89, 0x01, 0xcc};
CODE does_more[]{0x53, 0x48, 0x83, 0xec, 0x20, 0x48, 0x83, 0xc4, 0x20, 0x5b, 0xc3, 0xcc, 0xcc, 0xcc, 0xcc, 0xcc};

namespace {
enum { kInt = 0, kFloat = 1, kVector = 2, kTime = 3, kText = 4, kTable = 6 };
void* code(const unsigned char* p) { return const_cast<unsigned char*>(p); }
RecvProp prop(const char* name, int type, int offset, void* proxy = nullptr, RecvTable* table = nullptr) {
  RecvProp p{};
  p.name = name;
  p.type = type;
  p.offset = offset;
  p.proxy = proxy;
  p.table = table;
  p.stride = -1;
  p.elements = 1;
  return p;
}

// Two base classes, as the game has them.
RecvProp base_props[]{prop("m_flSimulationTime", kInt, 0xb0, code(does_more)), prop("m_vecOrigin", kVector, 0x10), prop("m_nFlags", kInt, 0x1c, code(copy_int))};
RecvTable base_table{base_props, 3, nullptr, "DT_BaseEntity", false, false};
RecvProp temp_props[]{prop("should_never_see_this", kInt, 0, code(copy_int))};
RecvTable temp_table{temp_props, 1, nullptr, "DT_BaseTempEntity", false, false};
RecvProp particle_props[]{prop("baseclass", kTable, 0, nullptr, &temp_table), prop("m_vecOrigin[0]", kFloat, 0x20), prop("m_vecOrigin[1]", kFloat, 0x24),
                          prop("m_vecOrigin[2]", kFloat, 0x28)};
RecvTable particle_table{particle_props, 4, nullptr, "DT_TEParticleSystem", false, false};

#ifdef NL_FAKE_NO_PLACE
RecvTable* const explosion_base = &temp_table;
#else
RecvTable* const explosion_base = &particle_table;
#endif
RecvProp explosion_props[]{prop("baseclass", kTable, 0, nullptr, explosion_base), prop("m_fScale", kFloat, offsetof(fake::Explosion, scale)),
                           prop("m_nFlags", kInt, offsetof(fake::Explosion, flags), code(copy_int)),
                           prop("m_nRadius", kInt, offsetof(fake::Explosion, radius), code(copy_int)),
                           prop("m_nMagnitude", kInt, offsetof(fake::Explosion, magnitude), code(copy_int))};
#ifdef NL_FAKE_OTHER
RecvTable explosion_table{explosion_props, 5, nullptr, "DT_TEBang", false, false};
#else
RecvTable explosion_table{explosion_props, 5, nullptr, "DT_TEExplosion", false, false};
#endif
RecvProp concussion_props[]{prop("baseclass", kTable, 0, nullptr, &particle_table), prop("m_vecNormal", kVector, offsetof(fake::Concussion, normal)),
                            prop("m_flScale", kFloat, offsetof(fake::Concussion, scale)), prop("m_nRadius", kInt, offsetof(fake::Concussion, radius), code(copy_int)),
                            prop("m_nMagnitude", kInt, offsetof(fake::Concussion, magnitude), code(copy_int))};
RecvTable concussion_table{concussion_props, 5, nullptr, "DT_TEConcussiveExplosion", false, false};
RecvProp smoke_props[]{prop("baseclass", kTable, 0, nullptr, &temp_table), prop("m_vecOrigin", kVector, offsetof(fake::Smoke, origin)),
                       prop("m_nModelIndex", kInt, offsetof(fake::Smoke, model), code(does_more)), prop("m_fScale", kFloat, offsetof(fake::Smoke, scale))};
RecvTable smoke_table{smoke_props, 4, nullptr, "DT_TESmoke", false, false};
RecvProp dust_props[]{prop("baseclass", kTable, 0, nullptr, &particle_table), prop("m_flSize", kFloat, offsetof(fake::Dust, size)),
                      prop("m_flSpeed", kFloat, offsetof(fake::Dust, speed)), prop("m_vecDirection", kVector, offsetof(fake::Dust, direction))};
RecvTable dust_table{dust_props, 4, nullptr, "DT_TEDust", false, false};
RecvProp decal_props[]{prop("m_vecOrigin", kVector, offsetof(fake::WorldDecal, origin)),
                       prop("m_nIndex", kInt, offsetof(fake::WorldDecal, index), code(copy_int))};
RecvTable decal_table{decal_props, 2, nullptr, "DT_TEWorldDecal", false, false};

struct Fire {
  std::uint8_t before[0x10];
  float origin[3];
  int base_flags;
  float scale;
  int flags;
  std::uint8_t emits, two;
  short small;
  unsigned attached, nothing;
  std::uint8_t colour[4];
  float broken;
  double when;
  char text[8];
};
RecvProp nested_props[]{prop("m_flInner", kFloat, 0)};
RecvTable nested_table{nested_props, 1, nullptr, "DT_Nested", false, false};
RecvProp fire_props[]{prop("baseclass", kTable, 0, nullptr, &base_table),
                      prop("m_flScale", kFloat, offsetof(Fire, scale), code(does_more)),  // (a fraction may be written by anything)
                      prop("m_nFlags", kInt, offsetof(Fire, flags), code(copy_int)),
                      prop("m_bEmit", kInt, offsetof(Fire, emits), code(copy_byte)),
                      prop("m_nSmall", kInt, offsetof(Fire, small), code(copy_short)),
                      prop("m_hEntAttached", kInt, offsetof(Fire, attached), code(copy_handle)),
                      prop("m_hNothing", kInt, offsetof(Fire, nothing), code(copy_handle)),
                      prop("m_clrRender", kInt, offsetof(Fire, colour), code(copy_colour)),
                      prop("m_nSecret", kInt, offsetof(Fire, flags), code(does_more)),
                      prop("m_flBroken", kFloat, offsetof(Fire, broken)),
                      prop("m_flWhen", kTime, offsetof(Fire, when)),
                      prop("m_szText", kText, offsetof(Fire, text)),
                      prop("m_Nested", kTable, offsetof(Fire, scale), nullptr, &nested_table)};
RecvTable fire_table{fire_props, static_cast<int>(std::size(fire_props)), nullptr, "DT_FireSmoke", false, false};
struct Particles {
  int effect, active;
};
RecvProp system_props[]{prop("m_iEffectIndex", kInt, 0, code(copy_int)), prop("m_bActive", kInt, 4, code(copy_byte))};
RecvTable system_table{system_props, 2, nullptr, "DT_ParticleSystem", false, false};

// The network's side of an object of the game's: thirteen functions, and a place that the variables' offsets count from, which is not its own.
template <class T>
class Object : public Networkable {
 public:
  explicit Object(ClientClass* c) : class_(c) {}
  void* unknown() override { return this; }
  void release() override {}
  ClientClass* client_class() override { return class_; }
  void should_transmit(int) override {}
  void before_change(int) override {}
  void after_change(int) override {}
  void before_update(int) override { ++before; }
  void after_update(int) override {
    ++drawn;
    last = data;
  }
  bool dormant() override { return false; }
  int index() const override { return -1; }
  void receive(int, void*) override {}
  void* object() override { return &data; }
  void recreated() override {}

  T data{}, last{};
  int before = 0, drawn = 0;

 private:
  ClientClass* class_;
};

extern ClientClass classes[];
Object<fake::Explosion> explosion(&classes[0]);
Object<fake::Concussion> concussion(&classes[1]);
Object<fake::Smoke> smoke(&classes[2]);
Object<fake::Dust> dust(&classes[3]);
Object<fake::WorldDecal> decal(&classes[fake::kWorldDecal]);
Networkable* create_explosion() { return &explosion; }
Networkable* create_concussion() { return &concussion; }
Networkable* create_smoke() { return &smoke; }
Networkable* create_dust() { return &dust; }
Networkable* create_decal() { return &decal; }
Networkable* create_entity() { return nullptr; }

ClientClass classes[]{
    {nullptr, reinterpret_cast<void*>(&create_explosion), "CTEExplosion", &explosion_table, &classes[1], 0},
    {nullptr, reinterpret_cast<void*>(&create_concussion), "CTEConcussiveExplosion", &concussion_table, &classes[2], 0},
    {nullptr, reinterpret_cast<void*>(&create_smoke), "CTESmoke", &smoke_table, &classes[3], 0},
    {nullptr, reinterpret_cast<void*>(&create_dust), "CTEDust", &dust_table, &classes[4], 0},
    {reinterpret_cast<void*>(&create_entity), nullptr, "CFireSmoke", &fire_table, &classes[5], 0},
    {reinterpret_cast<void*>(&create_entity), nullptr, "CParticleSystem", &system_table, nullptr, 0},
    // The decal class precedes the explosion classes, as in the live client's list.
    {nullptr, reinterpret_cast<void*>(&create_decal), "CTEWorldDecal", &decal_table, &classes[0], 0},
};
#ifdef NL_FAKE_TWO
const char** second = &classes[0].name;  // (kept: see nl_two)
const char* named_twice = "CTEExplosion";
#endif

Object<Fire> fire(&classes[4]);
Object<Particles> particles(&classes[5]);
Object<Fire> strange(reinterpret_cast<ClientClass*>(&fire_table));  // (says that its class is something else)
Networkable* entities[8192]{};
// The client's list of entities: nine functions, the first of which is the one that counts.
class List {
 public:
  virtual Networkable* networkable(int index) { return index >= 0 && index < 8192 ? entities[index] : nullptr; }
  virtual void* a() { return nullptr; }
  virtual void* b() { return nullptr; }
  virtual void* c() { return nullptr; }
  virtual void* d() { return nullptr; }
  virtual int e() { return 0; }
  virtual int f() { return 0; }
  virtual void g() {}
  virtual int h() { return 0; }
} list;

template <class T>
int fire_one(ClientClass& c, const void* data, std::size_t size) {
  auto* const n = reinterpret_cast<Networkable* (*)()>(c.create_event)();
  if (!n || size != sizeof(T)) return 0;
  n->before_update(0);
  std::memcpy(n->object(), data, size);
  n->after_update(0);
  return 1;
}
}  // namespace

EXPORT int nl_fire(int which, const void* data, std::size_t size) {
  switch (which) {
    case fake::kExplosion: return fire_one<fake::Explosion>(classes[0], data, size);
    case fake::kConcussion: return fire_one<fake::Concussion>(classes[1], data, size);
    case fake::kSmoke: return fire_one<fake::Smoke>(classes[2], data, size);
    case fake::kWorldDecal: return fire_one<fake::WorldDecal>(classes[fake::kWorldDecal], data, size);
    default: return fire_one<fake::Dust>(classes[3], data, size);
  }
}
EXPORT int nl_drawn(int which) {
  if (which == fake::kWorldDecal) return decal.drawn;
  return which == 0 ? explosion.drawn : which == 1 ? concussion.drawn : which == 2 ? smoke.drawn : dust.drawn;
}
EXPORT const void* nl_last(int which) {
  if (which == fake::kWorldDecal) return &decal.last;
  return which == 0 ? static_cast<const void*>(&explosion.last) : which == 1 ? &concussion.last : which == 2 ? static_cast<const void*>(&smoke.last) : &dust.last;
}
EXPORT void* nl_function(int which, void* other) {
  auto* const before = classes[which].create_event;
  if (other) classes[which].create_event = other;
  return before;
}
EXPORT void nl_put(int index, void* networkable) { entities[index] = static_cast<Networkable*>(networkable); }
#ifdef NL_FAKE_TWO
EXPORT const char* nl_two() { return second == &named_twice ? *second : named_twice; }
#endif
EXPORT void* CreateInterface(const char* name, int* result) {
  if (result) *result = 0;
  if (std::strcmp(name, "VClientEntityList003")) return nullptr;
  fire.data = {{}, {100, 200, -300}, 77, 96, 3, 1, 2, -5, (9u << 14) | 1234u, 0xffffffffu, {255, 51, 0, 128}, 0, 5.5, "text"};
  const unsigned nan = 0x7fc00000u;
  std::memcpy(&fire.data.broken, &nan, sizeof(nan));
  particles.data = {2, 1};
  entities[fake::kFire] = &fire;
  entities[fake::kParticles] = &particles;
  entities[fake::kStrange] = &strange;
  return &list;
}
