// The light of static props is computed once in a renderer switch. See prop_light.h.
#include "prop_light.h"

#include "image_memory.h"
#include "queue_check.h"

#include <cstdlib>
#include <cstring>
#include <iterator>
#include <string_view>
#include <utility>

namespace nl::engine_guard::prop_light {
namespace {
using image_memory::readable;
constexpr int any = -1;

// CModelRender::RestoreAllStaticPropColorData: push rsi; sub rsp, 20h; cmp qword ptr [the map], 0; mov rsi, rcx; je the end;
// mov [rsp + 30h], rbx; mov [rsp + 38h], rbp; call the function below.
constexpr int kRestore[] = {0x40, 0x56, 0x48, 0x83, 0xec, 0x20, 0x48, 0x83, 0x3d, any,  any,  any, any, 0x00, 0x48, 0x8b, 0xf1,
                            0x74, 0x6f, 0x48, 0x89, 0x5c, 0x24, 0x30, 0x48, 0x89, 0x6c, 0x24, 0x38, 0xe8, any, any, any, any};
constexpr std::size_t kCall = 30;
// InvalidateStaticLightingCache, all of it: for each prop of the list, forget that its light is computed and for whom, and
// ask for it: and [prop + 1e8h], ~4; mov [prop + 220h], 0; LightcacheGetStatic(prop, nullptr, 1); mov prop, [prop + 218h].
constexpr int kInvalidate[] = {
    0x40, 0x53, 0x48, 0x83, 0xec, 0x20, 0x48, 0x8b, 0x1d, any,  any,  any,  any,  0x48, 0x85, 0xdb, 0x74, 0x3a, 0x48, 0x89, 0x7c,
    0x24, 0x30, 0x33, 0xff, 0x0f, 0x1f, 0x80, 0x00, 0x00, 0x00, 0x00, 0x83, 0xa3, 0xe8, 0x01, 0x00, 0x00, 0xfb, 0x33, 0xd2, 0x48,
    0x8b, 0xcb, 0x89, 0xbb, 0x20, 0x02, 0x00, 0x00, 0x44, 0x8d, 0x42, 0x01, 0xe8, any,  any,  any,  any,  0x48, 0x8b, 0x9b, 0x18,
    0x02, 0x00, 0x00, 0x48, 0x85, 0xdb, 0x75, 0xd9, 0x48, 0x8b, 0x7c, 0x24, 0x30, 0x48, 0x83, 0xc4, 0x20, 0x5b, 0xc3};
constexpr std::size_t kList = 9;

struct Prop {
  std::byte before[0x1e8];
  std::uint32_t flags;
  std::byte between[0x218 - 0x1ec];
  Prop* next;
  std::uint32_t asked;
};
static_assert(offsetof(Prop, flags) == 0x1e8 && offsetof(Prop, next) == 0x218 && offsetof(Prop, asked) == 0x220);
constexpr std::uint32_t kComputed = 4;

Prop** g_first = nullptr;
Prop* g_hidden = nullptr;

// ConVar and IConVar of Valve's public SDK. The numbers beside the text are stored differently on the x86-64 branch.
constexpr std::size_t kInterface = 0x30, kParent = 0x38, kText = 0x48;
struct Variable {
  const char* name;
  int for_source;
  std::byte* object = nullptr;
  int before = 0;
  bool raised = false;

