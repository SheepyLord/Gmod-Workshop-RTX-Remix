#include "prelude.h"
#include "nl/sha256.h"

#include <windows.h>
#include <intrin.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <cstring>
#include <initializer_list>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>

namespace nl::client::prelude {
namespace {
// ILuaInterface::FindAndRunScript(filename, run, showErrors, stringToRun, noReturns) with the state first: on x64 a
// member function and this free function take their arguments the same way.
using FindAndRun = bool (*)(void* state, const char* filename, bool run, bool showErrors, const char* stringToRun,
                            bool noReturns);
using RunString = bool (*)(void* state, const char* filename, const char* path, const char* stringToRun, bool run,
                           bool printErrors, bool dontPushErrors, bool noReturns);
std::atomic<FindAndRun> original{nullptr};
std::atomic<RunString> original_run{nullptr};
std::atomic<Runner> current{nullptr};
std::atomic<void*> client_state{nullptr};
std::atomic<unsigned> count{0};
std::atomic<unsigned> verified_runs{0};
std::atomic<unsigned> external_runs{0};
std::atomic<bool> known_origin_build{false};
std::atomic<std::uint32_t> file_caller_rva{0};
std::atomic<std::uint32_t> luacmd_caller_rva{0};
std::atomic<OriginInterceptor> origin_interceptor{nullptr};
std::atomic<HostedCheck> hosted_check{nullptr};
thread_local unsigned verified_depth = 0;
thread_local Origin active_origin = Origin::none;
struct LoadedFile {
  bool from_datatable;
  std::string name;
  std::string hash;
};
thread_local std::vector<LoadedFile> pending_files;
thread_local std::uint64_t virtual_file_sequence = 0;
thread_local std::unordered_map<std::string, VirtualFileObservation> virtual_files;

std::string canonical_name(std::string_view name) {
  while (!name.empty() && (name.front() == '@' || name.front() == '!')) name.remove_prefix(1);
  std::string result;
  result.reserve(name.size());
  for (const unsigned char c : name)
    result += c == '\\' ? '/' : c >= 'A' && c <= 'Z' ? static_cast<char>(c + ('a' - 'A')) : static_cast<char>(c);
  return result;
}
std::string source_digest(const char* source) {
  if (!source) return {};
  const std::size_t length = strnlen_s(source, 2U << 20);
  return length < (2U << 20) ? nl::sha256::of(std::string_view(source, length)) : std::string{};
}
// Whether this run is of the file the server's datatable just returned (its name and bytes): then it is the server's,
// whoever runs it. Verified code that reaches a server object's metamethod must not lend it its label (review of
// 2026-12-06, ADR 0363). The record is used up.
bool takes_server_record(const char* filename, const char* source) {
  if (!known_origin_build.load() || !filename || !source || pending_files.empty()) return false;
  const std::string run_name = canonical_name(filename);
  std::string hash;
  for (std::size_t index = pending_files.size(); index > 0; --index) {
    const auto& file = pending_files[index - 1];
    if (!file.from_datatable || file.name.empty() || file.name.front() != '!') continue;
    if (canonical_name(file.name) != run_name) continue;
    if (hash.empty()) hash = source_digest(source);
    if (hash.empty() || hash != file.hash) continue;
    pending_files.erase(pending_files.begin() + static_cast<std::ptrdiff_t>(index - 1));
    return true;
  }
  return false;
}
Origin classified_external(const char* filename, const char* source, const void* caller) {
  if (!known_origin_build.load() || !caller) return Origin::external_client;
  HMODULE owner = nullptr;
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                         reinterpret_cast<LPCWSTR>(caller), &owner) || owner != GetModuleHandleW(L"lua_shared.dll"))
    return Origin::external_client;
  const auto rva = reinterpret_cast<std::uintptr_t>(caller) - reinterpret_cast<std::uintptr_t>(owner);
  const std::string hash = source_digest(source);
  const Origin route = classify_transport_route(static_cast<std::uint32_t>(rva), luacmd_caller_rva.load(),
                                                 filename ? filename : "", hash);
  if (route != Origin::unattributed || rva != file_caller_rva.load() || !filename || hash.empty()) return route;
  for (std::size_t index = pending_files.size(); index > 0; --index) {
    const auto& file = pending_files[index - 1];
    const Origin found = classify_file_record(file.from_datatable, file.name, file.hash, filename, hash);
    if (found == Origin::external_client) continue;
    pending_files.erase(pending_files.begin() + static_cast<std::ptrdiff_t>(index - 1));
    return found;
  }
  return Origin::unattributed;
}

