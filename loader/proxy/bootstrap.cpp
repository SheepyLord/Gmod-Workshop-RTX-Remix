#include "bootstrap.h"
#include "observer.h"
#include "handover.h"
#include "exports.h"  // this proxy's generated table: generated/ (winmm.dll)
#include <winternl.h>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <cwchar>

extern "C" {
FARPROC nl_forward_table[nl::proxy::kExportCount]{};
}

namespace nl::proxy {
BootstrapState g_bootstrap;
namespace {
constexpr bool same(const wchar_t* a, const wchar_t* b) noexcept {
  while (*a && *a == *b) { ++a; ++b; }
  return *a == *b;
}
constexpr Proxy kProxy = same(kSystemName, L"wsock32.dll") ? Proxy::wsock32 : Proxy::winmm;
static_assert(kProxy == Proxy::wsock32 || same(kSystemName, L"winmm.dll"), "a proxy for an unknown system DLL");

constexpr SIZE_T kPatchSize = 14;
using EntryPoint = std::uintptr_t(WINAPI*)(void*);
using LauncherMain = int (*)(HINSTANCE, HINSTANCE, LPSTR, int);
unsigned char* g_entry{};
unsigned char g_saved_entry[kPatchSize]{};
bool g_missing_exports[kExportCount]{};

INT_PTR WINAPI missing_export() noexcept { return 0; }

bool append_path(wchar_t* destination, std::wstring_view base, std::wstring_view suffix) noexcept {
  if (base.size() + suffix.size() >= kPathCapacity) return false;
  std::memmove(destination, base.data(), base.size() * sizeof(wchar_t));
  std::memcpy(destination + base.size(), suffix.data(), suffix.size() * sizeof(wchar_t));
  destination[base.size() + suffix.size()] = L'\0';
  return true;
}

void resolve_exports() noexcept {
  for (auto& address : nl_forward_table) address = &missing_export;
  const UINT length = GetSystemDirectoryW(g_bootstrap.system_dll, kPathCapacity);
  HMODULE system{};
  if (length && length < kPathCapacity && append_path(g_bootstrap.system_dll, {g_bootstrap.system_dll, length}, L"\\") &&
      append_path(g_bootstrap.system_dll, g_bootstrap.system_dll, kSystemName)) {
    // Never load by base name: that would return this proxy and recurse.
    //
    // This runs in DllMain, under the loader lock, which Microsoft's DllMain guidance says not to load
    // libraries under: a DLL whose initialization waits for another thread that itself needs the lock
    // would deadlock. No such cycle can form here (R19, proxy F-08, kept by design). The loader lock is
    // re-entrant on this thread, so the load itself is legal; what matters is what the system DLL runs
    // while it loads.
    //
    // winmm.dll: its static imports are ntdll.dll and api-ms-win-* API sets only (kernelbase and the
    // UCRT, already initialized or initialized on this thread). WINMMBASE.dll, the multimedia API sets,
    // AudioSes.dll, the user32 sets and OLEAUT32.dll are delay-loaded: they load at a function's first
    // call, never in winmm's own DllMain. Read from the import tables of Windows 11 26100's winmm.dll
    // (docs/RESEARCH.md).
    //
    // wsock32.dll: its static imports are msvcrt.dll, WS2_32.dll and API sets, with no delay imports
    // (Windows 11 26300). 71 of its 75 exports are forwarders, 45 to ws2_32.dll and 26 to mswsock.dll, so
    // the lookups below load mswsock.dll too. Windows does the same under this lock when it binds an
    // import of such an export; the game brings ws2_32.dll and mswsock.dll in as soon as it opens a
    // socket.
    //
    // The forwarding table must be filled before any caller can reach an export, so it cannot wait
    // for the start-up hook.
    system = LoadLibraryW(g_bootstrap.system_dll);
  }
  if (!system) g_bootstrap.system_load_error = GetLastError();
  for (std::size_t i = 0; i < kExportCount; ++i) {
    const auto& spec = kExports[i];
    const auto address = system ? GetProcAddress(system, spec.name ? spec.name : MAKEINTRESOURCEA(spec.ordinal)) : nullptr;
    if (address) {
      nl_forward_table[i] = address;
      ++g_bootstrap.resolved_exports;
    } else {
      g_missing_exports[i] = true;
    }
  }
  if (g_bootstrap.resolved_exports != kExportCount) OutputDebugStringW(L"Native Loader: unresolved system exports use zero-return stubs.\n");
  // This reference lives for the process lifetime, like the static import it stands in for.
}

bool restore_entry() noexcept {
  DWORD old_protection{};
  if (!VirtualProtect(g_entry, kPatchSize, PAGE_EXECUTE_READWRITE, &old_protection)) {
    // The Windows debugger write path can recover if the protection call failed.
    SIZE_T written{};
    if (!WriteProcessMemory(GetCurrentProcess(), g_entry, g_saved_entry, kPatchSize, &written) || written != kPatchSize) return false;
    return FlushInstructionCache(GetCurrentProcess(), g_entry, kPatchSize) != FALSE;
  }
  std::memcpy(g_entry, g_saved_entry, kPatchSize);
  DWORD ignored{};
  const bool protected_again = VirtualProtect(g_entry, kPatchSize, old_protection, &ignored) != FALSE;
  const bool flushed = FlushInstructionCache(GetCurrentProcess(), g_entry, kPatchSize) != FALSE;
  // This helper is also used for rollback in DllMain, where file writes are forbidden.
  if (!protected_again) OutputDebugStringW(L"Native Loader: entry protection restore failed.\n");
  return flushed;
}

// Puts a 14-byte absolute jump to `hook` over the code at `entry`, whose bytes are kept for restore_entry.
// The caller has checked that those 14 bytes belong to the one function that starts there.
bool patch_entry(unsigned char* entry, const void* hook) noexcept {
  g_entry = entry;
  std::memcpy(g_saved_entry, g_entry, kPatchSize);
  unsigned char jump[kPatchSize] = {0xff, 0x25, 0, 0, 0, 0};
  const auto destination = reinterpret_cast<std::uintptr_t>(hook);
  std::memcpy(jump + 6, &destination, sizeof(destination));
  DWORD old_protection{};
  if (!VirtualProtect(g_entry, kPatchSize, PAGE_EXECUTE_READWRITE, &old_protection)) return false;
  std::memcpy(g_entry, jump, kPatchSize);
  DWORD ignored{};
  const bool protected_again = VirtualProtect(g_entry, kPatchSize, old_protection, &ignored) != FALSE;
  const bool flushed = FlushInstructionCache(GetCurrentProcess(), g_entry, kPatchSize) != FALSE;
  if (!protected_again || !flushed) {
    restore_entry();
    return false;
  }
  return true;
}

// The headers of a mapped 64-bit image, or null. Reads are the caller's to guard.
const IMAGE_NT_HEADERS64* image_headers(const unsigned char* base) noexcept {
  const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
  if (!base || dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 1024 * 1024) return nullptr;
  const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
  if (nt->Signature != IMAGE_NT_SIGNATURE || nt->FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64 ||
      nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return nullptr;
  return nt;
}

// --- A route that should have started the loader and could not ----------------------------------------------
//
// The game then runs as Steam ships it. DllMain and a loader notification hold the loader lock, under which
// nothing may write a file: the reason goes to a debugger at once and into the loader's log from a thread,
// which Windows lets run only once the lock is free. One note for a process.
const char* g_refusal{};

DWORD WINAPI refusal_thread(void*) noexcept {
  refusal_log(g_refusal);
  return 0;
}

void refuse(const char* why) noexcept {
  OutputDebugStringA("Native Loader: ");
  OutputDebugStringA(why);
  OutputDebugStringA("; the game runs without the loader.\n");
  if (g_refusal) return;
  g_refusal = why;
  if (const HANDLE thread = CreateThread(nullptr, 0, &refusal_thread, nullptr, 0, nullptr)) CloseHandle(thread);
}

std::uintptr_t WINAPI entry_hook(void* argument) noexcept {
  // Restore before running any loader work. Calling the patched entry would recurse.
  if (!restore_entry()) {
    emergency_log("cannot restore executable entry point", GetLastError());
    TerminateProcess(GetCurrentProcess(), ERROR_INVALID_ACCESS);
    return ERROR_INVALID_ACCESS;
  }
  startup_guarded();
  return reinterpret_cast<EntryPoint>(g_entry)(argument);
}

// Null when the hook is in; else why it is not.
const char* install_entry_hook() noexcept {
  // PE header reads and the tiny write are guarded, with no C++ unwinding here.
  __try {
    auto* base = reinterpret_cast<unsigned char*>(GetModuleHandleW(nullptr));
    const auto* nt = image_headers(base);
    if (!nt) return "the executable is not a 64-bit image";
    const DWORD rva = nt->OptionalHeader.AddressOfEntryPoint;
    if (!rva || rva >= nt->OptionalHeader.SizeOfImage || nt->OptionalHeader.SizeOfImage - rva < kPatchSize)
      return "the executable's entry point is not inside its image";
    if (!patch_entry(base + rva, &entry_hook)) return "the executable's entry point could not be written";
    g_bootstrap.phase = "exe_entry_point";
    return nullptr;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return "the executable's headers could not be read";
  }
}

// --- The main branches' start: launcher.dll's LauncherMain (ADR 0308) -------------------------------------
//
// <root>\gmod_win64.exe takes winmm.dll from System32, so no file in bin\win64 loads with it. It then loads
// <root>\bin\win64\launcher.dll with LOAD_WITH_ALTERED_SEARCH_PATH, and launcher.dll imports WSOCK32.dll by
// name: this DLL. Its DllMain therefore runs inside that LoadLibraryExA call, under the loader lock, with
// launcher.dll mapped and its own DllMain still to come. The executable's entry point ran long ago; what is
// still ahead is the call the executable makes next, launcher.dll's export LauncherMain, which is where the
// engine reads its command line (through tier0's GetCommandLineA) and from where it loads every engine DLL.

// What LauncherMain gets as its command line: WinMain's lpCmdLine, the process command line after the
// program's name. Start-up may have swapped the process command line for one with more arguments; the
// executable read its pointer before that. Garry's Mod's launcher ignores the argument, but a launcher
// that used it must see the same text GetCommandLineA() gives. The same steps as the C runtime's.
LPSTR launcher_arguments(LPSTR original) noexcept {
  char* p = GetCommandLineA();
  if (!p) return original;
  const auto byte = [](const char* at) noexcept { return static_cast<unsigned char>(*at); };
  bool quoted = false;
  while (byte(p) > ' ' || (byte(p) && quoted)) {
    if (*p == '"') quoted = !quoted;
    if (IsDBCSLeadByte(byte(p)) && p[1]) ++p;
    ++p;
  }
  while (byte(p) && byte(p) <= ' ') ++p;
  return p;
}

int launcher_hook(HINSTANCE instance, HINSTANCE previous, LPSTR command_line, int show) noexcept {
  // Restore before running any loader work. Calling the patched function would recurse.
  if (!restore_entry()) {
    emergency_log("cannot restore LauncherMain", GetLastError());
    TerminateProcess(GetCurrentProcess(), ERROR_INVALID_ACCESS);
    return ERROR_INVALID_ACCESS;
  }
  startup_guarded();
  return reinterpret_cast<LauncherMain>(g_entry)(instance, previous, launcher_arguments(command_line), show);
}

// True if `path` is the file `name` ("\\launcher.dll") in `folder` (this module's folder, <root>\bin\win64).
bool is_file_in(std::wstring_view path, std::wstring_view folder, std::wstring_view name) noexcept {
  return path.size() == folder.size() + name.size() && path_equal(path.substr(0, folder.size()), folder) &&
         path_equal(path.substr(folder.size()), name);
}

// The base of <root>\bin\win64\launcher.dll in this process, or null. While this DLL's DllMain runs as one
// of launcher.dll's imports, launcher.dll is mapped and listed but not initialized: GetModuleHandleW finds
// such a module, and the loader's own list, read under the loader lock this thread holds, is asked second.
unsigned char* find_launcher(std::wstring_view folder) noexcept {
  static wchar_t path[kPathCapacity];
  if (const HMODULE module = GetModuleHandleW(L"launcher.dll")) {
    const DWORD length = GetModuleFileNameW(module, path, kPathCapacity);
    if (length && length < kPathCapacity && is_file_in({path, length}, folder, L"\\launcher.dll")) return reinterpret_cast<unsigned char*>(module);
  }
  const auto* peb = NtCurrentTeb()->ProcessEnvironmentBlock;
  if (!peb || !peb->Ldr) return nullptr;
  const LIST_ENTRY* head = &peb->Ldr->InMemoryOrderModuleList;
  std::size_t walked = 0;
  for (const LIST_ENTRY* link = head->Flink; link && link != head && walked < 4096; link = link->Flink, ++walked) {
    const auto* entry = CONTAINING_RECORD(link, LDR_DATA_TABLE_ENTRY, InMemoryOrderLinks);
    const auto& name = entry->FullDllName;
    if (!name.Buffer || !name.Length) continue;
    if (is_file_in({name.Buffer, name.Length / sizeof(wchar_t)}, folder, L"\\launcher.dll")) return static_cast<unsigned char*>(entry->DllBase);
  }
  return nullptr;
}

// The address of a mapped image's export `wanted`, or 0 when it has none, forwards it elsewhere or its
// export table does not hold together. Read by hand: GetProcAddress may run pending DllMains first.
DWORD export_rva(const unsigned char* base, const IMAGE_NT_HEADERS64* nt, std::string_view wanted) noexcept {
  const DWORD image = nt->OptionalHeader.SizeOfImage;
  if (nt->OptionalHeader.NumberOfRvaAndSizes <= IMAGE_DIRECTORY_ENTRY_EXPORT) return 0;
  const auto& directory = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];
  if (!directory.VirtualAddress || directory.Size < sizeof(IMAGE_EXPORT_DIRECTORY) || directory.VirtualAddress >= image ||
      image - directory.VirtualAddress < directory.Size) return 0;
  const auto* exports = reinterpret_cast<const IMAGE_EXPORT_DIRECTORY*>(base + directory.VirtualAddress);
  const auto fits = [image](DWORD rva, std::uint64_t count, std::uint64_t size) noexcept {
    return rva && rva < image && count * size <= image - rva;
  };
  if (exports->NumberOfNames > 65536 || exports->NumberOfFunctions > 65536 ||
      !fits(exports->AddressOfNames, exports->NumberOfNames, sizeof(DWORD)) ||
      !fits(exports->AddressOfNameOrdinals, exports->NumberOfNames, sizeof(WORD)) ||
      !fits(exports->AddressOfFunctions, exports->NumberOfFunctions, sizeof(DWORD))) return 0;
  const auto* names = reinterpret_cast<const DWORD*>(base + exports->AddressOfNames);
  const auto* indices = reinterpret_cast<const WORD*>(base + exports->AddressOfNameOrdinals);
  const auto* functions = reinterpret_cast<const DWORD*>(base + exports->AddressOfFunctions);
  for (DWORD i = 0; i < exports->NumberOfNames; ++i) {
    if (!fits(names[i], wanted.size() + 1, 1)) continue;
    const char* name = reinterpret_cast<const char*>(base + names[i]);
    if (std::memcmp(name, wanted.data(), wanted.size()) != 0 || name[wanted.size()] != '\0') continue;
    if (indices[i] >= exports->NumberOfFunctions) return 0;
    const DWORD rva = functions[indices[i]];
    // An address inside the export directory is a forwarder's text, not code.
    if (rva >= directory.VirtualAddress && rva - directory.VirtualAddress < directory.Size) return 0;
    return rva;
  }
  return 0;
}

// True if the image's function table says one function starts at `rva` and runs for at least `size` bytes.
// The entry starting there must cover the patch. An entry immediately after it may be another function.
bool function_spans(const unsigned char* base, const IMAGE_NT_HEADERS64* nt, DWORD rva, DWORD size) noexcept {
  const DWORD image = nt->OptionalHeader.SizeOfImage;
  if (nt->OptionalHeader.NumberOfRvaAndSizes <= IMAGE_DIRECTORY_ENTRY_EXCEPTION) return false;
  const auto& directory = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXCEPTION];
  if (!directory.VirtualAddress || directory.VirtualAddress >= image || image - directory.VirtualAddress < directory.Size) return false;
  const auto* table = reinterpret_cast<const IMAGE_RUNTIME_FUNCTION_ENTRY*>(base + directory.VirtualAddress);
  const std::size_t count = directory.Size / sizeof(IMAGE_RUNTIME_FUNCTION_ENTRY);
  for (std::size_t i = 0; i < count; ++i) {
    if (table[i].BeginAddress != rva) continue;
    const DWORD end = table[i].EndAddress;
    return end > rva && end <= image && end - rva >= size;
  }
  return false;
}

// Where a function that starts with a jump really begins: an incremental link exports a five-byte jump to
// the function (E9 rel32), and a jump may go through a pointer (FF 25 rel32). At most two steps, each landing
// inside the image; 0 when one leaves it (an import's thunk does: a LauncherMain that lives in another DLL is
// not hooked). Garry's Mod's launcher.dll exports the function itself.
DWORD past_jumps(const unsigned char* base, const IMAGE_NT_HEADERS64* nt, DWORD rva) noexcept {
  const std::int64_t image = nt->OptionalHeader.SizeOfImage;
  std::int64_t at = rva;
  for (int step = 0; step < 2; ++step) {
    if (at <= 0 || image - at < 6) return 0;
    const unsigned char* code = base + at;
    std::int32_t offset{};
    if (code[0] == 0xE9) {
      std::memcpy(&offset, code + 1, sizeof(offset));
      at += 5 + static_cast<std::int64_t>(offset);
    } else if (code[0] == 0xFF && code[1] == 0x25) {
      std::memcpy(&offset, code + 2, sizeof(offset));
      const std::int64_t slot = at + 6 + static_cast<std::int64_t>(offset);
      if (slot <= 0 || image - slot < 8) return 0;
      std::uintptr_t address{};
      std::memcpy(&address, base + slot, sizeof(address));
      const auto begin = reinterpret_cast<std::uintptr_t>(base);
      if (address <= begin || address - begin >= static_cast<std::uintptr_t>(image)) return 0;
      at = static_cast<std::int64_t>(address - begin);
    } else {
      break;
    }
  }
  return at > 0 && at < image ? static_cast<DWORD>(at) : 0;
}

// Hooks LauncherMain of the launcher.dll mapped at `base`: null when the hook is in, else why it is not. Image
// reads and the tiny write are guarded, with no C++ unwinding here.
const char* install_launcher_hook(unsigned char* base) noexcept {
  __try {
    const auto* nt = image_headers(base);
    if (!nt) return "launcher.dll is not a 64-bit image";
    const DWORD exported = export_rva(base, nt, "LauncherMain");
    if (!exported) return "launcher.dll has no export LauncherMain of its own";
    const DWORD rva = past_jumps(base, nt, exported);
    if (!rva || rva >= nt->OptionalHeader.SizeOfImage || nt->OptionalHeader.SizeOfImage - rva < kPatchSize)
      return "LauncherMain's code is not inside launcher.dll";
    if (!function_spans(base, nt, rva, kPatchSize))
      return "LauncherMain is not one function of at least 14 bytes in launcher.dll's function table";
    if (!patch_entry(base + rva, &launcher_hook)) return "LauncherMain could not be written";
    g_bootstrap.phase = "launcher_main";
    return nullptr;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return "launcher.dll's headers could not be read";
  }
}

// --- One start for each process -----------------------------------------------------------------------------
//
// Both files may be in the game, and on the x86-64 branch both are loaded: winmm.dll with the executable,
// wsock32.dll with launcher.dll. A file marks the process before it puts its hook in, and the other, which asks
// before it takes a route, stays a plain proxy. The mark is a variable of this process's own environment,
// NATIVE_LOADER_CLAIM, holding the process id: nothing outside the process can set or remove it (a named kernel
// object could be made by any program of the session), and a child that inherits it has another id. All of it
// happens in DllMain or a loader notification, under the loader lock, so the two files cannot race.
#ifdef NL_TEST_NO_CLAIM  // the tests' stand-in for a loader older than this rule (0.16.0 and before)
bool claimed() noexcept { return false; }
bool claim() noexcept { return true; }
void unclaim() noexcept {}
#else
constexpr wchar_t kClaimName[] = L"NATIVE_LOADER_CLAIM";
void process_id_text(wchar_t (&text)[16]) noexcept {
  wchar_t digits[16]{};
  std::size_t count = 0;
  for (DWORD id = GetCurrentProcessId(); count < 15; id /= 10) {
    digits[count++] = static_cast<wchar_t>(L'0' + id % 10);
    if (id < 10) break;
  }
  std::size_t at = 0;
  while (count) text[at++] = digits[--count];
  text[at] = L'\0';
}
bool claimed() noexcept {
  wchar_t mine[16]{}, value[16]{};
  process_id_text(mine);
  const DWORD length = GetEnvironmentVariableW(kClaimName, value, 16);
  return length && length < 16 && std::wcscmp(value, mine) == 0;
}
// True if this call marked the process: false when it was marked already, or cannot be.
bool claim() noexcept {
  if (claimed()) return false;
  wchar_t mine[16]{};
  process_id_text(mine);
  return SetEnvironmentVariableW(kClaimName, mine) && claimed();
}
void unclaim() noexcept { SetEnvironmentVariableW(kClaimName, nullptr); }
#endif

// Marks the process, then puts the hook in. A hook that cannot go in takes the mark off again, so that the
// loader's other file may still start by its own route, and leaves its reason.
template <typename Install>
void take_route(Install install) noexcept {
  if (!claim()) {
    refuse("the process could not be marked as started by this file");
    return;
  }
  if (const char* why = install()) {
    unclaim();
    refuse(why);
  }
}

// --- A launcher.dll that loads after this DLL ---------------------------------------------------------------
//
// Today this DLL comes into the game as launcher.dll's own import, so launcher.dll is there when DllMain runs.
// If a game update makes another module ask for WSOCK32.dll first, launcher.dll is still to come: Windows then
// tells this callback when it maps it, before any of its code runs, and LauncherMain is hooked there.
struct LoadedNotification {
  ULONG flags;
  const UNICODE_STRING* full_name;
  const UNICODE_STRING* base_name;
  void* base;
  ULONG size;
};
constexpr ULONG kNotificationLoaded = 1;
using NotificationCallback = void(CALLBACK*)(ULONG, const LoadedNotification*, void*);
using RegisterNotification = LONG(NTAPI*)(ULONG, NotificationCallback, void*, void**);
std::size_t g_folder_length{};  // of this DLL's folder, at the start of g_bootstrap.module
bool g_in_root{};               // the executable is in the game root: no tool of bin\win64, which import this DLL too

void CALLBACK launcher_loaded(ULONG reason, const LoadedNotification* data, void*) noexcept {
  if (reason != kNotificationLoaded || g_entry || g_refusal || !data || !data->full_name || !data->full_name->Buffer) return;
  const std::wstring_view path(data->full_name->Buffer, data->full_name->Length / sizeof(wchar_t));
  const std::wstring_view folder(g_bootstrap.module, g_folder_length);
  if (is_file_in(path, folder, L"\\launcher.dll")) {
    if (claimed()) return;  // the other file took the start while this one waited
    take_route([data]() noexcept { return install_launcher_hook(static_cast<unsigned char*>(data->base)); });
  } else if (g_in_root && is_file_in(path, folder, L"\\engine.dll") && !claimed()) {
    // The engine without the launcher's LauncherMain before it: this game starts another way now.
    refuse("engine.dll was loaded and no launcher.dll before it: the game no longer starts through LauncherMain");
  }
}

bool watch_for_launcher() noexcept {
  const HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
  const auto enroll = ntdll ? reinterpret_cast<RegisterNotification>(GetProcAddress(ntdll, "LdrRegisterDllNotification")) : nullptr;
  void* cookie{};  // kept for the process's lifetime, as this DLL is (it is pinned): after a hook or a refusal the callback does nothing
  return enroll && enroll(0, &launcher_loaded, nullptr, &cookie) == 0;
}

// True if the image mapped at `base` has `text` (UTF-16) in its resource section. Every release of the loader
// has its product name there ("GMod Native Loader"): how wsock32.dll tells a loader's winmm.dll from another
// mod's. A build that marks the process it starts also says so there ("NATIVE_LOADER_CLAIM"): one that does
// not is a loader up to 0.16.0, which starts in <root>\bin\win64\gmod.exe without telling.
bool resource_holds(const unsigned char* base, std::wstring_view text) noexcept {
  __try {
    const auto* nt = image_headers(base);
    if (!nt) return false;
    const std::size_t bytes = text.size() * sizeof(wchar_t);
    const auto* section = IMAGE_FIRST_SECTION(nt);
    for (unsigned i = 0; i < nt->FileHeader.NumberOfSections; ++i, ++section) {
      if (std::memcmp(section->Name, ".rsrc", 6) != 0) continue;
      const DWORD size = section->Misc.VirtualSize;
      if (section->VirtualAddress >= nt->OptionalHeader.SizeOfImage || nt->OptionalHeader.SizeOfImage - section->VirtualAddress < size) return false;
      const unsigned char* data = base + section->VirtualAddress;
      for (std::size_t at = 0; at + bytes <= size; at += 2) {
        if (std::memcmp(data + at, text.data(), bytes) == 0) return true;
      }
    }
    return false;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// The module loaded from this DLL's folder under `name` ("\\winmm.dll"), or null. By its full path: System32's
// DLL of the same name is in the process too.
HMODULE module_beside(std::wstring_view folder, std::wstring_view name) noexcept {
  static wchar_t path[kPathCapacity];
  return append_path(path, folder, name) ? GetModuleHandleW(path) : nullptr;
}

// Whether a winmm.dll of a loader up to 0.16.0 is in the process, loaded from this DLL's folder.
bool older_loader_beside(std::wstring_view folder) noexcept {
  const auto* winmm = reinterpret_cast<const unsigned char*>(module_beside(folder, L"\\winmm.dll"));
  return winmm && resource_holds(winmm, L"GMod Native Loader") && !resource_holds(winmm, L"NATIVE_LOADER_CLAIM");
}

// The executable's and this DLL's paths, once DllMain has read them; false in a process no route is for.
bool g_paths_read{};

// The route that the bootstrap file `file` takes in this process, and everything it sets up: `file` is this DLL
// (winmm.dll's entry route) or, for the launcher route, the forwarding wsock32.dll beside it (ADR 0324), which
// holds none of the loader and hands the start to this DLL. Under the loader lock, as DllMain. True when this
// process keeps something of the route: then this DLL is pinned.
bool take(Proxy as, std::wstring_view file) noexcept {
  // The game root is where the file is, <root>\bin\win64: a game update may rename or move the executable.
  const auto root = module_root(file, as);
  if (!g_paths_read || root.empty()) return false;
  const std::wstring_view dll(g_bootstrap.module);
  const std::wstring_view folder = dll.substr(0, dll.find_last_of(L"\\/"));
  // Both files of the bootstrap are in the same folder: this DLL's.
  if (!path_equal(file.substr(0, file.find_last_of(L"\\/")), folder)) return false;
  wchar_t environment[4]{};
  const auto env_length = GetEnvironmentVariableW(L"NATIVE_LOADER_DISABLE", environment, 4);
  static wchar_t disable_path[kPathCapacity];
  if (!append_path(disable_path, root, L"\\native-loader\\disable")) return false;
  Process process;
  process.exe = g_bootstrap.exe;
  process.module = file;
  process.command_line = GetCommandLineW();
  process.environment = env_length && env_length < 4 ? std::wstring_view(environment, env_length) : std::wstring_view{};
  process.disable_file_exists = GetFileAttributesW(disable_path) != INVALID_FILE_ATTRIBUTES;
  process.claimed = claimed();
  if (as == Proxy::wsock32) process.older_loader_beside = !process.claimed && older_loader_beside(folder);
  // Both routes run in this one DLL: a route that is not for this process leaves the state of the one that is alone
  // (on the x86-64 branch the entry route has started the loader when the forwarder asks for the launcher route).
  const Activation activation = should_activate(process, as);
  if (!activation.active()) return false;
  if (!append_path(g_bootstrap.root, root, L"") || !append_path(g_bootstrap.log_path, root, L"\\native-loader\\logs\\loader.log"))
    return false;
  g_bootstrap.activation = activation;
  g_bootstrap.route_file = as == Proxy::winmm ? L"winmm.dll" : L"wsock32.dll";
  g_folder_length = folder.size();
  g_in_root = in_folder(process.exe, root);
  // From here on Windows may call into this DLL after whatever imported it is gone: the loader notification,
  // the jump in a patched function, the thread that writes a refusal. It must never be unmapped.
  HMODULE pinned{};
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                          reinterpret_cast<LPCWSTR>(&g_bootstrap), &pinned)) {
    OutputDebugStringW(L"Native Loader: this DLL could not be pinned; continuing as pass-through.\n");
    return false;
  }
  if (g_bootstrap.activation.route == Route::entry_point) {
    take_route([]() noexcept { return install_entry_hook(); });
  } else if (unsigned char* launcher = find_launcher(folder)) {
    // LauncherMain loads the engine. With the engine in the process it has been entered and will not be called
    // again: this DLL came too late (a launcher.dll that no longer imports WSOCK32.dll would leave it to the
    // menu's DLLs to bring this file in).
    if (module_beside(folder, L"\\engine.dll")) refuse("the game was already running when this file was loaded: launcher.dll no longer brings it in");
    else take_route([launcher]() noexcept { return install_launcher_hook(launcher); });
  } else if (!watch_for_launcher()) {
    // Nothing is claimed while waiting: this may be another program of bin\win64, which never loads the
    // launcher, and a route that can start now goes first.
    if (g_in_root) refuse("there is no launcher.dll in the process and Windows gives no notice of one");
    else OutputDebugStringW(L"Native Loader: no notification for launcher.dll; continuing as pass-through.\n");
  }
  return true;
}

void attach(HMODULE module) noexcept {
  g_bootstrap.proxy = kProxy;
  g_bootstrap.system_name = kSystemName;
  g_bootstrap.exports = kExports;
  g_bootstrap.export_count = kExportCount;
  g_bootstrap.missing_exports = g_missing_exports;
  // Every host first: rundll32 runs the observer from this DLL, and any module there that imports
  // this proxy's system DLL by name binds to this one, already loaded, so no export may jump through an
  // empty slot (R19, proxy F-06).
  resolve_exports();
  if (observer::host()) return;  // rundll32 runs only the exported observer/preview, never the loader
  const auto exe_length = GetModuleFileNameW(nullptr, g_bootstrap.exe, kPathCapacity);
  const auto dll_length = GetModuleFileNameW(module, g_bootstrap.module, kPathCapacity);
  if (!exe_length || exe_length >= kPathCapacity || !dll_length || dll_length >= kPathCapacity) return;
  g_paths_read = true;
  take(kProxy, {g_bootstrap.module, dll_length});
}

// The launcher route for the forwarding wsock32.dll beside this DLL (ADR 0324). It reads what the forwarder hands
// over inside a guard: the struct comes from another module, perhaps of another release.
bool launcher_route(const NativeLoaderHandover* handover) noexcept {
  static wchar_t forwarder[kPathCapacity];
  std::size_t length = 0;
  DWORD resolved{}, total{}, load_error{};
  __try {
    if (!handover || handover->size < offsetof(NativeLoaderHandover, exports_resolved) || !handover->forwarder) return false;
    while (length < kPathCapacity && handover->forwarder[length]) {
      forwarder[length] = handover->forwarder[length];
      ++length;
    }
    if (!length || length >= kPathCapacity) return false;
    forwarder[length] = L'\0';
    if (handover->size >= offsetof(NativeLoaderHandover, system_load_error) + sizeof(DWORD)) {
      resolved = handover->exports_resolved;
      total = handover->exports_total;
      load_error = handover->system_load_error;
    }
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
  if (!take(Proxy::wsock32, {forwarder, length})) return false;
  g_bootstrap.forwarder_resolved = resolved;
  g_bootstrap.forwarder_total = total;
  g_bootstrap.forwarder_load_error = load_error;
  return true;
}
}  // namespace
}  // namespace nl::proxy

BOOL WINAPI DllMain(HINSTANCE module, DWORD reason, LPVOID) {
  if (reason == DLL_PROCESS_ATTACH) nl::proxy::attach(module);
  // Keep static CRT thread notifications; no waits or writes under the loader lock (a refusal's line is
  // written by a thread, which starts once the lock is free).
  return TRUE;
}

#ifndef NL_TEST_NO_CLAIM  // the tests' stand-in for a loader up to 0.16.0 has no such export, as those loaders have none
// The forwarding wsock32.dll calls this from its DllMain, under the loader lock (handover.h).
extern "C" __declspec(dllexport) BOOL WINAPI NativeLoaderLauncherRoute(const NativeLoaderHandover* handover) {
  return nl::proxy::launcher_route(handover) ? TRUE : FALSE;
}
#endif
