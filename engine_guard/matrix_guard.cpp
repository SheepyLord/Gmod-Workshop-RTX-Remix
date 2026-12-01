// A render matrix pop that would empty its stack is refused: PopMatrix wrapped in both render contexts' vtables
// (ADR 0292).
#include "matrix_guard.h"

#include "queue_check.h"

#include <windows.h>
#include <intrin.h>

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <cwchar>
#include <mutex>
#include <string_view>

namespace nl::engine_guard::matrix_guard {

namespace {
// The core: 4C 8B C1 | 48 63 89 mode32 | 48 C1 E1 shift8 | 42 8B 84 01 count32 | 83 F8 01 | 7D rel8 | 48 8D 0D text32
constexpr std::size_t kCore = 34;
constexpr std::size_t kReach = 0x400;  // a function's code is read up to its padding (int3 int3), this far at most

std::uint32_t u32(const std::uint8_t* p) noexcept {
  std::uint32_t value = 0;
  std::memcpy(&value, p, 4);
  return value;
}

struct Sections {
  const IMAGE_SECTION_HEADER* first = nullptr;
  unsigned count = 0;
};

bool read_sections(const std::uint8_t* image, Sections& out) noexcept {
  if (!image) return false;
  const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(image);
  if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 0x10000) return false;
  const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(image + dos->e_lfanew);
  if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return false;
  out.first = IMAGE_FIRST_SECTION(nt);
  out.count = nt->FileHeader.NumberOfSections;
  return true;
}

const IMAGE_SECTION_HEADER* section_at(const Sections& s, std::uintptr_t rva) noexcept {
  for (unsigned i = 0; i < s.count; ++i) {
    const auto& h = s.first[i];
    if (rva >= h.VirtualAddress && rva < h.VirtualAddress + h.Misc.VirtualSize) return &h;
  }
  return nullptr;
}

bool is_code(const IMAGE_SECTION_HEADER* h) noexcept { return h && (h->Characteristics & IMAGE_SCN_MEM_EXECUTE); }

bool is_constant(const IMAGE_SECTION_HEADER* h) noexcept {
  return h && (h->Characteristics & IMAGE_SCN_MEM_READ) &&
         !(h->Characteristics & (IMAGE_SCN_MEM_WRITE | IMAGE_SCN_MEM_EXECUTE));
}

// A function's code: from `rva` up to its padding (int3 int3) or kReach bytes, never past its section.
const std::uint8_t* function_code(const std::uint8_t* image, const Sections& s, std::uintptr_t rva,
                                  std::size_t& size) noexcept {
  size = 0;
  const auto* h = section_at(s, rva);
  if (!is_code(h)) return nullptr;
  std::size_t n = static_cast<std::size_t>(std::min<std::uintptr_t>(kReach, h->VirtualAddress + h->Misc.VirtualSize - rva));
  const std::uint8_t* code = image + rva;
  for (std::size_t i = 0; i + 1 < n; ++i) {
    if (code[i] == 0xCC && code[i + 1] == 0xCC) {
      n = i;
      break;
    }
  }
  size = n;
  return code;
}

// How many slots of a vtable in the image may be read: to the end of its section, at most kMaxSlots.
std::size_t readable_slots(const std::uint8_t* image, const Sections& s, const std::uintptr_t* vtable) noexcept {
  const auto rva = static_cast<std::uintptr_t>(reinterpret_cast<const std::uint8_t*>(vtable) - image);
  const auto* h = section_at(s, rva);
  if (!h) return 0;
  return std::min<std::size_t>(kMaxSlots, (h->VirtualAddress + h->Misc.VirtualSize - rva) / sizeof(std::uintptr_t));
}

struct ImageText {
  const std::uint8_t* image;
  const Sections* sections;
};

// The image's read-only data holds the engine's underflow text at `rva`.
bool image_underflow(const void* context, std::uintptr_t rva) {
  const auto* text = static_cast<const ImageText*>(context);
  const auto* h = section_at(*text->sections, rva);
  if (!is_constant(h)) return false;
  const std::uintptr_t end = h->VirtualAddress + h->Misc.VirtualSize;
  const auto* at = reinterpret_cast<const char*>(text->image + rva);
  const std::size_t length = strnlen(at, static_cast<std::size_t>(std::min<std::uintptr_t>(end - rva, 128)));
  return std::string_view(at, length).find("PopMatrix: Underflow") != std::string_view::npos;
}

// The core within the first kCoreReach bytes of a function.
Layout core_near(const std::uint8_t* code, std::size_t size, std::uintptr_t rva, IsUnderflow underflow,
                 const void* context) noexcept {
  for (std::size_t at = 0; at <= kCoreReach && at + kCore <= size; ++at) {
    const Layout layout = parse_core(code + at, size - at, rva + at, underflow, context);
    if (layout.found()) return layout;
  }
  return {};
}

Slots failed(Slots slots, const char* why) {
  slots.reason = why;
  return slots;
}
}  // namespace

