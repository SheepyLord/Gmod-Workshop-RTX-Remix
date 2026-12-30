#include "device.h"

#include <algorithm>
#include <array>
#include <cstring>
#include <vector>

namespace nl::audio::device {
namespace {

struct Image {
  const std::uint8_t* base = nullptr;
  std::uint32_t size = 0, text = 0, text_end = 0, rdata = 0, rdata_end = 0;
  const RUNTIME_FUNCTION* functions = nullptr;
  std::uint32_t function_count = 0;

  bool open(HMODULE module) {
    base = reinterpret_cast<const std::uint8_t*>(module);
    if (!base) return false;
    const auto* const dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return false;
    const auto* const nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return false;
    size = nt->OptionalHeader.SizeOfImage;
    const auto* section = IMAGE_FIRST_SECTION(nt);
    for (int i = 0; i < nt->FileHeader.NumberOfSections; ++i, ++section) {
      const std::uint32_t from = section->VirtualAddress, to = std::min(size, static_cast<std::uint32_t>(from + section->Misc.VirtualSize));
      if (!std::memcmp(section->Name, ".text\0\0", 8)) text = from, text_end = to;
      if (!std::memcmp(section->Name, ".rdata\0", 8)) rdata = from, rdata_end = to;
    }
    const auto& table = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXCEPTION];
    if (table.VirtualAddress && table.VirtualAddress < size && table.Size <= size - table.VirtualAddress) {
      functions = reinterpret_cast<const RUNTIME_FUNCTION*>(base + table.VirtualAddress);
      function_count = table.Size / sizeof(RUNTIME_FUNCTION);
    }
    return text_end > text && rdata_end > rdata && function_count > 0;
  }
  template <class T>
  T at(std::size_t rva) const {
    T v{};
    if (rva <= size && sizeof(T) <= size - rva) std::memcpy(&v, base + rva, sizeof(T));
    return v;
  }
  std::uint32_t rva(const std::uint8_t* p) const { return static_cast<std::uint32_t>(p - base); }
  bool code(const void* p) const {
    const auto offset = static_cast<const std::uint8_t*>(p) - base;
    return offset >= static_cast<std::ptrdiff_t>(text) && offset < static_cast<std::ptrdiff_t>(text_end);
  }
  // The beginning of the function a place lies in; the compiler's separate parts of a function lead back to it.
  std::uint32_t root(std::uint32_t place) const {
    const auto* f = std::upper_bound(functions, functions + function_count, place, [](std::uint32_t v, const RUNTIME_FUNCTION& r) { return v < r.BeginAddress; });
    if (f == functions || place >= (--f)->EndAddress) return 0;
    RUNTIME_FUNCTION r = *f;
    for (int i = 0; i < 16 && ((at<std::uint8_t>(r.UnwindData) >> 3) & UNW_FLAG_CHAININFO); ++i)
      r = at<RUNTIME_FUNCTION>(r.UnwindData + 4 + ((at<std::uint8_t>(r.UnwindData + 2) + 1u) & ~1u) * 2);
    return r.BeginAddress;
  }
  std::span<const std::uint8_t> body(const void* function) const {
    const auto* const start = static_cast<const std::uint8_t*>(function);
    const auto* const last = functions + function_count;
    std::uint32_t end = rva(start);
    for (auto* f = std::lower_bound(functions, last, rva(start), [](const RUNTIME_FUNCTION& r, std::uint32_t v) { return r.BeginAddress < v; });
         f != last && root(f->BeginAddress) == rva(start); ++f)
      end = f->EndAddress;
    return {start, end - rva(start)};
  }
};

// The functions called from a body, in order.
std::vector<const std::uint8_t*> calls(const Image& image, std::span<const std::uint8_t> body) {
  std::vector<const std::uint8_t*> out;
  for (std::size_t i = 0; i + 5 <= body.size(); ++i) {
    if (body[i] != 0xe8) continue;
    std::int32_t way;
    std::memcpy(&way, body.data() + i + 1, 4);
    const auto* const to = body.data() + i + 5 + way;
    // (a function begins there: with a record of its own or, for a small one, on a round address behind padding)
    if (!image.code(to) || (image.root(image.rva(to)) != image.rva(to) && !((image.rva(to) & 15) == 0 && to[-1] == 0xcc))) continue;
    out.push_back(to);
    i += 4;
  }
  return out;
}
// Which of the offsets a stretch of code holds, as bits.
std::uint32_t uses(std::span<const std::uint8_t> code, std::span<const std::uint16_t> offsets) {
  std::uint32_t seen = 0;
  for (std::size_t i = 0; i + 4 <= code.size(); ++i) {
    std::uint32_t v;
    std::memcpy(&v, code.data() + i, 4);
    if (v >= 0x200) continue;
    for (std::size_t k = 0; k < offsets.size(); ++k)
      if (offsets[k] == v) seen |= 1u << k;
  }
  return seen;
}
bool all(std::uint32_t seen, std::span<const std::uint16_t> offsets) { return seen == (1u << offsets.size()) - 1; }

void** table_of(const Image& image, std::string_view name) {
  // The name lies 16 bytes inside the class's type descriptor; the locator before a table points to that, and to itself.
  const auto* const end = image.base + image.size;
  std::uint32_t type = 0;
  MEMORY_BASIC_INFORMATION region{};
  for (const auto* p = image.base; p < end && !type; p = static_cast<const std::uint8_t*>(region.BaseAddress) + region.RegionSize) {
    if (!VirtualQuery(p, &region, sizeof(region))) return nullptr;
    if (region.State != MEM_COMMIT || (region.Protect & (PAGE_NOACCESS | PAGE_GUARD))) continue;
    const std::string_view text(reinterpret_cast<const char*>(p), static_cast<std::size_t>(std::min(end, static_cast<const std::uint8_t*>(region.BaseAddress) + region.RegionSize) - p));
    if (const auto found = text.find(name); found != text.npos && found + static_cast<std::size_t>(p - image.base) >= 16) type = image.rva(p) + static_cast<std::uint32_t>(found) - 16;
  }
  if (!type) return nullptr;
  for (std::uint32_t r = (image.rdata + 3) & ~3u; r + 24 <= image.rdata_end; r += 4) {
    if (image.at<std::uint32_t>(r) != 1 || image.at<std::uint32_t>(r + 4) != 0 || image.at<std::uint32_t>(r + 12) != type || image.at<std::uint32_t>(r + 20) != r) continue;
    for (std::uint32_t v = (image.rdata + 7) & ~7u; v + 16 <= image.rdata_end; v += 8)
      if (image.at<const std::uint8_t*>(v) == image.base + r) return reinterpret_cast<void**>(const_cast<std::uint8_t*>(image.base) + v + 8);
  }
  return nullptr;
}

}  // namespace

