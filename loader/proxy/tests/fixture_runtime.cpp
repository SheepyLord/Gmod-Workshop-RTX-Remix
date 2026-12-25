#include <windows.h>
#include <cstdint>
#include <cstring>
#include <cwchar>

namespace {
// An independent copy of the renderer's Win64 record. The DLL receives a handle to the
// archive, not a filename it could reopen or a buffer holding loose texture bytes.
struct EnhancementV1 {
  const char* path;
  HANDLE file;
  std::uint64_t offset, size, mtime;
};
static_assert(sizeof(EnhancementV1) == 40);
int registrations = 0;
}  // namespace

extern "C" __declspec(dllexport) int WINAPI NativeLoaderMountEnhancementsV1(
    const wchar_t* root, const EnhancementV1* entries, std::uint32_t count, std::uint32_t stride) {
  wchar_t cwd[32768]{};
  const auto length = GetCurrentDirectoryW(32768, cwd);
  if (!length || length >= 32768 || !root || _wcsicmp(root, cwd) || !entries || count != 1 ||
      stride != sizeof(EnhancementV1) || ++registrations != 1) return 0;
  const auto& item = entries[0];
  LARGE_INTEGER bytes{};
  FILETIME modified{};
  if (!item.path || std::strcmp(item.path, "rtx-remix/mods/m4_test/sample.dds") ||
      !GetFileSizeEx(item.file, &bytes) || bytes.QuadPart < 132 || bytes.QuadPart > (1 << 20) ||
      !item.offset || item.size != 132 || item.offset > static_cast<std::uint64_t>(bytes.QuadPart) - item.size) return 0;
  if (item.mtime && (!GetFileTime(item.file, nullptr, nullptr, &modified) ||
      item.mtime != ((std::uint64_t{modified.dwHighDateTime} << 32) | modified.dwLowDateTime))) return 0;
  const auto mapping = CreateFileMappingW(item.file, nullptr, PAGE_READONLY, 0, 0, nullptr);
  if (!mapping) return 0;
  const auto* data = static_cast<const char*>(MapViewOfFile(mapping, FILE_MAP_READ, 0, 0, 0));
  const bool matched = data && !std::memcmp(data, "GMAD", 4) && !std::memcmp(data + item.offset, "DDS ", 4) &&
                       !std::memcmp(data + item.offset + 128, "RGBA", 4);
  if (data) UnmapViewOfFile(data);
  CloseHandle(mapping);
  return matched && !GetEnvironmentVariableW(L"NL_M4_REFUSE_MOUNTS", nullptr, 0);
}

extern "C" __declspec(dllexport) int nl_m4_registrations() { return registrations; }

extern "C" __declspec(dllimport) int nl_m4_static_value();
extern "C" __declspec(dllimport) int nl_m4_delay_value();
extern "C" __declspec(dllexport) int nl_m4_probe() { return nl_m4_static_value() + nl_m4_delay_value(); }
#ifdef NL_FIXTURE_IMPORT_ENGINE
extern "C" __declspec(dllimport) const char* nl_m5_now();
extern "C" __declspec(dllexport) const char* early_engine_marker() { return nl_m5_now(); }
#endif
BOOL WINAPI DllMain(HINSTANCE, DWORD reason, LPVOID) {
  if (reason == DLL_PROCESS_ATTACH) {
    wchar_t fail[2]{};
    if (GetEnvironmentVariableW(L"NL_M4_FAIL_ATTACH", fail, 2) == 1 && fail[0] == L'1') return FALSE;
    if (GetEnvironmentVariableW(L"NL_M4_SEH_ATTACH", fail, 2) == 1 && fail[0] == L'1') RaiseException(0xE0424242, 0, 0, nullptr);
  }
  return TRUE;
}
