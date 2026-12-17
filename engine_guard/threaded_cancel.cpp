// Requests pending at a Lua shutdown no longer hold the main thread (ADR 0406): see threaded_cancel.h.
#include "threaded_cancel.h"

#include <windows.h>
#include <intrin.h>

#include <atomic>
#include <cstring>
#include <mutex>
#include <new>

namespace nl::engine_guard::threaded_cancel {

namespace {
// The engine's two Cancel functions as every build of 2026-11 and 2026-12 has them (x86-64, default, dev; read in the
// public builds 25375506 and 27128702, the dev build 27072695 and the x86-64 builds of 2026-11-12 and 2026-12-02).
// -1: a byte of a call's rel32.
//   HTTP:    push rbx; sub rsp,20h; mov eax,1; lea rbx,[rcx-20h]; xchg [rcx+0Ah],al; mov rcx,rbx; call join;
//            test rbx,rbx; je +13h; mov rax,[rbx]; mov edx,1; mov rcx,rbx; add rsp,20h; pop rbx; jmp [rax]
//   PlayURL: mov [rsp+8],rbx; push rdi; sub rsp,20h; lea rbx,[rcx-20h]; mov rdi,rcx; mov rcx,rbx; call join;
//            mov rcx,[rdi+8]; test rcx,rcx; je +17h; mov rax,[rcx]; call [rax+8]; mov rcx,[rdi+8]; mov rax,[rcx];
//            call [rax]; mov qword [rdi+8],0; test rbx,rbx; je +0Dh; mov rax,[rbx]; mov edx,1; mov rcx,rbx; call [rax]
constexpr int kHttp[] = {0x40, 0x53, 0x48, 0x83, 0xEC, 0x20, 0xB8, 0x01, 0x00, 0x00, 0x00, 0x48, 0x8D, 0x59, 0xE0,
                         0x86, 0x41, 0x0A, 0x48, 0x8B, 0xCB, 0xE8, -1,   -1,   -1,   -1,   0x48, 0x85, 0xDB, 0x74,
                         0x13, 0x48, 0x8B, 0x03, 0xBA, 0x01, 0x00, 0x00, 0x00, 0x48, 0x8B, 0xCB, 0x48, 0x83, 0xC4,
                         0x20, 0x5B, 0x48, 0xFF, 0x20};
constexpr std::size_t kHttpJoin = 21;  // the call's E8
constexpr std::size_t kHttpFlag = 17;  // the xchg's displacement
constexpr int kPlayUrl[] = {0x48, 0x89, 0x5C, 0x24, 0x08, 0x57, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x8D, 0x59, 0xE0, 0x48,
                            0x8B, 0xF9, 0x48, 0x8B, 0xCB, 0xE8, -1,   -1,   -1,   -1,   0x48, 0x8B, 0x4F, 0x08, 0x48,
                            0x85, 0xC9, 0x74, 0x17, 0x48, 0x8B, 0x01, 0xFF, 0x50, 0x08, 0x48, 0x8B, 0x4F, 0x08, 0x48,
                            0x8B, 0x01, 0xFF, 0x10, 0x48, 0xC7, 0x47, 0x08, 0x00, 0x00, 0x00, 0x00, 0x48, 0x85, 0xDB,
                            0x74, 0x0D, 0x48, 0x8B, 0x03, 0xBA, 0x01, 0x00, 0x00, 0x00, 0x48, 0x8B, 0xCB, 0xFF, 0x10};
constexpr std::size_t kPlayUrlJoin = 20;

template <std::size_t N>
bool matches(const std::uint8_t* code, std::size_t size, const int (&pattern)[N]) {
  if (size < N) return false;
  for (std::size_t i = 0; i < N; ++i)
    if (pattern[i] >= 0 && code[i] != static_cast<std::uint8_t>(pattern[i])) return false;
  return true;
}

std::uintptr_t call_target(const std::uint8_t* code, std::size_t at, std::uintptr_t address) {
  std::int32_t displacement = 0;
  std::memcpy(&displacement, code + at + 1, 4);
  return address + at + 5 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(displacement));
}

std::uint32_t u32(const std::uint8_t* p) {
  std::uint32_t v = 0;
  std::memcpy(&v, p, 4);
  return v;
}

struct Sections {
  const IMAGE_NT_HEADERS64* nt = nullptr;
  const IMAGE_SECTION_HEADER* first = nullptr;
  unsigned count = 0;
};

bool read_sections(const std::uint8_t* image, Sections& out) {
  const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(image);
  if (dos->e_magic != IMAGE_DOS_SIGNATURE) return false;
  out.nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(image + dos->e_lfanew);
  if (out.nt->Signature != IMAGE_NT_SIGNATURE || out.nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC)
    return false;
  out.first = IMAGE_FIRST_SECTION(out.nt);
  out.count = out.nt->FileHeader.NumberOfSections;
  return true;
}

bool is_constant(const IMAGE_SECTION_HEADER& h) {
  return !(h.Characteristics & (IMAGE_SCN_MEM_EXECUTE | IMAGE_SCN_MEM_WRITE)) &&
         (h.Characteristics & IMAGE_SCN_CNT_INITIALIZED_DATA);
}

std::size_t code_left(const Sections& s, std::uintptr_t rva) {
  for (unsigned i = 0; i < s.count; ++i) {
    const auto& h = s.first[i];
    if ((h.Characteristics & IMAGE_SCN_MEM_EXECUTE) && rva >= h.VirtualAddress && rva < h.VirtualAddress + h.Misc.VirtualSize)
      return static_cast<std::size_t>(h.VirtualAddress + h.Misc.VirtualSize - rva);
  }
  return 0;
}
}  // namespace