Layout parse_core(const std::uint8_t* code, std::size_t size, std::uintptr_t rva, IsUnderflow underflow,
                  const void* context) noexcept {
  const Layout none;
  if (!code || size < kCore || !underflow) return none;
  static constexpr std::uint8_t k0[] = {0x4C, 0x8B, 0xC1, 0x48, 0x63, 0x89};
  static constexpr std::uint8_t k10[] = {0x48, 0xC1, 0xE1};
  static constexpr std::uint8_t k14[] = {0x42, 0x8B, 0x84, 0x01};
  static constexpr std::uint8_t k22[] = {0x83, 0xF8, 0x01, 0x7D};
  static constexpr std::uint8_t k27[] = {0x48, 0x8D, 0x0D};
  if (std::memcmp(code, k0, sizeof(k0)) != 0 || std::memcmp(code + 10, k10, sizeof(k10)) != 0 ||
      std::memcmp(code + 14, k14, sizeof(k14)) != 0 || std::memcmp(code + 22, k22, sizeof(k22)) != 0 ||
      std::memcmp(code + 27, k27, sizeof(k27)) != 0)
    return none;
  Layout layout;
  layout.mode = u32(code + 6);
  layout.count = u32(code + 18);
  const std::uint8_t shift = code[13];
  // A stack is a CUtlStack (32 bytes in this build); the offsets lie in the object.
  if (shift < 3 || shift > 8 || layout.mode >= 0x10000 || layout.count >= 0x10000) return none;
  const auto text = static_cast<std::int32_t>(u32(code + 30));
  const std::int64_t target = static_cast<std::int64_t>(rva) + static_cast<std::int64_t>(kCore) + text;
  if (target <= 0 || !underflow(context, static_cast<std::uintptr_t>(target))) return none;
  layout.shift = shift;
  return layout;
}

Slots find_slots(const std::uint8_t* image, std::uintptr_t loaded_base, const std::uintptr_t* hardware,
                 std::size_t hardware_slots, const std::uintptr_t* queued, std::size_t queued_slots) noexcept {
  Slots out;
  try {
    Sections s;
    if (!read_sections(image, s)) return failed(out, "materialsystem.dll's headers could not be read");
    if (!hardware) return failed(out, "CMatRenderContext's vtable was not found once");
    if (!queued) return failed(out, "CMatQueuedRenderContext's vtable was not found once");
    hardware_slots = std::min(hardware_slots, readable_slots(image, s, hardware));
    queued_slots = std::min(queued_slots, readable_slots(image, s, queued));
    const ImageText text{image, &s};
    // The hardware context's PopMatrix: its own code reads the stacks and warns.
    unsigned found = 0;
    for (std::size_t i = 0; i < hardware_slots; ++i) {
      if (hardware[i] < loaded_base) break;
      const std::uintptr_t rva = hardware[i] - loaded_base;
      std::size_t size = 0;
      const std::uint8_t* code = function_code(image, s, rva, size);
      if (!code) break;  // the vtable ends where its slots stop pointing into code
      const Layout layout = core_near(code, size, rva, &image_underflow, &text);
      if (!layout.found()) continue;
      ++found;
      out.slot = i;
      out.hardware_rva = rva;
      out.layout = layout;
    }
    if (found == 0) return failed(out, "CMatRenderContext's PopMatrix was not found (another game build)");
    if (found > 1) return failed(out, "CMatRenderContext's PopMatrix was found more than once");
    // The queued context's PopMatrix: mov rbx,rcx; call <the base class's pop, the same core> for its own stacks.
    found = 0;
    std::size_t queued_slot = SIZE_MAX;
    Layout queued_layout;
    for (std::size_t i = 0; i < queued_slots; ++i) {
      if (queued[i] < loaded_base) break;
      const std::uintptr_t rva = queued[i] - loaded_base;
      std::size_t size = 0;
      const std::uint8_t* code = function_code(image, s, rva, size);
      if (!code) break;
      for (std::size_t at = 0; at <= kCoreReach && at + 8 <= size; ++at) {
        if (code[at] != 0x48 || code[at + 1] != 0x8B || code[at + 2] != 0xD9 || code[at + 3] != 0xE8) continue;
        const auto relative = static_cast<std::int32_t>(u32(code + at + 4));
        const std::int64_t target = static_cast<std::int64_t>(rva + at + 8) + relative;
        if (target <= 0) break;
        std::size_t target_size = 0;
        const std::uint8_t* target_code = function_code(image, s, static_cast<std::uintptr_t>(target), target_size);
        if (!target_code) break;
        const Layout layout = core_near(target_code, target_size, static_cast<std::uintptr_t>(target), &image_underflow, &text);
        if (layout.found()) {
          ++found;
          queued_slot = i;
          out.queued_rva = rva;
          out.base_rva = static_cast<std::uintptr_t>(target);
          queued_layout = layout;
        }
        break;
      }
    }
    if (found == 0) return failed(out, "CMatQueuedRenderContext's PopMatrix was not found (another game build)");
    if (found > 1) return failed(out, "CMatQueuedRenderContext's PopMatrix was found more than once");
    if (queued_slot != out.slot) return failed(out, "the two contexts' PopMatrix are not in the same slot");
    if (!(queued_layout == out.layout)) return failed(out, "the two contexts' PopMatrix read different stacks");
    return out;
  } catch (...) {
    return failed(out, "materialsystem.dll could not be read");
  }
}

