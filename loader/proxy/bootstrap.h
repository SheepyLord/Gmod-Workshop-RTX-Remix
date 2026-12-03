#pragma once
#include <windows.h>
#include "activation.h"
#include "export_spec.h"

namespace nl::proxy {
inline constexpr DWORD kPathCapacity = 32768;
// Process state shared by the hook and the logger. The same for every proxy (winmm.dll, wsock32.dll): what
// differs between them, the export table and the system DLL's name, is reached through the pointers, which
// bootstrap.cpp sets from its generated exports.h before anything else.
struct BootstrapState {
  wchar_t exe[kPathCapacity]{};
  wchar_t module[kPathCapacity]{};
  wchar_t root[kPathCapacity]{};
  wchar_t system_dll[kPathCapacity]{};  // System32's copy of the DLL this proxy stands in for
  wchar_t log_path[kPathCapacity]{};
  Activation activation{};
  DWORD system_load_error{};
  std::size_t resolved_exports{};
  Proxy proxy{Proxy::winmm};            // which system DLL this build stands in for
  const wchar_t* system_name{L""};      // "winmm.dll" or "wsock32.dll"
  const ExportSpec* exports{};
  std::size_t export_count{};
  const bool* missing_exports{};        // export_count flags
  // Where start-up ran: "exe_entry_point" (the executable's entry point, winmm.dll) or "launcher_main"
  // (launcher.dll's LauncherMain, wsock32.dll). Empty until a hook is installed.
  const char* phase{""};
  // The file whose route this process took: "winmm.dll" (the entry route) or "wsock32.dll" (the launcher route,
  // which the forwarding wsock32.dll hands to winmm.dll from loader 1.0.5 on, ADR 0324). Null until a route is taken.
  const wchar_t* route_file{};
  // What the forwarding wsock32.dll reported when it handed over the launcher route; all 0 on the entry route.
  DWORD forwarder_resolved{};
  DWORD forwarder_total{};
  DWORD forwarder_load_error{};
};
extern BootstrapState g_bootstrap;
void startup_guarded() noexcept;
void emergency_log(const char* message, DWORD error) noexcept;
// Appends why a route that should have started the loader did not (ADR 0308). Never under the loader lock:
// bootstrap.cpp calls it from a thread, which Windows starts once the lock is free.
void refusal_log(const char* why) noexcept;
}  // namespace nl::proxy