Shape classify(const std::uint8_t* code, std::size_t size, std::uintptr_t address) noexcept {
  Shape shape;
  if (!code) return shape;
  if (matches(code, size, kHttp)) {
    shape.kind = Kind::http;
    shape.join = call_target(code, kHttpJoin, address);
    shape.flag = code[kHttpFlag];
  } else if (matches(code, size, kPlayUrl)) {
    shape.kind = Kind::playurl;
    shape.join = call_target(code, kPlayUrlJoin, address);
  }
  return shape;
}

const std::uintptr_t* find_vtable(const std::uint8_t* image, std::uintptr_t loaded_base, const char* rtti_name,
                                  std::uint32_t offset) noexcept {
  Sections s;
  if (!image || !rtti_name || !*rtti_name || !read_sections(image, s)) return nullptr;
  const std::size_t length = std::strlen(rtti_name) + 1;  // with its NUL
  // The type descriptor {vtable pointer, spare, name}: the name 16 bytes in, exactly once.
  std::uintptr_t descriptor = 0;
  unsigned descriptors = 0;
  for (unsigned i = 0; i < s.count; ++i) {
    const auto& h = s.first[i];
    if (h.Characteristics & IMAGE_SCN_MEM_EXECUTE) continue;
    const std::size_t size = (std::min)(static_cast<std::size_t>(h.Misc.VirtualSize), static_cast<std::size_t>(h.SizeOfRawData));
    const std::uint8_t* data = image + h.VirtualAddress;
    for (std::size_t at = 16; at + length <= size; ++at) {
      if (data[at] == static_cast<std::uint8_t>(rtti_name[0]) && std::memcmp(data + at, rtti_name, length) == 0) {
        descriptor = h.VirtualAddress + at - 16;
        ++descriptors;
      }
    }
  }
  if (descriptors != 1) return nullptr;
  // The complete object locator for this sub-object: {1, offset, cd offset, descriptor, hierarchy, self}.
  std::uintptr_t locator = 0;
  unsigned locators = 0;
  for (unsigned i = 0; i < s.count; ++i) {
    const auto& h = s.first[i];
    if (!is_constant(h)) continue;
    const std::size_t size = (std::min)(static_cast<std::size_t>(h.Misc.VirtualSize), static_cast<std::size_t>(h.SizeOfRawData));
    for (std::size_t at = 0; at + 24 <= size; at += 4) {
      const std::uint8_t* p = image + h.VirtualAddress + at;
      if (u32(p) == 1 && u32(p + 4) == offset && u32(p + 12) == descriptor && u32(p + 20) == h.VirtualAddress + at) {
        locator = h.VirtualAddress + at;
        ++locators;
      }
    }
  }
  if (locators != 1) return nullptr;
  // The vtable follows the one pointer to that locator; its first slot is code.
  const std::uint64_t wanted = loaded_base + locator;
  const std::uintptr_t* found = nullptr;
  unsigned tables = 0;
  for (unsigned i = 0; i < s.count; ++i) {
    const auto& h = s.first[i];
    if (!is_constant(h)) continue;
    const std::size_t size = (std::min)(static_cast<std::size_t>(h.Misc.VirtualSize), static_cast<std::size_t>(h.SizeOfRawData));
    const std::uintptr_t start = (h.VirtualAddress + 7) & ~std::uintptr_t{7};
    for (std::uintptr_t at = start; at + 16 <= h.VirtualAddress + size; at += 8) {
      std::uint64_t value = 0;
      std::memcpy(&value, image + at, 8);
      if (value != wanted) continue;
      const auto* table = reinterpret_cast<const std::uintptr_t*>(image + at + 8);
      if (table[0] < loaded_base || !code_left(s, table[0] - loaded_base)) continue;
      found = table;
      ++tables;
    }
  }
  return tables == 1 ? found : nullptr;
}

