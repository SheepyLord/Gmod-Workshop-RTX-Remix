#pragma once
// ADR 0246: the companion's client prelude. The engine starts each client realm's Lua with
// ILuaInterface::FindAndRunScript("includes/init.lua", ...) (client.dll), before any other Lua runs there; on a remote
// server even that file is the server's copy. Hooked once per process in the vtable every Lua state shares, that call
// first hands the realm to a runner (the module runs the companion's verified prelude scripts), then goes on as before.
// No Garry's Mod header is needed here: a state is the engine's ILuaInterface, passed through as it is.
#include <cstddef>
#include <cstdint>
#include <optional>
#include <span>
#include <string>
#include <string_view>

namespace nl::client::prelude {
// The companion's prelude scripts in the catalog: direct children of this folder, run in name order.
inline constexpr std::string_view kScripts = "nativeloader/nativeloader/prelude/";
// The first script the engine runs in a realm.
inline constexpr std::string_view kInit = "includes/init.lua";
// ILuaInterface's vtable slots in Garry's Mod x64, in the vendored header's order (third_party/gmod): IsClient,
// FindAndRunScript (client.dll calls [vtable+0x308] with "includes/init.lua") and RunStringEx. The tests check them
// against the header.
inline constexpr std::size_t kIsClientSlot = 76;
inline constexpr std::size_t kFindAndRunScriptSlot = 97;
inline constexpr std::size_t kRunStringExSlot = 111;
// The raw global set in the realm while its prelude runs, so a script knows the module ran it.
inline constexpr const char* kMarker = "__NATIVELOADER_CLIENT_PRELUDE";

// Called with the state whose includes/init.lua is about to run, any realm's; true when it ran the prelude there.
// It must not throw.
using Runner = bool (*)(void* state) noexcept;

// The native module marks calls that execute bytes from its verified package catalog. The engine's other top-level
// client RunStringEx calls are external to that catalog. This is an execution label, not a claim that every external
// call is server-owned: a normal local add-on may use the same entry point.
enum class Origin { none, verified_package, external_client, unattributed, server_file, server_luacmd, local_file };
class VerifiedScope {
 public:
  VerifiedScope() noexcept;
  ~VerifiedScope();
  VerifiedScope(const VerifiedScope&) = delete;
  VerifiedScope& operator=(const VerifiedScope&) = delete;
};
// The opposite, for a call of the module's that may reach server Lua (the server view's refresh): nothing run inside
// it inherits the verified label or the running chunk's origin (review of 2026-12-06).
class UnverifiedScope {
 public:
  UnverifiedScope() noexcept;
  ~UnverifiedScope();
  UnverifiedScope(const UnverifiedScope&) = delete;
  UnverifiedScope& operator=(const UnverifiedScope&) = delete;
 private:
  unsigned depth_;
  Origin origin_;
};
Origin current_origin() noexcept;
// Record the exact file object returned by lua_shared before RunStringEx executes it.
// Only checked lua_shared.dll builds may use their observed caller offsets.
void record_loaded_file(bool from_datatable, std::string_view returned_name, std::string_view sha256) noexcept;
struct VirtualFileObservation {
  std::uint64_t sequence = 0;
  bool server_datatable = false;
};
std::optional<std::string> virtual_lua_path(std::string_view loaded_name) noexcept;
VirtualFileObservation observed_virtual_file(std::string_view virtual_path) noexcept;
void enable_known_origin_build(std::uint32_t file_caller_rva, std::uint32_t luacmd_caller_rva) noexcept;
// A call from the checked lua_shared.dll's code that is not an authenticated file or inbound
// LuaCmd must be rejected in remote games. Startup is the one exact engine-owned exception.
Origin classify_transport_route(std::uint32_t caller_rva, std::uint32_t luacmd_caller_rva,
                                std::string_view filename,
                                std::string_view source_sha256) noexcept;
Origin classify_file_record(bool from_datatable, std::string_view returned_name, std::string_view returned_hash,
                            std::string_view run_name, std::string_view run_hash) noexcept;
using OriginInterceptor = std::optional<bool> (*)(void* state, const char* filename, const char* path,
                                                  const char* source, bool run, bool print_errors,
                                                  bool dont_push_errors, bool no_returns, Origin origin) noexcept;
void set_origin_interceptor(OriginInterceptor interceptor) noexcept;
// True while this process hosts the game's server realm (single-player, a listen host). Then no client Lua is
// filtered, so none is hashed or classified either: the server view's work stays out of those games (ADR 0363).
using HostedCheck = bool (*)() noexcept;
void set_hosted_check(HostedCheck check) noexcept;
// Execute the checked call through the original RunStringEx while keeping the current origin
// for its nested file loads. Used only for an exact reviewed transport bootstrap.
std::optional<bool> run_original(void* state, const char* filename, const char* path, const char* source,
                                 bool run, bool print_errors, bool dont_push_errors, bool no_returns) noexcept;

// Whether a FindAndRunScript call starts a realm: the engine runs includes/init.lua.
bool starts_realm(const char* filename, bool run) noexcept;
// Whether a catalog key is a prelude script: a direct child of kScripts ending in .lua.
bool is_prelude_script(std::string_view key) noexcept;

// Whether `code`, mapped at `code_address`, loads `string_address` as the file name (`lea rdx, [rip+disp32]`) and then,
// within 64 bytes, calls the FindAndRunScript slot (`call qword ptr [reg+0x308]`): how client.dll starts a realm.
bool calls_through_slot(std::span<const unsigned char> code, std::uintptr_t code_address,
                        std::uintptr_t string_address) noexcept;
// Only where sure, for the engine's side: the loaded module `client` (client.dll) holds "includes/init.lua" in its data
// and calls the FindAndRunScript slot with it from its code (calls_through_slot), so the slot hooked is the one that
// starts a realm in this build. Returns an empty string, or why not.
std::string confirm_engine_call(const void* client) noexcept;

// Hooks FindAndRunScript in the vtable of `state` (any of the engine's Lua states: they share CLuaInterface's), once
// per process; later calls only replace the runner. Only where sure: the vtable must lie in `module`'s image outside
// its executable sections, and the IsClient, FindAndRunScript and RunStringEx slots must point into its executable
// sections. The caller confirms the engine's call first (confirm_engine_call). Returns an empty string, or why nothing
// was changed.
std::string install(const void* state, const void* module, Runner runner) noexcept;
// Observe top-level RunStringEx execution after the realm-start hook is installed. The hook only labels execution and
// passes the original arguments and answer through; it never evaluates, suppresses or rewrites source. It is an
// independent optional hook, so a failure leaves the verified prelude intact.
std::string install_origin_hook(const void* state, const void* module) noexcept;
bool origin_hook_installed() noexcept;
unsigned verified_run_count() noexcept;
unsigned external_run_count() noexcept;
// A client realm can end while the shared vtable remains hooked in the pinned module.
void clear_client_state() noexcept;
// Whether the hook is in place, and how many times the runner ran a prelude.
bool installed() noexcept;
unsigned runs() noexcept;
}