bool refuse(std::int32_t mode, std::int32_t count) noexcept { return mode >= 0 && mode < kModes && count <= 1; }

namespace {
using Pop = void (*)(void* context);
enum class Kind : std::uint8_t { hardware, queued };

// Set before the slots change and never after.
Pop g_hardware_pop = nullptr;
Pop g_queued_pop = nullptr;
Layout g_layout;
DWORD g_main_thread = 0;
std::size_t g_slot = SIZE_MAX;
std::atomic<bool> g_owns{false};  // this copy switched the slots
bool g_passive = false;           // -nl_matrix_guard_passive: refuse nothing, count what would be refused
bool g_test = false;              // -nl_matrix_guard_test
std::atomic<int> g_test_pops{0};  // the main thread's next view pops made twice

std::atomic<std::uint64_t> g_refused{0};
std::atomic<std::uint64_t> g_refused_queued{0};
std::atomic<std::uint64_t> g_claimed{0};    // records claimed (a refusal claims the next one)
std::atomic<bool> g_pending{false};         // a record made off the main thread waits for it
std::atomic<std::uint32_t> g_trace_modes{0};  // the stacks traced (bit per mode) since a refusal
std::atomic<std::uint64_t> g_trace_until{0};  // tracing stops at this tick count unless a refusal renews it
constexpr std::uint64_t kTraceFor = 120000;  // ms

// lua_shared's debug functions and the module's state source (set at install, on the main thread).
struct LuaDebug {  // LuaJIT 2.1's lua_Debug (LUA_IDSIZE 60), with room to spare
  int event;
  const char* name;
  const char* namewhat;
  const char* what;
  const char* source;
  int currentline;
  int nups;
  int linedefined;
  int lastlinedefined;
  char short_src[60];
  int i_ci;
  char spare[192];
};
using GetStack = int (*)(void* state, int level, LuaDebug* ar);
using GetInfo = int (*)(void* state, const char* what, LuaDebug* ar);
GetStack g_getstack = nullptr;
GetInfo g_getinfo = nullptr;
LuaStates g_states = nullptr;
using Msg = void (*)(const char*, ...);
Msg g_msg = nullptr;
std::wstring g_log_path;

// The main thread's pops made while Lua runs, after a refusal (main thread only).
struct Traced {
  std::int32_t mode = 0;
  std::int32_t count = 0;
  std::uintptr_t caller = 0;
  std::uint32_t times = 1;  // the same pop again and again (a panel that draws every frame) is kept once
  char lua[360] = {};
};
Traced g_trace[kTrace];
std::uint64_t g_traced = 0;

struct Record {
  std::atomic<bool> ready{false};
  bool written = false;  // main thread
  std::uint64_t number = 0;
  Kind kind = Kind::hardware;
  std::int32_t mode = 0;
  std::int32_t count = 0;
  std::uintptr_t caller = 0;
  DWORD thread = 0;
  bool main = false;
  SYSTEMTIME time{};
  char lua[480] = {};
  Traced trace[kTrace];
  std::uint32_t traced = 0;
};
Record g_records[kRecords];
std::uintptr_t g_said[kRecords] = {};  // callers the console has named (main thread)
std::size_t g_said_count = 0;

// Up to `frames` Lua frames of one state, "src:line (name) < ...", appended at `out`; false when it runs no Lua.
// Plain buffers only: it runs under SEH.
bool lua_frames(void* state, char* out, std::size_t size, int frames) noexcept {
  bool any = false;
  std::size_t used = std::strlen(out);
  for (int level = 0, shown = 0; level < 24 && shown < frames; ++level) {
    LuaDebug ar{};
    if (!g_getstack(state, level, &ar)) break;
    if (!g_getinfo(state, "nSl", &ar) || ar.currentline <= 0) continue;  // a C function
    char line[200];
    ar.short_src[sizeof(ar.short_src) - 1] = 0;
    const char* name = ar.name && *ar.name ? ar.name : "?";
    std::snprintf(line, sizeof(line), "%s%s:%d (%s)", any ? " < " : "", ar.short_src, ar.currentline, name);
    const std::size_t length = std::strlen(line);
    if (used + length + 1 >= size) break;
    std::memcpy(out + used, line, length + 1);
    used += length;
    any = true;
    ++shown;
  }
  return any;
}

// The running Lua of each state the module names (the client's, then the menu's), joined by " || ".
bool lua_where_unguarded(char* out, std::size_t size, int frames) noexcept {
  out[0] = 0;
  if (!g_getstack || !g_getinfo || !g_states || size < 8) return false;
  void* states[4] = {};
  const std::size_t count = std::min<std::size_t>(g_states(states, 4), 4);
  bool any = false;
  for (std::size_t i = 0; i < count; ++i) {
    if (!states[i]) continue;
    char frames_of[480];
    frames_of[0] = 0;
    if (!lua_frames(states[i], frames_of, sizeof(frames_of), frames)) continue;
    const std::size_t used = std::strlen(out);
    std::snprintf(out + used, size - used, "%s%s", any ? " || " : "", frames_of);
    any = true;
  }
  return any;
}

// The running Lua, read under SEH: a state in an unexpected condition must not end the game over a log line.
bool lua_where(char* out, std::size_t size, int frames) noexcept {
  __try {
    return lua_where_unguarded(out, size, frames);
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    out[0] = 0;
    return false;
  }
}

// The module an address lies in, by its export directory's name (no loader lock), and the offset into it.
void describe_address_unguarded(std::uintptr_t address, char* out, std::size_t size) noexcept {
  MEMORY_BASIC_INFORMATION m{};
  if (!address || !VirtualQuery(reinterpret_cast<const void*>(address), &m, sizeof(m)) || m.Type != MEM_IMAGE) {
    std::snprintf(out, size, "0x%llx", static_cast<unsigned long long>(address));
    return;
  }
  const auto* base = static_cast<const std::uint8_t*>(m.AllocationBase);
  const auto offset = static_cast<unsigned long long>(address - reinterpret_cast<std::uintptr_t>(base));
  const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
  const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
  const auto& directory = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];
  if (dos->e_magic == IMAGE_DOS_SIGNATURE && nt->Signature == IMAGE_NT_SIGNATURE && directory.VirtualAddress &&
      directory.Size >= sizeof(IMAGE_EXPORT_DIRECTORY)) {
    const auto* exports = reinterpret_cast<const IMAGE_EXPORT_DIRECTORY*>(base + directory.VirtualAddress);
    if (exports->Name && exports->Name < nt->OptionalHeader.SizeOfImage) {
      const char* name = reinterpret_cast<const char*>(base + exports->Name);
      std::snprintf(out, size, "%.64s+0x%llx", name, offset);
      return;
    }
  }
  std::snprintf(out, size, "the image at 0x%llx+0x%llx", static_cast<unsigned long long>(reinterpret_cast<std::uintptr_t>(base)),
                offset);
}

