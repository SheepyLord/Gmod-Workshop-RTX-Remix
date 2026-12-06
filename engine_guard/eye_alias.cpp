#include "eye_alias.h"

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cstring>
#include <mutex>

namespace nl::engine_guard::eye_alias {

namespace {

using GetModuleHandleAFn = HMODULE(WINAPI*)(LPCSTR);

std::atomic<GetModuleHandleAFn> g_original{nullptr};
std::atomic<std::uint64_t> g_answered{0};
std::mutex g_install;

const IMAGE_NT_HEADERS64* nt_headers(HMODULE module) noexcept {
  if (module == nullptr) return nullptr;
  const auto base = reinterpret_cast<const std::uint8_t*>(module);
  const auto dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
  if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0) return nullptr;
  const auto nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
  if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return nullptr;
  return nt;
}

// The base name, in lower case, of the module whose image holds `address`; "" for none.
std::string module_name_at(const void* address) {
  HMODULE owner = nullptr;
  if (!GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          static_cast<LPCSTR>(address), &owner)) {
    return {};
  }
  char path[MAX_PATH] = {};
  const DWORD length = GetModuleFileNameA(owner, path, MAX_PATH);
  std::string name(path, length);
  const auto slash = name.find_last_of("\\/");
  if (slash != std::string::npos) name.erase(0, slash + 1);
  for (char& c : name) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
  return name;
}

}  // namespace

bool asks_for_fixes(const char* name) noexcept { return name != nullptr && _stricmp(name, kFixesX86) == 0; }

void** find_import(HMODULE module, const char* dll, const char* function) noexcept {
  const IMAGE_NT_HEADERS64* nt = nt_headers(module);
  if (nt == nullptr || dll == nullptr || function == nullptr) return nullptr;
  const auto base = reinterpret_cast<std::uint8_t*>(module);
  const IMAGE_DATA_DIRECTORY& imports = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
  if (imports.VirtualAddress == 0 || imports.Size < sizeof(IMAGE_IMPORT_DESCRIPTOR)) return nullptr;
  for (auto entry = reinterpret_cast<const IMAGE_IMPORT_DESCRIPTOR*>(base + imports.VirtualAddress); entry->Name != 0;
       ++entry) {
    if (_stricmp(reinterpret_cast<const char*>(base + entry->Name), dll) != 0) continue;
    if (entry->OriginalFirstThunk == 0) continue;  // no name table: nothing to match by
    auto names = reinterpret_cast<const IMAGE_THUNK_DATA64*>(base + entry->OriginalFirstThunk);
    auto slots = reinterpret_cast<IMAGE_THUNK_DATA64*>(base + entry->FirstThunk);
    for (; names->u1.AddressOfData != 0; ++names, ++slots) {
      if (IMAGE_SNAP_BY_ORDINAL64(names->u1.Ordinal)) continue;
      const auto by_name = reinterpret_cast<const IMAGE_IMPORT_BY_NAME*>(base + names->u1.AddressOfData);
      if (_stricmp(reinterpret_cast<const char*>(by_name->Name), function) == 0) {
        return reinterpret_cast<void**>(&slots->u1.Function);
      }
    }
  }
  return nullptr;
}

bool image_has_text(HMODULE module, const char* text) noexcept {
  const IMAGE_NT_HEADERS64* nt = nt_headers(module);
  if (nt == nullptr || text == nullptr || *text == '\0') return false;
  const std::size_t length = std::strlen(text);
  const auto base = reinterpret_cast<const std::uint8_t*>(module);
  const IMAGE_SECTION_HEADER* section = IMAGE_FIRST_SECTION(nt);
  for (WORD i = 0; i < nt->FileHeader.NumberOfSections; ++i, ++section) {
    if ((section->Characteristics & IMAGE_SCN_MEM_READ) == 0 || section->Misc.VirtualSize < length) continue;
    const std::uint8_t* begin = base + section->VirtualAddress;
    const std::uint8_t* end = begin + section->Misc.VirtualSize;
    if (std::search(begin, end, text, text + length) != end) return true;
  }
  return false;
}

HMODULE WINAPI lookup(LPCSTR name) {
  GetModuleHandleAFn original = g_original.load(std::memory_order_acquire);
  if (original == nullptr) original = &::GetModuleHandleA;
  HMODULE found = original(name);
  if (found == nullptr && asks_for_fixes(name)) {
    found = original(kFixesMain);
    if (found != nullptr) g_answered.fetch_add(1, std::memory_order_relaxed);
  }
  return found;
}

Status install_into(HMODULE shader) {
  Status status;
  if (shader == nullptr) {
    status.reason = "stdshader_dx6.dll is not loaded";
    return status;
  }
  if (!image_has_text(shader, kHelper)) {
    status.reason = "stdshader_dx6.dll is the game's own: no eye helper to find";
    return status;
  }
  void** slot = find_import(shader, "KERNEL32.dll", "GetModuleHandleA");
  if (slot == nullptr) {
    status.reason = "stdshader_dx6.dll does not import GetModuleHandleA";
    return status;
  }
  std::lock_guard<std::mutex> lock(g_install);
  void* current = *slot;
  if (current == reinterpret_cast<void*>(&lookup)) {
    status.installed = true;
    status.reason = "installed";
    return status;
  }
  if (module_name_at(current).find("nlengineguard") != std::string::npos) {
    status.installed = true;
    status.reason = "installed by the other copy of this module";
    return status;
  }
  // The shader DLL calls `lookup` for the rest of the process: this module must never unload under it.
  HMODULE self = nullptr;
  if (!GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                          reinterpret_cast<LPCSTR>(&lookup), &self)) {
    status.reason = "this module could not be pinned";
    return status;
  }
  g_original.store(reinterpret_cast<GetModuleHandleAFn>(current), std::memory_order_release);
  DWORD protection = 0;
  if (!VirtualProtect(slot, sizeof(void*), PAGE_READWRITE, &protection)) {
    status.reason = "the import table could not be written";
    return status;
  }
  *slot = reinterpret_cast<void*>(&lookup);
  DWORD unused = 0;
  VirtualProtect(slot, sizeof(void*), protection, &unused);
  status.installed = true;
  status.reason = "installed";
  return status;
}

Status install() { return install_into(GetModuleHandleA(kShaderModule)); }

std::uint64_t answered() noexcept { return g_answered.load(std::memory_order_relaxed); }

}  // namespace nl::engine_guard::eye_alias