void trace_run_string(void* state, const char* filename, const char* path, const char* source, Origin origin,
                      const void* caller) noexcept {
  static const std::wstring target = [] {
    std::array<wchar_t, 4096> buffer{};
    const DWORD size = GetEnvironmentVariableW(L"NL_ORIGIN_TRACE", buffer.data(), static_cast<DWORD>(buffer.size()));
    return size && size < buffer.size() ? std::wstring(buffer.data(), size) : std::wstring{};
  }();
  if (target.empty()) return;
  try {
    auto safe = [](const char* input) {
      std::string output;
      if (!input) return output;
      for (const unsigned char* p = reinterpret_cast<const unsigned char*>(input); *p && output.size() < 512; ++p)
        output += *p < 32 || *p == 127 ? '_' : static_cast<char>(*p);
      return output;
    };
    std::string hash = "-";
    if (source) {
      const std::size_t length = strnlen_s(source, 2U << 20);
      hash = length < (2U << 20) ? nl::sha256::of(std::string_view(source, length)) : "oversize";
    }
    HMODULE caller_module = nullptr;
    const bool mapped = caller && GetModuleHandleExW(
        GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        reinterpret_cast<LPCWSTR>(caller), &caller_module);
    const char* owner = !mapped ? "unknown" : caller_module == GetModuleHandleW(L"client.dll") ? "client"
        : caller_module == GetModuleHandleW(L"lua_shared.dll") ? "lua_shared" : "other";
    const auto rva = mapped ? reinterpret_cast<std::uintptr_t>(caller) - reinterpret_cast<std::uintptr_t>(caller_module) : 0;
    std::string location;
    if (state) {
      auto* const* table = *static_cast<void* const* const*>(state);
      constexpr std::size_t kGetCurrentLocationSlot = 114;
      HMODULE location_owner = nullptr;
      if (GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                             reinterpret_cast<LPCWSTR>(table[kGetCurrentLocationSlot]), &location_owner) &&
          location_owner == GetModuleHandleW(L"lua_shared.dll")) {
        using CurrentLocation = const char* (*)(void*);
        location = safe(reinterpret_cast<CurrentLocation>(table[kGetCurrentLocationSlot])(state));
      }
    }
    const char* label = origin == Origin::verified_package ? "verified" : origin == Origin::unattributed ? "unattributed"
        : origin == Origin::server_file ? "server_file"
        : origin == Origin::server_luacmd ? "server_luacmd" : origin == Origin::local_file ? "local_file"
        : origin == Origin::external_client ? "external" : "other";
    const std::string row = std::string("run\t") + label +
        "\t" + safe(filename) + "\t" + safe(path) + "\t" + hash + "\t" + owner +
        "\t" + std::to_string(rva) + "\t" + location + "\n";
    const HANDLE file = CreateFileW(target.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                                    OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) return;
    DWORD written = 0;
    WriteFile(file, row.data(), static_cast<DWORD>(row.size()), &written, nullptr);
    CloseHandle(file);
  } catch (...) { }
}

bool hook(void* state, const char* filename, bool run, bool showErrors, const char* stringToRun, bool noReturns) {
  // The file records start over before anything of a realm runs (a script's include of includes/init.lua clears
  // only records its own loads are about to replace). The runner says whether this is a client realm's real start;
  // only then is the realm's view state reset and its prelude run (review of 2026-12-06).
  const bool start = starts_realm(filename, run);
  if (start) {
    pending_files.clear();
    virtual_files.clear();
    virtual_file_sequence = 0;
  }
  const auto runner = current.load();
  if (start && runner && runner(state)) {
    client_state.store(state);
    count.fetch_add(1);
  }
  return original.load()(state, filename, run, showErrors, stringToRun, noReturns);
}

