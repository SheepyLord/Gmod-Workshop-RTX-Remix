#include "fault_location.h"
#include "nl/evidence.h"
#include "nl/fs.h"
#include "nl/json.h"
#include "nl/paths.h"
#include "nl/sha256.h"
#include <algorithm>
#include <set>
#include <windows.h>
#include <dbghelp.h>
#include <winevt.h>
#include <array>
#include <cwchar>
#include <limits>
#include <vector>

namespace nl::proxy::fault {
namespace {
constexpr std::uint64_t kSecond = 10000000, kEpoch = 116444736000000000;
// A final fault may precede process teardown while a crash handler makes a dump.
bool in_window(const Process& p, std::uint64_t time) {
  return p.pid && p.created && p.exited >= p.created && time >= p.created &&
      (time <= p.exited || time - p.exited <= 5 * kSecond) &&
      (time >= p.exited || p.exited - time <= 120 * kSecond);
}
bool same_image(const std::filesystem::path& a, const std::filesystem::path& b) {
  return a.is_absolute() && b.is_absolute() &&
      CompareStringOrdinal(a.c_str(), -1, b.c_str(), -1, TRUE) == CSTR_EQUAL;
}
std::optional<Location> location(const std::filesystem::path& path, std::uint64_t offset) {
  const auto name = path.filename().wstring();
  if (name.empty() || name.size() > 255 || name == L"." || name == L"..") return {};
  for (const auto c : name)
    if (c < 32 || c == 127 || (c >= 0x202a && c <= 0x202e) || (c >= 0x2066 && c <= 0x2069) ||
        std::wcschr(L"<>:\"/\\|?*", c)) return {};
  return Location{fs::utf8(name), offset};
}

struct Dump {
  HANDLE file;
  std::uint64_t size = 0;
  mutable bool unreadable = false;
  ~Dump() { if (file != INVALID_HANDLE_VALUE) CloseHandle(file); }
  bool fits(std::uint64_t at, std::size_t n) const { return at <= size && n <= size - at; }
  bool read(std::uint64_t at, void* dest, DWORD n) const {
    LARGE_INTEGER pos{};
    pos.QuadPart = static_cast<LONGLONG>(at);
    DWORD got{};
    if (!fits(at, n) || !SetFilePointerEx(file, pos, nullptr, FILE_BEGIN) || !ReadFile(file, dest, n, &got, nullptr) || got != n) {
      unreadable = true;
      return false;
    }
    return true;
  }
  template<class T> bool get(std::uint64_t at, T& object) const { return read(at, &object, sizeof(T)); }
  std::filesystem::path name(RVA at) const {
    DWORD bytes{};
    if (!get(at, bytes) || !bytes || (bytes % sizeof(wchar_t)) || bytes > 32767 * sizeof(wchar_t)) return {};
    std::wstring text(bytes / sizeof(wchar_t), L'\0');
    if (!read(std::uint64_t{at} + sizeof(bytes), text.data(), bytes) || text.find(L'\0') != text.npos) return {};
    return text;
  }
};

struct EventApi {
  decltype(&EvtQuery) query{};
  decltype(&EvtNext) next{};
  decltype(&EvtCreateRenderContext) context{};
  decltype(&EvtRender) render{};
  decltype(&EvtClose) close{};
};
struct EvtHandle {
  EVT_HANDLE value;
  decltype(&EvtClose) close;
  ~EvtHandle() { if (value) close(value); }
};
std::optional<std::uint64_t> event_number(const EVT_VARIANT& v, bool unprefixed_hex = false) {
  switch (v.Type) {
    case EvtVarTypeUInt32: case EvtVarTypeHexInt32: return v.UInt32Val;
    case EvtVarTypeUInt64: case EvtVarTypeHexInt64: return v.UInt64Val;
    case EvtVarTypeSizeT: return v.SizeTVal;
    case EvtVarTypeFileTime: return v.FileTimeVal;
    case EvtVarTypeSysTime: {
      FILETIME t{};
      if (!v.SysTimeVal || !SystemTimeToFileTime(v.SysTimeVal, &t)) return {};
      return (std::uint64_t{t.dwHighDateTime} << 32) | t.dwLowDateTime;
    }
    case EvtVarTypeString: {
      // These Application Error fields are hexadecimal, including an unprefixed fault offset.
      if (!v.StringVal) return {};
      std::wstring_view s(v.StringVal);
      if (s.starts_with(L"0x") || s.starts_with(L"0X")) s.remove_prefix(2);
      else if (!unprefixed_hex) return {};
      if (s.empty() || s.size() > 16) return {};
      std::uint64_t n = 0;
      for (auto c : s) {
        if (c >= L'A' && c <= L'F') c += L'a' - L'A';
        if (c >= L'0' && c <= L'9') n = n * 16 + c - L'0';
        else if (c >= L'a' && c <= L'f') n = n * 16 + 10 + c - L'a';
        else return {};
      }
      return n;
    }
    default: return {};
  }
}
void events(const EventApi& api, const Process& game, Candidates& candidates) {
  const auto utc = [](std::uint64_t value) { const auto t = evidence::utc(value); return std::wstring(t.begin(), t.end()); };
  const auto since = (std::max)(game.created, game.exited - (std::min)(game.exited, 120 * kSecond));
  const auto filter = L"*[System[Provider[@Name='Application Error'] and EventID=1000 and TimeCreated[@SystemTime >= '" +
      utc(since) + L"' and @SystemTime <= '" + utc(game.exited + 5 * kSecond) + L"']]]";
  EvtHandle query{api.query(nullptr, L"Application", filter.c_str(), EvtQueryChannelPath | EvtQueryReverseDirection), api.close};
  LPCWSTR paths[] = {L"Event/EventData/Data[@Name='ProcessId']", L"Event/EventData/Data[@Name='ProcessCreationTime']",
      L"Event/System/TimeCreated/@SystemTime", L"Event/EventData/Data[@Name='FaultingOffset']",
      L"Event/EventData/Data[@Name='AppPath']", L"Event/EventData/Data[@Name='ModuleName']",
      L"Event/EventData/Data[@Name='ModulePath']", L"Event/EventData/Data[@Name='ExceptionCode']"};
  EvtHandle ctx{api.context(static_cast<DWORD>(std::size(paths)), paths, EvtRenderContextValues), api.close};
  if (!query.value || !ctx.value) { candidates.incomplete = true; return; }
  const auto deadline = GetTickCount64() + 1000;
  for (unsigned i = 0; i <= 64;) {
    EVT_HANDLE raw{};
    DWORD count{};
    const auto now = GetTickCount64();
    if (now >= deadline) { candidates.incomplete = true; return; }
    if (!api.next(query.value, 1, &raw, static_cast<DWORD>(std::min<ULONGLONG>(250, deadline - now)), 0, &count)) {
      const DWORD error = GetLastError();
      if (error == ERROR_TIMEOUT) continue;
      if (error != ERROR_NO_MORE_ITEMS) candidates.incomplete = true;
      return;
    }
    EvtHandle event{raw, api.close};
    if (i++ == 64) { candidates.incomplete = true; return; }  // an incomplete search cannot decide
    std::array<EVT_VARIANT, 1024> values{};  // bounded space for variants and their strings
    DWORD used{}, fields{};
    if (!api.render(ctx.value, raw, EvtRenderEventValues, sizeof(values), values.data(), &used, &fields) ||
        fields != std::size(paths)) { candidates.incomplete = true; continue; }
    try {
      const auto pid = event_number(values[0]), created = event_number(values[1]), at = event_number(values[2]);
      if ((pid && *pid != game.pid) || (created && *created != game.created) || (at && !in_window(game, *at))) continue;
      if (values[4].Type == EvtVarTypeString && values[4].StringVal && !same_image(game.image, values[4].StringVal)) continue;
      const auto code = event_number(values[7], true);
      if (code && game.exception && *code != *game.exception) continue;
      if (const auto place = from_event_values(game, {values.data(), fields}); place && code && *code && *code <= MAXDWORD)
        candidates.found.push_back({*place, static_cast<std::uint32_t>(*code)});
      else candidates.incomplete = true;
    } catch (...) { candidates.incomplete = true; }
  }
}
}  // namespace

std::optional<Location> from_event(const Process& game, const Event& e) {
  if (e.pid != game.pid || e.created != game.created || !in_window(game, e.reported) || !same_image(game.image, e.image) ||
      (game.exception && game.exception != e.exception)) return {};
  return location(e.module, e.offset);
}

std::optional<Location> from_event_values(const Process& game, std::span<const EVT_VARIANT> v) {
  if (v.size() != 8) return {};
  const auto pid = event_number(v[0]), created = event_number(v[1]);
  const auto at = event_number(v[2]), offset = event_number(v[3], true);
  if (!pid || !created || !at || !offset) return {};
  for (const auto& field : v.subspan(4, 3)) if (field.Type != EvtVarTypeString || !field.StringVal) return {};
  const std::filesystem::path module(v[6].StringVal);
  if (!module.is_absolute() || CompareStringOrdinal(module.filename().c_str(), -1, v[5].StringVal, -1, TRUE) != CSTR_EQUAL) return {};
  const auto code = event_number(v[7], true);
  return from_event(game, {*pid, *created, *at, *offset, v[4].StringVal, module,
      code && *code <= MAXDWORD ? std::optional(static_cast<DWORD>(*code)) : std::nullopt});
}

namespace {
std::optional<Observation> parse_dump(const Process& game, const Dump& dump, bool& uncertain) {
  MINIDUMP_HEADER h{};
  DWORD signature = 0;
  if (dump.size < sizeof(signature) || !dump.get(0, signature) || signature != MINIDUMP_SIGNATURE) return {};
  uncertain = true;
  if (!dump.get(0, h) || LOWORD(h.Version) != MINIDUMP_VERSION || h.NumberOfStreams > 128) return {};
  if (!in_window(game, kEpoch + h.TimeDateStamp * kSecond)) { uncertain = false; return {}; }
  MINIDUMP_LOCATION_DESCRIPTOR mods{}, misc{}, exception{};
  for (DWORD i = 0; i < h.NumberOfStreams; ++i) {
    MINIDUMP_DIRECTORY d{};
    if (!dump.get(std::uint64_t{h.StreamDirectoryRva} + i * sizeof(d), d)) return {};
    auto* target = d.StreamType == ModuleListStream ? &mods : d.StreamType == MiscInfoStream ? &misc :
        d.StreamType == ExceptionStream ? &exception : nullptr;
    if (target) {
      if (target->DataSize || !d.Location.DataSize || !dump.fits(d.Location.Rva, d.Location.DataSize)) return {};
      *target = d.Location;
    }
  }
  MINIDUMP_MISC_INFO identity{};
  MINIDUMP_EXCEPTION_STREAM fault{};
  DWORD count{};
  constexpr DWORD required = MINIDUMP_MISC1_PROCESS_ID | MINIDUMP_MISC1_PROCESS_TIMES;
  if (misc.DataSize < sizeof(identity) || !dump.get(misc.Rva, identity) || identity.SizeOfInfo < sizeof(identity) ||
      identity.SizeOfInfo > misc.DataSize || (identity.Flags1 & required) != required) return {};
  if (identity.ProcessId != game.pid || game.created < kEpoch || identity.ProcessCreateTime != (game.created - kEpoch) / kSecond) {
    uncertain = false; return {};
  }
  if (exception.DataSize < sizeof(fault) || !dump.get(exception.Rva, fault)) return {};
  if (game.exception && *game.exception != fault.ExceptionRecord.ExceptionCode) { uncertain = false; return {}; }
  if (!fault.ExceptionRecord.ExceptionAddress ||
      mods.DataSize < sizeof(count) || !dump.get(mods.Rva, count) || !count || count > 4096 ||
      count > (mods.DataSize - sizeof(count)) / sizeof(MINIDUMP_MODULE)) return {};
  std::optional<Location> found;
  const auto address = fault.ExceptionRecord.ExceptionAddress;
  for (DWORD i = 0; i < count; ++i) {
    MINIDUMP_MODULE m{};
    if (!dump.get(std::uint64_t{mods.Rva} + sizeof(count) + i * sizeof(m), m)) return {};
    if (!i) {
      const auto image = dump.name(m.ModuleNameRva);
      if (!image.is_absolute()) return {};
      if (!same_image(game.image, image)) { uncertain = false; return {}; }
    }
    if (address < m.BaseOfImage || address - m.BaseOfImage >= m.SizeOfImage) continue;
    if (found) return {};  // overlapping module ranges
    found = location(dump.name(m.ModuleNameRva), address - m.BaseOfImage);
    if (!found) return {};
  }
  if (!found) return {};
  return Observation{std::move(*found), fault.ExceptionRecord.ExceptionCode};
}

struct ReceiptFile { std::uint64_t bytes; std::string hash; };

void inspect_dump(const Process& game, const std::filesystem::path& file, const ReceiptFile* expected, Candidates& out) {
  Dump dump{CreateFileW(fs::long_path(file).c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE, nullptr,
                        OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_RANDOM_ACCESS, nullptr)};
  BY_HANDLE_FILE_INFORMATION info{};
  if (dump.file == INVALID_HANDLE_VALUE || !GetFileInformationByHandle(dump.file, &info) ||
      (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) || GetFileType(dump.file) != FILE_TYPE_DISK) {
    out.incomplete = true;
    return;
  }
  dump.size = (std::uint64_t{info.nFileSizeHigh} << 32) | info.nFileSizeLow;
  if (expected) {
    if (dump.size != expected->bytes) { out.incomplete = true; return; }
    sha256::Hasher hash;
    std::array<unsigned char, 65536> chunk;
    for (std::uint64_t at = 0; at < dump.size;) {
      const DWORD n = static_cast<DWORD>(std::min<std::uint64_t>(chunk.size(), dump.size - at));
      if (!dump.read(at, chunk.data(), n)) { out.incomplete = true; return; }
      hash.update(chunk.data(), n);
      at += n;
    }
    if (hash.finish_hex() != expected->hash) { out.incomplete = true; return; }
  }
  bool uncertain = false;
  if (auto hit = parse_dump(game, dump, uncertain)) out.found.push_back(std::move(*hit));
  else if (dump.unreadable || uncertain) out.incomplete = true;
}

bool dump_name(std::string_view folded) { return folded.ends_with(".dmp") || folded.ends_with(".mdmp"); }

struct Search {
  const Process& game;
  const std::filesystem::path& root;
  Candidates dumps;
  std::set<std::string> archived;
  std::uint64_t hash_budget = evidence::Limits{}.bytes;
  std::size_t live_files = 0, folders = 0;

