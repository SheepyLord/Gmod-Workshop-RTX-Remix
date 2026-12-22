#include "catalog.h"
#include "bootstrap_data.h"
#include "packed_compile_data.h"
#include "server_view_data.h"
#include "addon_list.h"
#include "disk_space.h"
#include "former_rtx.h"
#include "leftovers.h"
#include "owned_paths.h"
#include "server_keys.h"
#include "steam_switch.h"
#include "stock_lua.h"
#include "system_facts.h"
#include "update_request.h"
#include "update_consent.h"
#include "nl/loader_update.h"
#include "poll.h"
#include "prelude.h"
#include "nl/fs.h"
#include "nl/game.h"
#include "nl/sha256.h"
#include <GarrysMod/Lua/Interface.h>
#include <GarrysMod/Lua/LuaInterface.h>
#include <GarrysMod/Lua/LuaShared.h>
#include <windows.h>
#include <array>
#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <optional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <unordered_set>
#include <utility>

namespace {
using GarrysMod::Lua::ILuaBase;
using GarrysMod::Lua::ILuaInterface;
using GarrysMod::Lua::ILuaShared;
namespace Type = GarrysMod::Lua::Type;
std::optional<nl::client::Catalog> catalog;
std::optional<nl::client::OwnedPaths> owned_paths;
std::unordered_set<std::string> owned_convars;
// ADR 0368: the key and mouse-button enum names (KEY_P) the server's client Lua of the current realm names.
std::unordered_set<std::string> server_key_names;
std::string convar_key(std::string_view name) {
  if (name.empty() || name.find('\0') != name.npos) return {};
  std::string key(name);
  std::transform(key.begin(), key.end(), key.begin(), [](unsigned char ch) { return static_cast<char>(std::tolower(ch)); });
  return key;
}
ILuaShared* shared = nullptr;
ILuaBase* menu = nullptr;
ILuaBase* server = nullptr;  // ADR 0206: the engine's server state that required this module, for NativeLoaderLeftovers
ILuaInterface* client = nullptr;
ILuaInterface* server_view_state = nullptr;
int server_view_ref = -1;
int server_view_finish_ref = -1;
int server_view_refresh_ref = -1;
int server_view_env_ref = -1;
ILuaBase* disconnected_view_state = nullptr;
// ADR 0363: a client realm whose server Lua the view stood aside for (it began in a way the view cannot follow):
// there the server's Lua runs as it would without the view, and the player stays on the server.
ILuaBase* bypassed_view_state = nullptr;
thread_local bool reviewed_core_running = false;
bool reviewed_core_seen = false;
bool reviewed_hook_seen = false;
nl::client::stock_lua::Build origin_build = nl::client::stock_lua::Build::none;
using LoadFileFn = GarrysMod::Lua::File* (*)(void*, const std::string&, const std::string&, bool, bool);
LoadFileFn traced_load_file = nullptr;
void** traced_load_slot = nullptr;
std::string status = "not initialized";
std::filesystem::path verified_root;  // the game folder of the verified RTX start (ADR 0188)
std::string rtx_item;                 // the Workshop item the verified RTX package came from, or empty (ADR 0189)
bool listed_by_us = false;            // this session wrote rtx_item into GMod's add-on list (ADR 0189)
std::vector<nl::client::PackageFootprint> footprints;  // what each deployed package holds (ADR 0260)
nl::client::PollGate gate;
constexpr const char* kHook = "NativeLoader.VerifiedRTXClient";
constexpr const char* kRegistry = "NativeLoader.VerifiedRTXClient.Identity";
constexpr const char* kAttempts = "NativeLoader.VerifiedRTXClient.Attempts";
constexpr const char* kApi = "__NATIVELOADER_CLIENT_API";
// R24: the companion's menu scripts (its lua/nativeloader/menu/*.lua, verified like every other script) run once in
// the menu realm, so what the menu shows, such as the multiplayer notice, changes with the package, not the loader.
// While they run, __NATIVELOADER_MENU_API.read gives them the companion's own verified files and nothing else.
constexpr std::string_view kMenuScripts = "nativeloader/nativeloader/menu/";
constexpr std::string_view kMenuReadable = "nativeloader/";
constexpr const char* kMenuApi = "__NATIVELOADER_MENU_API";
std::filesystem::path module_path(HMODULE module);
void raw_set(ILuaBase* lua, int table, const char* key);
void raw_get(ILuaBase* lua, int table, const char* key);

// The trace file of a diagnostic start (NL_ORIGIN_TRACE), read once: a normal start has none and builds no trace line.
const std::wstring& origin_trace_path() {
  static const std::wstring path = [] {
    std::array<wchar_t, 4096> buffer{};
    const DWORD size = GetEnvironmentVariableW(L"NL_ORIGIN_TRACE", buffer.data(), static_cast<DWORD>(buffer.size()));
    return size && size < buffer.size() ? std::wstring(buffer.data(), size) : std::wstring{};
  }();
  return path;
}
bool tracing() noexcept { return !origin_trace_path().empty(); }
void origin_trace_line(std::string_view line) noexcept {
  const auto& target = origin_trace_path();
  if (target.empty()) return;
  const HANDLE file = CreateFileW(target.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                                  OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  DWORD written = 0;
  WriteFile(file, line.data(), static_cast<DWORD>(line.size()), &written, nullptr);
  WriteFile(file, "\n", 1, &written, nullptr);
  CloseHandle(file);
}
// Single-player and a listen host: this process hosts the server realm, so every client file is local and nothing
// is filtered. The view's hashing and classification stay out of those games (ADR 0363).
bool hosts_server_realm() noexcept {
  try {
    return shared && shared->GetLuaInterface(GarrysMod::Lua::State::SERVER) != nullptr;
  } catch (...) { return false; }
}
// ADR 0363: before any server Lua has entered the view, a start the view cannot follow (Lua before GMod's core
// libraries that is neither stock nor the reviewed packed startup, or a view that could not be built) leaves this
// realm's server Lua to run as it would without the view, instead of disconnecting the player.
void bypass_server_view(ILuaBase* lua, std::string_view reason) noexcept {
  if (!lua || bypassed_view_state == lua) return;
  bypassed_view_state = lua;
  if (tracing()) try { origin_trace_line("fixture_env\tview stands aside\t" + std::string(reason)); } catch (...) { }
}
// The engine's RunConsoleCommand, kept in the registry at a client realm's start, before any server Lua ran.
constexpr const char* kRealRunConsoleCommand = "NativeLoader.VerifiedRTXClient.RunConsoleCommand";
bool disconnect_filtered_client(ILuaBase* lua, std::string_view reason) noexcept {
  if (!lua || disconnected_view_state == lua) return false;
  if (tracing()) try { origin_trace_line("fixture_env\tfail closed\t" + std::string(reason)); } catch (...) { }
  try {
    const int top = lua->Top();
    // The function kept at the realm's start: a server script cannot have put its own in its place, and it runs
    // under no verified label (review of 2026-12-06).
    raw_get(lua, GarrysMod::Lua::SPECIAL_REG, kRealRunConsoleCommand);
    if (!lua->IsType(-1, Type::Function)) {
      lua->Pop();
      raw_get(lua, GarrysMod::Lua::SPECIAL_GLOB, "RunConsoleCommand");  // a realm started before this module
    }
    if (!lua->IsType(-1, Type::Function)) {
      lua->Pop();
      return false;
    }
    lua->PushString("disconnect");
    const bool requested = lua->PCall(1, 0, 0) == 0;
    if (lua->Top() > top) lua->Pop(lua->Top() - top);
    if (requested) disconnected_view_state = lua;
    return requested;
  } catch (...) { return false; }
}
std::string trace_field(std::string_view input) {
  std::string result;
  for (const unsigned char c : input) {
    if (result.size() == 512) break;
    result += c < 32 || c == 127 ? '_' : static_cast<char>(c);
  }
  return result;
}
// A server script's error message for this client's console: bounded, without control characters.
std::string printable_error(std::string_view input) {
  std::string result;
  for (const unsigned char c : input) {
    if (result.size() == 2048) break;
    result += c < 32 || c == 127 ? ' ' : static_cast<char>(c);
  }
  return result;
}
GarrysMod::Lua::File* traced_load(void* owner, const std::string& name, const std::string& path_id,
                                  bool from_datatable, bool from_file) {
  auto* result = traced_load_file(owner, name, path_id, from_datatable, from_file);
  // Nothing is filtered in a game this process hosts: no file there needs a record (ADR 0363).
  if (hosts_server_realm() && !tracing()) return result;
  try {
    const std::string content_hash = result && result->contents.size() <= (2U << 20)
        ? nl::sha256::of(result->contents) : "-";
    if (result && content_hash != "-")
      nl::client::prelude::record_loaded_file(from_datatable, result->name, content_hash);
    if (tracing())
      origin_trace_line("load\t" + std::to_string(from_datatable) + "\t" + std::to_string(from_file) +
                        "\t" + trace_field(name) + "\t" + trace_field(path_id) + "\t" +
                        (result ? trace_field(result->source) : "-") + "\t" +
                        (result ? trace_field(result->name) : "-") + "\t" + content_hash);
  } catch (...) { }
  return result;
}
void uninstall_origin_trace() noexcept {
  origin_build = nl::client::stock_lua::Build::none;
  if (!traced_load_slot || !traced_load_file) return;
  DWORD protection = 0;
  if (VirtualProtect(traced_load_slot, sizeof(void*), PAGE_READWRITE, &protection)) {
    InterlockedExchangePointer(traced_load_slot, reinterpret_cast<void*>(traced_load_file));
    DWORD ignored = 0;
    VirtualProtect(traced_load_slot, sizeof(void*), protection, &ignored);
  }
  traced_load_slot = nullptr;
  traced_load_file = nullptr;
}
void install_origin_trace() {
  if (!shared) return;
  const HMODULE module = GetModuleHandleW(L"lua_shared.dll");
  if (!module) return;
  const auto hash = nl::fs::hash_file(module_path(module)).sha256;
  const bool poc_build = hash == "56fa0a521a4691d72d842e95d34c67db861df22ce34d46b1e6bb02735fbb8062";
  const bool field_build = hash == "4c7f9eb43a3a83b5594410816492f8b6d94e92a6f1f548da6ca7ef78630a12de";
  if (!poc_build && !field_build) {
    origin_trace_line("trace\trefused: lua_shared.dll hash mismatch");
    return;
  }
  auto** table = *reinterpret_cast<void***>(shared);
  constexpr std::size_t kLoadFileSlot = 7;
  HMODULE owner = nullptr;
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                         reinterpret_cast<LPCWSTR>(table[kLoadFileSlot]), &owner) || owner != module) {
    origin_trace_line("trace\trefused: LoadFile slot is outside lua_shared.dll");
    return;
  }
  auto** slot = &table[kLoadFileSlot];
  DWORD protection = 0;
  if (!VirtualProtect(slot, sizeof(void*), PAGE_READWRITE, &protection)) return;
  traced_load_file = reinterpret_cast<LoadFileFn>(*slot);
  traced_load_slot = slot;
  InterlockedExchangePointer(slot, reinterpret_cast<void*>(&traced_load));
  DWORD ignored = 0;
  VirtualProtect(slot, sizeof(void*), protection, &ignored);
  origin_build = field_build ? nl::client::stock_lua::Build::field_main
                             : nl::client::stock_lua::Build::poc_x64;
  nl::client::prelude::enable_known_origin_build(field_build ? 39118 : 40478,
                                                 field_build ? 65402 : 67146);
  origin_trace_line("trace\tLoadFile and RunStringEx observers installed");
}
LUA_FUNCTION_STATIC(ViewOwnedPath) {
  unsigned path_size = 0, realm_size = 0;
  const char* path = LUA->IsType(1, Type::String) ? LUA->GetString(1, &path_size) : nullptr;
  const char* realm = LUA->IsType(2, Type::String) ? LUA->GetString(2, &realm_size) : nullptr;
  LUA->PushBool(!owned_paths || !path || !realm ||
                owned_paths->hidden(std::string_view(path, path_size), std::string_view(realm, realm_size)));
  return 1;
}
LUA_FUNCTION_STATIC(ViewOwnedWorkshopItem) {
  unsigned length = 0;
  const char* item = LUA->IsType(1, Type::String) ? LUA->GetString(1, &length) : nullptr;
  LUA->PushBool(owned_paths && item && owned_paths->owns_workshop_item(std::string_view(item, length)));
  return 1;
}
LUA_FUNCTION_STATIC(MarkOwnedConVar) {
  unsigned length = 0;
  const char* name = LUA->IsType(1, Type::String) ? LUA->GetString(1, &length) : nullptr;
  if (name) {
    auto key = convar_key(std::string_view(name, length));
    if (!key.empty()) owned_convars.insert(std::move(key));
  }
  return 0;
}
LUA_FUNCTION_STATIC(ViewOwnedConVar) {
  unsigned length = 0;
  const char* name = LUA->IsType(1, Type::String) ? LUA->GetString(1, &length) : nullptr;
  const auto key = name ? convar_key(std::string_view(name, length)) : std::string{};
  LUA->PushBool(!key.empty() && owned_convars.contains(key));
  return 1;
}
// ADR 0368: the view hands each source it compiles to NoteKeys; KeyNamed answers whether a key enum was named.
LUA_FUNCTION_STATIC(ViewNoteKeys) {
  unsigned length = 0;
  const char* source = LUA->IsType(1, Type::String) ? LUA->GetString(1, &length) : nullptr;
  if (source) {
    try { nl::client::server_keys::collect(std::string_view(source, length), server_key_names); } catch (...) { }
  }
  return 0;
}
LUA_FUNCTION_STATIC(ViewKeyNamed) {
  unsigned length = 0;
  const char* name = LUA->IsType(1, Type::String) ? LUA->GetString(1, &length) : nullptr;
  bool named = false;
  if (name && length > 0 && length < 64) {
    try { named = server_key_names.contains(std::string(name, length)); } catch (...) { named = false; }
  }
  LUA->PushBool(named);
  return 1;
}
LUA_FUNCTION_STATIC(ViewServerLuaFile) {
  unsigned length = 0;
  const char* path = LUA->IsType(1, Type::String) ? LUA->GetString(1, &length) : nullptr;
  const auto observed = path
      ? nl::client::prelude::observed_virtual_file(std::string_view(path, length))
      : nl::client::prelude::VirtualFileObservation{};
  LUA->PushNumber(static_cast<double>(observed.sequence));
  LUA->PushBool(observed.server_datatable);
  return 2;
}
LUA_FUNCTION_STATIC(ViewInclude) {
  unsigned length = 0;
  const char* path = LUA->IsType(1, Type::String) ? LUA->GetString(1, &length) : nullptr;
  // ADR 0363: what a server's include asks for never disconnects the player. A name no file can have finds nothing,
  // as GMod's own include would; a package path the server did not send itself is not found either.
  if (!path || !length || length >= 512 || std::string_view(path, length).find('\0') != std::string_view::npos) {
    LUA->PushNil();
    return 1;
  }
  const std::string_view name(path, length);
  if (owned_paths && owned_paths->hidden(name, "LUA")) {
    const auto before = nl::client::prelude::observed_virtual_file(name).sequence;
    raw_get(LUA, GarrysMod::Lua::SPECIAL_GLOB, "CompileFile");
    if (!LUA->IsType(-1, Type::Function)) {
      LUA->Pop();
      LUA->PushNil();
      return 1;
    }
    LUA->PushString(path);
    LUA->PushBool(false);
    if (LUA->PCall(2, 1, 0) != 0) {
      LUA->Pop();
      LUA->PushNil();
      return 1;
    }
    const bool compiled = LUA->IsType(-1, Type::Function);
    LUA->Pop();
    const auto observed = nl::client::prelude::observed_virtual_file(name);
    if (!compiled || observed.sequence <= before || !observed.server_datatable) {
      LUA->PushNil();
      return 1;
    }
  }
  const int top = LUA->Top();
  raw_get(LUA, GarrysMod::Lua::SPECIAL_GLOB, "include");
  if (!LUA->IsType(-1, Type::Function)) {
    LUA->Pop();
    LUA->PushNil();
    return 1;
  }
  LUA->PushString(path);
  if (LUA->PCall(1, -1, 0) != 0) {
    // GMod's include reports an included file's error and returns nothing; the player stays.
    unsigned size = 0;
    const char* text = LUA->IsType(-1, Type::String) ? LUA->GetString(-1, &size) : nullptr;
    const std::string message = text ? printable_error(std::string_view(text, size)) : std::string{};
    if (LUA->Top() > top) LUA->Pop(LUA->Top() - top);
    static_cast<ILuaInterface*>(LUA)->Msg("%s", ("[ERROR] " + (message.empty() ? std::string("include failed")
                                                                                : message) + "\n").c_str());
    return 0;
  }
  return LUA->Top() - top;
}
LUA_FUNCTION_STATIC(RefreshServerView) {
  if (LUA != server_view_state || server_view_refresh_ref < 0) return 0;
  const int top = LUA->Top();
  LUA->ReferencePush(server_view_refresh_ref);
  if (LUA->IsType(1, Type::Table)) LUA->Push(1); else LUA->PushNil();
  bool failed = false;
  {
    // The refresh reads the server's spawn menu objects; whatever they run is not the package's (review of
    // 2026-12-06): it inherits neither the verified label nor the calling chunk's origin.
    const nl::client::prelude::UnverifiedScope unverified;
    failed = LUA->PCall(1, 0, 0) != 0;
  }
  if (failed) {
    origin_trace_line("fixture_env\trefresh failed");
    if (LUA->Top() > top) LUA->Pop(LUA->Top() - top);
  }
  return 0;
}
constexpr std::string_view kReviewedPackedInit =
    "777a03812849da2f1172bac1813dfaf591d0c6660f20bca1010b8cc471d248eb";
