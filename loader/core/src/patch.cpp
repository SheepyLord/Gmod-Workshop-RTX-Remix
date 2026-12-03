#include "nl/patch.h"

#include <windows.h>

#include <cstring>
#include <algorithm>

namespace nl::patch {

std::vector<std::size_t> find(const std::uint8_t* data, std::size_t size, const std::vector<int>& pattern, std::size_t limit) {
  std::vector<std::size_t> found;
  if (pattern.empty() || size < pattern.size()) return found;
  // Anchor on the first concrete byte, then compare the rest.
  std::size_t anchor = 0;
  while (anchor < pattern.size() && pattern[anchor] < 0) ++anchor;
  if (anchor == pattern.size()) return found;
  const auto first = static_cast<std::uint8_t>(pattern[anchor]);
  for (std::size_t at = anchor; at + (pattern.size() - anchor) <= size;) {
    const void* hit = std::memchr(data + at, first, size - (pattern.size() - anchor) - at + 1);
    if (!hit) break;
    const std::size_t start = static_cast<std::size_t>(static_cast<const std::uint8_t*>(hit) - data) - anchor;
    bool match = true;
    for (std::size_t i = 0; i < pattern.size() && match; ++i) {
      if (pattern[i] >= 0 && data[start + i] != static_cast<std::uint8_t>(pattern[i])) match = false;
    }
    if (match) {
      found.push_back(start);
      if (found.size() >= limit) break;
    }
    at = start + anchor + 1;
  }
  return found;
}

Compiled compile(const manifest::Patch& spec) {
  Compiled result{manifest::parse_pattern(spec.find), manifest::parse_hex(spec.replace), spec.offset, 0};
  if (result.pattern.empty() || result.replacement.empty() || result.offset > result.pattern.size() ||
      result.replacement.size() > result.pattern.size() - result.offset)
    throw std::runtime_error("invalid byte recipe");
  while (result.pattern[result.anchor] < 0) ++result.anchor;
  return result;
}

namespace {
bool readable(DWORD p) noexcept {
  if (p & PAGE_GUARD) return false;
  switch (p & 0xff) {
    case PAGE_READONLY: case PAGE_READWRITE: case PAGE_WRITECOPY:
    case PAGE_EXECUTE_READ: case PAGE_EXECUTE_READWRITE: case PAGE_EXECUTE_WRITECOPY: return true;
    default: return false;
  }
}
bool matches(const std::uint8_t* p, const Compiled& spec) noexcept {
  for (std::size_t i = 0; i < spec.pattern.size(); ++i)
    if (spec.pattern[i] >= 0 && p[i] != spec.pattern[i]) return false;
  return true;
}
struct Match { std::uint8_t* address{}; unsigned count{}; };
void scan(std::uint8_t* data, std::size_t size, const Compiled& spec, Match& hit) noexcept {
  if (size < spec.pattern.size()) return;
  auto* p = data + spec.anchor;
  auto* stop = p + (size - spec.pattern.size()) + 1;
  while (p < stop && hit.count < 2) {
    p = static_cast<std::uint8_t*>(std::memchr(p, spec.pattern[spec.anchor], stop - p));
    if (!p) break;
    if (matches(p - spec.anchor, spec)) { hit.address = p - spec.anchor; ++hit.count; }
    ++p;
  }
}
bool accessible(void* image, const void* at, std::size_t size) noexcept {
  auto p = static_cast<const std::uint8_t*>(at);
  while (size) {
    MEMORY_BASIC_INFORMATION m{};
    if (!VirtualQuery(p, &m, sizeof(m)) || m.AllocationBase != image || m.State != MEM_COMMIT || !readable(m.Protect)) return false;
    auto n = std::min(size, static_cast<std::size_t>(static_cast<const std::uint8_t*>(m.BaseAddress) + m.RegionSize - p));
    p += n; size -= n;
  }
  return true;
}
#ifdef NL_TEST_HOOKS
thread_local Code fault = Code::pending;
#endif
bool flush(void* p, std::size_t n) noexcept {
#ifdef NL_TEST_HOOKS
  if (fault == Code::flush_failed) { fault = Code::pending; return false; }
#endif
  return FlushInstructionCache(GetCurrentProcess(), p, n) != 0;
}
bool restore(void* p, std::size_t n, DWORD old) noexcept {
#ifdef NL_TEST_HOOKS
  if (fault == Code::restore_failed) { fault = Code::pending; return false; }
#endif
  DWORD ignored{};
  return VirtualProtect(p, n, old, &ignored) != 0;
}
bool copy_bytes(void* p, const void* source, std::size_t n) noexcept {
  __try { std::memcpy(p, source, n); return true; }
  __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
Attempt checked_write(const Match& match, const Compiled& spec) noexcept {
  auto* dest = match.address + spec.offset;
  const auto n = spec.replacement.size();
  MEMORY_BASIC_INFORMATION m{};
  if (!VirtualQuery(dest, &m, sizeof(m)) || m.State != MEM_COMMIT || !readable(m.Protect) ||
      n > static_cast<std::size_t>(static_cast<std::uint8_t*>(m.BaseAddress) + m.RegionSize - dest))
    return {Code::protection};  // one write must not span different page protections
  if (!matches(match.address, spec)) return {Code::changed};
  std::uint8_t saved[256]{};
  if (n > sizeof(saved) || !copy_bytes(saved, dest, n)) return {Code::unreadable};
  DWORD old{};
  if (!VirtualProtect(dest, n, PAGE_EXECUTE_READWRITE, &old)) return {Code::protection};
  Code code = Code::applied;
  if (!copy_bytes(dest, spec.replacement.data(), n)) code = Code::write_failed;
  else if (!flush(dest, n)) code = Code::flush_failed;
  else if (!restore(dest, n, old)) code = Code::restore_failed;
  if (code == Code::applied) return {code, reinterpret_cast<std::uintptr_t>(dest)};
  const bool reverted = copy_bytes(dest, saved, n);
  const bool flushed = FlushInstructionCache(GetCurrentProcess(), dest, n) != 0;
  if (!restore(dest, n, old)) return {Code::restore_failed};
  return {reverted && flushed ? code : reverted ? Code::flush_failed : Code::write_failed};
}
struct Layout { IMAGE_SECTION_HEADER* sections{}; unsigned count{}, size{}; };
Code layout(std::uint8_t* image, std::size_t mapped, Layout& out) noexcept {
  __try {
  if (!image || !accessible(image, image, sizeof(IMAGE_DOS_HEADER))) return Code::unreadable;
  const auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(image);
  if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 4096) return Code::invalid;
  auto* nt = reinterpret_cast<IMAGE_NT_HEADERS64*>(image + dos->e_lfanew);
  if (!accessible(image, nt, sizeof(*nt))) return Code::unreadable;
  if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC ||
      nt->FileHeader.SizeOfOptionalHeader < sizeof(IMAGE_OPTIONAL_HEADER64)) return Code::invalid;
  const auto size = nt->OptionalHeader.SizeOfImage;
  auto* sect = IMAGE_FIRST_SECTION(nt);
  const auto count = nt->FileHeader.NumberOfSections;
  if ((mapped && size > mapped) || !count || nt->OptionalHeader.SizeOfHeaders > size ||
      reinterpret_cast<const std::uint8_t*>(sect + count) > image + nt->OptionalHeader.SizeOfHeaders ||
      !accessible(image, sect, count * sizeof(*sect))) return Code::invalid;
  out = {sect, count, size};
  return Code::pending;
  } __except (EXCEPTION_EXECUTE_HANDLER) { return Code::unreadable; }
}
Attempt scan_image(std::uint8_t* image, std::size_t mapped, const Compiled& spec) noexcept {
  Layout pe;
  const auto checked = layout(image, mapped, pe);
  if (checked != Code::pending) return {checked};
  const auto* sect = pe.sections;
  const auto count = pe.count, size = pe.size;
  Match hit;
  for (unsigned i = 0; i < count; ++i) {
    auto rva = sect[i].VirtualAddress, len = sect[i].Misc.VirtualSize ? sect[i].Misc.VirtualSize : sect[i].SizeOfRawData;
    if (rva > size || len > size - rva) return {Code::invalid};
    auto* run = image + rva;
    auto* end = run + len;
    for (auto* p = run; p < end;) {
      MEMORY_BASIC_INFORMATION m{};
      if (!VirtualQuery(p, &m, sizeof(m)) || m.AllocationBase != image) return {Code::unreadable};
      auto* next = std::min(end, static_cast<std::uint8_t*>(m.BaseAddress) + m.RegionSize);
      if (m.State != MEM_COMMIT) {
        if (!(sect[i].Characteristics & IMAGE_SCN_MEM_DISCARDABLE) || m.State != MEM_RESERVE) return {Code::unreadable};
        scan(run, p - run, spec, hit);
        run = next;
      } else if (!readable(m.Protect)) return {Code::unreadable};
      p = next;
    }
    scan(run, end - run, spec, hit);
    if (hit.count > 1) return {Code::ambiguous};
  }
  return hit.count ? checked_write(hit, spec) : Attempt{Code::absent};
}
}  // namespace
#ifdef NL_TEST_HOOKS
void fail_next_write_step(Code code) noexcept { fault = code; }
#endif
std::vector<Section> sections(void* base) {
  auto* image = static_cast<std::uint8_t*>(base);
  Layout pe;
  if (layout(image, 0, pe) != Code::pending) return {};
  std::vector<Section> result;
  for (unsigned i = 0; i < pe.count; ++i) {
    const auto& s = pe.sections[i];
    const auto n = s.Misc.VirtualSize ? s.Misc.VirtualSize : s.SizeOfRawData;
    if (!n) continue;
    if (s.VirtualAddress > pe.size || n > pe.size - s.VirtualAddress) return {};
    if (accessible(image, image + s.VirtualAddress, n)) result.push_back({image + s.VirtualAddress, n});
  }
  return result;
}
Attempt apply_compiled(void* base, std::size_t size, const Compiled& spec) noexcept {
  __try { return scan_image(static_cast<std::uint8_t*>(base), size, spec); }
  __except (EXCEPTION_EXECUTE_HANDLER) { return {Code::unreadable}; }
}
const char* outcome(Code code, bool signed_recipe) noexcept {
  if (code == Code::applied) return "applied";
  if (code == Code::absent && signed_recipe) return "absent";
  if (code == Code::mapped_before_activation) return "missed-before-activation";
  if (code == Code::unrecognised_path) return "not-recognised";
  if (code == Code::unreadable) return "unreadable";
  if (code == Code::restore_failed) return "protection-restore-failed";
  if (code == Code::flush_failed) return "cache-flush-failed";
  if (code == Code::write_failed) return "write-failed";
  return "skipped";
}
const char* reason(Code code, bool signed_recipe) noexcept {
  switch (code) {
    case Code::applied: return "";
    case Code::absent: return signed_recipe ? "" : "the pattern does not occur (another build?)";
    case Code::ambiguous: return "the pattern occurs more than once";
    case Code::unreadable: return "image page unreadable; match count unknown";
    case Code::invalid: return "invalid patch or image headers";
    case Code::changed: return "matched bytes changed before the write";
    case Code::protection: return "write protection unavailable or differs across the replacement";
    case Code::restore_failed: return "page protection restoration failed";
    case Code::flush_failed: return "instruction cache flush failed";
    case Code::write_failed: return "byte write or rollback failed";
    case Code::mapped_before_activation: return "module already mapped at signed selection";
    case Code::unrecognised_path:
      return "a module of this name was mapped from a path that is not bin/win64 of the game under any spelling the loader "
             "knows (letter case, short names, long-path prefixes); not patched";
    default: return "pending";
  }
}
Result apply(void* base, std::string_view module, const manifest::Patch& spec, bool absent_ok) {
  Attempt attempt{Code::invalid};
  try { attempt = apply_compiled(base, 0, compile(spec)); }
  catch (const std::runtime_error&) {}
  return {std::string(module), spec.name, outcome(attempt.code, absent_ok), reason(attempt.code, absent_ok), attempt.address};
}

}  // namespace nl::patch
