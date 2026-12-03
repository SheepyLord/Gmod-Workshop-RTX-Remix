#include "nl/update_depots.h"
#include "nl/vdf.h"
#include "update_json.h"
#include <windows.h>
#include <charconv>
#include <cstring>

namespace nl::update {
namespace {
using detail::require;
using Bytes = std::string_view;
Bytes take(Bytes& data, std::uint64_t n) {
  require(n <= data.size(), "A cached Steam depot manifest is incomplete.");
  auto result = data.substr(0, static_cast<std::size_t>(n));
  data.remove_prefix(result.size());
  return result;
}
std::uint32_t word(Bytes& data) {
  const auto bytes = take(data, 4);
  std::uint32_t n;
  std::memcpy(&n, bytes.data(), 4);
  return n;
}
std::uint64_t varint(Bytes& data) {
  std::uint64_t n = 0;
  for (unsigned shift = 0; shift < 64; shift += 7) {
    const auto b = static_cast<unsigned char>(take(data, 1)[0]);
    require(shift < 63 || b <= 1, "A Steam manifest number is invalid.");
    n |= static_cast<std::uint64_t>(b & 127) << shift;
    if (!(b & 128)) return n;
  }
  throw std::runtime_error("A Steam manifest number is too large.");
}
struct Field {
  std::uint64_t id, wire, value{};
  Bytes bytes;
};
Field next(Bytes& data) {
  const auto tag = varint(data);
  Field f{tag >> 3, tag & 7, 0, {}};
  require(f.id > 0, "A Steam manifest field is invalid.");
  switch (f.wire) {
    case 0:
      f.value = varint(data);
      break;
    case 1:
      take(data, 8);
      break;
    case 2:
      f.bytes = take(data, varint(data));
      break;
    case 5:
      take(data, 4);
      break;
    default:
      throw std::runtime_error("The Steam depot manifest format is unfamiliar.");
  }
  return f;
}
std::string fold(Bytes s) {
  std::string out(s);
  for (auto& c : out) {
    if (c == '\\') c = '/';
    if (c >= 'A' && c <= 'Z') c += 32;
  }
  return out;
}
void check_entry(Bytes entry) {
  std::string path;
  std::uint64_t flags = 0;
  while (!entry.empty()) {
    const auto f = next(entry);
    require(f.id >= 1 && f.id <= 7 && f.wire == ((f.id == 2 || f.id == 3) ? 0u : 2u),
            "A Steam depot file entry has an unfamiliar layout.");
    if (f.id == 1) {
      require(path.empty() && f.wire == 2 && !f.bytes.empty() && f.bytes.size() < 32768,
              "A Steam depot entry has an invalid name.");
      path = fold(f.bytes);
    }
    if (f.id == 3) {
      require(f.wire == 0, "A Steam depot entry has unfamiliar flags.");
      flags = f.value;
    }
  }
  require(!path.empty() && path.find('\0') == path.npos && path.find(':') == path.npos && !path.starts_with('/') &&
              path.find("//") == path.npos && path.find("..") == path.npos && path.find("./") == path.npos &&
              path.find(" /") == path.npos,
          "A Steam depot path could not be checked.");
  while (!path.empty() && (path.back() == ' ' || path.back() == '.' || path.back() == '/')) path.pop_back();
  require(!((path == "bin" || path == "bin/win64") && (!(flags & 0x40) || (flags & 0x200))),
          "Steam owns a non-directory in the bootstrap path.");
  if (path.size() <= 128) {
    const auto wide = fs::join({}, path).generic_wstring();
    for (const auto* protected_path :
         {L"bin/win64/winmm.dll", L"bin/win64/wsock32.dll", L"bin/win64/winmm.pdb", L"bin/win64/wsock32.pdb"}) {
      const auto cmp = CompareStringOrdinal(wide.c_str(), -1, protected_path, -1, TRUE);
      require(cmp == CSTR_LESS_THAN || cmp == CSTR_GREATER_THAN,
              "Steam owns a bootstrap or symbols path. The loader update was stopped.");
    }
  }
}
std::uint64_t decimal(Bytes s) {
  std::uint64_t n{};
  auto result = std::from_chars(s.data(), s.data() + s.size(), n);
  require(result.ec == std::errc{} && result.ptr == s.data() + s.size() && n && s == std::to_string(n),
          "A Steam depot identity is invalid.");
  return n;
}
const vdf::Node& child(const vdf::Node& node, Bytes name) {
  const vdf::Node* found = nullptr;
  for (const auto& [k, v] : node.children)
    if (fold(k) == fold(name)) {
      require(!found, "Steam's app manifest contains conflicting entries.");
      found = &v;
    }
  require(found, "Steam's app manifest is incomplete.");
  return *found;
}
}  // namespace
fs::Path steam_client_root() {
  const auto lib = LoadLibraryExW(L"advapi32.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  const auto get = lib ? reinterpret_cast<decltype(&RegGetValueW)>(GetProcAddress(lib, "RegGetValueW")) : nullptr;
  std::array<wchar_t, 32768> value{};
  DWORD size = sizeof(value);
  const auto result =
      get ? get(HKEY_CURRENT_USER, L"Software\\Valve\\Steam", L"SteamPath", RRF_RT_REG_SZ, nullptr, value.data(), &size)
          : ERROR_NOT_FOUND;
  if (lib) FreeLibrary(lib);
  require(result == ERROR_SUCCESS && size >= 2 && value.back() == 0 && fs::Path(value.data()).is_absolute(),
          "Steam's depot cache could not be located.");
  return fs::Path(value.data());
}
void check_depot(Bytes data, std::uint64_t depot, std::uint64_t manifest) {
  require(word(data) == 0x71F617D0, "The Steam depot payload format is unfamiliar.");
  auto payload = take(data, word(data));
  unsigned entries = 0;
  while (!payload.empty()) {
    auto f = next(payload);
    require(f.id == 1, "Steam's depot file list has an unfamiliar layout.");
    if (f.id == 1) {
      require(f.wire == 2, "The Steam depot file list is invalid.");
      check_entry(f.bytes);
      ++entries;
    }
  }
  require(entries && word(data) == 0x1F4812BE, "The Steam depot manifest has no file list or identity.");
  auto metadata = take(data, word(data));
  bool id = false, revision = false;
  while (!metadata.empty()) {
    const auto f = next(metadata);
    if (f.id == 1) {
      require(!id && f.wire == 0 && f.value == depot, "Steam's cached depot ID differs.");
      id = true;
    }
    if (f.id == 2) {
      require(!revision && f.wire == 0 && f.value == manifest, "Steam's cached depot revision differs.");
      revision = true;
    }
    if (f.id == 4) require(f.wire == 0 && f.value == 0, "The Steam depot file names are encrypted.");
  }
  require(id && revision, "Steam's cached manifest has no depot identity.");
  require(word(data) == 0x1B81B817, "The Steam depot signature section is missing.");
  take(data, word(data));
  require(word(data) == 0x32C415AB && data.empty(), "The Steam depot manifest is truncated or unfamiliar.");
}
void check_steam_ownership(const fs::Path& root, const fs::Path& steam_root) {
  const auto apps = root.parent_path().parent_path();
  require(fold(fs::utf8(root.parent_path().filename())) == "common" && fold(fs::utf8(apps.filename())) == "steamapps",
          "This game folder cannot be matched to a Steam depot inventory.");
  const auto app = apps / L"appmanifest_4000.acf";
  const auto raw = fs::read_file(app, 1 << 20);
  const auto tree = vdf::parse(raw);
  const auto& state = child(tree, "appstate");
  require(child(state, "appid").value == "4000" &&
              fold(child(state, "installdir").value) == fold(fs::utf8(root.filename())) &&
              child(state, "stateflags").value == "4",
          "Steam has not confirmed this install is complete and current.");
  const auto& depots = child(state, "installeddepots");
  for (const auto& [key, value] : state.children)
    if (fold(key) == "shareddepots")
      require(value.block && value.children.empty(), "Ownership of a shared Steam depot is unknown.");
  require(depots.block && !depots.children.empty() && depots.children.size() <= 128,
          "Steam's installed depot list is unavailable.");
  std::set<std::uint64_t> seen;
  for (const auto& [id, info] : depots.children) {
    const auto n = decimal(id);
    require(seen.insert(n).second, "Steam lists a depot more than once.");
    const auto& revision = child(info, "manifest").value;
    const auto gid = decimal(revision);
    const auto rel = "depotcache/" + id + "_" + revision + ".manifest";
    fs::refuse_links(steam_root, rel);
    check_depot(fs::read_file(fs::join(steam_root, rel), 64u << 20), n, gid);
  }
  require(fs::read_file(app, 1 << 20) == raw, "Steam changed its install record during the ownership check.");
}
}  // namespace nl::update