constexpr std::string_view kReviewedPackedHook =
    "d01e887d673b873009eeabe64311b18242b4f2761b35164dc233b57da592a595";
constexpr std::string_view kPackedStub =
    "abe71d8e8362ffb746ae19680180a9ae19d69978fac4f581dd8b6fa8eacea779";
// ADR 0363: the largest server Lua the view takes (a script, its name). Anything larger is no script the view needs
// to follow: the engine gets it as it is and the view stands aside for that realm.
constexpr std::size_t kMaxServerSource = std::size_t{64} << 20;
constexpr std::size_t kMaxServerName = 4096;
LUA_FUNCTION_STATIC(PackedStockLua) {
  unsigned name_size = 0, source_size = 0;
  const char* raw_name = LUA->IsType(1, Type::String) ? LUA->GetString(1, &name_size) : nullptr;
  const char* source = LUA->IsType(2, Type::String) ? LUA->GetString(2, &source_size) : nullptr;
  bool matched = false;
  try {
    if (raw_name && source && name_size < 512 && source_size < (2U << 20)) {
      std::string name(raw_name, name_size);
      if (!name.empty() && name.front() == '@') name.erase(name.begin());
      std::replace(name.begin(), name.end(), '\\', '/');
      const bool reviewed_hook = reviewed_core_running && !reviewed_hook_seen &&
          name == "addons/srlion_s_hook_library/lua/includes/modules/hook.lua" &&
          nl::sha256::of(std::string_view(source, source_size)) == kReviewedPackedHook;
      matched = name.find("..") == name.npos && name.find(':') == name.npos &&
                (nl::client::stock_lua::matches(origin_build, name, std::string_view(source, source_size)) ||
                 reviewed_hook);
      if (matched && reviewed_hook) reviewed_hook_seen = true;
      if (!matched) nl::client::server_keys::collect(std::string_view(source, source_size), server_key_names);
      if (tracing())
        origin_trace_line("packed_compile\t" + trace_field(name) + "\t" +
                          (matched ? "stock" : "server") + "\t" +
                          nl::sha256::of(std::string_view(source, source_size)));
    }
  } catch (...) { matched = false; }
  LUA->PushBool(matched);
  return 1;
}
LUA_FUNCTION_STATIC(PackedViewLua) {
  if (LUA == server_view_state && server_view_env_ref >= 0 && bypassed_view_state != LUA)
    LUA->ReferencePush(server_view_env_ref);
  else LUA->PushNil();
  return 1;
}
LUA_FUNCTION_STATIC(PackedFailLua) {
  const char* detail = LUA->IsType(1, Type::String) ? LUA->GetString(1) : "invalid packed Lua";
  try { origin_trace_line("packed_compile\tfail\t" + trace_field(detail)); } catch (...) { }
  // ADR 0363: the transport's chunk compiles as it would without the view (packed_compile.lua), which stands aside.
  bypass_server_view(LUA, "unsupported early packed Lua");
  return 0;
}
bool run_reviewed_packed_init(ILuaInterface* lua, const char* filename, const char* path,
                              const char* source, bool run, bool print_errors,
                              bool dont_push_errors, bool no_returns) noexcept {
  const int top = lua->Top();
  int original_ref = -1, wrapper_ref = -1;
  bool started = false;
  auto cleanup = [&]() {
    reviewed_core_running = false;
    if (original_ref >= 0) {
      const int restore_ref = original_ref;
      original_ref = -1;
      lua->ReferencePush(restore_ref);
      raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "CompileString");
      lua->ReferenceFree(restore_ref);
    }
    if (wrapper_ref >= 0) {
      const int discard_ref = wrapper_ref;
      wrapper_ref = -1;
      lua->ReferenceFree(discard_ref);
    }
    for (const char* key : {"__NATIVELOADER_PACKED_STOCK", "__NATIVELOADER_PACKED_VIEW",
                            "__NATIVELOADER_PACKED_FAIL"}) {
      lua->PushNil(); raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, key);
    }
  };
  try {
    raw_get(lua, GarrysMod::Lua::SPECIAL_GLOB, "CompileString");
    if (!lua->IsType(-1, Type::Function)) { lua->Pop(); throw std::runtime_error("CompileString unavailable"); }
    original_ref = lua->ReferenceCreate();
    lua->PushCFunction(PackedStockLua);
    raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_PACKED_STOCK");
    lua->PushCFunction(PackedViewLua);
    raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_PACKED_VIEW");
    lua->PushCFunction(PackedFailLua);
    raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_PACKED_FAIL");
    bool ready = false;
    {
      const nl::client::prelude::VerifiedScope verified;
      ready = lua->RunStringEx("@nativeloader/packed-compile", "", nl::client::kPackedCompile.data(),
                               true, true, true, false);
    }
    if (!ready || lua->Top() != top + 1 || !lua->IsType(-1, Type::Function))
      throw std::runtime_error("packed compile bridge unavailable");
    wrapper_ref = lua->ReferenceCreate();
    lua->ReferencePush(wrapper_ref);
    raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "CompileString");
    reviewed_core_running = true;
    started = true;
    const auto executed = nl::client::prelude::run_original(lua, filename, path, source, run,
        print_errors, dont_push_errors, no_returns);
    cleanup();
    reviewed_core_seen = true;
    if (disconnected_view_state == lua) {
      if (lua->Top() > top) lua->Pop(lua->Top() - top);
      return false;
    }
    if (!executed || !*executed) {
      // ADR 0363: the server's own startup failed as it would without the view; the view stands aside.
      if (lua->Top() > top) lua->Pop(lua->Top() - top);
      bypass_server_view(lua, "reviewed packed startup failed");
      return false;
    }
    origin_trace_line("packed_compile\treviewed core ready");
    return true;
  } catch (...) {
    try { cleanup(); } catch (...) { }
    if (lua->Top() > top) lua->Pop(lua->Top() - top);
    // ADR 0363: the view stands aside; a startup that never ran runs as it would without the view.
    bypass_server_view(lua, "reviewed packed startup failed");
    if (started) return false;
    const auto executed = nl::client::prelude::run_original(lua, filename, path, source, run,
        print_errors, dont_push_errors, no_returns);
    return executed && *executed;
  }
}
std::optional<bool> intercept_origin_fixture(void* state, const char* filename, const char* path, const char* source,
                                             bool run, bool print_errors, bool dont_push_errors, bool no_returns,
                                             nl::client::prelude::Origin origin) noexcept {
  if (hosts_server_realm()) return std::nullopt;
  if (!run) return std::nullopt;
  auto* lua = static_cast<ILuaInterface*>(state);
  if (disconnected_view_state == lua) return false;
  if (bypassed_view_state == lua) return std::nullopt;
  // ADR 0363: Lua whose transport the checked build cannot name (a server file over the record's 2 MiB, say) is
  // treated as the server's: it runs in the view like any other server file, never as a reason to leave.
  const bool server_root = filename && source && (origin == nl::client::prelude::Origin::server_luacmd ||
                                                  origin == nl::client::prelude::Origin::server_file ||
                                                  origin == nl::client::prelude::Origin::unattributed);
  if (!server_root) return std::nullopt;
  const std::size_t source_size = strnlen_s(source, kMaxServerSource);
  const std::size_t name_size = strnlen_s(filename, kMaxServerName);
  if (source_size >= kMaxServerSource || name_size >= kMaxServerName) {
    // Beyond any real script: the engine runs it as it would without the view, and the view stands aside.
    bypass_server_view(lua, "oversized server Lua");
    return std::nullopt;
  }
  const std::string_view name(filename, name_size);
  const std::string_view source_bytes(source, source_size);
  try {
    if (reviewed_core_running) {
      const bool stock_path = origin == nl::client::prelude::Origin::server_file &&
          nl::client::stock_lua::expected_sha256(origin_build, name).has_value();
      const bool reviewed_hook_path = origin == nl::client::prelude::Origin::server_file &&
          name == "addons/srlion_s_hook_library/lua/includes/modules/hook.lua";
      if ((stock_path && (nl::client::stock_lua::matches(origin_build, name, source_bytes) ||
                          nl::sha256::of(source_bytes) == kPackedStub)) ||
          (reviewed_hook_path && nl::sha256::of(source_bytes) == kPackedStub)) return std::nullopt;
      origin_trace_line("packed_compile\tunsupported early file\t" + trace_field(name));
      bypass_server_view(lua, "unsupported early packed file");
      return std::nullopt;
    }
    if (!reviewed_core_seen && origin == nl::client::prelude::Origin::server_file &&
        name == "lua/includes/init.lua" && nl::sha256::of(source_bytes) == kReviewedPackedInit) {
      return run_reviewed_packed_init(lua, filename, path, source, run, print_errors,
                                      dont_push_errors, no_returns);
    }
  } catch (...) {
    bypass_server_view(lua, "early server Lua check failed");
    return std::nullopt;
  }
  if (origin == nl::client::prelude::Origin::server_file) {
    // Stock client files are needed to create the Lua libraries used by the view itself.
    // Accept only package-pinned stock bytes; every other server file enters the view.
    try {
      if (name.starts_with("lua/") && name.find("..") == name.npos &&
          name.find('\\') == name.npos && name.find(':') == name.npos &&
          (!owned_paths || !owned_paths->hidden(name, "GAME"))) {
        if (nl::client::stock_lua::matches(origin_build, name, source_bytes)) return std::nullopt;
      }
    } catch (...) { }
  }
  raw_get(lua, GarrysMod::Lua::SPECIAL_GLOB, "hook");
  const bool hook_ready = lua->IsType(-1, Type::Table);
  lua->Pop();
  if (!hook_ready) {
    // ADR 0363: Lua before GMod's core libraries that is neither pinned stock bytes nor the reviewed packed start:
    // a server on another game version, another packer or its own core. The view cannot be built under it, so the
    // view stands aside for this server and its Lua runs as it would without it; the player stays.
    if (tracing()) try { origin_trace_line("fixture_env\tcore libraries unavailable\t" + trace_field(name)); } catch (...) { }
    bypass_server_view(lua, "server Lua before core libraries");
    return std::nullopt;
  }
  const int top = lua->Top();
  try {
    if (server_view_state != lua) {
      server_view_state = lua; server_view_ref = -1; server_view_finish_ref = -1; server_view_refresh_ref = -1;
      server_view_env_ref = -1;
      server_key_names.clear();
    }
    if (server_view_ref < 0) {
      // ADR 0364: the live view needs only the module's answers about what the package owns.
      const nl::client::prelude::VerifiedScope verified;
      lua->PushCFunction(ViewOwnedPath);
      raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_OWNED");
      lua->PushCFunction(ViewOwnedWorkshopItem);
      raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_WORKSHOP");
      lua->PushCFunction(ViewOwnedConVar);
      raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_CONVAR");
      lua->PushCFunction(ViewServerLuaFile);
      raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_SERVER_LUA");
      lua->PushCFunction(ViewInclude);
      raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_INCLUDE");
      lua->PushCFunction(ViewNoteKeys);
      raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_NOTE_KEYS");
      lua->PushCFunction(ViewKeyNamed);
      raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_KEY_NAMED");
      lua->PushBool(!origin_trace_path().empty());
      raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_DIAGNOSTIC");
      const bool initialized = lua->RunStringEx("@nativeloader/server-view-bootstrap", "",
          kServerViewBootstrap.data(), true, true, true, false);
      lua->PushNil(); raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_OWNED");
      lua->PushNil(); raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_WORKSHOP");
      lua->PushNil(); raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_CONVAR");
      lua->PushNil(); raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_SERVER_LUA");
      lua->PushNil(); raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_INCLUDE");
      lua->PushNil(); raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_NOTE_KEYS");
      lua->PushNil(); raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_KEY_NAMED");
      lua->PushNil(); raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "__NATIVELOADER_VIEW_DIAGNOSTIC");
      if (!initialized || lua->Top() != top + 4 ||
          !lua->IsType(-1, Type::Table) || !lua->IsType(-2, Type::Function) ||
          !lua->IsType(-3, Type::Function) || !lua->IsType(-4, Type::Function)) {
        origin_trace_line("fixture_env\tbootstrap failed");
        if (lua->Top() > top) lua->Pop(lua->Top() - top);
        // ADR 0363: no server Lua has entered a view yet; this server's Lua runs as it would without one.
        bypass_server_view(lua, "bootstrap failed");
        return std::nullopt;
      }
      server_view_env_ref = lua->ReferenceCreate();
      server_view_refresh_ref = lua->ReferenceCreate();
      server_view_finish_ref = lua->ReferenceCreate();
      server_view_ref = lua->ReferenceCreate();
      origin_trace_line("fixture_env\tbootstrap ready");
    }
    // The view compiles the chunk into itself (prepare). A syntax error comes back as no chunk: GMod's own
    // RunStringEx compiles the same source, finds the same error and reports it as it does without the view, running
    // nothing (ADR 0366).
    lua->ReferencePush(server_view_ref);
    lua->PushString(source);
    lua->PushString(filename);
    if (lua->PCall(2, 2, 0) != 0) {
      origin_trace_line("fixture_env\trunner failed");
      if (lua->Top() > top) lua->Pop(lua->Top() - top);
      disconnect_filtered_client(lua, "runner failed");
      return false;
    }
    if (!lua->IsType(top + 1, Type::Function)) {
      if (lua->Top() > top) lua->Pop(lua->Top() - top);
      origin_trace_line("fixture_env\tsyntax error\t" + trace_field(filename));
      const auto reported = nl::client::prelude::run_original(lua, filename, path, source, run, print_errors,
                                                              dont_push_errors, no_returns);
      return reported.value_or(false);
    }
    const int before_ref = lua->ReferenceCreate();
    // GMod's own protected call runs it, so a script's error is printed with its stack, counted and sent to the
    // server as a vanilla client's is (ADR 0366); no frame of the view's is under it. Its returns (include's) stay.
    const bool ok = lua->CallFunctionProtected(0, no_returns ? 0 : -1, print_errors);
    // finish: a hook library the file installed gets the package's hooks (ADR 0364).
    const int after = lua->Top();
    lua->ReferencePush(server_view_finish_ref);
    lua->ReferencePush(before_ref);
    lua->ReferenceFree(before_ref);
    if (lua->PCall(1, 0, 0) != 0) {
      origin_trace_line("fixture_env\tfinish failed");
      if (lua->Top() > after) lua->Pop(lua->Top() - after);
    }
    origin_trace_line(std::string("fixture_env\t") + (ok ? "executed\t" : "script error\t") + trace_field(filename));
    if (!ok || no_returns) {
      if (lua->Top() > top) lua->Pop(lua->Top() - top);
    }
    return ok;
  } catch (...) {
    origin_trace_line("fixture_env\tnative exception");
    if (lua->Top() > top) lua->Pop(lua->Top() - top);
    disconnect_filtered_client(lua, "native exception");
    return false;
  }
}

