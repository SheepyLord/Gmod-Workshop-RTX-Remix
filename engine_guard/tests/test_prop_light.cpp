// No light of static props computed in advance in a reload (prop_light.h), with the game's own code of both functions in
// this program: the model renderer's, cut short after its first call, and the whole one that goes through the list of props.
#include "nl_test.h"
#include "prop_light.h"
#include "queue_check.h"

#include <windows.h>

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <string_view>

namespace {
namespace light = nl::engine_guard::prop_light;

struct Prop {
  unsigned char before[0x1e8]{};
  std::uint32_t flags = 0;
  unsigned char between[0x218 - 0x1ec]{};
  Prop* next = nullptr;
  std::uint32_t asked = 0;
};
Prop g_props[5];
Prop* g_first = nullptr;
void* g_map = &g_map;
int g_computed = 0;

// LightcacheGetStatic, as far as this goes: computes when it is asked for another purpose than last time.
void compute(Prop* prop, void*, std::uint32_t purpose) {
  if (prop->asked == purpose) return;
  prop->asked = purpose;
  if (prop->flags & 4) return;
  prop->flags |= 4;
  ++g_computed;
}

constexpr std::size_t kRestore = 0, kInvalidate = 0x100, kCompute = 0x200;
constexpr std::size_t kRestoreBytes = 34, kInvalidateBytes = 0x52;
constexpr std::uint8_t kRestoreCode[] = {
    0x40, 0x56, 0x48, 0x83, 0xec, 0x20, 0x48, 0x83, 0x3d, 0, 0, 0, 0, 0x00, 0x48, 0x8b, 0xf1, 0x74, 0x6f, 0x48, 0x89, 0x5c, 0x24, 0x30,
    0x48, 0x89, 0x6c, 0x24, 0x38, 0xe8, 0, 0, 0, 0,
    // mov rbx, [rsp + 30h]; mov rbp, [rsp + 38h]; add rsp, 20h; pop rsi; ret
    0x48, 0x8b, 0x5c, 0x24, 0x30, 0x48, 0x8b, 0x6c, 0x24, 0x38, 0x48, 0x83, 0xc4, 0x20, 0x5e, 0xc3};
constexpr std::uint8_t kInvalidateCode[] = {
    0x40, 0x53, 0x48, 0x83, 0xec, 0x20, 0x48, 0x8b, 0x1d, 0, 0, 0, 0, 0x48, 0x85, 0xdb, 0x74, 0x3a, 0x48, 0x89, 0x7c, 0x24, 0x30, 0x33,
    0xff, 0x0f, 0x1f, 0x80, 0x00, 0x00, 0x00, 0x00, 0x83, 0xa3, 0xe8, 0x01, 0x00, 0x00, 0xfb, 0x33, 0xd2, 0x48, 0x8b, 0xcb, 0x89, 0xbb,
    0x20, 0x02, 0x00, 0x00, 0x44, 0x8d, 0x42, 0x01, 0xe8, 0, 0, 0, 0, 0x48, 0x8b, 0x9b, 0x18, 0x02, 0x00, 0x00, 0x48, 0x85, 0xdb, 0x75,
    0xd9, 0x48, 0x8b, 0x7c, 0x24, 0x30, 0x48, 0x83, 0xc4, 0x20, 0x5b, 0xc3};
static_assert(sizeof(kInvalidateCode) == kInvalidateBytes);

#pragma section(".nlcode", execute, read)
__declspec(allocate(".nlcode")) alignas(4096) std::uint8_t g_code[4096] = {1};
std::uint8_t* code() { return const_cast<std::uint8_t*>(g_code); }
// The compiler takes what lies in such a section for constant.
void write(std::size_t at, const void* from, std::size_t size) {
  for (std::size_t i = 0; i < size; ++i) const_cast<volatile std::uint8_t*>(g_code)[at + i] = static_cast<const std::uint8_t*>(from)[i];
}
void point(std::size_t operand, std::size_t end, const void* to) {
  const auto offset = static_cast<std::int32_t>(static_cast<const std::uint8_t*>(to) - (code() + end));
  write(operand, &offset, sizeof(offset));
}

int g_self = 0;
// What the engine does with the light in a reload, and the model renderer after it.
void reload() {
  reinterpret_cast<void (*)()>(code() + kInvalidate)();
  reinterpret_cast<void (*)(void*)>(code() + kRestore)(&g_self);
}

void fresh() {
  DWORD old = 0;
  REQUIRE(VirtualProtect(code(), 4096, PAGE_EXECUTE_READWRITE, &old));
  write(kRestore, kRestoreCode, sizeof(kRestoreCode));
  write(kInvalidate, kInvalidateCode, sizeof(kInvalidateCode));
  point(kRestore + 9, kRestore + 14, &g_map);
  point(kRestore + 30, kRestore + 34, code() + kInvalidate);
  point(kInvalidate + 9, kInvalidate + 13, &g_first);
  point(kInvalidate + 55, kInvalidate + 59, code() + kCompute);
  // jmp [compute]
  const std::uint8_t jump[] = {0xff, 0x25, 0, 0, 0, 0};
  const auto to = &compute;
  write(kCompute, jump, sizeof(jump));
  write(kCompute + sizeof(jump), &to, sizeof(to));
  for (std::size_t i = 0; i < std::size(g_props); ++i) {
    g_props[i] = {};
    g_props[i].flags = 3;  // of other meaning
    g_props[i].next = i + 1 < std::size(g_props) ? &g_props[i + 1] : nullptr;
  }
  g_first = g_props;
  g_computed = 0;
}
bool prepared() { return light::prepare(GetModuleHandleW(nullptr), code() + kRestore) == nullptr; }
int length() {
  int count = 0;
  for (const Prop* prop = g_first; prop; prop = prop->next) ++count;
  return count;
}
}  // namespace

