// The classic-line forms of four of the loader's seven rendering fixes (ADR 0309).
#include "render_recipes.h"
#include "nl/pinned_file.h"
#include "nl/json.h"
#include "nl/memory.h"
#include "nl/status.h"
#include "render_recipe_write.h"
#include <windows.h>
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <cwchar>
#include <span>

namespace nl::engine_guard::render_recipes {
namespace {
// Mod_LoadWorldlights: the branch to lump 15 has displacement FC on classic, FA on x86-64.
constexpr int kWorldLights[] = {0xff, 0x90, -1, -1, -1, -1, 0x85, 0xc0, 0x0f, 0x84, 0xfc, 0, 0, 0};
constexpr std::uint8_t kHdr[] = {0xb8, 2, 0, 0, 0, 0x90};  // HDR type 2

// Classic has no cookie check to reuse in the vertex-size function. Require the whole frame setup,
// load and seven bytes of int3 padding. The nop puts add rsp on the last byte covered by .pdata.
constexpr int kVertexSize[] = {
    0x48, 0x81, 0xec, 0x38, 1, 0, 0, 0x48, 0x8b, 0xd1, 0x4c, 0x8d, 0x44, 0x24, 0x20, 0x33, 0xc9,
    0xe8, -1, -1, -1, -1, 0x8b, 0x44, 0x24, 0x68, 0x48, 0x81, 0xc4, 0x38, 1, 0, 0, 0xc3,
    0xcc, 0xcc, 0xcc, 0xcc, 0xcc, 0xcc, 0xcc};
constexpr std::uint8_t kReturnFour[] = {0x85, 0xc0, 0x75, 3, 0xb0, 4, 0x90, 0x48, 0x81, 0xc4, 0x38, 1, 0, 0, 0xc3};

// GetDynamicMesh keeps the format in rdx and the material in rbp. Keep the short jump's destination.
constexpr int kVertexFormat[] = {0x48, 0x85, 0xd2, 0x75, -1, 0x48, 0x8b, 0x45, 0};
constexpr std::uint8_t kSkipError[] = {0xeb};

// GetMaxVerticesToRender: skip the idiv for a zero divisor. Here too the relocated add rsp begins
// inside the function's exception-table entry, and at the ret in the padding the frame is already gone.
constexpr int kVertexLimit[] = {0xf7, 0x7c, 0x24, 0x68, 0x3b, 0xc1, 0x0f, 0x4f, 0xc1,
                                0x48, 0x81, 0xc4, 0x38, 1, 0, 0, 0xc3, 0xcc, 0xcc, 0xcc, 0xcc, 0xcc, 0xcc, 0xcc};
constexpr std::uint8_t kGuardDivide[] = {0x83, 0x7c, 0x24, 0x68, 0, 0x74, 4, 0xf7, 0x7c, 0x24, 0x68, 0x3b,
                                         0xc1, 0x0f, 0x4f, 0xc1, 0x48, 0x81, 0xc4, 0x38, 1, 0, 0, 0xc3};

struct Spec {
  const char* name;
  const wchar_t* dll;
  std::span<const int> before;
  std::size_t offset;
  std::span<const std::uint8_t> replacement;
};
constexpr Spec kRecipes[] = {
    {"mod_loadworldlights_hdr", L"engine.dll", kWorldLights, 0, kHdr},
    {"zero_size_buffer_returns_4", L"shaderapidx9.dll", kVertexSize, 26, kReturnFour},
    {"skip_invalid_vertex_format_error", L"shaderapidx9.dll", kVertexFormat, 3, kSkipError},
    {"zero_size_buffer_guard", L"materialsystem.dll", kVertexLimit, 0, kGuardDivide}};
static_assert(std::size(kRecipes) == static_cast<std::size_t>(Recipe::count));
constexpr std::size_t kMaxPattern = std::size(kVertexSize);
static_assert([] {
  for (const auto& r : kRecipes)
    if (r.before.empty() || r.before.front() < 0 || r.before.size() > kMaxPattern ||
        r.replacement.empty() || r.offset + r.replacement.size() > r.before.size()) return false;
  return true;
}());

// These four forms are the classic line's. The x86-64 branch's engine gets the loader's seven, and a short pattern
// of one line's code can occur exactly once in the other's by chance: ask which engine this is before reading it.
// The console-variable interface is what differs for certain: VEngineCvar004 there, VEngineCvar007 on x86-64.
bool classic_line() noexcept {
  const auto vstdlib = GetModuleHandleW(L"vstdlib.dll");
  using Factory = void* (*)(const char*, int*);
  const auto factory = vstdlib ? reinterpret_cast<Factory>(GetProcAddress(vstdlib, "CreateInterface")) : nullptr;
  if (!factory) return false;
  __try {
    return factory("VEngineCvar004", nullptr) && !factory("VEngineCvar007", nullptr);
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

bool matches(const std::uint8_t* bytes, std::span<const int> pattern) noexcept {
  for (std::size_t i = 0; i < pattern.size(); ++i)
    if (pattern[i] >= 0 && pattern[i] != bytes[i]) return false;
  return true;
}

struct Match {
  unsigned count = 0;
  std::uint8_t* site = nullptr;
  bool already = false;
  std::array<std::uint8_t, kMaxPattern> observed{};
};

void search(std::span<std::uint8_t> bytes, std::span<const int> pattern, bool already, Match& match) noexcept {
  if (bytes.size() < pattern.size()) return;
  auto* next = bytes.data();
  auto* end = next + bytes.size() - pattern.size() + 1;
  while (next < end && match.count < 2) {
    auto* hit = static_cast<std::uint8_t*>(std::memchr(next, pattern.front(), static_cast<std::size_t>(end - next)));
    if (!hit) break;
    if (matches(hit, pattern)) {
      ++match.count;
      match.site = hit;
      match.already = already;
    }
    next = hit + 1;  // the loader counts overlapping matches too
  }
}

// In a live DLL Windows can already have discarded a section (usually .reloc). Scan each run of
// mapped bytes within the section, including matches across page-protection boundaries. An unexpected
// unreadable page leaves the count unknown. Never consume another component's PAGE_GUARD on a read.
bool search_section(std::uint8_t* image, const IMAGE_SECTION_HEADER& section, std::size_t size,
                    std::span<const int> before, std::span<const int> after, Match& match) noexcept {
  auto* run = image + section.VirtualAddress;
  auto* const end = run + size;
  const auto search_run = [&](std::uint8_t* until) {
    const std::span<std::uint8_t> bytes(run, until);
    search(bytes, before, false, match);
    search(bytes, after, true, match);
  };
  for (auto* at = run; at < end;) {
    MEMORY_BASIC_INFORMATION page{};
    if (!VirtualQuery(at, &page, sizeof(page)) || page.AllocationBase != image) return false;
    auto* next = std::min(end, static_cast<std::uint8_t*>(page.BaseAddress) + page.RegionSize);
    if (page.State != MEM_COMMIT) {
      if (page.State != MEM_RESERVE || !(section.Characteristics & IMAGE_SCN_MEM_DISCARDABLE)) return false;
      search_run(at);
      run = next;
    } else if (page.Protect & (PAGE_NOACCESS | PAGE_GUARD)) return false;
    at = next;
  }
  search_run(end);
  return true;
}

bool locate(std::uint8_t* image, const Spec& spec, Match& match) noexcept {
  // Include the original pattern on both sides of the write in the 'already' signature. A jump,
  // mov eax,2 or similar fragment elsewhere in the module is no evidence of a previous open.
  std::array<int, kMaxPattern> after{};
  std::copy(spec.before.begin(), spec.before.end(), after.begin());
  std::copy(spec.replacement.begin(), spec.replacement.end(), after.begin() + spec.offset);
  __try {
    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(image);
    if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 4096) return false;
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(image + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC ||
        nt->FileHeader.SizeOfOptionalHeader < sizeof(IMAGE_OPTIONAL_HEADER64)) return false;
    const auto* sections = IMAGE_FIRST_SECTION(nt);
    const auto count = nt->FileHeader.NumberOfSections;
    const auto headers = nt->OptionalHeader.SizeOfHeaders;
    const auto image_size = nt->OptionalHeader.SizeOfImage;
    if (!count || headers > image_size || reinterpret_cast<const std::uint8_t*>(sections + count) > image + headers)
      return false;
    for (unsigned i = 0; i < count && match.count < 2; ++i) {
      const auto& s = sections[i];
      // loader/core/src/patch.cpp uses VirtualSize, falls back to raw size, and never joins sections.
      const auto size = s.Misc.VirtualSize ? s.Misc.VirtualSize : s.SizeOfRawData;
      if (!size || s.VirtualAddress >= image_size || size > image_size - s.VirtualAddress) continue;
      if (!search_section(image, s, size, spec.before, {after.data(), spec.before.size()}, match)) return false;
    }
    if (match.count == 1) {
      std::memcpy(match.observed.data(), match.site, spec.before.size());
      const std::span<const int> expected = match.already ? std::span(after).first(spec.before.size()) : spec.before;
      return matches(match.observed.data(), expected);
    }
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

}  // namespace

const char* name(Recipe recipe) noexcept { return kRecipes[static_cast<std::size_t>(recipe)].name; }

const char* describe(Outcome outcome) noexcept {
  switch (outcome) {
    case Outcome::absent: return "absent";
    case Outcome::applied: return "applied";
    case Outcome::already: return "already";
    case Outcome::ambiguous: return "ambiguous";
    case Outcome::busy: return "busy";
    default: return "failed";
  }
}

Outcome apply(Recipe recipe, void* image) noexcept {
  if (!image) return Outcome::absent;
  const auto& spec = kRecipes[static_cast<std::size_t>(recipe)];
  Match match;
  if (!locate(static_cast<std::uint8_t*>(image), spec, match)) return Outcome::failed;
  if (match.count == 0) return Outcome::absent;
  if (match.count != 1) return Outcome::ambiguous;
  if (match.already) return Outcome::already;
  const auto write = write_verified(match.site, std::span(match.observed).first(spec.before.size()),
                                    spec.offset, spec.replacement);
  switch (write.outcome) {
    case WriteOutcome::applied: return Outcome::applied;
    case WriteOutcome::already: return Outcome::already;
    case WriteOutcome::busy: return Outcome::busy;
    default: return Outcome::failed;
  }
}

// Only an explicit false in this process's own report stops the variants (ADR 0311). A report that is
// missing, unreadable, from another process or without the field (loader 0.16.0) keeps the released behaviour.
bool player_allows(const std::filesystem::path& root) noexcept {
  try {
    if (root.empty()) return true;
    const auto report = json::parse(PinnedFile(root, status::kPath).read(1 << 20));
    const auto token = report.find("session_token");
    const auto session = report.find("session");
    const auto allowed = session ? session->find("render_recipes_allowed") : nullptr;
    return !token || token->as_string() != memory::process_token() || !allowed || allowed->as_bool();
  } catch (...) { return true; }
}

Report install(bool allowed) noexcept {
  Report report{};  // absent until the renderer, the classic line's engine and the recipe's DLL are present
  if (!allowed) return report;
  const auto renderer = GetModuleHandleW(L"d3d9.dll");
  if (!renderer || !GetProcAddress(renderer, "remixapi_InitializeLibrary")) return report;
  if (!classic_line()) return report;

  // The menu/server and client DLLs have separate globals. Serialize the scan as well as the write,
  // so neither copy can count bytes half way through the other's pass.
  wchar_t mutex_name[80]{};
  swprintf_s(mutex_name, L"Local\\NativeLoader.RenderRecipes.%lu", GetCurrentProcessId());
  const auto mutex = CreateMutexW(nullptr, FALSE, mutex_name);
  const auto wait = mutex ? WaitForSingleObject(mutex, 1000) : WAIT_FAILED;
  if (wait != WAIT_OBJECT_0 && wait != WAIT_ABANDONED) {
    report.fill(wait == WAIT_TIMEOUT ? Outcome::busy : Outcome::failed);
    if (mutex) CloseHandle(mutex);
    return report;
  }
  unsigned applied = 0;
  for (std::size_t i = 0; i < report.size(); ++i) {
    HMODULE dll = nullptr;
    if (GetModuleHandleExW(0, kRecipes[i].dll, &dll)) {
      report[i] = apply(static_cast<Recipe>(i), dll);
      if (report[i] == Outcome::applied) ++applied;
      FreeLibrary(dll);
    } else if (GetLastError() != ERROR_MOD_NOT_FOUND) {
      report[i] = Outcome::failed;
    }
  }
  ReleaseMutex(mutex);
  CloseHandle(mutex);
  if (applied) {
    const auto tier0 = GetModuleHandleW(L"tier0.dll");
    using Msg = void (*)(const char*, ...);
    const auto msg = tier0 ? reinterpret_cast<Msg>(GetProcAddress(tier0, "Msg")) : nullptr;
    if (msg) msg("[NativeLoader] Applied %u of %u classic rendering fixes for Remix (engine guard, ADR 0309).\n",
                 applied, static_cast<unsigned>(report.size()));
  }
  return report;
}

}  // namespace nl::engine_guard::render_recipes