// Menu realm only: that state is ours.
bool boolean(ILuaBase* lua, const char* key) {
  lua->GetField(GarrysMod::Lua::INDEX_GLOBAL, key);
  const bool value = lua->IsType(-1, Type::Bool) && lua->GetBool(-1);
  lua->Pop();
  return value;
}
// Client realm: server Lua may have set metamethods on _G (a __newindex could take the API), so
// every access there is raw. Pushes table[key].
void raw_get(ILuaBase* lua, int table, const char* key) {
  lua->PushSpecial(table);
  lua->PushString(key);
  lua->RawGet(-2);
  lua->Remove(-2);
}
// table[key] = the value on top of the stack, which is popped.
void raw_set(ILuaBase* lua, int table, const char* key) {
  lua->PushSpecial(table);
  lua->Insert(-2);
  lua->PushString(key);
  lua->Insert(-2);
  lua->RawSet(-3);
  lua->Pop();
}
bool raw_bool(ILuaBase* lua, const char* key) {
  raw_get(lua, GarrysMod::Lua::SPECIAL_GLOB, key);
  const bool value = lua->IsType(-1, Type::Bool) && lua->GetBool(-1);
  lua->Pop();
  return value;
}
void done(ILuaBase* lua) {
  lua->PushString(catalog->identity.c_str());
  raw_set(lua, GarrysMod::Lua::SPECIAL_REG, kRegistry);
}
bool is_done(ILuaBase* lua) {
  raw_get(lua, GarrysMod::Lua::SPECIAL_REG, kRegistry);
  unsigned length = 0;
  const char* text = lua->IsType(-1, Type::String) ? lua->GetString(-1, &length) : nullptr;
  const bool result = text && std::string_view(text, length) == std::string_view(catalog->identity);
  lua->Pop();
  return result;
}
unsigned attempts(ILuaBase* lua) {
  raw_get(lua, GarrysMod::Lua::SPECIAL_REG, kAttempts);
  const double value = lua->IsType(-1, Type::Number) ? lua->GetNumber(-1) : 0;
  lua->Pop();
  if (!(value >= 1)) return 0;
  return value >= nl::client::kMaxClientAttempts ? nl::client::kMaxClientAttempts : static_cast<unsigned>(value);
}
LUA_FUNCTION_STATIC(Read) {
  if (!catalog || LUA != client || !LUA->IsType(1, Type::String)) {
    LUA->PushNil(); LUA->PushString("RTX payload read is unavailable in this realm"); return 2;
  }
  unsigned length = 0;
  const auto* name = LUA->GetString(1, &length);
  const auto found = catalog->scripts.find(std::string(name, length));
  if (found == catalog->scripts.end()) {
    LUA->PushNil(); LUA->PushString("File is outside the verified RTX client payload"); return 2;
  }
  LUA->PushString(found->second.text.data(), static_cast<unsigned>(found->second.text.size()));
  return 1;
}
LUA_FUNCTION_STATIC(List) {
  if (!catalog || LUA != client) { LUA->PushNil(); return 1; }
  LUA->CreateTable();
  unsigned index = 0;
  for (const auto& [name, script] : catalog->scripts) {
    (void)script;
    LUA->PushNumber(++index); LUA->PushString(name.c_str()); LUA->RawSet(-3);
  }
  return 1;
}
LUA_FUNCTION_STATIC(Finish) {
  if (!catalog || LUA != client) return 0;
  status = LUA->IsType(3, Type::String) ? LUA->GetString(3) : "client payload completed";
  done(client);
  return 0;
}
// Menu realm only: a verified file of the companion add-on, by its catalog key ("nativeloader/<path under lua/>").
LUA_FUNCTION_STATIC(MenuRead) {
  if (!catalog || LUA != menu || !LUA->IsType(1, Type::String)) {
    LUA->PushNil(); LUA->PushString("RTX menu read is unavailable in this realm"); return 2;
  }
  unsigned length = 0;
  const auto* name = LUA->GetString(1, &length);
  const std::string key(name, length);
  const auto found = key.starts_with(kMenuReadable) ? catalog->scripts.find(key) : catalog->scripts.end();
  // ADR 0336: another verified package's file is never the companion's, whatever its key.
  if (found == catalog->scripts.end() || found->second.package != nl::client::kPackage) {
    LUA->PushNil(); LUA->PushString("File is outside the verified companion"); return 2;
  }
  LUA->PushString(found->second.text.data(), static_cast<unsigned>(found->second.text.size()));
  return 1;
}
// ADR 0189: the companion's menu script turns RTX off when the player disables its item in GMod's add-on list, by
// writing the item into garrysmod/cfg/addonnomount.txt, the list the installed loaders read, and takes its own entry
// out again if the player enables the item before the game restarts (argument false). Only the verified RTX package's
// Workshop item, never an id from Lua; menu realm only. Returns "added", "already listed", "removed", "not listed" or
// "kept" (an entry this session did not write stays), or nil and why.
LUA_FUNCTION_STATIC(MenuAddonList) {
  if (!catalog || LUA != menu || !LUA->IsType(1, Type::Bool)) {
    LUA->PushNil(); LUA->PushString("RTX add-on list change is unavailable in this realm"); return 2;
  }
  if (rtx_item.empty()) {
    LUA->PushNil(); LUA->PushString("the RTX package does not come from a Workshop item"); return 2;
  }
  const bool off = LUA->GetBool(1);
  const char* result = "kept";
  std::string problem;
  try {
    if (off) {
      const auto change = nl::client::add_to_addon_list(verified_root, rtx_item);
      if (change == nl::client::ListChange::added) listed_by_us = true;
      result = change == nl::client::ListChange::added ? "added" : "already listed";
    } else if (listed_by_us) {
      const auto change = nl::client::remove_from_addon_list(verified_root, rtx_item);
      listed_by_us = false;
      result = change == nl::client::ListChange::removed ? "removed" : "not listed";
    }
  } catch (const std::exception& error) {
    problem = error.what();
  }
  if (!problem.empty()) {
    LUA->PushNil(); LUA->PushString(problem.c_str()); return 2;
  }
  LUA->PushString(result);
  return 1;
}
// ADR 0189: the signed-in Steam account's own switch for the verified RTX item, from Steam's per-account list
// (steam_switch.h): "disabled", "enabled", "not listed", or nil and why. Menu realm only; reads, never writes.
LUA_FUNCTION_STATIC(MenuSteamState) {
  if (!catalog || LUA != menu) {
    LUA->PushNil(); LUA->PushString("RTX Steam state is unavailable in this realm"); return 2;
  }
  if (rtx_item.empty()) {
    LUA->PushNil(); LUA->PushString("the RTX package does not come from a Workshop item"); return 2;
  }
  std::optional<nl::client::SteamItem> state;
  try {
    state = nl::client::signed_in_steam_item(rtx_item);
  } catch (...) {
    state.reset();
  }
  if (!state) {
    LUA->PushNil(); LUA->PushString("Steam's list of the signed-in account cannot be read"); return 2;
  }
  LUA->PushString(*state == nl::client::SteamItem::disabled ? "disabled"
                  : *state == nl::client::SteamItem::enabled ? "enabled" : "not listed");
  return 1;
}
// ADR 0260: the free space of the game's drive, read now as the loader reads it before it unpacks, and what each package
// of the committed generation holds (its payload folder, unpacked whole for each new version, and its other files), so
// the companion's menu can warn before an update no longer fits and explain one that did not. Menu realm only; reads.
// Returns { available, total, drive, packages = { { id, payload, files }, ... } } in bytes, or nil and why.
LUA_FUNCTION_STATIC(MenuDiskSpace) {
  if (!catalog || LUA != menu) {
    LUA->PushNil(); LUA->PushString("disk space is unavailable in this realm"); return 2;
  }
  std::optional<nl::client::DriveSpace> space;
  try {
    space = nl::client::drive_space(verified_root);
  } catch (...) {
    space.reset();
  }
  if (!space) {
    LUA->PushNil(); LUA->PushString(("Windows cannot tell the free space (error " + std::to_string(GetLastError()) + ")").c_str());
    return 2;
  }
  LUA->CreateTable();
  LUA->PushNumber(static_cast<double>(space->available)); LUA->SetField(-2, "available");
  LUA->PushNumber(static_cast<double>(space->total)); LUA->SetField(-2, "total");
  LUA->PushString(space->drive.c_str()); LUA->SetField(-2, "drive");
  LUA->CreateTable();
  double index = 0;
  for (const auto& footprint : footprints) {
    LUA->PushNumber(++index);
    LUA->CreateTable();
    LUA->PushString(footprint.id.c_str()); LUA->SetField(-2, "id");
    LUA->PushNumber(static_cast<double>(footprint.payload)); LUA->SetField(-2, "payload");
    LUA->PushNumber(static_cast<double>(footprint.files)); LUA->SetField(-2, "files");
    LUA->SetTable(-3);
  }
  LUA->SetField(-2, "packages");
  return 1;
}
// ADR 0394: automatic loader updates, for the companion's loader update notice (lua/nativeloader/menu/loader_update.lua).
// Menu realm only, and only through the menu scripts' own API table: nothing else in the game can call them.
// loader_update_state() returns { work, version, message, journal, journal_version, loader, offered, can_install,
// why_not, no_offer }; loader_update_install() and loader_update_withdraw() start the loader's own consent or withdrawal
// on a thread of their own and return whether they started; loader_update_choices() returns { automatic, declined =
// { versions } }; loader_update_choose(automatic[, declined version]) keeps the player's choice and returns whether it
// was written.
bool update_realm(ILuaBase* LUA) { return catalog && LUA == menu; }
LUA_FUNCTION_STATIC(MenuLoaderUpdateState) {
  if (!update_realm(LUA)) return 0;
  namespace au = nl::client::auto_update;
  const auto work = au::state();
  const auto journal = au::journal_state(verified_root);
  const auto e = au::eligibility(verified_root);
  LUA->CreateTable();
  const auto field = [&](const char* key, const std::string& value) { LUA->PushString(value.c_str()); LUA->SetField(-2, key); };
  field("work", work.work); field("version", work.version); field("message", work.message);
  field("journal", journal.first); field("journal_version", journal.second);
  field("loader", e.loader); field("offered", e.offered); field("why_not", e.why_not); field("no_offer", e.no_offer);
  LUA->PushBool(e.can_install()); LUA->SetField(-2, "can_install");
  return 1;
}
LUA_FUNCTION_STATIC(MenuLoaderUpdateInstall) {
  LUA->PushBool(update_realm(LUA) && nl::client::auto_update::start_install(verified_root));
  return 1;
}
LUA_FUNCTION_STATIC(MenuLoaderUpdateWithdraw) {
  LUA->PushBool(update_realm(LUA) && nl::client::auto_update::start_withdraw(verified_root));
  return 1;
}
LUA_FUNCTION_STATIC(MenuLoaderUpdateChoices) {
  if (!update_realm(LUA)) return 0;
  const auto choices = nl::client::auto_update::load_choices(verified_root);
  LUA->CreateTable();
  LUA->PushBool(choices.automatic); LUA->SetField(-2, "automatic");
  LUA->PushBool(choices.source == nl::client::auto_update::Choices::Source::known); LUA->SetField(-2, "known");
  LUA->CreateTable();
  double index = 0;
  for (const auto& version : choices.declined) {
    LUA->PushNumber(++index); LUA->PushString(version.c_str()); LUA->SetTable(-3);
  }
  LUA->SetField(-2, "declined");
  return 1;
}
LUA_FUNCTION_STATIC(MenuLoaderUpdateChoose) {
  namespace au = nl::client::auto_update;
  if (!update_realm(LUA) || !LUA->IsType(1, Type::Bool)) { LUA->PushBool(false); return 1; }
  auto choices = au::load_choices(verified_root);
  choices.automatic = LUA->GetBool(1);
  if (LUA->IsType(2, Type::String)) {
    unsigned int length = 0;
    const char* text = LUA->GetString(2, &length);
    const std::string version = text ? std::string(text, length) : std::string{};
    if (!nl::update::valid_version(version)) { LUA->PushBool(false); return 1; }
    if (!au::declined(choices, version)) {
      if (choices.declined.size() == au::kMaxDeclined) choices.declined.erase(choices.declined.begin());
      choices.declined.push_back(version);
    }
  }
  LUA->PushBool(au::save_choices(verified_root, choices));
  return 1;
}
// ADR 0335: this computer's Windows build, processor, memory and graphics adapters, read when asked, so the
// companion's menu can compare them with RTX Remix's minimum specification. Menu realm only; reads. Returns
// { windows = { major, minor, build }, processor = { name, vendor, family, model, cores, threads },
//   memory = { installed, usable }, graphics = { { name, vendor, dedicated }, ... } }, sizes in bytes, or nil and why.
LUA_FUNCTION_STATIC(MenuSystem) {
  if (!catalog || LUA != menu) {
    LUA->PushNil(); LUA->PushString("system facts are unavailable in this realm"); return 2;
  }
  const auto facts = nl::client::system_facts();
  LUA->CreateTable();
  LUA->CreateTable();
  LUA->PushNumber(facts.windows.major); LUA->SetField(-2, "major");
  LUA->PushNumber(facts.windows.minor); LUA->SetField(-2, "minor");
  LUA->PushNumber(facts.windows.build); LUA->SetField(-2, "build");
  LUA->SetField(-2, "windows");
  LUA->CreateTable();
  LUA->PushString(facts.processor.name.c_str()); LUA->SetField(-2, "name");
  LUA->PushString(facts.processor.vendor.c_str()); LUA->SetField(-2, "vendor");
  LUA->PushNumber(facts.processor.family); LUA->SetField(-2, "family");
  LUA->PushNumber(facts.processor.model); LUA->SetField(-2, "model");
  LUA->PushNumber(facts.processor.cores); LUA->SetField(-2, "cores");
  LUA->PushNumber(facts.processor.threads); LUA->SetField(-2, "threads");
  LUA->SetField(-2, "processor");
  LUA->CreateTable();
  LUA->PushNumber(static_cast<double>(facts.memory.installed)); LUA->SetField(-2, "installed");
  LUA->PushNumber(static_cast<double>(facts.memory.usable)); LUA->SetField(-2, "usable");
  LUA->SetField(-2, "memory");
  LUA->CreateTable();
  double index = 0;
  for (const auto& adapter : facts.graphics) {
    LUA->PushNumber(++index);
    LUA->CreateTable();
    LUA->PushString(adapter.name.c_str()); LUA->SetField(-2, "name");
    LUA->PushNumber(adapter.vendor); LUA->SetField(-2, "vendor");
    LUA->PushNumber(static_cast<double>(adapter.dedicated)); LUA->SetField(-2, "dedicated");
    LUA->SetTable(-3);
  }
  LUA->SetField(-2, "graphics");
  return 1;
}
// The Workshop item a generation's RTX package came from (its archive's folder), or empty for another source.
std::string workshop_item(const nl::journal::Generation& generation) {
  for (const auto& package : generation.packages) {
    if (package.id != nl::client::kPackage || package.source != "workshop") continue;
    const auto item = nl::fs::utf8(nl::fs::join({}, package.location).parent_path().filename());
    if (!item.empty() && item.size() <= 20 &&
        item.find_first_not_of("0123456789") == std::string::npos) return item;
  }
  return {};
}
// Runs the companion's menu scripts once, in catalog (name) order; each one's errors are printed by the game and end
// only that script. Returns how many ran without an error.
unsigned run_menu_scripts(ILuaBase* lua) {
  auto* state = shared ? shared->GetLuaInterface(GarrysMod::Lua::State::MENU) : nullptr;
  if (!catalog || !state || static_cast<ILuaBase*>(state) != lua) return 0;
  lua->CreateTable();
  lua->PushCFunction(MenuRead); lua->SetField(-2, "read");
  lua->PushString(catalog->identity.c_str()); lua->SetField(-2, "identity");
  lua->PushCFunction(MenuAddonList); lua->SetField(-2, "rtx_addon_list");
  lua->PushCFunction(MenuSteamState); lua->SetField(-2, "rtx_steam_state");
  lua->PushCFunction(MenuDiskSpace); lua->SetField(-2, "disk_space");
  lua->PushCFunction(MenuSystem); lua->SetField(-2, "system");
  lua->PushCFunction(MenuLoaderUpdateState); lua->SetField(-2, "loader_update_state");
  lua->PushCFunction(MenuLoaderUpdateInstall); lua->SetField(-2, "loader_update_install");
  lua->PushCFunction(MenuLoaderUpdateWithdraw); lua->SetField(-2, "loader_update_withdraw");
  lua->PushCFunction(MenuLoaderUpdateChoices); lua->SetField(-2, "loader_update_choices");
  lua->PushCFunction(MenuLoaderUpdateChoose); lua->SetField(-2, "loader_update_choose");
  lua->PushString(rtx_item.c_str()); lua->SetField(-2, "rtx_item");
  lua->SetField(GarrysMod::Lua::INDEX_GLOBAL, kMenuApi);
  unsigned ran = 0;
  for (const auto& [name, script] : catalog->scripts) {
    if (!name.starts_with(kMenuScripts) || !name.ends_with(".lua") || name.find('/', kMenuScripts.size()) != std::string::npos) continue;
    if (script.package != nl::client::kPackage) continue;  // ADR 0336: the menu realm runs the companion's alone
    const std::string chunk = "@" + name;
    if (state->RunStringEx(chunk.c_str(), "", script.text.c_str(), true, true, true, true)) ++ran;
  }
  lua->PushNil();
  lua->SetField(GarrysMod::Lua::INDEX_GLOBAL, kMenuApi);
  return ran;
}
// ADR 0246: called by the prelude hook (prelude.h) right before the engine runs a realm's includes/init.lua. In a
// client realm of this verified start, the companion's prelude scripts run there first, in name order, before any Lua
// a server sends; the marker is raw-set while they run. Every access is raw: no server Lua has run in this realm yet,
// but none is needed. Never throws into the engine.
bool run_prelude(void* state) noexcept {
  try {
    auto* lua = static_cast<ILuaInterface*>(state);
    if (!catalog || !lua || !lua->IsClient()) return false;
    // A realm starts once, before GMod's hook library exists. A script's include of includes/init.lua later in the
    // realm is no start: it resets nothing and runs no prelude (review of 2026-12-06).
    raw_get(lua, GarrysMod::Lua::SPECIAL_GLOB, "hook");
    const bool begun = !lua->IsType(-1, Type::Nil);
    lua->Pop();
    if (begun) return false;
    raw_get(lua, GarrysMod::Lua::SPECIAL_GLOB, "RunConsoleCommand");
    raw_set(lua, GarrysMod::Lua::SPECIAL_REG, kRealRunConsoleCommand);
    server_view_state = nullptr; server_view_ref = -1; server_view_finish_ref = -1; server_view_refresh_ref = -1;
    server_view_env_ref = -1; reviewed_core_seen = false; reviewed_hook_seen = false;
    disconnected_view_state = nullptr;
    bypassed_view_state = nullptr;
    const nl::client::prelude::VerifiedScope verified;
    lua->PushBool(true);
    raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, nl::client::prelude::kMarker);
    for (const auto& [name, script] : catalog->scripts) {
      if (!nl::client::prelude::is_prelude_script(name)) continue;
      if (script.package != nl::client::kPackage) continue;  // ADR 0336: the prelude is the companion's alone
      const std::string chunk = "@lua/" + script.path;
      lua->RunStringEx(chunk.c_str(), "", script.text.c_str(), true, true, true, true);
    }
    lua->PushNil();
    raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, nl::client::prelude::kMarker);
    return true;
  } catch (...) {
    return false;
  }
}
// ADR 0246: the prelude hook goes into the vtable the engine's Lua states share, found from the menu state, only where
// sure: client.dll must start a realm through that slot in this build (prelude::confirm_engine_call), and the vtable
// and its slots must be lua_shared.dll's (prelude::install). Returns what the status line says of it.
std::string install_prelude() {
  auto why = nl::client::prelude::confirm_engine_call(GetModuleHandleW(L"client.dll"));
  auto* state = shared ? shared->GetLuaInterface(GarrysMod::Lua::State::MENU) : nullptr;
  const auto module = GetModuleHandleW(L"lua_shared.dll");
  if (why.empty()) {
    why = nl::client::prelude::install(state, module, run_prelude);
  }
  if (!why.empty()) return "; client prelude not hooked: " + why;
  const auto origin_why = nl::client::prelude::install_origin_hook(state, module);
  return "; client prelude hooked" +
         (origin_why.empty() ? std::string("; client Lua origin hooked")
                             : std::string("; client Lua origin not hooked: ") + origin_why);
}
LUA_FUNCTION_STATIC(Status) {
  LUA->CreateTable();
  LUA->PushString(status.c_str()); LUA->SetField(-2, "status");
  LUA->PushBool(catalog.has_value()); LUA->SetField(-2, "verified");
  LUA->PushBool(catalog && catalog->signed_render_recipes); LUA->SetField(-2, "signed_render_recipes");
  LUA->PushNumber(catalog ? static_cast<double>(catalog->scripts.size()) : 0); LUA->SetField(-2, "scripts");
  // ADR 0336: the other verified packages whose Lua is in the snapshot, and those left out with why.
  LUA->CreateTable();
  if (catalog) for (std::size_t i = 0; i < catalog->packages.size(); ++i) {
    LUA->PushNumber(static_cast<double>(i + 1)); LUA->PushString(catalog->packages[i].c_str()); LUA->RawSet(-3);
  }
  LUA->SetField(-2, "packages");
  LUA->CreateTable();
  if (catalog) for (std::size_t i = 0; i < catalog->skipped.size(); ++i) {
    LUA->PushNumber(static_cast<double>(i + 1)); LUA->PushString(catalog->skipped[i].c_str()); LUA->RawSet(-3);
  }
  LUA->SetField(-2, "skipped");
  LUA->PushBool(nl::client::prelude::installed()); LUA->SetField(-2, "prelude");
  LUA->PushNumber(static_cast<double>(nl::client::prelude::runs())); LUA->SetField(-2, "prelude_runs");
  LUA->PushBool(nl::client::prelude::origin_hook_installed()); LUA->SetField(-2, "origin_hook");
  LUA->PushNumber(static_cast<double>(nl::client::prelude::verified_run_count())); LUA->SetField(-2, "verified_runs");
  LUA->PushNumber(static_cast<double>(nl::client::prelude::external_run_count())); LUA->SetField(-2, "external_runs");
  return 1;
}
// Runs on the client realm, called protected there by Poll: an error raised in that state outside
// a protected call would end the process. Only the VerifiedScope below has a destructor, and nothing past it raises a
// Lua error (RunStringEx returns false).
LUA_FUNCTION_STATIC(InitializeClient) {
  if (!catalog || LUA != client) return 0;
  if (!raw_bool(LUA, "CLIENT_DLL") || raw_bool(LUA, "SERVER") || is_done(LUA)) return 0;
  raw_get(LUA, GarrysMod::Lua::SPECIAL_GLOB, "GAMEMODE");
  const bool ready = LUA->IsType(-1, Type::Table);
  LUA->Pop();
  if (!ready) return 0;
  // The initializer declines while the local player is not valid; a realm that never gets one is
  // given up instead of being compiled again on every poll.
  const unsigned attempt = attempts(LUA) + 1;
  if (!nl::client::attempt_allowed(attempt)) {
    status = "the client realm never became ready for the verified RTX payload";
    done(LUA);
    return 0;
  }
  LUA->PushNumber(attempt);
  raw_set(LUA, GarrysMod::Lua::SPECIAL_REG, kAttempts);
  LUA->CreateTable();
  LUA->PushString("read"); LUA->PushCFunction(Read); LUA->RawSet(-3);
  LUA->PushString("list"); LUA->PushCFunction(List); LUA->RawSet(-3);
  LUA->PushString("finish"); LUA->PushCFunction(Finish); LUA->RawSet(-3);
  LUA->PushString("identity"); LUA->PushString(catalog->identity.c_str()); LUA->RawSet(-3);
  LUA->PushString("private_hooks_probe");
  LUA->PushBool(true);
  LUA->RawSet(-3);
  LUA->PushString("carrier_probe");
  LUA->PushBool(true);
  LUA->RawSet(-3);
  LUA->PushString("diagnostic"); LUA->PushBool(!origin_trace_path().empty()); LUA->RawSet(-3);
  LUA->PushString("mark_convar"); LUA->PushCFunction(MarkOwnedConVar); LUA->RawSet(-3);
  LUA->PushString("refresh_view"); LUA->PushCFunction(RefreshServerView); LUA->RawSet(-3);
  // ADR 0336: the other verified packages whose Lua the snapshot holds, for the payload's record.
  LUA->PushString("packages");
  LUA->CreateTable();
  for (std::size_t i = 0; i < catalog->packages.size(); ++i) {
    LUA->PushNumber(static_cast<double>(i + 1)); LUA->PushString(catalog->packages[i].c_str()); LUA->RawSet(-3);
  }
  LUA->RawSet(-3);
  raw_set(LUA, GarrysMod::Lua::SPECIAL_GLOB, kApi);
  const nl::client::prelude::VerifiedScope verified;
  const bool ok = client->RunStringEx("@nativeloader/verified-client-bootstrap", "", kClientBootstrap.data(), true, false, true, true);
  LUA->PushNil();
  raw_set(LUA, GarrysMod::Lua::SPECIAL_GLOB, kApi);
  if (!ok) { status = "verified client bootstrap failed"; done(LUA); }
  return 0;
}
LUA_FUNCTION_STATIC(Poll) {
  if (LUA != menu || !catalog || !shared || !gate.due(GetTickCount64())) return 0;
  client = shared->GetLuaInterface(GarrysMod::Lua::State::CLIENT);
  if (!client) return 0;
  const int top = client->Top();
  client->PushCFunction(InitializeClient);
  if (client->PCall(0, 0, 0) != 0) status = "verified client bootstrap step failed";
  client->Pop(client->Top() - top);
  return 0;
}
std::filesystem::path module_path(HMODULE module) {
  std::wstring buffer(32768, L'\0');
  const auto size = GetModuleFileNameW(module, buffer.data(), static_cast<DWORD>(buffer.size()));
  if (!size || size >= buffer.size()) throw std::runtime_error("Cannot resolve RTX client module path");
  buffer.resize(size);
  return std::filesystem::path(buffer).lexically_normal();
}
bool same_path(const std::filesystem::path& a, const std::filesystem::path& b) {
  const auto x = a.lexically_normal().wstring(), y = b.lexically_normal().wstring();
  return CompareStringOrdinal(x.c_str(), static_cast<int>(x.size()), y.c_str(), static_cast<int>(y.size()), TRUE) == CSTR_EQUAL;
}
ILuaShared* lua_shared() {
  const auto library = GetModuleHandleW(L"lua_shared.dll");
  using Factory = void* (__cdecl*)(const char*, int*);
  const auto factory = library ? reinterpret_cast<Factory>(GetProcAddress(library, "CreateInterface")) : nullptr;
  return factory ? static_cast<ILuaShared*>(factory(GMOD_LUASHARED_INTERFACE, nullptr)) : nullptr;
}
// The engine's own menu state. MENU_DLL alone is not enough: any realm's Lua can set that global, and a server
// realm (a listen server's add-ons) that required this module would take over `menu` and, when it closed, the
// catalog with it (R24 review).
bool is_menu_state(ILuaBase* lua) {
  auto* found = lua_shared();
  auto* state = found ? found->GetLuaInterface(GarrysMod::Lua::State::MENU) : nullptr;
  return state && static_cast<ILuaBase*>(state) == lua;
}
bool is_server_state(ILuaBase* lua) {
  auto* found = lua_shared();
  auto* state = found ? found->GetLuaInterface(GarrysMod::Lua::State::SERVER) : nullptr;
  return state && static_cast<ILuaBase*>(state) == lua;
}
LUA_FUNCTION_STATIC(ReviewLoaderUpdate) {
  if (LUA->Top()==0 && catalog && LUA==menu && is_menu_state(LUA)) {
    if (auto request=nl::client::update_request(verified_root)) request();
  }
  return 0;
}
// ADR 0323: the player's explicit check, which also asks GitHub's release.
LUA_FUNCTION_STATIC(CheckLoaderUpdate) {
  if (LUA->Top()==0 && catalog && LUA==menu && is_menu_state(LUA)) {
    if (auto request=nl::client::update_request(verified_root, true)) request();
  }
  return 0;
}
// ADR 0206: the game folder of a Garry's Mod client that loaded this module from its deployed path, or nullopt and why.
// A dedicated server (srcds.exe) or another folder's game is not one.
std::optional<std::filesystem::path> client_root(std::string& why) {
  try {
    HMODULE self = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(&server), &self)) throw std::runtime_error("cannot identify the RTX client module");
    const auto file = module_path(self);
    auto root = file;
    for (unsigned i = 0; i < 4; ++i) root = root.parent_path();
    if (!same_path(file, nl::fs::join(root, nl::client::kModule))) throw std::runtime_error("the RTX client module is outside its deployed path");
    // The 64-bit game of either layout (ADR 0308): bin/win64/gmod.exe, or gmod_win64.exe in the game folder.
    if (nl::game::layout_of_image(root, module_path(nullptr).wstring()) == nl::game::Layout::none)
      throw std::runtime_error("this is not the Garry's Mod of the module's folder");
    return root;
  } catch (const std::exception& error) {
    why = error.what();
    return std::nullopt;
  }
}
std::string utc_stamp();
// NativeLoaderLeftovers.Check(): true when RTX a removed loader left is to be removed from this game (leftovers.h),
// else false and why. Reads only.
LUA_FUNCTION_STATIC(LeftoversCheck) {
  std::string why = "unavailable in this realm";
  if (LUA == server) {
    why.clear();
    if (const auto root = client_root(why)) why = nl::client::leftovers_refusal(*root);
  }
  LUA->PushBool(why.empty());
  LUA->PushString(why.c_str());
  return 2;
}
// NativeLoaderLeftovers.Remove(): removes it (nl::client::remove_leftovers) and returns what happened as a table:
// outcome, deleted, restored, former, aside, former_folder, aside_folder, error, notes = {text...} and
// restore = {{name, value}...}, the console settings for the caller to put back.
LUA_FUNCTION_STATIC(LeftoversRemove) {
  nl::client::Removed result;
  if (LUA != server) {
    result.outcome = "not needed";
    result.error = "unavailable in this realm";
  } else if (const auto root = client_root(result.error)) {
    try {
      result = nl::client::remove_leftovers(*root, utc_stamp(), GetCurrentProcessId());
    } catch (const std::exception& error) {
      result.outcome = "refused";
      result.error = error.what();
    }
  } else {
    result.outcome = "not needed";
  }
  LUA->CreateTable();
  LUA->PushString(result.outcome.c_str()); LUA->SetField(-2, "outcome");
  LUA->PushNumber(static_cast<double>(result.deleted)); LUA->SetField(-2, "deleted");
  LUA->PushNumber(static_cast<double>(result.restored)); LUA->SetField(-2, "restored");
  LUA->PushNumber(static_cast<double>(result.former)); LUA->SetField(-2, "former");
  LUA->PushNumber(static_cast<double>(result.aside)); LUA->SetField(-2, "aside");
  LUA->PushString(result.former_folder.c_str()); LUA->SetField(-2, "former_folder");
  LUA->PushString(result.aside_folder.c_str()); LUA->SetField(-2, "aside_folder");
  LUA->PushString(result.error.c_str()); LUA->SetField(-2, "error");
  LUA->CreateTable();
  for (std::size_t i = 0; i < result.notes.size(); ++i) {
    LUA->PushNumber(static_cast<double>(i + 1)); LUA->PushString(result.notes[i].c_str()); LUA->RawSet(-3);
  }
  LUA->SetField(-2, "notes");
  LUA->CreateTable();
  for (std::size_t i = 0; i < result.restore.size(); ++i) {
    LUA->PushNumber(static_cast<double>(i + 1));
    LUA->CreateTable();
    LUA->PushNumber(1); LUA->PushString(result.restore[i].first.c_str()); LUA->RawSet(-3);
    LUA->PushNumber(2); LUA->PushString(result.restore[i].second.c_str()); LUA->RawSet(-3);
    LUA->RawSet(-3);
  }
  LUA->SetField(-2, "restore");
  return 1;
}
// The server realm's part: NativeLoaderLeftovers, set raw (add-ons' Lua may have set metamethods on _G).
void expose_leftovers(ILuaBase* lua) {
  server = lua;
  lua->CreateTable();
  lua->PushString("Check"); lua->PushCFunction(LeftoversCheck); lua->RawSet(-3);
  lua->PushString("Remove"); lua->PushCFunction(LeftoversRemove); lua->RawSet(-3);
  raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, "NativeLoaderLeftovers");
}
std::string utc_stamp() {
  SYSTEMTIME now{};
  GetSystemTime(&now);
  char stamp[32];
  std::snprintf(stamp, sizeof stamp, "%04u%02u%02uT%02u%02u%02uZ", now.wYear, now.wMonth, now.wDay, now.wHour,
                now.wMinute, now.wSecond);
  return stamp;
}
// ADR 0188: in a verified RTX start, the files the RTX package displaced at its add-on and lua/bin paths go to
// native-loader/backup/former-rtx, so that uninstalling the package does not put an earlier RTX installation back.
// Never stops the module: what it did or left is added to the status line.
std::string archive_former_rtx(const std::filesystem::path& root, const nl::journal::Journal& journal) {
  try {
    const auto result = nl::client::archive_former_rtx(root, journal, utc_stamp());
    std::string text;
    if (result.moved) text += "; former RTX files kept at " + result.folder + ": " + std::to_string(result.moved);
    if (!result.notes.empty()) {
      text += "; former RTX files left: " + std::to_string(result.notes.size()) + " (" + result.notes.front() + ")";
    }
    return text;
  } catch (const std::exception& error) {
    return std::string("; former RTX files not archived: ") + error.what();
  }
}
// ADR 0188: when the menu state closes with the game and no client realm is left, the RTX package's adopted former
// files (an earlier copy of its own add-on and lua/bin files, which the loader never deletes) go to
// native-loader/backup/former-rtx as well; the next start places the package's own copies, which an uninstall
// removes. Only for the game folder verified at the start; never throws.
void release_adopted_files() noexcept {
  try {
    if (!catalog || verified_root.empty()) return;
    if (shared && shared->GetLuaInterface(GarrysMod::Lua::State::CLIENT)) return;  // a game may still read them
    if (nl::client::another_game_running(verified_root)) return;                   // -multirun: so may another
    const auto journal = nl::journal::load(verified_root);
    if (!journal || !journal->current || journal->pending) return;
    nl::client::release_adopted(verified_root, *journal, utc_stamp() + "-adopted");
  } catch (...) {
  }
}
void hook(ILuaBase* lua, bool add) {
  const int top = lua->Top();
  lua->GetField(GarrysMod::Lua::INDEX_GLOBAL, "hook");
  lua->GetField(-1, add ? "Add" : "Remove");
  lua->PushString("Think"); lua->PushString(kHook);
  if (add) lua->PushCFunction(Poll);
  const int result = lua->PCall(add ? 3 : 2, 0, 0);
  lua->Pop(lua->Top() - top);
  if (result != 0) throw std::runtime_error("Menu Think hook is unavailable");
}
}