Plan plan(const std::uint8_t* image, std::uintptr_t loaded_base, bool with_playurl, Already already) noexcept {
  Plan out;
  Sections s;
  if (!image || !read_sections(image, s)) {
    out.reason = "not an image";
    return out;
  }
  // 1: the engine's code of that kind; 2: a wrapper `already` accepts; 0: neither.
  auto slot_shape = [&](const std::uintptr_t* table, Kind kind, Shape& shape) -> int {
    const std::uintptr_t pointer = table[kCancelSlot];
    if (already && already(pointer)) return 2;
    if (pointer < loaded_base) return 0;
    const std::uintptr_t rva = pointer - loaded_base;
    const std::size_t left = code_left(s, rva);
    if (!left) return 0;
    shape = classify(image + rva, left, pointer);
    if (shape.kind != kind || shape.join < loaded_base || !code_left(s, shape.join - loaded_base)) {
      shape = Shape{};
      return 0;
    }
    return 1;
  };
  const std::uintptr_t* http = find_vtable(image, loaded_base, ".?AVCLuaCurlHTTPRequest@@", kSubObject);
  if (!http) {
    out.reason = "the HTTP request's vtable was not found once";
  } else {
    const int found = slot_shape(http, Kind::http, out.http);
    if (found) out.http_slot = reinterpret_cast<std::uintptr_t>(&http[kCancelSlot]);
    out.http_wrapped = found == 2;
    if (!found) out.reason = "the HTTP request's Cancel is not the expected code";
  }
  if (with_playurl) {
    const std::uintptr_t* sound = find_vtable(image, loaded_base, ".?AVCPlaySoundThread@@", kSubObject);
    if (!sound) {
      if (out.reason.empty()) out.reason = "the PlayURL thread's vtable was not found once";
    } else {
      const int found = slot_shape(sound, Kind::playurl, out.playurl);
      if (found) out.playurl_slot = reinterpret_cast<std::uintptr_t>(&sound[kCancelSlot]);
      out.playurl_wrapped = found == 2;
      if (!found && out.reason.empty()) out.reason = "the PlayURL thread's Cancel is not the expected code";
    }
    // Both the engine's: they must call the same join, or neither is wrapped.
    if (out.http.kind == Kind::http && out.playurl.kind == Kind::playurl && out.http.join != out.playurl.join) {
      out = Plan{};
      out.reason = "the two Cancel functions join differently";
    }
  }
  return out;
}