  void receipt(const std::string& archive, std::string_view trusted) {
    if (archive.empty()) return;
    if (!paths::is_safe(archive) || !paths::within(archive, evidence::kSessions)) { dumps.incomplete = true; return; }
    const auto name = archive + "/evidence.json";
    fs::refuse_links(root, name);
    const auto bytes = fs::read_file(fs::join(root, name), evidence::kReceiptBytes);
    if (trusted.empty() || sha256::of(bytes) != trusted) { dumps.incomplete = true; return; }
    const auto doc = json::parse(bytes);
    const auto* marker = doc.find("native_loader_session");
    const auto* files = doc.find("files");
    if (!marker || marker->as_int() != 1 || !files || !files->is_array() || files->as_array().size() > evidence::kReceiptEntries) {
      dumps.incomplete = true;
      return;
    }
    for (const auto& item : files->as_array()) {
      try {
        const auto* path = item.find("path");
        if (!path || !path->is_string()) { dumps.incomplete = true; continue; }
        const auto& relative = path->as_string();
        const auto folded = paths::fold(relative);
        if (!dump_name(folded)) continue;
        const auto* length = item.find("size");
        const auto* hash = item.find("sha256");
        if (!paths::is_safe(relative) || !archived.insert(folded).second || !length || !hash || !hash->is_string() ||
            length->as_int() < 0 || static_cast<std::uint64_t>(length->as_int()) > hash_budget) {
          dumps.incomplete = true;
          continue;
        }
        ReceiptFile expected{static_cast<std::uint64_t>(length->as_int()), hash->as_string()};
        hash_budget -= expected.bytes;
        const auto local = archive + '/' + relative;
        fs::refuse_links(root, local);
        inspect_dump(game, fs::join(root, local), &expected, dumps);
      } catch (...) { dumps.incomplete = true; }
    }
  }