void describe_address(std::uintptr_t address, char* out, std::size_t size) noexcept {
  __try {
    describe_address_unguarded(address, out, size);
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    std::snprintf(out, size, "0x%llx", static_cast<unsigned long long>(address));
  }
}

const char* mode_name(std::int32_t mode) {
  static const char* const names[kModes] = {"view",     "projection", "unused 0", "unused 1", "unused 2", "unused 3",
                                            "unused 4", "unused 5",   "unused 6", "unused 7", "model"};
  return mode >= 0 && mode < kModes ? names[mode] : "?";
}

// Appends to the log, which starts again once it passes 256 KiB.
void write_log(const std::string& text) {
  if (g_log_path.empty()) return;
  const auto slash = g_log_path.find_last_of(L"\\/");
  if (slash != std::wstring::npos) CreateDirectoryW(g_log_path.substr(0, slash).c_str(), nullptr);
  WIN32_FILE_ATTRIBUTE_DATA attributes{};
  const bool large = GetFileAttributesExW(g_log_path.c_str(), GetFileExInfoStandard, &attributes) &&
                     (attributes.nFileSizeHigh != 0 || attributes.nFileSizeLow > 256 * 1024);
  const HANDLE file = CreateFileW(g_log_path.c_str(), large ? GENERIC_WRITE : FILE_APPEND_DATA, FILE_SHARE_READ, nullptr,
                                  large ? CREATE_ALWAYS : OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  DWORD written = 0;
  WriteFile(file, text.data(), static_cast<DWORD>(text.size()), &written, nullptr);
  CloseHandle(file);
}

std::string format(const Record& r) {
  char head[512];
  std::snprintf(head, sizeof(head),
                "%04u-%02u-%02u %02u:%02u:%02u.%03u refused pop #%llu: the %s stack (mode %d) of the %s held %d "
                "entr%s; without the guard the next frame would stop the game with \"CUtlStack::EnsureCapacity ran out "
                "of memory!\"\n",
                r.time.wYear, r.time.wMonth, r.time.wDay, r.time.wHour, r.time.wMinute, r.time.wSecond,
                r.time.wMilliseconds, static_cast<unsigned long long>(r.number), mode_name(r.mode), r.mode,
                r.kind == Kind::queued ? "main thread's queued context" : "hardware context", r.count,
                r.count == 1 ? "y" : "ies");
  std::string out = head;
  char caller[160];
  describe_address(r.caller, caller, sizeof(caller));
  char line[640];
  std::snprintf(line, sizeof(line), "  thread: %s (id %lu)\n  caller: %s\n  Lua: %s\n", r.main ? "main" : "not the main thread",
                static_cast<unsigned long>(r.thread), caller,
                r.lua[0] ? r.lua : (r.main ? "(none running)" : "(not read off the main thread)"));
  out += line;
  if (r.traced) {
    out += "  the main thread's pops while Lua ran, before this one, newest first (one is the pop too many):\n";
    for (std::uint32_t i = 0; i < r.traced; ++i) {
      const Traced& t = r.trace[i];
      describe_address(t.caller, caller, sizeof(caller));
      char times[24] = "";
      if (t.times > 1) std::snprintf(times, sizeof(times), " (x%u)", t.times);
      std::snprintf(line, sizeof(line), "    %s %d -> %d%s  %s  %s\n", mode_name(t.mode), t.count, t.count - 1, times, caller,
                    t.lua);
      out += line;
    }
  } else if (r.number == 1) {
    out += "  (the pops before it are traced from now on: a later refusal lists them)\n";
  }
  return out;
}

// Writes the ready records to the log and names a new caller once in the console. Main thread only.
void write_pending() noexcept {
  try {
    g_pending.store(false, std::memory_order_relaxed);
    const std::uint64_t claimed = std::min<std::uint64_t>(g_claimed.load(std::memory_order_relaxed), kRecords);
    for (std::uint64_t i = 0; i < claimed; ++i) {
      Record& r = g_records[i];
      if (r.written) continue;
      if (!r.ready.load(std::memory_order_acquire)) {
        g_pending.store(true, std::memory_order_relaxed);
        continue;
      }
      r.written = true;
      write_log(format(r));
      bool said = false;
      for (std::size_t k = 0; k < g_said_count; ++k) said = said || g_said[k] == r.caller;
      if (!said && g_said_count < kRecords && g_msg) {
        g_said[g_said_count++] = r.caller;
        char caller[160];
        describe_address(r.caller, caller, sizeof(caller));
        g_msg("[NativeLoader] Engine guard: refused a render matrix pop that would have emptied the %s stack (the game "
              "would have stopped with \"CUtlStack::EnsureCapacity ran out of memory!\"); caller %s%s%s. Details: "
              "garrysmod/data/native-loader/matrix-stack-guard.log (ADR 0292)\n",
              mode_name(r.mode), caller, r.lua[0] ? ", Lua " : "", r.lua[0] ? r.lua : "");
      }
    }
  } catch (...) {
  }
}

bool on_main_thread() noexcept { return GetCurrentThreadId() == g_main_thread; }

// A refused pop: counted; the process's first kRecords recorded (and written at once on the main thread).
void refused(Kind kind, std::int32_t mode, std::int32_t count, std::uintptr_t caller) noexcept {
  const std::uint64_t number = g_refused.fetch_add(1, std::memory_order_relaxed) + 1;
  if (kind == Kind::queued) g_refused_queued.fetch_add(1, std::memory_order_relaxed);
  const bool main = on_main_thread();
  const std::uint64_t index = g_claimed.fetch_add(1, std::memory_order_relaxed);
  if (index < kRecords) {
    Record& r = g_records[index];
    r.number = number;
    r.kind = kind;
    r.mode = mode;
    r.count = count;
    r.caller = caller;
    r.thread = GetCurrentThreadId();
    r.main = main;
    GetLocalTime(&r.time);
    r.lua[0] = 0;
    r.traced = 0;
    if (main) {
      lua_where(r.lua, sizeof(r.lua), 4);
      // The traced pops, newest first.
      const std::uint64_t have = std::min<std::uint64_t>(g_traced, kTrace);
      for (std::uint64_t k = 0; k < have; ++k) r.trace[r.traced++] = g_trace[(g_traced - 1 - k) % kTrace];
      g_traced = 0;
    }
    r.ready.store(true, std::memory_order_release);
    // Trace this stack's pops until the records are used up.
    if (index + 1 < kRecords) {
      g_trace_modes.fetch_or(1u << mode, std::memory_order_relaxed);
      g_trace_until.store(GetTickCount64() + kTraceFor, std::memory_order_relaxed);
    } else {
      g_trace_modes.store(0, std::memory_order_relaxed);
    }
  }
  if (main)
    write_pending();
  else if (index < kRecords)
    g_pending.store(true, std::memory_order_relaxed);
}

// After a refusal: a main-thread pop of a traced stack made while Lua runs is kept (the last kTrace).
void trace(std::int32_t mode, std::int32_t count, std::uintptr_t caller) noexcept {
  if (!on_main_thread()) return;
  if (GetTickCount64() > g_trace_until.load(std::memory_order_relaxed)) {
    g_trace_modes.store(0, std::memory_order_relaxed);
    return;
  }
  char lua[sizeof(Traced::lua)];
  if (!lua_where(lua, sizeof(lua), 5)) return;
  if (g_traced) {
    Traced& last = g_trace[(g_traced - 1) % kTrace];
    if (last.mode == mode && last.count == count && last.caller == caller && std::strcmp(last.lua, lua) == 0) {
      ++last.times;
      return;
    }
  }
  Traced& t = g_trace[g_traced % kTrace];
  std::memcpy(t.lua, lua, sizeof(lua));
  t.mode = mode;
  t.count = count;
  t.caller = caller;
  t.times = 1;
  ++g_traced;
}

void read_stack(const void* context, std::int32_t& mode, std::int32_t& count) noexcept {
  const auto* bytes = static_cast<const std::uint8_t*>(context);
  std::memcpy(&mode, bytes + g_layout.mode, sizeof(mode));
  count = 0;
  if (mode >= 0 && mode < kModes)
    std::memcpy(&count, bytes + g_layout.count + (static_cast<std::size_t>(mode) << g_layout.shift), sizeof(count));
}

// The wrappers: the engine's PopMatrix unless the current stack holds one entry or fewer.
void pop(Kind kind, void* context, std::uintptr_t caller, bool again = false) noexcept {
  std::int32_t mode = 0, count = 0;
  read_stack(context, mode, count);
  if (refuse(mode, count)) {
    if (!g_passive) {
      refused(kind, mode, count, caller);
      return;
    }
    g_refused.fetch_add(1, std::memory_order_relaxed);  // passive (tests): counted, popped as the engine would
    if (kind == Kind::queued) g_refused_queued.fetch_add(1, std::memory_order_relaxed);
  }
  if (g_pending.load(std::memory_order_relaxed) && on_main_thread()) write_pending();
  const std::uint32_t traced = g_trace_modes.load(std::memory_order_relaxed);
  if (traced && mode >= 0 && mode < kModes && (traced & (1u << mode))) trace(mode, count, caller);
  (kind == Kind::queued ? g_queued_pop : g_hardware_pop)(context);
  // Tests: one pop too many from this caller, as the field's crash had it.
  if (g_test && !again && mode == 0 && g_test_pops.load(std::memory_order_relaxed) > 0 && on_main_thread()) {
    g_test_pops.fetch_sub(1, std::memory_order_relaxed);
    pop(kind, context, caller, true);
  }
}

void hardware_pop(void* context) { pop(Kind::hardware, context, reinterpret_cast<std::uintptr_t>(_ReturnAddress())); }
void queued_pop(void* context) { pop(Kind::queued, context, reinterpret_cast<std::uintptr_t>(_ReturnAddress())); }

std::mutex g_install;
Status g_status;  // under g_install
using Owner = int (*)(std::uint64_t* refused, std::uint64_t* queued, std::uint64_t* slot);
Owner g_owner = nullptr;  // under g_install

Status fail(std::string reason) {
  g_status.installed = false;
  g_status.reason = std::move(reason);
  return g_status;
}

Owner other_copy() {
  HMODULE self = nullptr;
  GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                     reinterpret_cast<LPCWSTR>(&hardware_pop), &self);
  for (const wchar_t* name : {L"gmcl_nlengineguard_win64.dll", L"gmsv_nlengineguard_win64.dll"}) {
    const HMODULE module = GetModuleHandleW(name);
    if (!module || module == self) continue;
    const auto owner = reinterpret_cast<Owner>(GetProcAddress(module, "nl_engine_guard_matrix_guard_v1"));
    if (owner && owner(nullptr, nullptr, nullptr) >= 0) return owner;
  }
  return nullptr;
}