bool find(HMODULE engine, Device& out, std::string& reason) {
  using namespace std::string_view_literals;
  out = {};
  Image image;
  const auto no = [&](const char* why) {
    reason = why;
    return false;
  };
  if (!image.open(engine)) return no("the game's engine is not readable");
  void** const table = table_of(image, ".?AVCAudioDirectSound@@\0"sv);
  if (!table) return no("the game's sound device was not found");
  for (int i = 0; i < kSlots; ++i)
    if (!image.code(table[i])) return no("the sound device has another shape");
  // One says yes, one hands out a number of the object: the rate, which the tap looks at before it takes anything.
  constexpr std::uint8_t yes[3] = {0xb0, 1, 0xc3};
  const auto* const rate = static_cast<const std::uint8_t*>(table[kRateOut]);
  if (rate[0] != 0x8b || rate[1] != 0x41 || rate[3] != 0xc3 || std::memcmp(table[kActive], yes, 3) != 0) return no("the sound device's functions are in another order");
  // Four functions that do nothing are one and the same.
  if (table[kNothingA] != table[kNothingB] || table[kNothingA] != table[kNothingC] || table[kNothingA] != table[kListener])
    return no("the sound device's empty functions are not empty");
  // The four mixing functions begin the same way: which bus, and how loud in it. The second is the one that knows ducking and the volume settings.
  const std::uint8_t* scale = nullptr;
  for (const int s : {kMix16, kMix8, kMix16Stereo, kMix8Stereo}) {
    const auto called = calls(image, image.body(table[s]));
    if (called.size() < 3 || (scale && called[1] != scale)) return no("the mixing functions have another shape");
    scale = called[1];
  }
  // It and the function that places a sound use these fields of the record, where this module does. One function has all of the second list.
  constexpr std::uint16_t heard[] = {0x100, 0x104, 0x108, 0x12a, 0x13c}, walls[] = {0x11c, 0x120, 0x124, 0x13c}, pitch[] = {0xbc};
  constexpr std::uint16_t placed[] = {0xac, 0xb0, 0xb8, 0xe4, 0xe8, 0xf4, 0x100, 0x104, 0x108, 0x10c, 0x118, 0x12a, 0x13c};
  if (!all(uses(image.body(scale), heard), heard)) return no("the record of a sound has changed (volume)");
  int places = 0;
  bool damped = false;
  std::uint32_t current = 0, seen = 0, seen_walls = 0;
  for (std::uint32_t i = 0; i < image.function_count; ++i) {
    const RUNTIME_FUNCTION f = image.functions[i];
    if (f.BeginAddress < image.text || f.EndAddress > image.text_end || f.EndAddress <= f.BeginAddress) continue;
    if (const auto mine = image.root(f.BeginAddress); mine != current) current = mine, seen = seen_walls = 0;
    const bool had = all(seen, placed);
    const std::span code(image.base + f.BeginAddress, f.EndAddress - f.BeginAddress);
    seen |= uses(code, placed);
    seen_walls |= uses(code, walls);
    places += !had && all(seen, placed);
    damped = damped || all(seen_walls, walls);
  }
  if (places != 1) return no("the record of a sound has changed (place)");
  if (!damped) return no("the record of a sound has changed (walls)");
  void** const mixer = table_of(image, ".?AVCAudioMixerWave16Mono@@\0"sv);
  if (!mixer || !image.code(mixer[1])) return no("the game's mixer was not found");
  const auto inner = calls(image, image.body(mixer[1]));
  if (inner.empty() || !all(uses(image.body(inner[0]), pitch), pitch)) return no("the record of a sound has changed (pitch)");
  out.table = table;
  out.scale = reinterpret_cast<ScaleFn>(reinterpret_cast<std::uintptr_t>(scale));
  return true;
}

}  // namespace nl::audio::device
