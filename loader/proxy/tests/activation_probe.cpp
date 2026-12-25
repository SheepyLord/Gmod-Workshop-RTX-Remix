#include "activation_probe.h"
#include "host_logic.h"
#include "nl/activate.h"
#include "nl/cmdline.h"
#include "nl/json.h"
#include "nl/fs.h"
#include "nl/sha256.h"
#include <winternl.h>
#include <intrin.h>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <string>

namespace {
std::string utf8(std::wstring_view text) { return nl::fs::utf8(std::filesystem::path(text)); }
std::string module_path(HMODULE module) {
  if (!module) return {};
  wchar_t buffer[32768]{};
  const auto length = GetModuleFileNameW(module, buffer, 32768);
  return length && length < 32768 ? utf8({buffer, length}) : std::string{};
}
std::wstring from_ansi(const char* text) {
  const int size = MultiByteToWideChar(CP_ACP, 0, text, -1, nullptr, 0);
  if (size <= 1) return {};
  std::wstring wide(static_cast<std::size_t>(size), L'\0');
  MultiByteToWideChar(CP_ACP, 0, text, -1, wide.data(), size);
  wide.resize(static_cast<std::size_t>(size) - 1);
  return wide;
}
DWORD probe_call(FARPROC address, int* value) noexcept {
  __try { *value = reinterpret_cast<int (*)()>(address)(); return 0; }
  __except (EXCEPTION_EXECUTE_HANDLER) { return GetExceptionCode(); }
}

// The synthetic layer is the delay dependency that probe_call just loaded. Keep this short-lived
// host alive until its own asynchronous session writer has observed it, as in session_probe.cpp.
void await_layer(const std::filesystem::path& root) {
  if (!GetEnvironmentVariableW(L"NL_M4_AWAIT_LAYER", nullptr, 0)) return;
  const auto deadline = GetTickCount64() + 10000;
  while (GetTickCount64() < deadline) {
    try {
      const auto report = nl::json::parse(nl::fs::read_file(root / "garrysmod/data/native-loader/session.json", 1 << 20));
      const auto* pid = report.find("process_id");
      const auto* layer = report.find("reshade");
      const auto* mapped = layer ? layer->find("layer_dll_mapped") : nullptr;
      if (pid && pid->as_int() == GetCurrentProcessId() && mapped && mapped->as_bool()) return;
    } catch (...) {}  // Not published yet. The Python test checks the final report.
    Sleep(10);
  }
}

// Both layouts can have a system winmm loaded as well. Accept only the already loaded
// bootstrap at the game's exact path, with both exports implemented by that same image.
FARPROC owned_export(HMODULE module, const char* name) {
  const auto address = module ? GetProcAddress(module, name) : nullptr;
  HMODULE owner{};
  return address && GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                      reinterpret_cast<LPCWSTR>(address), &owner) && owner == module ? address : nullptr;
}

