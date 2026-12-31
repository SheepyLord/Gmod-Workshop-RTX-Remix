// A stand-in engine.dll: the lists of names that a server sends, as entity_vars.cpp asks for them (INetworkStringTableContainer, INetworkStringTable).
#include <cstring>

namespace {
class Table {
 public:
  explicit Table(bool is_decal_table = false) : decals_(is_decal_table) {}
  virtual void deleting() {}
  virtual const char* title() const { return decals_ ? "decalprecache" : "ParticleEffectNames"; }
  virtual int id() const { return 7; }
  virtual int count() const { return decals_ ? 9 : 3; }
  virtual int most() const { return 1024; }
  virtual int bits() const { return 10; }
  virtual void set_tick(int) {}
  virtual bool changed_since(int) const { return false; }
  virtual int add(bool, const char*, int, const void*) { return -1; }
  virtual const char* text(int index) {
    static constexpr const char* kNames[]{"", "error", "fire_large_01"};
    static constexpr const char* kDecals[]{"", "decals/blood4_subrect", "decals/yblood6_subrect", "decals/blood9_subrect",
        "decals/yblood7_subrect", "decals/blood1", "decals/blood3_subrect_extra", "decals/bloodstain_001", "decals/scorch"};
    return decals_ ? kDecals[index] : kNames[index];
  }
  virtual void a() {}
  virtual void b() {}
  virtual void c() {}
  virtual void d() {}
  virtual void e() {}
  virtual void f() {}
 private:
  bool decals_;
} table, decals(true);
class Tables {
 public:
  virtual void deleting() {}
  virtual void* create(const char*, int, int, int) { return nullptr; }
  virtual void remove_all() {}
  virtual void* find(const char* name) const {
    if (!std::strcmp(name, "decalprecache")) return &decals;
    return std::strcmp(name, "ParticleEffectNames") ? nullptr : static_cast<void*>(&table);
  }
  virtual void* a() { return nullptr; }
  virtual int b() { return 1; }
  virtual void* c() { return nullptr; }
  virtual void d() {}
} tables;
}  // namespace

extern "C" __declspec(dllexport) void* CreateInterface(const char* name, int* result) {
  if (result) *result = 0;
  return std::strcmp(name, "VEngineClientStringTable001") ? nullptr : static_cast<void*>(&tables);
}
