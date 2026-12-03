// bin\win64\wsock32.dll from loader 1.0.5 on (ADR 0324): a proxy of System32's wsock32.dll that holds none of the loader.
//
// Windows loads it into the game of Garry's Mod's default, prerelease and dev branches as launcher.dll's WSOCK32.dll
// import (ADR 0308), and on the x86-64 branch with the same launcher.dll. It forwards the 75 exports of System32's
// wsock32.dll, resolved here at load as the loader's winmm.dll resolves its own, and asks the loader's winmm.dll in
// its own folder to take the launcher route. Everything else is winmm.dll's: whether this process is the game, the off
// switches, the one start per process, the hook in LauncherMain, the log. Loader 1.0.4 built this file from the whole
// loader, and Windows Defender's cloud took that build for a trojan (2026-12-03); this one is small and plain.
//
// It runs in DllMain, under the loader lock, as the whole bootstrap always has: loading winmm.dll here is the same kind
// of load the proxies make of their System32 namesakes (bootstrap.cpp, resolve_exports), and winmm.dll's own imports
// are KERNEL32's alone.
#include "exports.h"  // generated/wsock32: the names, the ordinals, kSystemName
#include "handover.h"
#include <windows.h>
#include <cstddef>
#include <cstdint>

extern "C" {
// thunks.asm jumps through this table: one slot for each export, in kExports' order.
FARPROC nl_forward_table[nl::proxy::kExportCount]{};
}

namespace {
constexpr DWORD kCapacity = 32768;
// Static, not on the stack: DllMain's stack is the loading thread's.
wchar_t g_self[kCapacity];  // this file's full path
wchar_t g_path[kCapacity];  // System32's wsock32.dll, then the winmm.dll beside this file
DWORD g_resolved{};
DWORD g_system_error{};

// An export System32's file does not have answers 0, as the loader's proxies do.
INT_PTR WINAPI missing_export() noexcept { return 0; }

// `destination` = the first `length` characters of `folder` + `name`; false when it does not fit.
bool join(wchar_t* destination, const wchar_t* folder, std::size_t length, const wchar_t* name) noexcept {
  std::size_t size = 0;
  while (name[size]) ++size;
  if (length + size >= kCapacity) return false;
  for (std::size_t i = 0; i < length; ++i) destination[i] = folder[i];
  for (std::size_t i = 0; i < size; ++i) destination[length + i] = name[i];
  destination[length + size] = L'\0';
  return true;
}

// Fills the table from System32's wsock32.dll, by its full path: by its base name Windows would return this file.
void resolve() noexcept {
  for (auto& slot : nl_forward_table) slot = reinterpret_cast<FARPROC>(&missing_export);
  const UINT length = GetSystemDirectoryW(g_path, kCapacity);
  HMODULE system{};
  if (length && length < kCapacity && join(g_path, g_path, length, L"\\") && join(g_path, g_path, length + 1, nl::proxy::kSystemName))
    system = LoadLibraryW(g_path);
  if (!system) {
    g_system_error = GetLastError();
    if (!g_system_error) g_system_error = ERROR_MOD_NOT_FOUND;
    return;
  }
  for (std::size_t i = 0; i < nl::proxy::kExportCount; ++i) {
    const auto& spec = nl::proxy::kExports[i];
    if (const FARPROC address = GetProcAddress(system, spec.name ? spec.name : MAKEINTRESOURCEA(spec.ordinal))) {
      nl_forward_table[i] = address;
      ++g_resolved;
    }
  }
  // The reference lives as long as the process, like the static import it stands in for.
}

// True if the 64-bit image mapped at `base` names `wanted` among its exports. Every read is checked against the
// image's size; the caller guards against a mapping that is not what its headers say.
bool names_export(const unsigned char* base, const char* wanted) noexcept {
  const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
  if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 1024 * 1024) return false;
  const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
  if (nt->Signature != IMAGE_NT_SIGNATURE || nt->FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64 ||
      nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC ||
      nt->OptionalHeader.NumberOfRvaAndSizes <= IMAGE_DIRECTORY_ENTRY_EXPORT) return false;
  const DWORD image = nt->OptionalHeader.SizeOfImage;
  const auto& directory = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];
  if (!directory.VirtualAddress || directory.Size < sizeof(IMAGE_EXPORT_DIRECTORY) || directory.VirtualAddress >= image ||
      image - directory.VirtualAddress < directory.Size) return false;
  const auto* exports = reinterpret_cast<const IMAGE_EXPORT_DIRECTORY*>(base + directory.VirtualAddress);
  const DWORD count = exports->NumberOfNames;
  if (count > 65536 || !exports->AddressOfNames || exports->AddressOfNames >= image ||
      (image - exports->AddressOfNames) / sizeof(DWORD) < count) return false;
  const auto* names = reinterpret_cast<const DWORD*>(base + exports->AddressOfNames);
  std::size_t length = 0;
  while (wanted[length]) ++length;
  for (DWORD i = 0; i < count; ++i) {
    const DWORD at = names[i];
    if (!at || at >= image || image - at <= length) continue;
    const char* name = reinterpret_cast<const char*>(base + at);
    std::size_t same = 0;
    while (same < length && name[same] == wanted[same]) ++same;
    if (same == length && name[length] == '\0') return true;
  }
  return false;
}