  // Look for dump extensions before traversing GPU subfolders, so support files spend no dump slots.
  void originals(const std::string& folder, unsigned depth) {
    if (++folders > evidence::Limits{}.files) { dumps.incomplete = true; return; }
    fs::refuse_links(root, folder);
    for (const wchar_t* pattern : {L"*.dmp", L"*.mdmp", L"*"}) {
      const bool directories = pattern[1] == 0;
      if (directories && !depth) continue;
      WIN32_FIND_DATAW entry{};
      const auto at = fs::long_path(fs::join(root, folder) / pattern);
      HANDLE find = FindFirstFileExW(at.c_str(), FindExInfoBasic, &entry,
          directories ? FindExSearchLimitToDirectories : FindExSearchNameMatch, nullptr, 0);
      if (find == INVALID_HANDLE_VALUE) {
        const auto error = GetLastError();
        if (error != ERROR_FILE_NOT_FOUND && error != ERROR_PATH_NOT_FOUND) dumps.incomplete = true;
        continue;
      }
      struct Close { HANDLE h; ~Close() { FindClose(h); } } close{find};
      std::size_t visited = 0;
      do {
        if (++visited > evidence::kReceiptEntries) { dumps.incomplete = true; break; }
        const std::wstring_view leaf(entry.cFileName);
        if (leaf == L"." || leaf == L".." || (entry.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) continue;
        if (bool(entry.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != directories) continue;
        try {
          const auto path = folder + '/' + fs::utf8(entry.cFileName);
          if (!paths::is_safe(path)) continue;
          if (directories) { originals(path, depth - 1); continue; }
          const auto time = (std::uint64_t{entry.ftLastWriteTime.dwHighDateTime} << 32) | entry.ftLastWriteTime.dwLowDateTime;
          if (!in_window(game, time) || archived.count(paths::fold(path))) continue;
          if (++live_files > evidence::Limits{}.files) { dumps.incomplete = true; break; }
          fs::refuse_links(root, path);
          inspect_dump(game, fs::join(root, path), nullptr, dumps);
        } catch (...) { dumps.incomplete = true; }
      } while (FindNextFileW(find, &entry));
      if (GetLastError() != ERROR_NO_MORE_FILES) dumps.incomplete = true;
    }
  }
};
}  // namespace

std::optional<Location> from_dump(const Process& game, const std::filesystem::path& file) {
  if (!game.exception) return {};
  Candidates dumps;
  inspect_dump(game, file, nullptr, dumps);
  return resolve(game, dumps, {}).location;
}

void Matches::add(std::optional<Location> candidate) {
  if (!candidate || count >= 2) return;
  if (location && location->offset == candidate->offset &&
      CompareStringOrdinal(fs::join({}, location->module).c_str(), -1, fs::join({}, candidate->module).c_str(), -1, TRUE) == CSTR_EQUAL) return;
  if (++count == 1) location = std::move(candidate);
  else location.reset();
}

Matches resolve(const Process& game, const Candidates& dumps, const Candidates& events) {
  Matches result;
  for (const auto& event : events.found)
    if (!game.exception || game.exception == event.exception) result.add(event.where);
  for (const auto& dump : dumps.found) {
    const bool terminal = game.exception ? *game.exception == dump.exception :
        std::any_of(events.found.begin(), events.found.end(), [&](const auto& e) { return e.exception == dump.exception; });
    if (terminal) result.add(dump.where);
  }
  result.incomplete = dumps.incomplete || events.incomplete;
  if (result.incomplete) result.location.reset();
  return result;
}

Candidates read_dumps(const Process& game, const std::filesystem::path& root, const std::string& archive,
                      std::string_view receipt_sha256) {
  Search search{game, root};
  try { search.receipt(archive, receipt_sha256); } catch (...) { search.dumps.incomplete = true; }
  for (const auto& folder : evidence::kSourceFolders) {
    try { search.originals(folder.path, folder.depth); } catch (...) { search.dumps.incomplete = true; }
  }
  return std::move(search.dumps);
}

Matches find(const Process& game, const std::filesystem::path& root, const std::string& archive,
             std::string_view receipt_sha256) noexcept {
  try {
    if (!in_window(game, game.exited)) return {};
    const auto dumps = read_dumps(game, root, archive, receipt_sha256);
    Candidates found;
    struct Library { HMODULE dll; ~Library() { if (dll) FreeLibrary(dll); } };
    Library lib{LoadLibraryExW(L"wevtapi.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32)};
    if (lib.dll) {
      const EventApi api{reinterpret_cast<decltype(&EvtQuery)>(GetProcAddress(lib.dll, "EvtQuery")),
          reinterpret_cast<decltype(&EvtNext)>(GetProcAddress(lib.dll, "EvtNext")),
          reinterpret_cast<decltype(&EvtCreateRenderContext)>(GetProcAddress(lib.dll, "EvtCreateRenderContext")),
          reinterpret_cast<decltype(&EvtRender)>(GetProcAddress(lib.dll, "EvtRender")),
          reinterpret_cast<decltype(&EvtClose)>(GetProcAddress(lib.dll, "EvtClose"))};
      if (api.query && api.next && api.context && api.render && api.close) events(api, game, found);
    }
    return resolve(game, dumps, found);
  } catch (...) { return {}; }
}
}  // namespace nl::proxy::fault