bool run_hook(void* state, const char* filename, const char* path, const char* stringToRun, bool run,
              bool printErrors, bool dontPushErrors, bool noReturns) {
  const void* caller = _ReturnAddress();
  const bool same_client = state == client_state.load();
  Origin entered = verified_depth ? Origin::verified_package
                   : !same_client ? Origin::none
                   : active_origin == Origin::verified_package || active_origin == Origin::server_file ||
                     active_origin == Origin::server_luacmd || active_origin == Origin::local_file
                       ? active_origin : Origin::external_client;
  const auto hosted = hosted_check.load();
  const bool hosting = hosted && hosted();
  if (entered == Origin::external_client && !hosting) {
    try { entered = classified_external(filename, stringToRun, caller); } catch (...) { }
  } else if (!hosting && (entered == Origin::verified_package || entered == Origin::local_file)) {
    try { if (takes_server_record(filename, stringToRun)) entered = Origin::server_file; } catch (...) { }
  }
  if (entered == Origin::verified_package) verified_runs.fetch_add(1);
  if (entered == Origin::external_client) external_runs.fetch_add(1);
  if (run) trace_run_string(state, filename, path, stringToRun, entered, caller);
  struct Restore {
    Origin previous;
    ~Restore() { active_origin = previous; }
  } restore{active_origin};
  active_origin = entered;
  if (run && (entered == Origin::server_file || entered == Origin::server_luacmd ||
              entered == Origin::unattributed)) {
    if (const auto handler = origin_interceptor.load()) {
      if (const auto handled = handler(state, filename, path, stringToRun, run, printErrors, dontPushErrors,
                                       noReturns, entered)) return *handled;
    }
  }
  return original_run.load()(state, filename, path, stringToRun, run, printErrors, dontPushErrors, noReturns);
}

struct Section {
  std::uintptr_t begin = 0, end = 0;
  bool code = false;
};
struct Image {
  std::uintptr_t begin = 0, end = 0;
  std::vector<Section> sections;  // the readable ones, as mapped
};
// A loaded module's extent and sections, from its own PE headers.
std::optional<Image> image_of(const void* module) {
  const auto base = reinterpret_cast<std::uintptr_t>(module);
  const auto* dos = static_cast<const IMAGE_DOS_HEADER*>(module);
  if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 4096) return std::nullopt;
  const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + static_cast<std::uintptr_t>(dos->e_lfanew));
  if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return std::nullopt;
  Image image{base, base + nt->OptionalHeader.SizeOfImage, {}};
  const auto* section = IMAGE_FIRST_SECTION(nt);
  for (WORD i = 0; i < nt->FileHeader.NumberOfSections; ++i, ++section) {
    if (!(section->Characteristics & IMAGE_SCN_MEM_READ)) continue;
    const auto begin = base + section->VirtualAddress;
    const auto size = section->Misc.VirtualSize ? section->Misc.VirtualSize : section->SizeOfRawData;
    const auto end = std::min<std::uintptr_t>(begin + size, image.end);
    if (begin < end) image.sections.push_back({begin, end, (section->Characteristics & IMAGE_SCN_MEM_EXECUTE) != 0});
  }
  return image;
}
bool in_code(const Image& image, std::uintptr_t first, std::uintptr_t last) {
  return std::any_of(image.sections.begin(), image.sections.end(),
                     [&](const Section& s) { return s.code && first >= s.begin && last <= s.end; });
}
bool touches_code(const Image& image, std::uintptr_t first, std::uintptr_t last) {
  return std::any_of(image.sections.begin(), image.sections.end(),
                     [&](const Section& s) { return s.code && first < s.end && last > s.begin; });
}
}  // namespace

Origin classify_transport_route(std::uint32_t caller_rva, std::uint32_t luacmd_rva,
                                std::string_view filename,
                                std::string_view source_sha256) noexcept {
  if (caller_rva == luacmd_rva) {
    if (filename == "LuaCmd") return Origin::server_luacmd;
    // The address is ILuaInterface::RunString's own call of RunStringEx: client.dll's "Startup" chunk and any other
    // caller's (a player's binary module, a later client.dll) land there too. Only "LuaCmd" is a server's
    // transport; the rest is external (ADR 0363, review of 2026-12-06).
    (void)source_sha256;
    return Origin::external_client;
  }
  // File callers are upgraded to server_file/local_file only after the checked LoadFile
  // path and content hash match. Other lua_shared callers have no proven origin.
  return Origin::unattributed;
}

std::optional<std::string> virtual_lua_path(std::string_view loaded_name) noexcept {
  try {
    auto name = canonical_name(loaded_name);
    if (name.starts_with("lua/") && name.size() > 4) return name.substr(4);
    if (name.starts_with("addons/")) {
      const auto folder = name.find("/lua/", 7);
      if (folder != name.npos && folder + 5 < name.size()) return name.substr(folder + 5);
    }
  } catch (...) { }
  return std::nullopt;
}

VirtualFileObservation observed_virtual_file(std::string_view virtual_path) noexcept {
  try {
    const auto found = virtual_files.find(canonical_name(virtual_path));
    return found == virtual_files.end() ? VirtualFileObservation{} : found->second;
  } catch (...) { return {}; }
}