TEST_CASE("prop light: a reload computes none, and each prop's is computed when it is asked for") {
  fresh();
  reload();
  CHECK(g_computed == 10);  // the game by itself: twice
  CHECK(prepared());
  for (const bool source : {true, false, true}) {
    g_computed = 0;
    {
      const light::During during(source);
      CHECK(!g_first && g_props[0].flags == 3 && g_props[4].flags == 3 && g_props[4].asked == 0);
      reload();
    }
    CHECK(g_computed == 0 && g_first == g_props && length() == 5);
    // Drawn with the purpose it was last asked for, and then with another one.
    for (const std::uint32_t purpose : {1u, 1u, 7u})
      for (auto& prop : g_props) compute(&prop, nullptr, purpose);
    CHECK(g_computed == 5);
  }
  reload();
  CHECK(g_computed == 5 + 10);  // any other reload is the game's
}

TEST_CASE("prop light: a map without props, and a prop that comes during the reload") {
  fresh();
  CHECK(prepared());
  g_first = nullptr;
  {
    const light::During during(true);
    reload();
  }
  CHECK(!g_first && g_computed == 0);
  // The engine puts a new one first.
  g_props[3].next = nullptr;
  g_first = g_props;
  {
    const light::During during(true);
    g_props[4].next = g_first;
    g_first = &g_props[4];
    reload();
    CHECK(g_computed == 2);
  }
  CHECK(g_first == &g_props[4] && g_props[4].next == g_props && length() == 5);
}

TEST_CASE("prop light: other code is left alone") {
  fresh();
  const auto refused = [] {
    const char* const why = light::prepare(GetModuleHandleW(nullptr), code() + kRestore);
    return why && std::string_view(why) == "another way to restore the light of props";
  };
  for (const auto& [from, size] : {std::pair{kRestore, kRestoreBytes}, std::pair{kInvalidate, kInvalidateBytes}})
    for (std::size_t i = from; i < from + size; ++i) {
      // Four addresses.
      if ((i >= 9 && i < 13) || (i >= 30 && i < 34) || (i >= 0x109 && i < 0x10d) || (i >= 0x137 && i < 0x13b)) continue;
      const std::uint8_t was = code()[i], other = was ^ 1;
      write(i, &other, 1);
      CHECK(refused());
      write(i, &was, 1);
    }
  {
    const light::During during(true);
    CHECK(g_first == g_props);
    reload();
  }
  CHECK(g_computed == 10);  // as the game does it
  CHECK(std::string_view(light::prepare(GetModuleHandleW(L"kernel32.dll"), code() + kRestore)) == "another way to restore the light of props");
  CHECK(prepared());
}

// NL_ENGINE_DLL names the engine.dll of an installed game. Mapped as data, nothing runs.
TEST_CASE("prop light: the installed game's engine has both functions") {
  wchar_t path[MAX_PATH]{};
  const auto length = GetEnvironmentVariableW(L"NL_ENGINE_DLL", path, MAX_PATH);
  if (!length) return;
  REQUIRE(length < MAX_PATH);
  const auto handle = LoadLibraryExW(path, nullptr, LOAD_LIBRARY_AS_IMAGE_RESOURCE | LOAD_LIBRARY_AS_DATAFILE);
  REQUIRE(handle);
  const auto* image = reinterpret_cast<const std::uint8_t*>(reinterpret_cast<std::uintptr_t>(handle) & ~std::uintptr_t{3});
  const auto& nt = *reinterpret_cast<const IMAGE_NT_HEADERS64*>(image + reinterpret_cast<const IMAGE_DOS_HEADER*>(image)->e_lfanew);
  const auto* table = nl::engine_guard::queue_check::find_vtable(image, nt.OptionalHeader.ImageBase, ".?AVCModelRender@@");
  REQUIRE(table);
  const auto* list = light::list_of(image + (table[16] - nt.OptionalHeader.ImageBase), [](const void*, std::size_t) { return true; });
  CHECK(list > image && list < image + nt.OptionalHeader.SizeOfImage);
  FreeLibrary(handle);
}