namespace {
// One slot this copy wrapped.
struct Entry {
  CancelFn engine = nullptr;
  int flag = -1;
  void* owner = nullptr;  // the DLL whose code the engine's Cancel is
};
Entry g_entries[3];  // client HTTP, client PlayURL, server HTTP; set before the slot changes, never after
std::atomic<bool> g_pinned[3];

std::atomic<std::uint64_t> g_quick{0}, g_handed{0}, g_finished{0};
std::atomic<bool> g_said{false};

struct Job {
  CancelFn engine;
  void* self;
  HANDLE done;
  std::atomic<int> state{0};  // 0 running, 1 ended within the wait, 2 handed over
  std::atomic<int> references{2};
};

void release(Job* job) {
  if (job->references.fetch_sub(1) == 1) {
    CloseHandle(job->done);
    delete job;
  }
}

DWORD WINAPI run(void* parameter) {
  auto* job = static_cast<Job*>(parameter);
  job->engine(job->self);  // the engine's Cancel: its flag, the join, the delete
  int running = 0;
  if (!job->state.compare_exchange_strong(running, 1)) g_finished.fetch_add(1, std::memory_order_relaxed);
  SetEvent(job->done);
  release(job);
  return 0;
}

using Msg = void (*)(const char*, ...);
void say(const char* text) {
  const HMODULE tier0 = GetModuleHandleW(L"tier0.dll");
  const auto msg = tier0 ? reinterpret_cast<Msg>(GetProcAddress(tier0, "Msg")) : nullptr;
  if (msg) msg("%s", text);
}

// The wrapper's logic. True when the cancel ended within the wait.
bool cancel(CancelFn engine, void* self, int flag, void* owner, std::atomic<bool>* pinned, unsigned wait_ms) noexcept {
  if (flag >= 0 && self) _InterlockedExchange8(static_cast<char*>(self) + flag, 1);  // as the engine's first step
  Job* job = new (std::nothrow) Job{engine, self, CreateEventW(nullptr, TRUE, FALSE, nullptr)};
  if (job && !job->done) {
    delete job;
    job = nullptr;
  }
  HANDLE thread = job ? CreateThread(nullptr, 256 * 1024, run, job, STACK_SIZE_PARAM_IS_A_RESERVATION, nullptr) : nullptr;
  if (!thread) {
    if (job) {
      CloseHandle(job->done);
      delete job;
    }
    engine(self);  // as the engine does
    g_quick.fetch_add(1, std::memory_order_relaxed);
    return true;
  }
  CloseHandle(thread);
  bool quick = WaitForSingleObject(job->done, wait_ms) == WAIT_OBJECT_0;
  if (!quick) {
    int running = 0;
    if (!job->state.compare_exchange_strong(running, 2)) quick = true;  // it ended just now
  }
  if (quick) {
    g_quick.fetch_add(1, std::memory_order_relaxed);
  } else {
    // The thread runs the DLL's code until the worker ends: keep the DLL mapped for the rest of the process.
    if (owner && pinned && !pinned->exchange(true)) {
      HMODULE kept = nullptr;
      GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                         static_cast<LPCWSTR>(owner), &kept);
    }
    g_handed.fetch_add(1, std::memory_order_relaxed);
    if (!g_said.exchange(true))
      say("[NativeLoader] A web request or stream still pending when Lua closed is cancelled in the background, so "
          "leaving the game does not wait for it (engine guard, ADR 0406).\n");
  }
  release(job);
  return quick;
}

void wrap_client_http(void* self) {
  cancel(g_entries[0].engine, self, g_entries[0].flag, g_entries[0].owner, &g_pinned[0], kWaitMs);
}
void wrap_client_playurl(void* self) {
  cancel(g_entries[1].engine, self, g_entries[1].flag, g_entries[1].owner, &g_pinned[1], kWaitMs);
}
void wrap_server_http(void* self) {
  cancel(g_entries[2].engine, self, g_entries[2].flag, g_entries[2].owner, &g_pinned[2], kWaitMs);
}
CancelFn const kWrappers[3] = {wrap_client_http, wrap_client_playurl, wrap_server_http};

std::mutex g_install;
Status g_status;              // under g_install
std::atomic<int> g_owned{0};  // slots this copy wrapped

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

// The other copy of this module (gmcl_ or gmsv_), and what it wrapped.
using Owner = int (*)(std::uint64_t* quick, std::uint64_t* handed, std::uint64_t* finished);
HMODULE self_module() {
  HMODULE self = nullptr;
  GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                     reinterpret_cast<LPCWSTR>(&wrap_client_http), &self);
  return self;
}
Owner other_copy() {
  const HMODULE self = self_module();
  for (const wchar_t* name : {L"gmcl_nlengineguard_win64.dll", L"gmsv_nlengineguard_win64.dll"}) {
    const HMODULE module = GetModuleHandleW(name);
    if (!module || module == self) continue;
    const auto owner = reinterpret_cast<Owner>(GetProcAddress(module, "nl_engine_guard_threaded_cancel_v1"));
    if (owner) return owner;
  }
  return nullptr;
}

// Whether a slot already points into one of this module's two copies.
bool ours(void* pointer) {
  HMODULE module = nullptr;
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          static_cast<LPCWSTR>(pointer), &module))
    return false;
  return module == GetModuleHandleW(L"gmcl_nlengineguard_win64.dll") ||
         module == GetModuleHandleW(L"gmsv_nlengineguard_win64.dll") || module == self_module();
}

bool already_wrapped(std::uintptr_t pointer) { return pointer && ours(reinterpret_cast<void*>(pointer)); }

void plan_into(const std::uint8_t* image, bool with_playurl, Plan* out) {
  *out = plan(image, reinterpret_cast<std::uintptr_t>(image), with_playurl, &already_wrapped);
}