Origin classify_file_record(bool from_datatable, std::string_view returned_name, std::string_view returned_hash,
                            std::string_view run_name, std::string_view run_hash) noexcept {
  try {
    if (returned_name.empty() || returned_hash.empty() || returned_hash != run_hash ||
        canonical_name(returned_name) != canonical_name(run_name)) return Origin::external_client;
    return from_datatable && returned_name.front() == '!' ? Origin::server_file : Origin::local_file;
  } catch (...) { return Origin::external_client; }
}
void record_loaded_file(bool from_datatable, std::string_view returned_name, std::string_view sha256) noexcept {
  if (!known_origin_build.load() || returned_name.empty() || sha256.empty()) return;
  try {
    if (pending_files.size() == 32) pending_files.erase(pending_files.begin());
    pending_files.push_back({from_datatable, std::string(returned_name), std::string(sha256)});
    if (const auto path = virtual_lua_path(returned_name)) {
      virtual_files[*path] = {++virtual_file_sequence,
                              from_datatable && returned_name.front() == '!'};
    }
  } catch (...) { }
}
void enable_known_origin_build(std::uint32_t file_rva, std::uint32_t luacmd_rva) noexcept {
  file_caller_rva.store(file_rva);
  luacmd_caller_rva.store(luacmd_rva);
  known_origin_build.store(file_rva != 0 && luacmd_rva != 0);
}
void set_origin_interceptor(OriginInterceptor interceptor) noexcept { origin_interceptor.store(interceptor); }
void set_hosted_check(HostedCheck check) noexcept { hosted_check.store(check); }
std::optional<bool> run_original(void* state, const char* filename, const char* path, const char* source,
                                 bool run, bool print_errors, bool dont_push_errors, bool no_returns) noexcept {
  const auto original_fn = original_run.load();
  if (!original_fn) return std::nullopt;
  return original_fn(state, filename, path, source, run, print_errors, dont_push_errors, no_returns);
}

VerifiedScope::VerifiedScope() noexcept { ++verified_depth; }
VerifiedScope::~VerifiedScope() { --verified_depth; }
UnverifiedScope::UnverifiedScope() noexcept : depth_(verified_depth), origin_(active_origin) {
  verified_depth = 0;
  active_origin = Origin::none;
}
UnverifiedScope::~UnverifiedScope() {
  verified_depth = depth_;
  active_origin = origin_;
}
Origin current_origin() noexcept { return active_origin; }

bool starts_realm(const char* filename, bool run) noexcept {
  return run && filename && std::strcmp(filename, kInit.data()) == 0;
}

bool is_prelude_script(std::string_view key) noexcept {
  if (!key.starts_with(kScripts) || !key.ends_with(".lua")) return false;
  const auto name = key.substr(kScripts.size());
  return name.size() > 4 && name.find('/') == std::string_view::npos;
}

bool calls_through_slot(std::span<const unsigned char> code, std::uintptr_t code_address,
                        std::uintptr_t string_address) noexcept {
  constexpr std::uint32_t offset = kFindAndRunScriptSlot * sizeof(void*);
  for (std::size_t i = 0; i + 7 <= code.size(); ++i) {
    if (code[i] != 0x48 || code[i + 1] != 0x8D || code[i + 2] != 0x15) continue;  // lea rdx, [rip+disp32]
    std::int32_t disp = 0;
    std::memcpy(&disp, code.data() + i + 3, sizeof disp);
    if (code_address + i + 7 + static_cast<std::intptr_t>(disp) != string_address) continue;
    const auto stop = std::min(code.size(), i + 7 + 64);
    for (std::size_t j = i + 7; j + 6 <= stop; ++j) {
      // call qword ptr [reg+disp32]: FF, then mod 10, reg 010 (/2), any base but rsp (a SIB byte would follow).
      if (code[j] != 0xFF || (code[j + 1] & 0xF8) != 0x90 || (code[j + 1] & 7) == 4) continue;
      std::uint32_t target = 0;
      std::memcpy(&target, code.data() + j + 2, sizeof target);
      if (target == offset) return true;
    }
  }
  return false;
}

