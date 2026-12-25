#include "update.h"
#include "nl/sha256.h"
#include "nl/manifest.h"
#include <windows.h>
#include <cstring>

namespace nl::proxy::updater {
namespace {
template <class T>
T get(std::string_view s, std::size_t at) {
  if (at > s.size() || sizeof(T) > s.size() - at) throw std::runtime_error("The bootstrap image header is incomplete.");
  T v{};
  std::memcpy(&v, s.data() + at, sizeof(v));
  return v;
}
struct VersionApi {
  HMODULE lib = LoadLibraryExW(L"version.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  decltype(&VerQueryValueW) query =
      lib ? reinterpret_cast<decltype(query)>(GetProcAddress(lib, "VerQueryValueW")) : nullptr;
};
}  // namespace
std::string image_version(const fs::Path& root, std::string_view relative, std::size_t slot,
                          const std::string& expected_hash) {
  update::Lease pin(root, relative, true);
  if (!pin) throw std::runtime_error("The bootstrap image is in use.");
  const auto path = fs::join(root, relative);
  const auto bytes = fs::read_file(path, update::dll_cap);
  if (sha256::of(bytes) != expected_hash)
    throw std::runtime_error("The bootstrap changed before its version could be checked.");
  const auto pe = static_cast<std::size_t>(get<DWORD>(bytes, 0x3c));
  if (get<WORD>(bytes, 0) != IMAGE_DOS_SIGNATURE || get<DWORD>(bytes, pe) != IMAGE_NT_SIGNATURE ||
      get<WORD>(bytes, pe + 4) != IMAGE_FILE_MACHINE_AMD64 || !(get<WORD>(bytes, pe + 22) & IMAGE_FILE_DLL) ||
      get<WORD>(bytes, pe + 24) != IMAGE_NT_OPTIONAL_HDR64_MAGIC)
    throw std::runtime_error("The release file is not an x64 DLL.");
  static const VersionApi api;
  // Map data only. Neither DLL initialization nor import resolution runs. Read the signed file's own resource.
  struct Mapping {
    HMODULE h;
    ~Mapping() {
      if (h) FreeLibrary(h);
    }
  };
  Mapping mapped{
      LoadLibraryExW(fs::long_path(path).c_str(), nullptr, LOAD_LIBRARY_AS_DATAFILE_EXCLUSIVE | LOAD_LIBRARY_AS_IMAGE_RESOURCE)};
  if (!mapped.h) {
    const DWORD code = GetLastError();
    throw std::runtime_error("Windows could not open the bootstrap DLL to read its version (error " + std::to_string(code) + ").");
  }
  const auto id = mapped.h ? FindResourceExW(mapped.h, RT_VERSION, MAKEINTRESOURCEW(VS_VERSION_INFO), 0x409) : nullptr;
  const auto len = id ? SizeofResource(mapped.h, id) : 0;
  auto resource = id ? LockResource(LoadResource(mapped.h, id)) : nullptr;
  if (!api.query || !resource || !len || len > (1u << 20))
    throw std::runtime_error("The bootstrap version resource is unavailable.");
  const auto field = [&](const wchar_t* name) -> std::wstring {
    void* value = nullptr;
    UINT count{};
    if (!api.query(resource, (std::wstring(L"\\StringFileInfo\\040904b0\\") + name).c_str(), &value, &count)) return {};
    const auto* text = static_cast<const wchar_t*>(value);
    if (!count || count > 256 || text[count - 1] != 0 || wcsnlen(text, count) != count - 1)
      throw std::runtime_error("An image identity field is invalid.");
    return {text, count - 1};
  };
  const auto expected = slot ? L"nl_wsock32.dll" : L"nl_winmm.dll";
  const auto v = field(L"FileVersion");
  if (field(L"InternalName") != expected || field(L"OriginalFilename") != expected ||
      field(L"ProductName") != L"GMod Native Loader" || field(L"ProductVersion") != v ||
      (!test_images() && !field(L"TestBuild").empty()))
    throw std::runtime_error("The DLL does not have this loader's product and file identity.");
  const auto version = fs::utf8(fs::Path(v));
  if (!update::valid_version(version)) throw std::runtime_error("The DLL has an invalid loader version.");
  void* value = nullptr;
  UINT size = 0;
  const auto parsed = manifest::parse_version(version);
  if (!api.query(resource, L"\\", &value, &size) || size != sizeof(VS_FIXEDFILEINFO))
    throw std::runtime_error("The DLL has no fixed version.");
  const auto& fixed = *static_cast<const VS_FIXEDFILEINFO*>(value);
  if (fixed.dwSignature != VS_FFI_SIGNATURE || fixed.dwFileType != VFT_DLL ||
      fixed.dwProductVersionMS != fixed.dwFileVersionMS || fixed.dwProductVersionLS != fixed.dwFileVersionLS ||
      HIWORD(fixed.dwFileVersionMS) != parsed->major || LOWORD(fixed.dwFileVersionMS) != parsed->minor ||
      HIWORD(fixed.dwFileVersionLS) != parsed->patch || LOWORD(fixed.dwFileVersionLS) != 0)
    throw std::runtime_error("The DLL's fixed and displayed versions disagree.");
  return version;
}
}  // namespace nl::proxy::updater