GMOD_MODULE_OPEN() {
  if (!boolean(LUA, "MENU_DLL") || !is_menu_state(LUA)) {
    // ADR 0206: in the engine's server state (a local game), only the clean-up of RTX a removed loader left.
    if (is_server_state(LUA)) expose_leftovers(LUA);
    return 0;
  }
  if (menu == LUA && catalog) return 0;
  try {
    HMODULE self = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          reinterpret_cast<LPCWSTR>(&catalog), &self)) throw std::runtime_error("Cannot identify RTX client bootstrap");
    const auto file = module_path(self);
    auto root = file;
    for (unsigned i = 0; i < 4; ++i) root = root.parent_path();
    if (!same_path(file, nl::fs::join(root, nl::client::kModule))) throw std::runtime_error("RTX bootstrap is outside its deployed path");
    const auto journal = nl::journal::load(root);
    if (!journal || !journal->current || journal->pending) throw std::runtime_error("There is no committed RTX deployment");
    auto snapshot = nl::client::prepare(root, nl::config::load(root), *journal->current);
    const auto runtime = GetModuleHandleW(L"d3d9.dll");
    if (!runtime || !same_path(module_path(runtime), nl::fs::join(root, snapshot.runtime)))
      throw std::runtime_error("The owned RTX runtime is not active");
    snapshot.signed_render_recipes = nl::client::signed_render_session(root);
    shared = lua_shared();
    if (!shared) throw std::runtime_error("The Lua shared interface is unavailable");
    // The owned environments keep api.read and the other callbacks reachable for the client
    // realm's lifetime, longer than the menu's require reference: never unload this code.
    HMODULE pinned = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                            reinterpret_cast<LPCWSTR>(&catalog), &pinned)) throw std::runtime_error("Cannot keep the RTX client bootstrap loaded");
    catalog = std::move(snapshot);
    owned_convars.clear();
    owned_paths.emplace(*journal->current, catalog->packages);
    menu = LUA;
    // Optional: without the observer (a lua_shared.dll that cannot be read, say) nothing is filtered and the rest of
    // the module works as before (review of 2026-12-06).
    try { install_origin_trace(); } catch (...) { uninstall_origin_trace(); }
    nl::client::prelude::set_origin_interceptor(&intercept_origin_fixture);
    nl::client::prelude::set_hosted_check(&hosts_server_realm);
    verified_root = root;
    rtx_item = workshop_item(*journal->current);
    footprints = nl::client::package_footprints(*journal->current);
    listed_by_us = false;
    status = "verified; waiting for the client realm";
    // ADR 0336: the other verified packages whose Lua joins the RTX package's in a server's client realm.
    status += "; other packages " + std::to_string(catalog->packages.size());
    if (!catalog->skipped.empty()) status += " (" + std::to_string(catalog->skipped.size()) + " left out)";
    status += archive_former_rtx(root, *journal);
    hook(LUA, true);
    status += "; menu scripts " + std::to_string(run_menu_scripts(LUA));
    status += install_prelude();
  } catch (const std::exception& error) {
    uninstall_origin_trace();
    nl::client::prelude::set_origin_interceptor(nullptr);
    nl::client::prelude::set_hosted_check(nullptr);
    status = error.what(); catalog.reset(); owned_paths.reset(); shared = nullptr; menu = nullptr;
  }
  LUA->CreateTable(); LUA->PushCFunction(Status); LUA->SetField(-2, "Status");
  if (catalog && menu==LUA && nl::client::update_request(verified_root)) {
    LUA->PushCFunction(ReviewLoaderUpdate); LUA->SetField(-2,"ReviewUpdate");
  }
  if (catalog && menu==LUA && nl::client::update_request(verified_root, true)) {
    LUA->PushCFunction(CheckLoaderUpdate); LUA->SetField(-2,"CheckUpdate");
  }
  LUA->SetField(GarrysMod::Lua::INDEX_GLOBAL, "NativeLoaderRTXClient");
  LUA->GetField(GarrysMod::Lua::INDEX_GLOBAL, "MsgN");
  if (LUA->IsType(-1, Type::Function)) {
    LUA->PushString(("[NativeLoader RTX menu] " + status).c_str());
    if (LUA->PCall(1, 0, 0) != 0) LUA->Pop();
  } else LUA->Pop();
  return 0;
}
GMOD_MODULE_CLOSE() {
  if (server == LUA) server = nullptr;
  if (menu == LUA) {
    try { hook(LUA, false); } catch (...) { }
    nl::client::prelude::set_origin_interceptor(nullptr);
    nl::client::prelude::set_hosted_check(nullptr);
    server_view_state = nullptr; server_view_ref = -1; server_view_finish_ref = -1; server_view_refresh_ref = -1;
    server_view_env_ref = -1; reviewed_core_seen = false; reviewed_hook_seen = false;
    disconnected_view_state = nullptr; bypassed_view_state = nullptr;
    nl::client::prelude::clear_client_state();
    release_adopted_files();
    menu = nullptr; client = nullptr; shared = nullptr; catalog.reset(); verified_root.clear(); rtx_item.clear();
    owned_paths.reset();
    owned_convars.clear();
    server_key_names.clear();
    footprints.clear();
  }
  return 0;
}