bool launched_with(const wchar_t* option) {
  const wchar_t* line = GetCommandLineW();
  if (!line) return false;
  const std::size_t length = std::wcslen(option);
  for (const wchar_t* at = std::wcsstr(line, option); at; at = std::wcsstr(at + 1, option)) {
    const bool starts = at == line || at[-1] == L' ' || at[-1] == L'\t';
    const bool ends = at[length] == 0 || at[length] == L' ' || at[length] == L'\t';
    if (starts && ends) return true;
  }
  return false;
}

// The two vtables in the loaded image, by their classes' RTTI names (each exactly once), and the slots in them.
Slots find_loaded(const std::uint8_t* image, std::uintptr_t base, void**& hardware, void**& queued) noexcept {
  const std::uintptr_t* h = queue_check::find_vtable(image, base, ".?AVCMatRenderContext@@");
  const std::uintptr_t* q = queue_check::find_vtable(image, base, ".?AVCMatQueuedRenderContext@@");
  hardware = reinterpret_cast<void**>(const_cast<std::uintptr_t*>(h));
  queued = reinterpret_cast<void**>(const_cast<std::uintptr_t*>(q));
  return find_slots(image, base, h, kMaxSlots, q, kMaxSlots);
}

// One vtable slot swapped for a wrapper: one aligned pointer, so another thread calls either the engine's function or
// the wrapper.
bool swap(void** slot, void* wrapper) {
  DWORD old = 0;
  if (!VirtualProtect(slot, sizeof(void*), PAGE_READWRITE, &old)) return false;
  InterlockedExchangePointer(slot, wrapper);
  VirtualProtect(slot, sizeof(void*), old, &old);
  return true;
}