// The live image read under SEH (no object needing unwinding in this frame).
bool plan_guarded(const std::uint8_t* image, bool with_playurl, Plan* out) noexcept {
  __try {
    plan_into(image, with_playurl, out);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// Wraps one found slot (index into g_entries). Returns whether it is wrapped now (by this copy or the other).
bool wrap(int index, std::uintptr_t slot_address, const Shape& shape, bool wrapped_already, HMODULE owner) {
  if (wrapped_already) return true;  // this copy's wrapper from an earlier realm, or the other copy's
  auto** slot = reinterpret_cast<void**>(slot_address);
  g_entries[index].engine = reinterpret_cast<CancelFn>(*slot);
  g_entries[index].flag = shape.kind == Kind::http ? shape.flag : -1;
  g_entries[index].owner = owner;
  DWORD old = 0;
  if (!VirtualProtect(slot, sizeof(void*), PAGE_READWRITE, &old)) return false;
  InterlockedExchangePointer(slot, reinterpret_cast<void*>(kWrappers[index]));
  VirtualProtect(slot, sizeof(void*), old, &old);
  g_owned.fetch_add(1);
  return true;
}

Status install_locked() {
  if (launched_with(L"-nl_threaded_cancel_off")) {
    g_status.installed = false;
    g_status.reason = "off for this start (-nl_threaded_cancel_off)";
    return g_status;
  }
  HMODULE pinned_self = nullptr;
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                          reinterpret_cast<LPCWSTR>(&wrap_client_http), &pinned_self)) {
    g_status.reason = "this module could not be pinned";
    return g_status;
  }
  std::string why;
  unsigned wrapped = 0;
  struct Target {
    const wchar_t* dll;
    const char* name;
    bool with_playurl;
    int http_index;
    int playurl_index;
  };
  const Target targets[] = {{L"client.dll", "client.dll", true, 0, 1}, {L"server.dll", "server.dll", false, 2, -1}};
  for (const auto& target : targets) {
    const HMODULE module = GetModuleHandleW(target.dll);
    if (!module) {
      if (why.empty()) why = std::string(target.name) + " is not loaded";
      continue;
    }
    Plan found;
    if (!plan_guarded(reinterpret_cast<const std::uint8_t*>(module), target.with_playurl, &found)) {
      if (why.empty()) why = std::string(target.name) + " could not be read";
      continue;
    }
    if (!found.reason.empty() && why.empty()) why = std::string(target.name) + ": " + found.reason;
    if (found.http_slot && wrap(target.http_index, found.http_slot, found.http, found.http_wrapped, module)) ++wrapped;
    if (target.playurl_index >= 0 && found.playurl_slot &&
        wrap(target.playurl_index, found.playurl_slot, found.playurl, found.playurl_wrapped, module))
      ++wrapped;
  }
  g_status.slots = wrapped;
  g_status.installed = wrapped > 0;
  if (!g_status.installed)
    g_status.reason = why.empty() ? "nothing to wrap" : why;
  else if (g_owned.load() == 0)
    g_status.reason = "installed by the other copy of this module";
  else
    g_status.reason = wrapped == 3 ? "installed" : "installed in part (" + why + ")";
  return g_status;
}

Status fill(Status out) {
  out.quick = g_quick.load(std::memory_order_relaxed);
  out.handed = g_handed.load(std::memory_order_relaxed);
  out.finished = g_finished.load(std::memory_order_relaxed);
  if (const Owner owner = other_copy()) {
    std::uint64_t quick = 0, handed = 0, finished = 0;
    if (owner(&quick, &handed, &finished) > 0) {
      out.quick += quick;
      out.handed += handed;
      out.finished += finished;
    }
  }
  return out;
}
}  // namespace

// What the other copy of this module reads: the slots this copy wrapped (0: none) and its counts.
extern "C" __declspec(dllexport) int nl_engine_guard_threaded_cancel_v1(std::uint64_t* quick, std::uint64_t* handed,
                                                                         std::uint64_t* finished) noexcept {
  if (quick) *quick = g_quick.load(std::memory_order_relaxed);
  if (handed) *handed = g_handed.load(std::memory_order_relaxed);
  if (finished) *finished = g_finished.load(std::memory_order_relaxed);
  return g_owned.load();
}

Status install() noexcept {
  try {
    std::lock_guard<std::mutex> lock(g_install);
    return fill(install_locked());
  } catch (...) {
    Status failed;
    failed.reason = "the threaded cancel failed while installing";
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

bool cancel_for_test(CancelFn engine, void* self, int flag, void* owner, unsigned wait_ms) noexcept {
  static std::atomic<bool> pinned{false};
  return cancel(engine, self, flag, owner, &pinned, wait_ms);
}

}  // namespace nl::engine_guard::threaded_cancel