  template <class T>
  T field(std::size_t at) const noexcept {
    T value;
    std::memcpy(&value, object + at, sizeof(value));
    return value;
  }
  int value() const noexcept {
    const auto* const text = field<const char*>(kText);
    return text ? std::atoi(text) : 0;
  }
};
// How much of the light that the map's surfaces throw back reaches a model, and how many of the map's lights shine on one.
Variable g_variables[] = {{"r_radiosity", 4}, {"r_worldlights", 4}};
std::size_t g_set = 0;  // the place of IConVar::SetValue(int)

template <std::size_t N>
bool same(const std::uint8_t* code, const int (&pattern)[N]) noexcept {
  for (std::size_t i = 0; i < N; ++i)
    if (pattern[i] != any && code[i] != pattern[i]) return false;
  return true;
}
const std::uint8_t* target(const std::uint8_t* operand) noexcept {
  std::int32_t offset = 0;
  std::memcpy(&offset, operand, sizeof(offset));
  return operand + sizeof(offset) + offset;
}

// An object whose class the game's own type information names, with at least that many virtual functions.
bool is_a(const void* object, std::string_view type, std::size_t functions) {
  const std::uintptr_t* table = nullptr;
  if (!readable(object, sizeof(table))) return false;
  std::memcpy(&table, object, sizeof(table));
  return readable(table, functions * sizeof(void*)) && queue_check::rtti_name(reinterpret_cast<std::uintptr_t>(table)) == type;
}
template <class Fn>
Fn slot(void* object, std::size_t index) noexcept {
  return reinterpret_cast<Fn>((*static_cast<void***>(object))[index]);
}
void set(const Variable& variable, int value) noexcept {
  void* const face = variable.object + kInterface;
  slot<void (*)(void*, int)>(face, g_set)(face, value);
}
}  // namespace

const void* list_of(const std::uint8_t* restore, IsCode is_code) noexcept {
  if (!is_code(restore, sizeof(kRestore) / sizeof(int)) || !same(restore, kRestore)) return nullptr;
  const std::uint8_t* const invalidate = target(restore + kCall);
  if (!is_code(invalidate, sizeof(kInvalidate) / sizeof(int)) || !same(invalidate, kInvalidate)) return nullptr;
  return target(invalidate + kList);
}

const char* prepare(HMODULE engine, const void* restore) noexcept {
  g_first = nullptr;
  static HMODULE module = nullptr;
  module = engine;
  const void* const list = list_of(static_cast<const std::uint8_t*>(restore),
                                   [](const void* p, std::size_t bytes) { return readable(p, bytes, module, true); });
  if (!list) return "another way to restore the light of props";
  if (reinterpret_cast<std::uintptr_t>(list) % alignof(Prop*) || !readable(list, sizeof(Prop*), engine)) return "the list of props";
  g_first = static_cast<Prop**>(const_cast<void*>(list));
  return nullptr;
}

const char* prepare_variables(HMODULE vstdlib, bool modern) noexcept {
  for (auto& variable : g_variables) variable = {variable.name, variable.for_source};
  // Seven more members of ICvar on x86-64, and one more SetValue, for a colour.
  const std::size_t find = modern ? 16 : 12, name = modern ? 4 : 3;
  g_set = modern ? 1 : 0;
  try {
    using Factory = void* (*)(const char*, int*);
    const auto factory = vstdlib ? reinterpret_cast<Factory>(GetProcAddress(vstdlib, "CreateInterface")) : nullptr;
    void* const console = factory ? factory(modern ? "VEngineCvar007" : "VEngineCvar004", nullptr) : nullptr;
    if (!is_a(console, ".?AVCCvar@@", find + 1)) return "unknown console";
    std::byte* found[std::size(g_variables)]{};
    for (std::size_t i = 0; i < std::size(found); ++i) {
      const std::string_view wanted = g_variables[i].name;
      auto* const object = static_cast<std::byte*>(slot<void* (*)(void*, const char*)>(console, find)(console, wanted.data()));
      std::byte* const face = object + kInterface;
      if (!is_a(object, ".?AVConVar@@", 1) || !is_a(face, ".?AVConVar@@", name + 1) ||
          !readable(object, kText + sizeof(void*)) ||
          Variable{.object = object}.field<const std::byte*>(kParent) != object ||
          slot<const char* (*)(void*)>(face, name)(face) != wanted) return "unknown console variables";
      found[i] = object;
    }
    for (std::size_t i = 0; i < std::size(found); ++i) g_variables[i].object = found[i];
  } catch (...) {
    return "unknown console";
  }
  return nullptr;
}

During::During(bool source) noexcept {
  for (auto& variable : g_variables) {
    if (!variable.object) continue;
    const int now = variable.value();
    if (source && now < variable.for_source) {
      variable.before = now;
      variable.raised = true;
      set(variable, variable.for_source);
    } else if (!source && std::exchange(variable.raised, false)) {
      // Somebody else's later choice stays.
      if (now == variable.for_source) set(variable, variable.before);
    }
  }
  g_hidden = g_first ? std::exchange(*g_first, nullptr) : nullptr;
  for (Prop* prop = g_hidden; prop; prop = prop->next) {
    prop->flags &= ~kComputed;
    prop->asked = 0;
  }
}
During::~During() {
  if (!g_hidden) return;
  // The engine puts a new prop first.
  Prop** end = g_first;
  while (*end) end = &(*end)->next;
  *end = std::exchange(g_hidden, nullptr);
}

}  // namespace nl::engine_guard::prop_light