Status install_locked() {
  if (g_status.installed || g_owner) return g_status;
  if (launched_with(L"-nl_matrix_guard_off")) return fail("off for this start (-nl_matrix_guard_off)");
  g_passive = launched_with(L"-nl_matrix_guard_passive");
  g_test = launched_with(L"-nl_matrix_guard_test");
  // Only where the Remix runtime is the game's d3d9.dll.
  const HMODULE d3d9 = GetModuleHandleW(L"d3d9.dll");
  if (!d3d9 || !GetProcAddress(d3d9, "remixapi_InitializeLibrary")) return fail("not a Remix start");
  if (const Owner owner = other_copy()) {
    g_owner = owner;
    std::uint64_t slot = SIZE_MAX;
    owner(nullptr, nullptr, &slot);
    g_status.installed = true;
    g_status.slot = static_cast<std::size_t>(slot);
    g_status.reason = "installed by the other copy of this module";
    return g_status;
  }
  const HMODULE materials = GetModuleHandleW(L"materialsystem.dll");
  if (!materials) return fail("materialsystem.dll is not loaded");
  const auto* image = reinterpret_cast<const std::uint8_t*>(materials);
  const auto base = reinterpret_cast<std::uintptr_t>(materials);
  void** hardware = nullptr;
  void** queued = nullptr;
  const Slots slots = find_loaded(image, base, hardware, queued);
  if (!slots.found()) return fail(slots.reason);
  if (!hardware || !queued) return fail("a render context's vtable was not found once");
  // This module stays loaded for the process's lifetime: the slots point into it.
  HMODULE self = nullptr;
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                          reinterpret_cast<LPCWSTR>(&hardware_pop), &self))
    return fail("this module could not be pinned");
  // What a refusal reads and writes, resolved here (the loader lock may be taken at a module's load, never later).
  if (const HMODULE lua = GetModuleHandleW(L"lua_shared.dll")) {
    g_getstack = reinterpret_cast<GetStack>(GetProcAddress(lua, "lua_getstack"));
    g_getinfo = reinterpret_cast<GetInfo>(GetProcAddress(lua, "lua_getinfo"));
  }
  if (const HMODULE tier0 = GetModuleHandleW(L"tier0.dll")) g_msg = reinterpret_cast<Msg>(GetProcAddress(tier0, "Msg"));
  try {
    wchar_t exe[MAX_PATH]{};
    if (GetModuleFileNameW(nullptr, exe, MAX_PATH)) {
      std::wstring root(exe);
      bool ok = true;
      for (int i = 0; i < 3 && ok; ++i) {  // ...\bin\win64\gmod.exe -> the game root
        const auto slash = root.find_last_of(L"\\/");
        ok = slash != std::wstring::npos;
        if (ok) root.erase(slash);
      }
      if (ok) g_log_path = root + L"\\garrysmod\\data\\native-loader\\matrix-stack-guard.log";
    }
  } catch (...) {
  }
  g_main_thread = GetCurrentThreadId();
  g_layout = slots.layout;
  g_slot = slots.slot;
  g_hardware_pop = reinterpret_cast<Pop>(hardware[slots.slot]);
  g_queued_pop = reinterpret_cast<Pop>(queued[slots.slot]);
  if (!swap(&queued[slots.slot], reinterpret_cast<void*>(&queued_pop)))
    return fail("CMatQueuedRenderContext's vtable could not be made writable");
  if (!swap(&hardware[slots.slot], reinterpret_cast<void*>(&hardware_pop))) {
    swap(&queued[slots.slot], reinterpret_cast<void*>(g_queued_pop));
    return fail("CMatRenderContext's vtable could not be made writable");
  }
  g_owns.store(true);
  g_status.installed = true;
  g_status.slot = slots.slot;
  g_status.reason = g_passive ? "installed, passive (-nl_matrix_guard_passive: refuses nothing)" : "installed";
  return g_status;
}