std::string enhancement_probe(const std::filesystem::path& root, HMODULE runtime) {
  wchar_t mode[8]{};
  if (!GetEnvironmentVariableW(L"NL_M4_MOUNTS", mode, 8)) return "null";
  if (mode[0] == L'2') {
    // The harness replaces its scratch archive after startup but before any host read.
    std::ofstream(root / "mount-ready").put('1');
    const auto deadline = GetTickCount64() + 60000;
    while (!std::filesystem::exists(root / "mount-replaced")) {
      if (GetTickCount64() >= deadline) return "null";
      Sleep(10);
    }
  }
  using Packed = std::uint32_t(WINAPI*)(const char*, std::uint32_t, std::uint64_t, std::uint64_t, void*, std::uint32_t);
  using Dds = std::uint32_t(WINAPI*)(const char*, std::uint32_t, std::uint64_t, void*, std::uint32_t, std::uint64_t*, char*);
  HMODULE proxy{};
  const auto file = root / "bin/win64/winmm.dll";
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, file.c_str(), &proxy)) return "null";
  const auto packet = reinterpret_cast<Packed>(owned_export(proxy, "NativeLoaderReadPackedV1"));
  const auto dds = reinterpret_cast<Dds>(owned_export(proxy, "NativeLoaderReadDdsV1"));
  const auto registrations = reinterpret_cast<int(*)()>(owned_export(runtime, "nl_m4_registrations"));
  if (!packet || !dds) return "null";
  const auto key = nl::sha256::of("packet");
  constexpr char path[] = "rtx-remix/mods/m4_test/sample.dds";
  constexpr std::uint32_t length = sizeof(path) - 1;
  std::uint64_t size{};
  char stamp[65]{}, pixel[5]{}, part[5]{};
  const auto packet_probe = packet(key.c_str(), 64, 6, 0, nullptr, 0);
  const auto dds_probe = dds(path, length, 0, nullptr, 0, &size, stamp);
  const auto packet_read = packet(key.c_str(), 64, 6, 1, part, 4);
  const auto dds_read = dds(path, length, 128, pixel, 4, nullptr, nullptr);
  char invalid[4]{};
  const bool refused = !packet(key.c_str(), 64, 7, 0, nullptr, 0) && !packet(key.c_str(), 64, 6, 3, invalid, 4) &&
                       !dds(path, length - 1, 0, nullptr, 0, nullptr, nullptr) &&
                       !dds(path, length, 129, invalid, 4, nullptr, nullptr);
  stamp[64] = '\0';
  return "{\"proxy\":" + nl::json::quote(module_path(proxy)) +
         ",\"registered\":" + std::to_string(registrations ? registrations() : 0) +
         ",\"packet_probe\":" + std::to_string(packet_probe) + ",\"packet_read\":" + std::to_string(packet_read) +
         ",\"part\":" + nl::json::quote(part) + ",\"dds_probe\":" + std::to_string(dds_probe) +
         ",\"dds_read\":" + std::to_string(dds_read) + ",\"pixel\":" + nl::json::quote(pixel) +
         ",\"size\":" + std::to_string(size) + ",\"digest\":" + nl::json::quote(stamp) +
         ",\"refused\":" + (refused ? "true" : "false") + "}";
}

// Test-only EXE TLS callback: runs after DLL attach but before the patched EXE entry point.
// It makes a descriptor invalid so the bootstrap must report fallback options and undo environment.
void NTAPI invalid_command_line(PVOID, DWORD reason, PVOID) {
  if (reason != DLL_PROCESS_ATTACH) return;
  SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX);
  wchar_t value[2]{};
  if (GetEnvironmentVariableW(L"NL_M4_BAD_CMDLINE", value, 2) != 1 || value[0] != L'1') return;
  const auto kernelbase = GetModuleHandleW(L"kernelbase.dll");
  auto* slot = nl::cmdline::cached_pointer_slot(reinterpret_cast<const void*>(GetProcAddress(kernelbase, "GetCommandLineW")));
  if (!slot) return;
  auto* record = reinterpret_cast<nl::cmdline::StringRecord*>(reinterpret_cast<unsigned char*>(slot) - 8);
  DWORD previous{};
  if (!VirtualProtect(record, sizeof(*record), PAGE_READWRITE, &previous)) return;
  record->maximum_length ^= 2;
  DWORD ignored{};
  VirtualProtect(record, sizeof(*record), previous, &ignored);
}
}  // namespace

#pragma section(".CRT$XLB", long, read)
extern "C" __declspec(allocate(".CRT$XLB")) PIMAGE_TLS_CALLBACK nl_m4_tls_callback = invalid_command_line;
#pragma comment(linker, "/INCLUDE:_tls_used")
#pragma comment(linker, "/INCLUDE:nl_m4_tls_callback")

