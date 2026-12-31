#include "packed_reader.h"

namespace nl::engine_guard::packed_reader {
namespace {
// Check the range first so that NaN, infinities and negatives never reach a cast.
bool integer(double value, double limit) noexcept {
  return value >= 0 && value <= limit && static_cast<double>(static_cast<std::uint64_t>(value)) == value;
}

bool lowercase_digest(std::string_view value) noexcept {
  if (value.size() != 64) return false;
  for (const char c : value)
    if (!(c >= '0' && c <= '9') && !(c >= 'a' && c <= 'f')) return false;
  return true;
}

// Supply only a normalized mod texture key. The loader resolves it solely in
// the mounted DDS table, never against arbitrary files in or outside the game.
bool texture_key(std::string_view path) noexcept {
  constexpr std::string_view prefix = "rtx-remix/mods/";
  if (path.size() > 2048 || !path.starts_with(prefix) || !path.ends_with(".dds")) return false;
  path.remove_prefix(prefix.size());
  const auto first = path.find('/');
  if (!first || first == path.npos) return false;
  const auto mod = path.substr(0, first);
  if (mod == "~gmod_topbr" || mod == "!advanced_material_editor") return false;
  for (const char c : path)
    if (c < ' ' || c > '~' || (c >= 'A' && c <= 'Z')) return false;
  if (path.find_first_of("\\:*?\"<>|") != path.npos) return false;
  for (;;) {
    const auto slash = path.find('/');
    const auto part = path.substr(0, slash);
    if (part.empty() || part.back() == '.' || part.back() == ' ') return false;
    if (slash == path.npos) return part.size() > 4;
    path.remove_prefix(slash + 1);
  }
}

// A function of the module itself: a forwarded export is another module's.
FARPROC own_export(HMODULE module, const char* name) noexcept {
  const auto proc = GetProcAddress(module, name);
  HMODULE owner{};
  if (!proc || !GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                   reinterpret_cast<LPCWSTR>(proc), &owner) || owner != module) return nullptr;
  return proc;
}

FARPROC resolve(const std::filesystem::path& root, const char* name) noexcept {
  try {
    if (!root.is_absolute()) return nullptr;
    const auto path = root / L"bin" / L"win64" / L"winmm.dll";
    // The default game can also have System32's winmm loaded. Reject a forwarded
    // export too. The bootstrap stays resident throughout the game process.
    HMODULE module{};
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, path.c_str(), &module)) return nullptr;
    return own_export(module, name);
  } catch (...) {
    return nullptr;
  }
}

}  // namespace

Reader find(const std::filesystem::path& root) noexcept {
  return reinterpret_cast<Reader>(resolve(root, "NativeLoaderReadPackedV1"));
}

DdsReader find_dds(const std::filesystem::path& root) noexcept {
  return reinterpret_cast<DdsReader>(resolve(root, "NativeLoaderReadDdsV1"));
}

DdsReader find_renderer_dds() noexcept {
  const auto module = GetModuleHandleW(L"d3d9.dll");
  return module ? reinterpret_cast<DdsReader>(own_export(module, "NativeLoaderReadPackedDdsV1")) : nullptr;
}

DdsReaders find_dds_readers(const std::filesystem::path& root) noexcept {
  return {find_dds(root), find_renderer_dds()};
}

std::uint32_t read_dds(DdsReader reader, std::string_view path, double offset, double count, Chunk& output, DdsInfo& info) noexcept {
  constexpr double max_exact = 9007199254740991.;  // Lua numbers
  if (!reader || !texture_key(path) || !integer(offset, max_exact) ||
      !integer(count, static_cast<double>(output.size())) || count > max_exact - offset) return 0;
  const auto length = static_cast<std::uint32_t>(path.size());
  if (!count) {
    if (offset != 0) return 0;
    info = {};
    if (reader(path.data(), length, 0, nullptr, 0, &info.size, info.digest.data()) != 1 ||
        !info.size || info.size > static_cast<std::uint64_t>(max_exact) || info.digest[64] != 0 ||
        !lowercase_digest({info.digest.data(), 64})) return 0;
    return 1;
  }
  const auto n = static_cast<std::uint32_t>(count);
  return reader(path.data(), length, static_cast<std::uint64_t>(offset), output.data(), n, nullptr, nullptr) == n ? n : 0;
}

std::uint32_t read_dds(const DdsReaders& readers, std::string_view path, double offset, double count, Chunk& output, DdsInfo& info) noexcept {
  const auto got = read_dds(readers.loader, path, offset, count, output, info);
  return got ? got : read_dds(readers.renderer, path, offset, count, output, info);
}

std::uint32_t read(Reader reader, std::string_view digest, double packed, double offset, double count, Chunk& output) noexcept {
  if (!reader || !lowercase_digest(digest) || !integer(packed, UINT32_MAX) || packed < 80 ||
      !integer(offset, packed) || !integer(count, static_cast<double>(output.size())) ||
      count > packed - offset || (count == 0 && offset != 0)) return 0;
  const auto size = static_cast<std::uint32_t>(count);
  const auto got = reader(digest.data(), 64, static_cast<std::uint64_t>(packed), static_cast<std::uint64_t>(offset),
                          size ? output.data() : nullptr, size);
  if (size == 0) return got == 1 ? 1 : 0;
  return got <= size ? got : 0;
}

}  // namespace nl::engine_guard::packed_reader