std::string confirm_engine_call(const void* client) noexcept {
  try {
    if (!client) return "client.dll is not loaded";
    const auto image = image_of(client);
    if (!image) return "client.dll is not a 64-bit image";
    constexpr std::string_view name{"includes/init.lua\0", 18};
    std::vector<std::uintptr_t> strings;
    for (const auto& section : image->sections) {
      if (section.code) continue;
      const std::string_view bytes(reinterpret_cast<const char*>(section.begin), section.end - section.begin);
      for (auto at = bytes.find(name); at != std::string_view::npos; at = bytes.find(name, at + 1)) {
        if (at == 0 || bytes[at - 1] == '\0') strings.push_back(section.begin + at);
      }
    }
    if (strings.empty()) return "client.dll does not name includes/init.lua";
    for (const auto& section : image->sections) {
      if (!section.code) continue;
      const std::span code(reinterpret_cast<const unsigned char*>(section.begin), section.end - section.begin);
      for (const auto address : strings) {
        if (calls_through_slot(code, section.begin, address)) return {};
      }
    }
    return "client.dll does not start a realm through the FindAndRunScript slot";
  } catch (...) {
    return "client.dll could not be read";
  }
}

std::string install(const void* state, const void* module, Runner runner) noexcept {
  try {
    if (!state || !module || !runner) return "no Lua state, module or runner";
    const auto image = image_of(module);
    if (!image) return "the Lua module is not a 64-bit image";
    auto* const* table = *static_cast<void* const* const*>(state);
    const auto first = reinterpret_cast<std::uintptr_t>(table);
    const auto last = reinterpret_cast<std::uintptr_t>(table + kRunStringExSlot + 1);
    if (first < image->begin || last > image->end || touches_code(*image, first, last))
      return "the Lua interface's vtable is not in the Lua module's data";
    const auto ours = reinterpret_cast<void*>(&hook);
    for (const auto slot : {kIsClientSlot, kFindAndRunScriptSlot, kRunStringExSlot}) {
      const auto target = reinterpret_cast<std::uintptr_t>(table[slot]);
      if (slot == kFindAndRunScriptSlot && table[slot] == ours) continue;
      if (!in_code(*image, target, target + 1)) return "a slot of the Lua interface's vtable is not the Lua module's code";
    }
    current.store(runner);
    if (table[kFindAndRunScriptSlot] == ours) return {};  // hooked by an earlier menu state: only the runner changes
    auto** slot = const_cast<void**>(&table[kFindAndRunScriptSlot]);
    DWORD protection = 0;
    if (!VirtualProtect(slot, sizeof(void*), PAGE_READWRITE, &protection)) {
      current.store(nullptr);
      return "the Lua interface's vtable cannot be written";
    }
    original.store(reinterpret_cast<FindAndRun>(*slot));
    InterlockedExchangePointer(slot, ours);
    DWORD ignored = 0;
    VirtualProtect(slot, sizeof(void*), protection, &ignored);
    return {};
  } catch (...) {
    return "the client prelude could not be installed";
  }
}

std::string install_origin_hook(const void* state, const void* module) noexcept {
  try {
    if (!installed() || !state || !module) return "the client prelude, Lua state or module is unavailable";
    const auto image = image_of(module);
    if (!image) return "the Lua module is not a 64-bit image";
    auto* const* table = *static_cast<void* const* const*>(state);
    const auto first = reinterpret_cast<std::uintptr_t>(table);
    const auto last = reinterpret_cast<std::uintptr_t>(table + kRunStringExSlot + 1);
    if (first < image->begin || last > image->end || touches_code(*image, first, last))
      return "the Lua interface's vtable is not in the Lua module's data";
    const auto ours = reinterpret_cast<void*>(&run_hook);
    if (table[kRunStringExSlot] == ours) return {};
    const auto target = reinterpret_cast<std::uintptr_t>(table[kRunStringExSlot]);
    if (!in_code(*image, target, target + 1)) return "RunStringEx does not point into the Lua module's code";
    auto** slot = const_cast<void**>(&table[kRunStringExSlot]);
    DWORD protection = 0;
    if (!VirtualProtect(slot, sizeof(void*), PAGE_READWRITE, &protection))
      return "the RunStringEx slot cannot be written";
    original_run.store(reinterpret_cast<RunString>(*slot));
    InterlockedExchangePointer(slot, ours);
    DWORD ignored = 0;
    VirtualProtect(slot, sizeof(void*), protection, &ignored);
    return {};
  } catch (...) {
    return "the client origin hook could not be installed";
  }
}

bool installed() noexcept { return original.load() != nullptr; }
unsigned runs() noexcept { return count.load(); }
bool origin_hook_installed() noexcept { return original_run.load() != nullptr; }
unsigned verified_run_count() noexcept { return verified_runs.load(); }
unsigned external_run_count() noexcept { return external_runs.load(); }
void clear_client_state() noexcept {
  client_state.store(nullptr);
  pending_files.clear();
  virtual_files.clear();
  virtual_file_sequence = 0;
}
}  // namespace nl::client::prelude