Status fill(Status out) {
  if (g_owner) {
    std::uint64_t refused = 0, queued = 0;
    g_owner(&refused, &queued, nullptr);
    out.refused = refused;
    out.queued = queued;
  } else {
    out.refused = g_refused.load(std::memory_order_relaxed);
    out.queued = g_refused_queued.load(std::memory_order_relaxed);
    if (g_owns.load() && g_pending.load(std::memory_order_relaxed) && on_main_thread()) write_pending();
  }
  return out;
}
}  // namespace

// What the other copy of this module reads from the copy that owns the slots: -1 when this copy did not install,
// else 1. Writes the pending records when called on the main thread.
extern "C" __declspec(dllexport) int nl_engine_guard_matrix_guard_v1(std::uint64_t* refused, std::uint64_t* queued,
                                                                     std::uint64_t* slot) noexcept {
  if (!g_owns.load()) return -1;
  if (refused) *refused = g_refused.load(std::memory_order_relaxed);
  if (queued) *queued = g_refused_queued.load(std::memory_order_relaxed);
  if (slot) *slot = g_slot;
  if (g_pending.load(std::memory_order_relaxed) && on_main_thread()) write_pending();
  return 1;
}

void set_lua_states(LuaStates source) noexcept { g_states = source; }

// Tests: the copy that owns the slots takes the request; the other copy forwards it (nl_engine_guard_matrix_test_v1).
extern "C" __declspec(dllexport) int nl_engine_guard_matrix_test_v1(int pops) noexcept {
  if (!g_owns.load() || !g_test || pops < 0 || pops > 16 || !on_main_thread()) return 0;
  g_test_pops.store(pops, std::memory_order_relaxed);
  return 1;
}

bool test_enabled() noexcept {
  if (!launched_with(L"-nl_matrix_guard_test")) return false;
  return status().installed;
}

bool test(int pops) noexcept {
  if (!test_enabled()) return false;
  if (g_owns.load()) return nl_engine_guard_matrix_test_v1(pops) == 1;
  for (const wchar_t* name : {L"gmcl_nlengineguard_win64.dll", L"gmsv_nlengineguard_win64.dll"}) {
    const HMODULE module = GetModuleHandleW(name);
    if (!module) continue;
    using Test = int (*)(int);
    const auto owner = reinterpret_cast<Test>(GetProcAddress(module, "nl_engine_guard_matrix_test_v1"));
    if (owner && owner(pops) == 1) return true;
  }
  return false;
}

Status install() noexcept {
  try {
    std::lock_guard<std::mutex> lock(g_install);
    return fill(install_locked());
  } catch (...) {
    Status failed;
    failed.reason = "the matrix stack guard failed while installing";
    return failed;
  }
}

Status status() noexcept {
  try {
    std::lock_guard<std::mutex> lock(g_install);
    return fill(g_status);
  } catch (...) {
    return {};
  }
}

}  // namespace nl::engine_guard::matrix_guard