// Whether the file at `path` exports the launcher route, read from a mapping of it as an image resource: none of its
// code runs and nothing it imports is loaded. A winmm.dll of another program, or of a loader before 1.0.5, is never
// started by this file.
bool offers_route(const wchar_t* path) noexcept {
  const HMODULE mapped = LoadLibraryExW(path, nullptr, LOAD_LIBRARY_AS_IMAGE_RESOURCE | LOAD_LIBRARY_AS_DATAFILE);
  if (!mapped) return false;
  // The handle of a resource mapping has its low bits set; the view starts at the handle without them.
  const auto* base = reinterpret_cast<const unsigned char*>(reinterpret_cast<std::uintptr_t>(mapped) & ~std::uintptr_t{3});
  bool offered = false;
  __try {
    offered = names_export(base, kNativeLoaderLauncherRoute);
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    offered = false;
  }
  FreeLibrary(mapped);
  return offered;
}

// Asks the loader's winmm.dll beside this file to take the launcher route.
void hand_over(HMODULE self) noexcept {
  const DWORD length = GetModuleFileNameW(self, g_self, kCapacity);
  if (!length || length >= kCapacity) return;
  std::size_t folder = length;  // the folder with its separator
  while (folder && g_self[folder - 1] != L'\\' && g_self[folder - 1] != L'/') --folder;
  if (!folder || !join(g_path, g_self, folder, L"winmm.dll")) return;
  // Loaded already where the game's executable imports it from this folder (the x86-64 branch's bin\win64\gmod.exe);
  // that winmm.dll then started the loader itself, and the route sees the process is taken.
  HMODULE winmm = GetModuleHandleW(g_path);
  bool loaded_here = false;
  if (!winmm) {
    if (!offers_route(g_path)) return;
    winmm = LoadLibraryW(g_path);
    if (!winmm) return;
    loaded_here = true;
  }
  const auto route = reinterpret_cast<NativeLoaderLauncherRouteFn>(GetProcAddress(winmm, kNativeLoaderLauncherRoute));
  const NativeLoaderHandover handover{sizeof(NativeLoaderHandover), g_self, g_resolved,
                                      static_cast<DWORD>(nl::proxy::kExportCount), g_system_error};
  // FALSE: this process is not the game, or an off switch is on, and winmm.dll kept nothing of the route.
  if ((!route || !route(&handover)) && loaded_here) FreeLibrary(winmm);
}
}  // namespace

BOOL WINAPI DllMain(HINSTANCE module, DWORD reason, LPVOID) {
  if (reason == DLL_PROCESS_ATTACH) {
    // The table first: anything that imports this file may call it once DllMain returns.
    resolve();
    hand_over(module);
  }
  return TRUE;
}
