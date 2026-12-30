// What the client says of the classes that a server sends. See net_tables.h.
#include "net_tables.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace nl::fluid {
namespace {

constexpr int kNumber = 0, kFraction = 1, kPlace = 2, kTable = 6;  // DPT_Int, DPT_Float, DPT_Vector, DPT_DataTable
constexpr int kMostProps = 1024;
constexpr std::size_t kMostVariables = 4096;
constexpr int kDeepest = 12;
constexpr int kMostClasses = 2048;

// The table of a number does not say how long the variable is that keeps it. The function that writes it does: these are the client's own, by their code,
// which is the same in all three builds. Any other one does something of its own with the number, and such a variable is left out.
constexpr std::uint8_t kCopyInt[]{0x8b, 0x41, 0x08, 0x41, 0x89, 0x00, 0xc3};
constexpr std::uint8_t kCopyShort[]{0x0f, 0xb7, 0x41, 0x08, 0x66, 0x41, 0x89, 0x00, 0xc3};
constexpr std::uint8_t kCopyByte[]{0x0f, 0xb6, 0x41, 0x08, 0x41, 0x88, 0x00, 0xc3};
constexpr std::uint8_t kCopyColour[]{0x8b, 0x51, 0x08, 0x8b, 0xc2, 0xc1, 0xe8, 0x18, 0x41, 0x88, 0x00, 0x8b, 0xc2, 0xc1, 0xe8, 0x10, 0x41,
                                     0x88, 0x40, 0x01, 0x8b, 0xc2, 0xc1, 0xe8, 0x08, 0x41, 0x88, 0x40, 0x02, 0x41, 0x88, 0x50, 0x03, 0xc3};
// A handle: 13 bits of a number of an entity and 10 of its serial come in, 14 bits and the serial above them are kept.
constexpr std::uint8_t kCopyHandle[]{0x48, 0x83, 0xec, 0x38, 0x4d, 0x8b, 0xc8, 0x44, 0x8b, 0x41, 0x08, 0x41, 0x81, 0xf8, 0xff, 0xff, 0x7f, 0x00, 0x75, 0x0c,
                                     0x41, 0xc7, 0x01, 0xff, 0xff, 0xff, 0xff, 0x48, 0x83, 0xc4, 0x38, 0xc3, 0x41, 0x8b, 0xd0, 0x41, 0xc1, 0xf8, 0x0d, 0x81,
                                     0xe2, 0xff, 0x1f, 0x00, 0x00, 0x41, 0x8b, 0xc0, 0xc1, 0xe0, 0x0e, 0x0b, 0xc2, 0x41, 0x89, 0x01};

bool is(const Image& client, const void* function, std::span<const std::uint8_t> code) noexcept {
  return client.code(function, code.size()) && !std::memcmp(function, code.data(), code.size());
}
bool kind_of(const Image& client, const RecvProp& p, Variable::Kind& kind) noexcept {
  using Kind = Variable::Kind;
  if (p.type == kFraction) return kind = Kind::Float, true;
  if (p.type == kPlace) return kind = Kind::Vector, true;
  if (p.type != kNumber) return false;
  if (is(client, p.proxy, kCopyInt)) return kind = Kind::Int, true;
  if (is(client, p.proxy, kCopyByte)) return kind = Kind::Byte, true;
  if (is(client, p.proxy, kCopyShort)) return kind = Kind::Short, true;
  if (is(client, p.proxy, kCopyHandle)) return kind = Kind::Entity, true;
  if (is(client, p.proxy, kCopyColour)) return kind = Kind::Colour, true;
  return false;
}
bool is_table(const Image& client, const RecvTable* t) noexcept {
  return client.data(t, sizeof(*t)) && t->count >= 0 && t->count <= kMostProps && !client.name(t->name).empty() &&
         (!t->count || client.data(t->props, sizeof(RecvProp) * static_cast<std::size_t>(t->count)));
}
void collect(const Image& client, const RecvTable* t, int base, int depth, std::vector<Variable>& out) {
  if (depth > kDeepest || !is_table(client, t)) return;
  // The class's own first, so that one of its base class never stands before them.
  for (const bool own : {true, false}) {
    for (int i = 0; i < t->count && out.size() < kMostVariables; ++i) {
      const auto& p = t->props[i];
      const auto name = client.name(p.name);
      if (name.empty() || p.inside_array || p.offset < 0 || (name != "baseclass") != own) continue;
      if (p.type == kTable) {
        collect(client, p.table, base + p.offset, depth + 1, out);
      } else if (Variable v{p.name, base + p.offset, Variable::Kind::Int}; kind_of(client, p, v.kind)) {
        out.push_back(v);
      }
    }
  }
}

// An object is the game's: it may be gone by the time somebody looks.
bool copy(void* to, const void* from, std::size_t size) noexcept {
  __try {
    std::memcpy(to, from, size);
  } __except (GetExceptionCode() == EXCEPTION_ACCESS_VIOLATION ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {
    return false;
  }
  return true;
}
template <class T>
bool value(const void* object, int offset, T& out) noexcept {
  return copy(&out, static_cast<const std::uint8_t*>(object) + offset, sizeof(out));
}

}  // namespace

Image::Image(HMODULE module) noexcept {
  const auto* base = reinterpret_cast<const std::uint8_t*>(module);
  if (!base) return;
  const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
  if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 0x1000) return;
  const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
  if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC || nt->FileHeader.NumberOfSections > 96) return;
  const auto* section = IMAGE_FIRST_SECTION(nt);
  for (unsigned i = 0; i < nt->FileHeader.NumberOfSections; ++i, ++section) {
    const auto traits = section->Characteristics;
    if (!(traits & IMAGE_SCN_MEM_READ) || (traits & IMAGE_SCN_MEM_DISCARDABLE) || !section->Misc.VirtualSize ||
        std::size_t{section->VirtualAddress} + section->Misc.VirtualSize > nt->OptionalHeader.SizeOfImage) continue;
    const auto part = traits & IMAGE_SCN_MEM_EXECUTE ? Part::Code : traits & IMAGE_SCN_MEM_WRITE ? Part::Data : Part::Constant;
    if (count_ == parts_.size()) return;
    parts_[count_++] = {part, base + section->VirtualAddress, section->Misc.VirtualSize};
  }
}
bool Image::within(const void* p, std::size_t size, Part part) const noexcept {
  const auto at = reinterpret_cast<std::uintptr_t>(p);
  return std::ranges::any_of(parts(), [&](const Section& s) {
    const auto begin = reinterpret_cast<std::uintptr_t>(s.begin);
    return s.part == part && at >= begin && at - begin < s.size && size <= s.size - (at - begin);
  });
}
std::string_view Image::name(const char* p) const noexcept {
  std::size_t n = 0;
  for (; n < 96 && constant(p + n); ++n) {
    const auto c = static_cast<unsigned char>(p[n]);
    if (!c) return {p, n};
    const bool fits = (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_' || c == '[' || c == ']' || c == '.' || c == ' ';
    if (!fits) break;
  }
  return {};
}
const char* Image::only_text(std::string_view text) const noexcept {
  const char* found = nullptr;
  for (const auto& s : parts()) {
    if (s.part != Part::Constant || s.size <= text.size()) continue;
    const auto* const last = s.begin + s.size - text.size() - 1;
    for (const auto* p = s.begin; p <= last; ++p) {
      p = static_cast<const std::uint8_t*>(std::memchr(p, static_cast<unsigned char>(text[0]), static_cast<std::size_t>(last - p) + 1));
      if (!p) break;
      if (std::memcmp(p, text.data(), text.size()) || p[text.size()] || (p != s.begin && p[-1])) continue;
      if (found) return nullptr;
      found = reinterpret_cast<const char*>(p);
    }
  }
  return found;
}
void* const* Image::only_pointer(const void* to) const noexcept {
  void* const* found = nullptr;
  for (const auto& s : parts()) {
    if (s.part != Part::Data) continue;
    const auto* p = reinterpret_cast<void* const*>(s.begin);  // (a section begins at a page)
    for (std::size_t i = 0; i < s.size / sizeof(void*); ++i) {
      if (p[i] != to) continue;
      if (found) return nullptr;
      found = p + i;
    }
  }
  return found;
}

std::vector<Variable> variables(const Image& client, const RecvTable* table) {
  std::vector<Variable> all;
  collect(client, table, 0, 0, all);
  return all;
}
const Variable* find(std::span<const Variable> all, std::string_view name) noexcept {
  const auto it = std::ranges::find_if(all, [&](const Variable& v) { return name == v.name; });
  return it == all.end() ? nullptr : &*it;
}

bool read(const void* object, const Variable& v, double& number) noexcept {
  using Kind = Variable::Kind;
  if (!object) return false;
  switch (v.kind) {
    case Kind::Float: {
      float f = 0;
      if (!value(object, v.offset, f) || !std::isfinite(f)) return false;
      number = f;
      return true;
    }
    case Kind::Byte: {
      std::uint8_t n = 0;
      if (!value(object, v.offset, n)) return false;
      number = n;
      return true;
    }
    case Kind::Short: {
      std::int16_t n = 0;
      if (!value(object, v.offset, n)) return false;
      number = n;
      return true;
    }
    case Kind::Int: {
      std::int32_t n = 0;
      if (!value(object, v.offset, n)) return false;
      number = n;
      return true;
    }
    case Kind::Entity: {
      std::uint32_t handle = 0;
      if (!value(object, v.offset, handle)) return false;
      number = handle == 0xffffffffu ? -1.0 : static_cast<double>(handle & 0x3fffu);
      return true;
    }
    default:
      return false;
  }
}
bool read(const void* object, const Variable& v, Vec& vector) noexcept {
  if (!object) return false;
  if (v.kind == Variable::Kind::Vector) {
    Vec found;
    if (!value(object, v.offset, found) || !std::isfinite(found.x) || !std::isfinite(found.y) || !std::isfinite(found.z)) return false;
    vector = found;
    return true;
  }
  if (v.kind == Variable::Kind::Colour) {
    std::uint8_t c[4]{};
    if (!value(object, v.offset, c)) return false;
    vector = {c[0] / 255.0f, c[1] / 255.0f, c[2] / 255.0f};
    return true;
  }
  return false;
}
bool is_object(const Image& client, const void* object, std::size_t functions) noexcept {
  const void* const* table = nullptr;
  if (!object || !copy(&table, object, sizeof(table)) || !client.constant(table, functions * sizeof(void*))) return false;
  return std::all_of(table, table + functions, [&](const void* f) { return client.code(f); });
}

bool is_class(const Image& client, const ClientClass* c) noexcept {
  return reinterpret_cast<std::uintptr_t>(c) % alignof(ClientClass) == 0 && client.data(c, sizeof(*c)) && !client.name(c->name).empty() &&
         is_table(client, c->table) && (!c->create || client.code(c->create)) && (!c->create_event || client.code(c->create_event)) &&
         (!c->next || client.data(c->next, sizeof(*c)));
}
ClientClass* find_class(const Image& client, const char* name, const char* table, const char*& why) noexcept {
  const auto no = [&](const char* reason) { why = reason; return nullptr; };
  if (!client.valid()) return no("the game's client is not there");
  const auto* text = client.only_text(name);
  if (!text) return no("the class's name is not in the game's client exactly once");
  auto* const* pointer = client.only_pointer(text);
  if (!pointer) return no("the class's name is not used exactly once");
  auto* c = reinterpret_cast<ClientClass*>(reinterpret_cast<std::uintptr_t>(pointer) - offsetof(ClientClass, name));
  if (!is_class(client, c)) return no("the class looks different");
  if (client.name(c->table->name) != table) return no("the class has another table");
  // Every class hangs in one list. Whatever comes after this one has to be a class too, and the list has to end.
  int count = 0;
  for (const auto* other = c->next; other; other = other->next) {
    if (++count > kMostClasses || !is_class(client, other)) return no("the list of classes looks different");
  }
  return c;
}

}  // namespace nl::fluid