int activation_probe(const wchar_t* output, const FILETIME& entered_main) {
  SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX);
  const bool preloaded = GetModuleHandleW(L"d3d9.dll") != nullptr;
  const auto vulkan = module_path(GetModuleHandleW(L"vulkan-1.dll"));
  const auto game_root = std::filesystem::path(output).parent_path();
  const bool status_at_main = GetFileAttributesW((game_root / L"garrysmod/data/native-loader/status.json").c_str()) != INVALID_FILE_ATTRIBUTES;
  wchar_t dll_directory[32768]{};
  GetDllDirectoryW(32768, dll_directory);
  const std::wstring command_w = GetCommandLineW();
  const std::string command_a = GetCommandLineA();
  const auto* peb = reinterpret_cast<PEB*>(__readgsqword(0x60));
  const std::wstring command_peb = peb->ProcessParameters->CommandLine.Buffer;
  const int ansi_size = WideCharToMultiByte(CP_ACP, 0, command_w.data(), static_cast<int>(command_w.size()), nullptr, 0, nullptr, nullptr);
  std::string expected_a(static_cast<std::size_t>(ansi_size), '\0');
  WideCharToMultiByte(CP_ACP, 0, command_w.data(), static_cast<int>(command_w.size()), expected_a.data(), ansi_size, nullptr, nullptr);
  const HMODULE runtime = LoadLibraryW(L"d3d9.dll");
  const auto entry = runtime ? GetProcAddress(runtime, "nl_m4_probe") : nullptr;
  int value{};
  const DWORD delay_error = entry ? probe_call(entry, &value) : 0;
  std::string text = "{\"process_id\":" + std::to_string(GetCurrentProcessId()) +
      ",\"host_main_filetime\":" + std::to_string((static_cast<unsigned long long>(entered_main.dwHighDateTime) << 32) | entered_main.dwLowDateTime) +
      ",\"preloaded\":" + (preloaded ? "true" : "false") + ",\"status_at_main\":" + (status_at_main ? "true" : "false") +
      ",\"runtime_path\":" + nl::json::quote(module_path(runtime)) + ",\"fake_probe\":" + std::to_string(value) +
      ",\"vulkan_path\":" + nl::json::quote(vulkan) +
      ",\"enhancements\":" + enhancement_probe(game_root, runtime) +
      ",\"delay_error\":" + std::to_string(delay_error) +
      ",\"static_dependency\":" + nl::json::quote(module_path(GetModuleHandleW(L"nl_m4_static.dll"))) +
      ",\"delay_dependency\":" + nl::json::quote(module_path(GetModuleHandleW(L"nl_m4_delay.dll"))) +
      ",\"dll_directory\":" + nl::json::quote(utf8(dll_directory)) +
      ",\"command_line_w\":" + nl::json::quote(utf8(command_w)) +
      ",\"command_line_peb\":" + nl::json::quote(utf8(command_peb)) +
      // The main branches' stand-in only (ADR 0308): what LauncherMain was given, and whether that is the
      // end of the ANSI command line as it is now, the loader's added arguments included.
      ",\"winmain_arguments\":" + (g_host_winmain_arguments ? nl::json::quote(utf8(from_ansi(g_host_winmain_arguments))) : "null") +
      ",\"winmain_arguments_current\":" + (g_host_winmain_arguments && command_a.size() >= std::strlen(g_host_winmain_arguments) &&
          command_a.compare(command_a.size() - std::strlen(g_host_winmain_arguments), std::string::npos, g_host_winmain_arguments) == 0
          ? "true" : "false") +
      ",\"ansi_matches_wide\":" + (command_a == expected_a ? "true" : "false") + ",\"environment\":{";
  bool first = true;
  for (const char* name : {"DXVK_RTX_CONFIG_FILE", "DXVK_CONFIG_FILE", "RTX_TEST", "RTX_NL_GMA_MOUNTS", "DXVK_LOG_LEVEL", "DXVK_AFTERMATH_DUMP_PATH",
                           "VK_LAYER_PATH", "VK_ADD_LAYER_PATH", "VK_INSTANCE_LAYERS", "RESHADE_BASE_PATH_OVERRIDE",
                           "DISABLE_VK_LAYER_reshade_1"}) {
    if (!first) text += ',';
    first = false;
    const auto environment = nl::activate::environment_value(name);
    text += nl::json::quote(name) + ':' + (environment ? nl::json::quote(*environment) : "null");
  }
  text += "}}\n";
  std::ofstream file(std::filesystem::path(output), std::ios::binary);
  file << text;
  file.close();
  await_layer(game_root);
  if (runtime) FreeLibrary(runtime);
  return file ? 0 : 12;
}
