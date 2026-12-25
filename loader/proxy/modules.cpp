#include "modules.h"

#include "nl/fs.h"
#include "nl/json.h"
#include "nl/patch.h"
#include "nl/status.h"

#include <windows.h>
#include <tlhelp32.h>

#include <algorithm>
#include <atomic>
#include <cstddef>
#include <cstdio>
#include <cstring>
#include <memory>
#include <mutex>
#include <type_traits>

namespace nl::proxy::modules {
namespace {

// LdrRegisterDllNotification (ntdll; documented, resolved at run time so winmm.dll keeps importing
// only KERNEL32). The loaded and unloaded data share this layout.
struct LdrString {
  USHORT length;
  USHORT maximum_length;
  PWSTR buffer;
};
struct LdrData {
  ULONG flags;
  const LdrString* full_name;
  const LdrString* base_name;
  PVOID base;
  ULONG size;
};
using Callback = VOID(CALLBACK*)(ULONG reason, const LdrData* data, PVOID context);
using Register = LONG(NTAPI*)(ULONG flags, Callback callback, PVOID context, PVOID* cookie);
using Unregister = LONG(NTAPI*)(PVOID cookie);
constexpr ULONG kLoaded = 1;

using LoadA = HMODULE(WINAPI*)(LPCSTR);
using LoadW = HMODULE(WINAPI*)(LPCWSTR);
using LoadExA = HMODULE(WINAPI*)(LPCSTR, HANDLE, DWORD);
using LoadExW = HMODULE(WINAPI*)(LPCWSTR, HANDLE, DWORD);
using FindFirstA = HANDLE(WINAPI*)(LPCSTR, LPWIN32_FIND_DATAA);
using FindFirstW = HANDLE(WINAPI*)(LPCWSTR, LPWIN32_FIND_DATAW);
using FindFirstExW = HANDLE(WINAPI*)(LPCWSTR, FINDEX_INFO_LEVELS, LPVOID, FINDEX_SEARCH_OPS, LPVOID, DWORD);
using FindNextA = BOOL(WINAPI*)(HANDLE, LPWIN32_FIND_DATAA);
using FindNextW = BOOL(WINAPI*)(HANDLE, LPWIN32_FIND_DATAW);
using FindCloseFn = BOOL(WINAPI*)(HANDLE);
using CreateA = HANDLE(WINAPI*)(LPCSTR, DWORD, DWORD, LPSECURITY_ATTRIBUTES, DWORD, DWORD, HANDLE);
using CreateW = HANDLE(WINAPI*)(LPCWSTR, DWORD, DWORD, LPSECURITY_ATTRIBUTES, DWORD, DWORD, HANDLE);
using AttributesA = BOOL(WINAPI*)(LPCSTR, GET_FILEEX_INFO_LEVELS, LPVOID);
using AttributesW = BOOL(WINAPI*)(LPCWSTR, GET_FILEEX_INFO_LEVELS, LPVOID);

// The module whose searches mount GMod's add-on folders (it imports FindFirstFileA/ExW and
// FindNextFileA/W: docs/RESEARCH.md section 13).
constexpr std::wstring_view kSearchModule = L"filesystem_stdio.dll";

struct Hooked {
  void** slot;
  void* original;
};

struct PreparedPatch { std::string name; patch::Compiled bytes; };
struct PreparedGroup {
  std::string module, source;
  std::wstring basename, path;
  // Lower-case spellings prepared outside the loader lock (N5): every known spelling of the game root
  // (as given, long, short) with bin\win64\ and every spelling of the file's name (long, short).
  std::vector<std::wstring> paths, basenames;
  std::vector<PreparedPatch> patches;
  std::unique_ptr<std::atomic<std::uint64_t>[]> results;  // count, sticky early-map bit, last outcome
  bool mapped = false, saw_event = false, unrecognised = false;
};
struct Selection {
  std::vector<PreparedGroup> groups;
  std::string receipt = "null", skipped = "[]";
};
// One atomic snapshot keeps the two reported facts consistent during rapid unload/reload.
enum class LayerMapping { unseen, mapped, unmapped };
static_assert(std::atomic<LayerMapping>::is_always_lock_free);

struct State {
  Setup setup;
  std::vector<std::wstring> reshade_paths;
  std::atomic<LayerMapping> reshade{LayerMapping::unseen};
  Selection manifest, selected;
  SRWLOCK phase = SRWLOCK_INIT;  // only mapping and publication, never reporting or file I/O
  bool tracking = false;
  std::atomic<bool> signed_ready{false};
  HANDLE wake = nullptr;
  std::atomic<bool> writer_error{}, imports_full{};
  std::atomic<int> search_count{-1}, read_count{-1};
  std::atomic<unsigned> seen{};
  struct Binding { std::string_view name; void* first; void* second; };
  std::vector<Binding> bindings;
  // False once uninstall() has run: every hook then only calls the original function. A hook that a
  // slot still points at (its restore failed) or that another thread is running stays valid.
  std::atomic<bool> active{true};
  std::wstring root_prefix;    // "<root>\" lower-case, for "is this a game module"
  std::vector<std::wstring> root_prefixes;  // root_prefix and its long and short spellings, each with "\"
  std::atomic<std::uint64_t> requested{0}, written{0};  // report generations asked for and written
  HANDLE flushed = nullptr;    // set after each write
  std::wstring loader_prefix;  // "<root>\native-loader\" lower-case: never touched
  std::wstring bin_folder;     // "<root>\bin\win64" lower-case: where overridden modules are expected
  std::vector<std::pair<std::wstring, std::wstring>> overrides;  // lower-case module -> replacement path
  PVOID cookie = nullptr;
  Unregister unregister = nullptr;
  LoadA load_a = nullptr;
  LoadW load_w = nullptr;
  LoadExA load_ex_a = nullptr;
  LoadExW load_ex_w = nullptr;
  std::vector<Hooked> hooked;  // for uninstall
  SRWLOCK lock = SRWLOCK_INIT;
  std::vector<std::string> overrides_done;  // JSON objects
  // Sessions without a runtime (ADR 0013).
  std::vector<std::wstring> hidden;          // lower-case add-on folder names left out of searches
  std::wstring addons_folder;                // "<root>\garrysmod\addons" lower-case
  std::wstring grant_probe_folder;           // a virtual listing below DATA's ordinary status.json file
  FindFirstA find_first_a = nullptr;
  FindFirstW find_first_w = nullptr;
  FindFirstExW find_first_ex_w = nullptr;
  FindNextA find_next_a = nullptr;
  FindNextW find_next_w = nullptr;
  FindCloseFn find_close = nullptr;
  std::vector<HANDLE> searches;              // open searches of the add-ons folder
  std::vector<std::string> hidden_seen;      // folders a search actually left out
  // Every session (ADR 0024): binary modules and what is loaded before them.
  std::vector<std::pair<std::wstring, std::vector<std::wstring>>> dependencies;  // lower-case module path -> paths
  std::vector<std::wstring> loaded_first;     // lower-case paths loaded once: not loaded again
  std::vector<std::wstring> failed_first;     // lower-case paths that failed once: tried again, reported once
  std::vector<std::string> dependencies_done; // JSON objects
  struct ReadRedirect {
    std::wstring source, replacement;
    std::string relative;
    std::uint64_t size, mtime;
  };
  std::vector<ReadRedirect> read_redirects;
  CreateA create_a = nullptr;
  CreateW create_w = nullptr;
  AttributesA attributes_a = nullptr;
  AttributesW attributes_w = nullptr;
  std::vector<std::string> reads_seen;
};
// Published before the first import slot points at a hook, and never cleared or freed: a hook reads
// it once and keeps using that state, even while uninstall() runs on another thread (R1-003). An
// install() after uninstall() publishes a new state (a failed RTX activation followed by the add-on
// hiding of a start without a runtime); the old one stays allocated.
std::atomic<State*> g_state{nullptr};
static_assert(std::atomic<std::uint64_t>::is_always_lock_free);
#ifdef NL_TEST_HOOKS
thread_local bool notifying = false;
std::atomic<HANDLE> barrier_ready{}, barrier_resume{};
#endif

State* state() noexcept { return g_state.load(std::memory_order_acquire); }

std::wstring lower(std::wstring text) {
  for (auto& c : text) {
    if (c >= L'A' && c <= L'Z') c = static_cast<wchar_t>(c - L'A' + L'a');
    else if (c == L'/') c = L'\\';
  }
  return text;
}

std::string narrow(std::wstring_view text) {
  if (text.empty()) return {};
  const int size = WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0, nullptr, nullptr);
  std::string out(static_cast<std::size_t>(size > 0 ? size : 0), '\0');
  if (size > 0) WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), out.data(), size, nullptr, nullptr);
  return out;
}

std::wstring full_path(std::wstring_view path) {
  wchar_t buffer[MAX_PATH * 4]{};
  const DWORD size = GetFullPathNameW(std::wstring(path).c_str(), MAX_PATH * 4, buffer, nullptr);
  return size && size < MAX_PATH * 4 ? std::wstring(buffer, size) : std::wstring(path);
}

std::string utc_now() {
  SYSTEMTIME utc{};
  GetSystemTime(&utc);
  char timestamp[40]{};
  std::snprintf(timestamp, sizeof(timestamp), "%04u-%02u-%02uT%02u:%02u:%02u.%03uZ", utc.wYear, utc.wMonth, utc.wDay, utc.wHour,
                utc.wMinute, utc.wSecond, utc.wMilliseconds);
  return timestamp;
}

struct Exclusive {
  SRWLOCK* lock;
  explicit Exclusive(SRWLOCK& l) noexcept : lock(&l) { AcquireSRWLockExclusive(lock); }
  ~Exclusive() { ReleaseSRWLockExclusive(lock); }
};

void request_write(State& s) noexcept {
  s.requested.fetch_add(1, std::memory_order_acq_rel);
  SetEvent(s.wake);
}
DWORD WINAPI writer_main(void* opaque) noexcept;

// The override for a load of `requested`, if it names an overridden module in bin\win64.
const std::pair<std::wstring, std::wstring>* override_for(const State& s, std::wstring_view requested) {
  if (s.overrides.empty() || requested.empty()) return nullptr;
  const std::wstring path = lower(full_path(requested));
  const std::size_t slash = path.rfind(L'\\');
  if (slash == std::wstring::npos) return nullptr;
  if (path.substr(0, slash) != s.bin_folder) return nullptr;
  const std::wstring name = path.substr(slash + 1);
  for (const auto& item : s.overrides) {
    if (item.first == name) return &item;
  }
  return nullptr;
}

std::wstring widen_ansi(LPCSTR text) {
  if (!text) return {};
  const int size = MultiByteToWideChar(CP_ACP, 0, text, -1, nullptr, 0);
  if (size <= 1) return {};
  std::wstring out(static_cast<std::size_t>(size - 1), L'\0');
  MultiByteToWideChar(CP_ACP, 0, text, -1, out.data(), size);
  return out;
}

// LoadLibraryEx's LOAD_LIBRARY_SEARCH_* flags. Windows refuses any of them together with
// LOAD_WITH_ALTERED_SEARCH_PATH (ERROR_INVALID_PARAMETER), so a caller's search flags are kept as they
// are: for a replacement loaded by its full path, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR or the default
// directories already look beside it first, as the altered search path would (R19, proxy F-05).
constexpr DWORD kSearchFlags = 0x00000100 /* DLL_LOAD_DIR */ | 0x00000200 /* APPLICATION_DIR */ | 0x00000400 /* USER_DIRS */ |
                               0x00000800 /* SYSTEM32 */ | 0x00001000 /* DEFAULT_DIRS */ | 0x00004000 /* SYSTEM32_NO_FORWARDER */;

DWORD replacement_flags(DWORD flags) {
  return (flags & kSearchFlags) ? flags : flags | LOAD_WITH_ALTERED_SEARCH_PATH;
}

HMODULE load_replacement(State& s, std::wstring_view requested, const std::pair<std::wstring, std::wstring>& item, HANDLE handle,
                         DWORD flags) {
  HMODULE module = s.load_ex_w(item.second.c_str(), handle, replacement_flags(flags));
  const DWORD error = module ? 0 : GetLastError();
  std::string entry = "{\"module\": " + json::quote(narrow(item.first)) + ", \"requested\": " + json::quote(narrow(requested)) +
                      ", \"loaded\": " + json::quote(narrow(item.second)) + ", \"result\": " +
                      json::quote(module ? "redirected" : "failed") + ", \"windows_error\": " + std::to_string(error) + "}";
  { Exclusive guard(s.lock); s.overrides_done.push_back(std::move(entry)); }
  request_write(s);
  if (!module) SetLastError(error);
  return module;
}

constexpr DWORD kNotAnImage = LOAD_LIBRARY_AS_DATAFILE | LOAD_LIBRARY_AS_IMAGE_RESOURCE | LOAD_LIBRARY_AS_DATAFILE_EXCLUSIVE;

// Before a load of a binary module that needs other files (ADR 0024), loads each of them by its
// absolute path, until it has loaded once in this process. The module's static import of the same base
// name then binds to the loaded file, wherever Windows would have searched (next to gmod.exe first). A
// file that fails to load is reported; the module's own load then fails as it would have, and the next
// load of the module tries the file again: a scanner or an update may have held it only for a moment
// (R19, proxy F-04). Each file's first failure and its success are reported, not every retry.
void load_first(State& s, std::wstring_view requested) {
  if (s.dependencies.empty() || requested.empty()) return;
  const std::wstring path = lower(full_path(requested));
  for (const auto& [module, files] : s.dependencies) {
    if (module != path) continue;
    for (const auto& file : files) {
      const std::wstring key = lower(file);
      AcquireSRWLockShared(&s.lock);
      const bool done = std::find(s.loaded_first.begin(), s.loaded_first.end(), key) != s.loaded_first.end();
      ReleaseSRWLockShared(&s.lock);
      if (done) continue;
      // Two threads can both get here; the second load only adds a reference to the same module.
      const HMODULE loaded = s.load_ex_w(file.c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
      const DWORD error = loaded ? 0 : GetLastError();
      bool report = false;
      {
        Exclusive guard(s.lock);
        if (loaded && std::find(s.loaded_first.begin(), s.loaded_first.end(), key) == s.loaded_first.end()) {
          s.loaded_first.push_back(key);
          report = true;
        } else if (!loaded && std::find(s.failed_first.begin(), s.failed_first.end(), key) == s.failed_first.end()) {
          s.failed_first.push_back(key);
          report = true;
        }
        if (report) {
          s.dependencies_done.push_back("{\"module\": " + json::quote(narrow(module)) + ", \"loaded_first\": " + json::quote(narrow(file)) +
                                        ", \"result\": " + json::quote(loaded ? "loaded" : "failed") +
                                        ", \"windows_error\": " + std::to_string(error) + "}");
        }
      }
      if (report) request_write(s);
    }
    return;
  }
}

HMODULE WINAPI hook_load_a(LPCSTR name) {
  State& s = *state();
  if (s.active.load(std::memory_order_acquire)) {
    const std::wstring wide = widen_ansi(name);
    load_first(s, wide);
    if (const auto* item = override_for(s, wide)) return load_replacement(s, wide, *item, nullptr, 0);
  }
  return s.load_a(name);
}
HMODULE WINAPI hook_load_w(LPCWSTR name) {
  State& s = *state();
  if (s.active.load(std::memory_order_acquire)) {
    load_first(s, name ? name : L"");
    if (const auto* item = override_for(s, name ? name : L"")) return load_replacement(s, name, *item, nullptr, 0);
  }
  return s.load_w(name);
}
HMODULE WINAPI hook_load_ex_a(LPCSTR name, HANDLE file, DWORD flags) {
  State& s = *state();
  if (s.active.load(std::memory_order_acquire) && (flags & kNotAnImage) == 0) {
    const std::wstring wide = widen_ansi(name);
    load_first(s, wide);
    if (const auto* item = override_for(s, wide)) return load_replacement(s, wide, *item, file, flags);
  }
  return s.load_ex_a(name, file, flags);
}
HMODULE WINAPI hook_load_ex_w(LPCWSTR name, HANDLE file, DWORD flags) {
  State& s = *state();
  if (s.active.load(std::memory_order_acquire) && (flags & kNotAnImage) == 0) {
    load_first(s, name ? name : L"");
    if (const auto* item = override_for(s, name ? name : L"")) return load_replacement(s, name, *item, file, flags);
  }
  return s.load_ex_w(name, file, flags);
}

// ---- Sessions without a runtime: add-on folders left out of searches of garrysmod\addons.

bool addons_search(const State& s, const std::wstring& pattern) {
  if (s.hidden.empty() || pattern.empty()) return false;
  const std::wstring path = lower(full_path(pattern));
  const std::size_t slash = path.rfind(L'\\');
  return slash != std::wstring::npos && path.compare(0, slash, s.addons_folder) == 0 && slash == s.addons_folder.size();
}

bool hidden_name(State& s, std::wstring_view name) {
  const std::wstring folded = lower(std::wstring(name));
  if (!s.grant_probe_folder.empty() && folded == L"nlloadaccel") return false;
  for (const auto& hidden : s.hidden) {
    if (hidden != folded) continue;
    const std::string text = narrow(folded);
    bool first;
    {
      Exclusive guard(s.lock);
      first = std::find(s.hidden_seen.begin(), s.hidden_seen.end(), text) == s.hidden_seen.end();
      if (first) s.hidden_seen.push_back(text);
    }
    if (first) request_write(s);
    return true;
  }
  return false;
}

void track(State& s, HANDLE search) {
  Exclusive guard(s.lock);
  s.searches.push_back(search);
}

// A handle value Windows hands out again (its search was closed through a path we do not see) is
// no longer an add-ons search.
void untrack(State& s, HANDLE search) {
  AcquireSRWLockExclusive(&s.lock);
  s.searches.erase(std::remove(s.searches.begin(), s.searches.end(), search), s.searches.end());
  ReleaseSRWLockExclusive(&s.lock);
}

bool tracked(State& s, HANDLE search) {
  AcquireSRWLockShared(&s.lock);
  const bool found = std::find(s.searches.begin(), s.searches.end(), search) != s.searches.end();
  ReleaseSRWLockShared(&s.lock);
  return found;
}

// A first result that is hidden is replaced by the next one; when none is left, the search is
// closed and reports what an empty folder would (ERROR_FILE_NOT_FOUND).
template <typename Data, typename Next, typename Name>
HANDLE first_visible(State& s, HANDLE search, Data* data, Next next, Name name) {
  while (hidden_name(s, name(data))) {
    if (!next(search, data)) {
      const DWORD error = GetLastError();
      s.find_close(search);
      SetLastError(error == ERROR_NO_MORE_FILES ? ERROR_FILE_NOT_FOUND : error);
      return INVALID_HANDLE_VALUE;
    }
  }
  track(s, search);
  return search;
}

std::wstring name_w(const WIN32_FIND_DATAW* data) { return data->cFileName; }
std::wstring name_a(const WIN32_FIND_DATAA* data) { return widen_ansi(data->cFileName); }

// A stock filesystem cannot list children of status.json while Lua can read it as a file. Only
// this process maps that exact DATA query to its own held marker. Keep the caller's ANSI or wide
// spelling of the root, including its encoding. An unfamiliar search falls through to Windows.
template<class Char>
std::basic_string<Char> grant_pattern(const State& s, const Char* pattern) {
  if (s.grant_probe_folder.empty() || !pattern || !s.active.load(std::memory_order_acquire)) return {};
  const std::basic_string_view<Char> text(pattern);
  constexpr Char separators[] = {'\\', '/'};
  const auto end = text.find_last_of(std::basic_string_view<Char>(separators, 2));
  constexpr std::wstring_view parent = L"status.json";
  if (end == text.npos || end <= parent.size()) return {};
  const auto start = end - parent.size();
  if (text[start - 1] != '\\' && text[start - 1] != '/') return {};
  for (size_t i = 0; i < parent.size(); ++i) {
    auto c = text[start + i];
    if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
    if (c != static_cast<Char>(parent[i])) return {};
  }
  std::wstring path;
  if constexpr (std::is_same_v<Char, char>) path = widen_ansi(pattern);
  else path = pattern;
  path = lower(full_path(path));
  const auto split = path.rfind(L'\\');
  if (split == path.npos || path.compare(0, split, s.grant_probe_folder) != 0) return {};
  const auto leaf = path.substr(split + 1);
  const auto& marker = s.setup.accelerator_marker;
  if (leaf != L"*" && leaf != L"*.*" && leaf != std::wstring(marker.begin(), marker.end())) return {};
  std::basic_string<Char> physical(text.substr(0, start));
  physical.append(marker.begin(), marker.end());
  return physical;
}

HANDLE WINAPI hook_find_first_a(LPCSTR pattern, LPWIN32_FIND_DATAA data) {
  State& s = *state();
  const auto grant = grant_pattern(s, pattern);
  const HANDLE search = s.find_first_a(grant.empty() ? pattern : grant.c_str(), data);
  if (search == INVALID_HANDLE_VALUE || !s.active.load(std::memory_order_acquire)) return search;
  if (!data || !addons_search(s, widen_ansi(pattern))) {
    untrack(s, search);
    return search;
  }
  return first_visible(s, search, data, s.find_next_a, &name_a);
}
HANDLE WINAPI hook_find_first_w(LPCWSTR pattern, LPWIN32_FIND_DATAW data) {
  State& s = *state();
  const auto grant = grant_pattern(s, pattern);
  const HANDLE search = s.find_first_w(grant.empty() ? pattern : grant.c_str(), data);
  if (search == INVALID_HANDLE_VALUE || !s.active.load(std::memory_order_acquire)) return search;
  if (!data || !addons_search(s, pattern ? pattern : L"")) {
    untrack(s, search);
    return search;
  }
  return first_visible(s, search, data, s.find_next_w, &name_w);
}
HANDLE WINAPI hook_find_first_ex_w(LPCWSTR pattern, FINDEX_INFO_LEVELS level, LPVOID data, FINDEX_SEARCH_OPS op, LPVOID filter,
                                   DWORD flags) {
  State& s = *state();
  const auto grant = grant_pattern(s, pattern);
  const HANDLE search = s.find_first_ex_w(grant.empty() ? pattern : grant.c_str(), level, data, op, filter, flags);
  if (search == INVALID_HANDLE_VALUE || !s.active.load(std::memory_order_acquire)) return search;
  if (!data || (level != FindExInfoStandard && level != FindExInfoBasic) || !addons_search(s, pattern ? pattern : L"")) {
    untrack(s, search);
    return search;
  }
  return first_visible(s, search, static_cast<WIN32_FIND_DATAW*>(data), s.find_next_w, &name_w);
}
BOOL WINAPI hook_find_next_a(HANDLE search, LPWIN32_FIND_DATAA data) {
  State& s = *state();
  BOOL found = s.find_next_a(search, data);
  if (!s.active.load(std::memory_order_acquire)) return found;
  while (found && data && tracked(s, search) && hidden_name(s, widen_ansi(data->cFileName))) found = s.find_next_a(search, data);
  return found;
}
BOOL WINAPI hook_find_next_w(HANDLE search, LPWIN32_FIND_DATAW data) {
  State& s = *state();
  BOOL found = s.find_next_w(search, data);
  if (!s.active.load(std::memory_order_acquire)) return found;
  while (found && data && tracked(s, search) && hidden_name(s, data->cFileName)) found = s.find_next_w(search, data);
  return found;
}
BOOL WINAPI hook_find_close(HANDLE search) {
  State& s = *state();
  untrack(s, search);
  return s.find_close(search);
}

// ---- Read-only presentation of native containers and the menu. Never hook the loader's own
// reads, Steam's writes, or the whitelist. The original archive is still the deployer's source.
std::wstring read_path(std::wstring_view path) {
  auto result = lower(full_path(path));
  if (result.starts_with(L"\\\\?\\unc\\")) result = L"\\\\" + result.substr(8);
  else if (result.starts_with(L"\\\\?\\") && result.size() > 6 && result[5] == L':') result.erase(0, 4);
  return result;
}

const State::ReadRedirect* redirect_for(State& s, std::wstring_view path) noexcept {
  if (path.empty() || s.read_redirects.empty()) return nullptr;
  try {
    const auto key = read_path(path);
    for (const auto& item : s.read_redirects) {
      if (item.source != key) continue;
      fs::refuse_links(s.setup.root, item.relative);
      const auto info = fs::stat(item.replacement);
      if (!info.exists || info.directory || info.link || info.size != item.size || info.mtime != item.mtime) return nullptr;
      return &item;
    }
  } catch (...) {
  }
  return nullptr;
}

bool read_only(DWORD access, DWORD disposition, DWORD flags) noexcept {
  return disposition == OPEN_EXISTING && (flags & FILE_FLAG_DELETE_ON_CLOSE) == 0 &&
      (access & ~(GENERIC_READ | FILE_GENERIC_READ)) == 0;
}

const State::ReadRedirect* redirect_for_ansi(State& s, LPCSTR name) noexcept {
  try { return redirect_for(s, widen_ansi(name)); } catch (...) { return nullptr; }
}

void record_read(State& s, const State::ReadRedirect& item) noexcept {
  try {
  const auto text = narrow(item.source);
  bool added = false;
  AcquireSRWLockExclusive(&s.lock);
  try {
  if (std::find(s.reads_seen.begin(), s.reads_seen.end(), text) == s.reads_seen.end()) {
    s.reads_seen.push_back(text);
    added = true;
  }
  } catch (...) { ReleaseSRWLockExclusive(&s.lock); return; }
  ReleaseSRWLockExclusive(&s.lock);
  if (added) request_write(s);
  } catch (...) {}
}

HANDLE WINAPI hook_create_a(LPCSTR name, DWORD access, DWORD sharing, LPSECURITY_ATTRIBUTES security,
                            DWORD disposition, DWORD flags, HANDLE template_file) {
  State& s = *state();
  if (s.active.load(std::memory_order_acquire) && read_only(access, disposition, flags)) {
    if (const auto* item = redirect_for_ansi(s, name)) {
      const HANDLE file = s.create_w(item->replacement.c_str(), access, sharing, security, disposition, flags, template_file);
      if (file != INVALID_HANDLE_VALUE) { record_read(s, *item); return file; }
    }
  }
  return s.create_a(name, access, sharing, security, disposition, flags, template_file);
}

HANDLE WINAPI hook_create_w(LPCWSTR name, DWORD access, DWORD sharing, LPSECURITY_ATTRIBUTES security,
                            DWORD disposition, DWORD flags, HANDLE template_file) {
  State& s = *state();
  if (s.active.load(std::memory_order_acquire) && read_only(access, disposition, flags)) {
    if (const auto* item = redirect_for(s, name ? name : L"")) {
      const HANDLE file = s.create_w(item->replacement.c_str(), access, sharing, security, disposition, flags, template_file);
      if (file != INVALID_HANDLE_VALUE) { record_read(s, *item); return file; }
    }
  }
  return s.create_w(name, access, sharing, security, disposition, flags, template_file);
}

BOOL WINAPI hook_attributes_a(LPCSTR name, GET_FILEEX_INFO_LEVELS level, LPVOID data) {
  State& s = *state();
  if (s.active.load(std::memory_order_acquire)) {
    if (const auto* item = redirect_for_ansi(s, name)) return s.attributes_w(item->replacement.c_str(), level, data);
  }
  return s.attributes_a(name, level, data);
}
BOOL WINAPI hook_attributes_w(LPCWSTR name, GET_FILEEX_INFO_LEVELS level, LPVOID data) {
  State& s = *state();
  if (s.active.load(std::memory_order_acquire)) {
    if (const auto* item = redirect_for(s, name ? name : L"")) return s.attributes_w(item->replacement.c_str(), level, data);
  }
  return s.attributes_w(name, level, data);
}

wchar_t folded(wchar_t c) noexcept {
  return c >= L'A' && c <= L'Z' ? c + (L'a' - L'A') : c == L'/' ? L'\\' : c;
}
bool same(std::wstring_view path, std::wstring_view normalized) noexcept {
  if (path.size() != normalized.size()) return false;
  for (std::size_t i = 0; i < path.size(); ++i) if (folded(path[i]) != normalized[i]) return false;
  return true;
}
// A path as the Windows loader reported it, without a \\?\ or \??\ prefix; `unc` when it named a share.
std::wstring_view plain(std::wstring_view path, bool& unc) noexcept {
  unc = false;
  for (const std::wstring_view prefix : {std::wstring_view(L"\\\\?\\"), std::wstring_view(L"\\??\\")}) {
    if (path.size() < prefix.size() || path.substr(0, prefix.size()) != prefix) continue;
    path.remove_prefix(prefix.size());
    if (path.size() > 4 && same(path.substr(0, 4), L"unc\\")) { path.remove_prefix(4); unc = true; }
    return path;
  }
  return path;
}
// Whether `path` (any letter case, with or without a long-path prefix) starts with, or is, a prepared spelling.
bool spelled(std::wstring_view path, std::wstring_view spelling, bool whole) noexcept {
  bool unc = false;
  path = plain(path, unc);
  if (unc) {
    if (spelling.size() < 2 || spelling.substr(0, 2) != L"\\\\") return false;
    spelling.remove_prefix(2);
  }
  if (whole) return same(path, spelling);
  return path.size() >= spelling.size() && same(path.substr(0, spelling.size()), spelling);
}
bool any_spelling(std::wstring_view path, const std::vector<std::wstring>& spellings, bool whole) noexcept {
  for (const auto& spelling : spellings) if (spelled(path, spelling, whole)) return true;
  return false;
}
// Lower-case spellings of an existing path: as given, long and short (8.3) where the volume has them.
std::vector<std::wstring> spellings_of(const std::wstring& path) {
  std::vector<std::wstring> out{lower(path)};
  for (auto convert : {&GetLongPathNameW, &GetShortPathNameW}) {
    std::wstring buffer(32768, L'\0');
    const DWORD size = convert(path.c_str(), buffer.data(), static_cast<DWORD>(buffer.size()));
    if (!size || size >= buffer.size()) continue;
    buffer.resize(size);
    buffer = lower(buffer);
    if (std::find(out.begin(), out.end(), buffer) == out.end()) out.push_back(std::move(buffer));
  }
  return out;
}
// Volume and file index of a path, or false. Outside the loader lock only.
bool identity(const std::wstring& path, BY_HANDLE_FILE_INFORMATION& info) noexcept {
  const HANDLE file = CreateFileW(path.c_str(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                  nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;
  const bool ok = GetFileInformationByHandle(file, &info) != 0;
  CloseHandle(file);
  return ok;
}
bool same_file(const std::wstring& a, const std::wstring& b) noexcept {
  BY_HANDLE_FILE_INFORMATION x{}, y{};
  return identity(a, x) && identity(b, y) && x.dwVolumeSerialNumber == y.dwVolumeSerialNumber &&
         x.nFileIndexHigh == y.nFileIndexHigh && x.nFileIndexLow == y.nFileIndexLow;
}
bool import_from_loader_dll(std::string_view dll) noexcept {
  for (const std::string_view name : {"kernel32", "kernelbase", "api-ms-win-core-libraryloader", "api-ms-win-core-file"}) {
    if (dll.size() < name.size()) continue;
    std::size_t i = 0;
    while (i < name.size() && folded(dll[i]) == name[i]) ++i;
    if (i == name.size()) return true;
  }
  return false;
}
State::Binding binding(const char* name) {
  const auto address = [&](const wchar_t* dll) -> void* {
    const auto module = GetModuleHandleW(dll);
    return module ? reinterpret_cast<void*>(GetProcAddress(module, name)) : nullptr;
  };
  return {name, address(L"kernel32.dll"), address(L"kernelbase.dll")};
}

// Points `module`'s imports of `function` at `replacement`. Every RVA is checked against the mapped
// image. A descriptor without an import name table (OriginalFirstThunk 0: its FirstThunk now holds
// addresses, not names) is matched by the bound address instead (R1-006). The slot is recorded
// before it is changed, so a record that cannot be stored leaves the slot alone (R1-002).
int hook_imports_recorded(void* module, const char* function, void* replacement, State* record, const State::Binding* standalone = nullptr) {
  auto* image = static_cast<std::uint8_t*>(module);
  if (!image) return 0;
  const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(image);
  if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 4096) return 0;
  const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(image + dos->e_lfanew);
  if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return 0;
  const std::uint64_t image_size = nt->OptionalHeader.SizeOfImage;
  const auto inside = [&](std::uint64_t rva, std::uint64_t size) { return rva < image_size && size <= image_size - rva; };
  const auto& directory = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
  if (!directory.VirtualAddress || !directory.Size || !inside(directory.VirtualAddress, directory.Size)) return 0;
  const auto* bound = standalone;
  if (record) {
    const auto found = std::find_if(record->bindings.begin(), record->bindings.end(),
                                    [&](const auto& item) { return item.name == function; });
    if (found == record->bindings.end()) return 0;
    bound = &*found;
  }
  int changed = 0;
  const auto change = [&](void** slot) {
    if (record) {
      if (record->hooked.size() == record->hooked.capacity()) {
        record->imports_full.store(true, std::memory_order_relaxed);
        return;
      }
      record->hooked.push_back({slot, *slot});
    }
    DWORD previous = 0;
    if (!VirtualProtect(slot, sizeof(void*), PAGE_READWRITE, &previous)) {
      if (record) record->hooked.pop_back();
      return;
    }
    *slot = replacement;
    DWORD ignored = 0;
    VirtualProtect(slot, sizeof(void*), previous, &ignored);
    ++changed;
  };
  // Walked like the Windows loader does, to the empty descriptor (some linkers understate Size), but
  // never past the image.
  const auto* descriptor = reinterpret_cast<const IMAGE_IMPORT_DESCRIPTOR*>(image + directory.VirtualAddress);
  for (std::uint64_t d = 0;
       inside(directory.VirtualAddress + d * sizeof(IMAGE_IMPORT_DESCRIPTOR), sizeof(IMAGE_IMPORT_DESCRIPTOR)) && descriptor[d].Name;
       ++d) {
    const IMAGE_IMPORT_DESCRIPTOR& entry = descriptor[d];
    if (!inside(entry.Name, 1) || !inside(entry.FirstThunk, sizeof(IMAGE_THUNK_DATA64))) continue;
    const char* dll = reinterpret_cast<const char*>(image + entry.Name);
    const auto room = static_cast<std::size_t>(image_size - entry.Name);
    const auto length = strnlen(dll, room);
    if (length == room || !import_from_loader_dll({dll, length})) continue;
    auto* slots = reinterpret_cast<IMAGE_THUNK_DATA64*>(image + entry.FirstThunk);
    if (!entry.OriginalFirstThunk) {
      for (std::uint64_t i = 0; inside(entry.FirstThunk + i * sizeof(IMAGE_THUNK_DATA64), sizeof(IMAGE_THUNK_DATA64)) &&
                                slots[i].u1.Function;
           ++i) {
        void** slot = reinterpret_cast<void**>(&slots[i].u1.Function);
        if (*slot != replacement && (*slot == bound->first || *slot == bound->second)) change(slot);
      }
      continue;
    }
    if (!inside(entry.OriginalFirstThunk, sizeof(IMAGE_THUNK_DATA64))) continue;
    const auto* names = reinterpret_cast<const IMAGE_THUNK_DATA64*>(image + entry.OriginalFirstThunk);
    for (std::uint64_t i = 0; inside(entry.OriginalFirstThunk + i * sizeof(IMAGE_THUNK_DATA64), sizeof(IMAGE_THUNK_DATA64)) &&
                              inside(entry.FirstThunk + i * sizeof(IMAGE_THUNK_DATA64), sizeof(IMAGE_THUNK_DATA64)) &&
                              names[i].u1.AddressOfData;
         ++i) {
      if (IMAGE_SNAP_BY_ORDINAL64(names[i].u1.Ordinal)) continue;
      const std::uint64_t name_rva = names[i].u1.AddressOfData;
      if (!inside(name_rva, sizeof(IMAGE_IMPORT_BY_NAME))) continue;
      const auto* by_name = reinterpret_cast<const IMAGE_IMPORT_BY_NAME*>(image + name_rva);
      const std::size_t name_room = static_cast<std::size_t>(image_size - name_rva - offsetof(IMAGE_IMPORT_BY_NAME, Name));
      const char* text = reinterpret_cast<const char*>(by_name->Name);
      if (strnlen(text, name_room) == name_room || std::strcmp(text, function) != 0) continue;
      void** slot = reinterpret_cast<void**>(&slots[i].u1.Function);
      if (*slot != replacement) change(slot);
    }
  }
  return changed;
}

void hook_loads(State& s, void* module) {
  if (s.overrides.empty() && s.dependencies.empty()) return;
  hook_imports_recorded(module, "LoadLibraryA", reinterpret_cast<void*>(&hook_load_a), &s);
  hook_imports_recorded(module, "LoadLibraryW", reinterpret_cast<void*>(&hook_load_w), &s);
  hook_imports_recorded(module, "LoadLibraryExA", reinterpret_cast<void*>(&hook_load_ex_a), &s);
  hook_imports_recorded(module, "LoadLibraryExW", reinterpret_cast<void*>(&hook_load_ex_w), &s);
}

void hook_searches(State& s, void* module, std::wstring_view base_name) {
  if (s.hidden.empty() || !same(base_name, kSearchModule)) return;
  int changed = hook_imports_recorded(module, "FindFirstFileA", reinterpret_cast<void*>(&hook_find_first_a), &s);
  changed += hook_imports_recorded(module, "FindFirstFileW", reinterpret_cast<void*>(&hook_find_first_w), &s);
  changed += hook_imports_recorded(module, "FindFirstFileExW", reinterpret_cast<void*>(&hook_find_first_ex_w), &s);
  changed += hook_imports_recorded(module, "FindNextFileA", reinterpret_cast<void*>(&hook_find_next_a), &s);
  changed += hook_imports_recorded(module, "FindNextFileW", reinterpret_cast<void*>(&hook_find_next_w), &s);
  changed += hook_imports_recorded(module, "FindClose", reinterpret_cast<void*>(&hook_find_close), &s);
  s.search_count.store(changed, std::memory_order_release);
}

void hook_reads(State& s, void* module, std::wstring_view base_name) {
  if (s.read_redirects.empty() || !same(base_name, kSearchModule)) return;
  int changed = hook_imports_recorded(module, "CreateFileA", reinterpret_cast<void*>(&hook_create_a), &s);
  changed += hook_imports_recorded(module, "CreateFileW", reinterpret_cast<void*>(&hook_create_w), &s);
  changed += hook_imports_recorded(module, "GetFileAttributesExA", reinterpret_cast<void*>(&hook_attributes_a), &s);
  changed += hook_imports_recorded(module, "GetFileAttributesExW", reinterpret_cast<void*>(&hook_attributes_w), &s);
  s.read_count.store(changed, std::memory_order_release);
}

bool game_module(const State& s, std::wstring_view path) noexcept {
  for (const auto& prefix : s.root_prefixes) {
    if (!spelled(path, prefix, false)) continue;
    bool unc = false;
    const auto rest = plain(path, unc).substr(prefix.size() - (unc ? 2 : 0));
    constexpr std::wstring_view loader = L"native-loader\\";
    return !rest.empty() && !(rest.size() >= loader.size() && same(rest.substr(0, loader.size()), loader));
  }
  return false;
}

PreparedGroup prepare_group(const State& s, const manifest::PatchSet& set, std::string source) {
  PreparedGroup group;
  group.module = set.module;
  group.basename.assign(set.module.begin(), set.module.end());
  group.path = s.bin_folder + L"\\" + group.basename;
  group.basenames.push_back(group.basename);
  for (const auto& spelling : spellings_of(group.path)) {
    const auto name = spelling.substr(spelling.rfind(L'\\') + 1);
    if (std::find(group.basenames.begin(), group.basenames.end(), name) == group.basenames.end()) group.basenames.push_back(name);
  }
  for (const auto& prefix : s.root_prefixes)
    for (const auto& name : group.basenames) group.paths.push_back(prefix + L"bin\\win64\\" + name);
  group.source = std::move(source);
  group.results = std::make_unique<std::atomic<std::uint64_t>[]>(set.patches.size());
  for (const auto& spec : set.patches) group.patches.push_back({spec.name, patch::compile(spec)});
  return group;
}

void record(PreparedGroup& group, std::size_t i, patch::Code code) noexcept {
  auto& slot = group.results[i];
  const auto previous = slot.load(std::memory_order_relaxed);
  const auto count = previous >> 9;
  const bool missed = (previous & 256) || code == patch::Code::mapped_before_activation;
  slot.store(((count + 1) << 9) | (missed ? 256 : 0) | static_cast<unsigned>(code), std::memory_order_release);
}

// A module named like a signed target and mapped outside every spelling of the game root (a junction to
// it, a spelling Windows did not give at start-up): the target cannot be told apart from another file
// without file I/O, which a notification must not do, so the row says so instead of staying away (N5).
bool unrecognised(const PreparedGroup& group, std::wstring_view name) noexcept {
  if (group.source.empty()) return false;
  for (const auto& known : group.basenames) if (same(name, known)) return true;
  return false;
}

void handle(State& s, ULONG kind, void* base, std::size_t size, std::wstring_view path, std::wstring_view name) noexcept {
  // The layer lives under native-loader, outside game_module. A mapping is evidence of the DLL
  // only. Windows delivers this before its entry point, well before any overlay could be drawn.
  if (!s.reshade_paths.empty() && any_spelling(path, s.reshade_paths, true)) {
    s.reshade.store(kind == kLoaded ? LayerMapping::mapped : LayerMapping::unmapped, std::memory_order_release);
    request_write(s);
  }
  if (!game_module(s, path)) {
    if (kind != kLoaded) return;
    bool changed = false;
    AcquireSRWLockExclusive(&s.phase);  // `tracking` and the selection are published under it
    const bool selected = s.signed_ready.load(std::memory_order_relaxed);
    if (s.tracking) for (auto& group : s.selected.groups) {
      if (!unrecognised(group, name)) continue;
      if (!selected) { group.unrecognised = true; continue; }
      for (std::size_t i = 0; i < group.patches.size(); ++i) record(group, i, patch::Code::unrecognised_path);
      changed = true;
    }
    ReleaseSRWLockExclusive(&s.phase);
    if (changed) request_write(s);
    return;
  }
  AcquireSRWLockExclusive(&s.phase);
  const bool selected = s.signed_ready.load(std::memory_order_relaxed);
  if (!selected && s.tracking) {
    for (auto& group : s.selected.groups) {
      if (!group.source.empty() && any_spelling(path, group.paths, true)) {
        group.saw_event = true;
        group.mapped = kind == kLoaded;
      }
    }
  }
  ReleaseSRWLockExclusive(&s.phase);
  if (kind != kLoaded) {
    const auto start = reinterpret_cast<std::uintptr_t>(base);
    std::erase_if(s.hooked, [&](const Hooked& h) {
      const auto address = reinterpret_cast<std::uintptr_t>(h.slot);
      return address >= start && address - start < size;
    });
    return;
  }
  auto& selection = selected ? s.selected : s.manifest;
  bool changed = false;
  for (auto& group : selection.groups) {
    if (group.source.empty() ? !any_spelling(name, group.basenames, true) : !any_spelling(path, group.paths, true)) continue;
    for (std::size_t i = 0; i < group.patches.size(); ++i)
      record(group, i, patch::apply_compiled(base, size, group.patches[i].bytes).code);
    changed = true;
  }
  if (!s.overrides.empty() || !s.dependencies.empty()) {
    hook_loads(s, base);
    s.seen.fetch_add(1, std::memory_order_relaxed);
    changed = true;
  }
  if (same(name, kSearchModule)) {
    hook_searches(s, base, name);
    hook_reads(s, base, name);
    changed = true;
  }
  if (changed) request_write(s);
}
VOID CALLBACK on_dll(ULONG reason, const LdrData* data, PVOID opaque) {
  if ((reason != kLoaded && reason != 2) || !data || !data->full_name || !data->base_name) return;
  auto& s = *static_cast<State*>(opaque);
  if (!s.active.load(std::memory_order_acquire)) return;
#ifdef NL_TEST_HOOKS
  notifying = true;
#endif
  __try {
    handle(s, reason, data->base, data->size, {data->full_name->buffer, data->full_name->length / sizeof(wchar_t)},
           {data->base_name->buffer, data->base_name->length / sizeof(wchar_t)});
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    s.imports_full.store(true, std::memory_order_release);
    request_write(s);
  }
#ifdef NL_TEST_HOOKS
  notifying = false;
#endif
}

// Undoes what install() changed: no more notifications, every hook a pass-through, every recorded
// import slot back. The state stays published and allocated (see g_state).
void deactivate(State& s) noexcept {
  if (!s.active.exchange(false, std::memory_order_acq_rel)) return;
  SetEvent(s.wake);
  if (s.cookie && s.unregister) {
    s.unregister(s.cookie);
    s.cookie = nullptr;
  }
  for (auto it = s.hooked.rbegin(); it != s.hooked.rend(); ++it) {
    DWORD previous = 0;
    if (VirtualProtect(it->slot, sizeof(void*), PAGE_READWRITE, &previous)) {
      *it->slot = it->original;
      DWORD ignored = 0;
      VirtualProtect(it->slot, sizeof(void*), previous, &ignored);
    }
  }
}

}  // namespace

int hook_imports(void* module, const char* function, void* replacement) {
  const auto addresses = binding(function);
  return hook_imports_recorded(module, function, replacement, nullptr, &addresses);
}

bool install(Setup setup, std::string& error) {
  if (const State* current = state(); current && current->active.load(std::memory_order_acquire)) {
    error = "module hooks are already installed";
    return false;
  }
  const HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
  const HMODULE kernel32 = GetModuleHandleW(L"kernel32.dll");
  const auto reg = ntdll ? reinterpret_cast<Register>(GetProcAddress(ntdll, "LdrRegisterDllNotification")) : nullptr;
  const auto unreg = ntdll ? reinterpret_cast<Unregister>(GetProcAddress(ntdll, "LdrUnregisterDllNotification")) : nullptr;
  if (!reg || !unreg || !kernel32) {
    error = "LdrRegisterDllNotification is not available";
    return false;
  }
  auto fresh = std::make_unique<State>();
  fresh->load_a = reinterpret_cast<LoadA>(GetProcAddress(kernel32, "LoadLibraryA"));
  fresh->load_w = reinterpret_cast<LoadW>(GetProcAddress(kernel32, "LoadLibraryW"));
  fresh->load_ex_a = reinterpret_cast<LoadExA>(GetProcAddress(kernel32, "LoadLibraryExA"));
  fresh->load_ex_w = reinterpret_cast<LoadExW>(GetProcAddress(kernel32, "LoadLibraryExW"));
  fresh->find_first_a = reinterpret_cast<FindFirstA>(GetProcAddress(kernel32, "FindFirstFileA"));
  fresh->find_first_w = reinterpret_cast<FindFirstW>(GetProcAddress(kernel32, "FindFirstFileW"));
  fresh->find_first_ex_w = reinterpret_cast<FindFirstExW>(GetProcAddress(kernel32, "FindFirstFileExW"));
  fresh->find_next_a = reinterpret_cast<FindNextA>(GetProcAddress(kernel32, "FindNextFileA"));
  fresh->find_next_w = reinterpret_cast<FindNextW>(GetProcAddress(kernel32, "FindNextFileW"));
  fresh->find_close = reinterpret_cast<FindCloseFn>(GetProcAddress(kernel32, "FindClose"));
  fresh->create_a = reinterpret_cast<CreateA>(GetProcAddress(kernel32, "CreateFileA"));
  fresh->create_w = reinterpret_cast<CreateW>(GetProcAddress(kernel32, "CreateFileW"));
  fresh->attributes_a = reinterpret_cast<AttributesA>(GetProcAddress(kernel32, "GetFileAttributesExA"));
  fresh->attributes_w = reinterpret_cast<AttributesW>(GetProcAddress(kernel32, "GetFileAttributesExW"));
  if (!fresh->load_a || !fresh->load_w || !fresh->load_ex_a || !fresh->load_ex_w || !fresh->find_first_a || !fresh->find_first_w ||
      !fresh->find_first_ex_w || !fresh->find_next_a || !fresh->find_next_w || !fresh->find_close) {
    error = "LoadLibrary or FindFirstFile functions not found";
    return false;
  }
  fresh->unregister = unreg;
  const std::wstring root = lower(full_path(setup.root.native()));
  fresh->root_prefix = root.back() == L'\\' ? root : root + L'\\';
  for (auto spelling : spellings_of(full_path(setup.root.native()))) {
    if (spelling.back() != L'\\') spelling += L'\\';
    if (std::find(fresh->root_prefixes.begin(), fresh->root_prefixes.end(), spelling) == fresh->root_prefixes.end())
      fresh->root_prefixes.push_back(std::move(spelling));
  }
  if (std::find(fresh->root_prefixes.begin(), fresh->root_prefixes.end(), fresh->root_prefix) == fresh->root_prefixes.end())
    fresh->root_prefixes.insert(fresh->root_prefixes.begin(), fresh->root_prefix);
  fresh->loader_prefix = fresh->root_prefix + L"native-loader\\";
  fresh->bin_folder = fresh->root_prefix + L"bin\\win64";
  if (setup.reshade_library.is_absolute())
    fresh->reshade_paths = spellings_of(full_path(setup.reshade_library.native()));
  for (const auto& [module, file] : setup.overrides) {
    std::wstring wide(module.begin(), module.end());  // validated: [a-z0-9_]+.dll
    fresh->overrides.emplace_back(lower(wide), full_path(file.native()));
  }
  for (const auto& name : setup.hidden_addons) fresh->hidden.push_back(lower(std::wstring(name.begin(), name.end())));  // ASCII
  for (const auto& [module, files] : setup.dependencies) {
    std::vector<std::wstring> paths;
    for (const auto& file : files) paths.push_back(full_path(file.native()));
    fresh->dependencies.emplace_back(lower(full_path(module.native())), std::move(paths));
  }
  fresh->addons_folder = fresh->root_prefix + L"garrysmod\\addons";
  if (!setup.accelerator_marker.empty())
    fresh->grant_probe_folder = fresh->root_prefix + L"garrysmod\\data\\native-loader\\status.json";
  if (!setup.read_redirects.empty() && (!fresh->create_a || !fresh->create_w || !fresh->attributes_a || !fresh->attributes_w)) {
    error = "native package presentation: filesystem functions not found";
    return false;
  }
  for (const auto& [source, replacement] : setup.read_redirects) {
    const auto normalized = std::filesystem::absolute(replacement).lexically_normal();
    auto relative = fs::utf8(normalized.lexically_relative(std::filesystem::absolute(setup.root).lexically_normal()));
    std::replace(relative.begin(), relative.end(), '\\', '/');
    if (!relative.starts_with("native-loader/presentation/")) {
      error = "native package presentation: replacement is outside its cache";
      return false;
    }
    fs::refuse_links(setup.root, relative);
    const auto info = fs::stat(normalized);
    if (!info.exists || info.link || info.directory) continue;
    fresh->read_redirects.push_back({read_path(source.native()), normalized.native(), relative, info.size, info.mtime});
  }
  for (const auto& group : setup.patch_sets) fresh->manifest.groups.push_back(prepare_group(*fresh, group.set, {}));
  for (const auto* name : {"LoadLibraryA","LoadLibraryW","LoadLibraryExA","LoadLibraryExW","FindFirstFileA",
       "FindFirstFileW","FindFirstFileExW","FindNextFileA","FindNextFileW","FindClose","CreateFileA","CreateFileW",
       "GetFileAttributesExA","GetFileAttributesExW"}) fresh->bindings.push_back(binding(name));
  fresh->setup = std::move(setup);
  // Slot rollback records are bounded before the first loader notification.
  fresh->hooked.reserve(16384);
  fresh->wake = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  fresh->flushed = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  if (!fresh->wake || !fresh->flushed) {
    if (fresh->wake) CloseHandle(fresh->wake);
    if (fresh->flushed) CloseHandle(fresh->flushed);
    error = "cannot create session report event";
    return false;
  }
  const auto writer = CreateThread(nullptr, 0, writer_main, fresh.get(), 0, nullptr);
  if (!writer) { CloseHandle(fresh->wake); CloseHandle(fresh->flushed); error = "cannot start session report writer"; return false; }
  CloseHandle(writer);
  State& s = *fresh;
  g_state.store(fresh.release(), std::memory_order_release);

  // From here on hooks can be reached: any failure undoes everything recorded so far (R1-002).
  try {
    // Modules mapped already (gmod.exe and whatever it imports) get their hooks now.
    const HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE, GetCurrentProcessId());
    if (snapshot != INVALID_HANDLE_VALUE) {
      MODULEENTRY32W entry{};
      entry.dwSize = sizeof(entry);
      for (BOOL more = Module32FirstW(snapshot, &entry); more; more = Module32NextW(snapshot, &entry)) {
        if (!game_module(s, lower(entry.szExePath))) continue;
        hook_loads(s, entry.modBaseAddr);
        hook_searches(s, entry.modBaseAddr, entry.szModule);
        hook_reads(s, entry.modBaseAddr, entry.szModule);
      }
      CloseHandle(snapshot);
    }
    const LONG status = reg(0, &on_dll, &s, &s.cookie);
    if (status < 0) {
      error = "LdrRegisterDllNotification failed (NTSTATUS " + std::to_string(static_cast<unsigned long>(status)) + ")";
      deactivate(s);
      return false;
    }
    // Check pre-existing mappings after registration. A load or unload seen during the lookup wins.
    for (const auto& path : s.reshade_paths) {
      if (!GetModuleHandleW(path.c_str())) continue;
      auto expected = LayerMapping::unseen;
      s.reshade.compare_exchange_strong(expected, LayerMapping::mapped, std::memory_order_release);
      break;
    }
  } catch (const std::exception& e) {
    error = std::string("module hooks could not be installed: ") + e.what();
    deactivate(s);
    return false;
  }
  request_write(s);
  return true;
}

std::size_t prepare_signed(const render_recipes::Verified& verified) {
  auto* s = state();
  if (!s || !s->active.load() || s->tracking) throw std::runtime_error("no available module watcher for signed recipes");
  Selection selection;
  for (const auto& group : verified.file.sets)
    if (group.applicable) selection.groups.push_back(prepare_group(*s, group.set,
        R"(, "source": "signed-file", "label": )" + json::quote(group.label)));
  for (const auto& original : s->setup.patch_sets) {
    auto set = original.set;
    if (original.reviewed_owner) {
      std::erase_if(set.patches, [&](const manifest::Patch& patch) {
        return render_recipes::contains(verified.file, set.module, patch);
      });
    }
    if (!set.patches.empty()) selection.groups.push_back(prepare_group(*s, set, {}));
  }
  selection.receipt = render_recipes::receipt_json(verified.receipt);
  selection.skipped = render_recipes::skipped_json(verified.skipped);
  std::size_t count = 0;
  for (const auto& group : selection.groups) count += group.patches.size();
  s->selected = std::move(selection);
  AcquireSRWLockExclusive(&s->phase);
  s->tracking = true;
  ReleaseSRWLockExclusive(&s->phase);
  // Register observation first. A map/unmap during this lookup supersedes the initial observation. A module
  // of the target's name loaded under any spelling is the target when it is the same file (N5); one that is
  // another file outside the game cannot be told apart later, in a notification, and is reported.
  std::vector<std::pair<std::wstring, std::wstring>> loaded;  // lower-case base name, full path
  if (const HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE, GetCurrentProcessId()); snapshot != INVALID_HANDLE_VALUE) {
    MODULEENTRY32W entry{};
    entry.dwSize = sizeof(entry);
    for (BOOL more = Module32FirstW(snapshot, &entry); more; more = Module32NextW(snapshot, &entry))
      loaded.emplace_back(lower(entry.szModule), entry.szExePath);
    CloseHandle(snapshot);
  }
  for (auto& group : s->selected.groups) {
    if (group.source.empty()) continue;
    bool mapped = false, other = false;
    for (const auto& spelling : group.paths) mapped = mapped || GetModuleHandleW(spelling.c_str()) != nullptr;
    for (const auto& [name, path] : loaded) {
      if (mapped || std::find(group.basenames.begin(), group.basenames.end(), name) == group.basenames.end()) continue;
      if (same_file(path, group.path)) mapped = true;
      else if (!game_module(*s, lower(path))) other = true;
    }
    AcquireSRWLockExclusive(&s->phase);
    if (!group.saw_event) group.mapped = mapped;
    if (!mapped && other) group.unrecognised = true;
    ReleaseSRWLockExclusive(&s->phase);
  }
  return count;
}
void publish_signed() noexcept {
  auto& s = *state();
  AcquireSRWLockExclusive(&s.phase);
  for (auto& group : s.selected.groups) {
    if (group.mapped) for (std::size_t i = 0; i < group.patches.size(); ++i)
      record(group, i, patch::Code::mapped_before_activation);
    else if (group.unrecognised) for (std::size_t i = 0; i < group.patches.size(); ++i)
      record(group, i, patch::Code::unrecognised_path);
  }
  s.signed_ready.store(true, std::memory_order_release);
  ReleaseSRWLockExclusive(&s.phase);
  request_write(s);
}

void uninstall() noexcept {
  if (State* s = state()) deactivate(*s);
}

namespace {
std::string snapshot(State* s) {
  const std::string written = utc_now();
  AcquireSRWLockShared(&s->lock);
  struct Unlock { SRWLOCK* lock; ~Unlock() { ReleaseSRWLockShared(lock); } } unlock{&s->lock};
  std::string out = "{\n  \"schema\": 1,\n  \"utc\": " + json::quote(written) + ",\n" + s->setup.session_json_base +
                    "  \"render_recipes\": ";
  const bool selected = s->signed_ready.load(std::memory_order_acquire);
  out += selected ? std::string_view(s->selected.receipt) : std::string_view("null");
  out += ",\n  \"render_recipe_not_applicable\": ";
  out += selected ? std::string_view(s->selected.skipped) : std::string_view("[]");
  if (!s->reshade_paths.empty()) {
    const auto mapping = s->reshade.load(std::memory_order_acquire);
    out += ",\n  \"reshade\": {\"layer_dll_seen\": ";
    out += mapping == LayerMapping::unseen ? "false" : "true";
    out += ", \"layer_dll_mapped\": ";
    out += mapping == LayerMapping::mapped ? "true}" : "false}";
  }
  out += ",\n  \"patches\": [";
  bool first = true;
  const auto append = [&](const Selection& selection) {
    for (const auto& group : selection.groups) for (std::size_t i = 0; i < group.patches.size(); ++i) {
      const auto value = group.results[i].load(std::memory_order_acquire);
      if (!value) continue;
      const bool signed_recipe = !group.source.empty();
      const auto code = static_cast<patch::Code>(value & 255);
      out += (first ? "\n    " : ",\n    ") + std::string("{\"module\":") + json::quote(group.module) +
             ",\"name\":" + json::quote(group.patches[i].name) + ",\"result\":" + json::quote(patch::outcome(code, signed_recipe)) +
             ",\"reason\":" + json::quote(patch::reason(code, signed_recipe)) + ",\"observations\":" + std::to_string(value >> 9) +
             ((value & 256) ? ",\"missed_before_activation\":true" : "") +
             (signed_recipe ? group.source : ",\"source\":\"manifest\"") + "}";
      first = false;
    }
  };
  append(s->manifest);
  if (selected) append(s->selected);
  out += "],\n";
  out += "  \"overrides\": [";
  for (std::size_t i = 0; i < s->overrides_done.size(); ++i) out += (i ? ",\n    " : "\n    ") + s->overrides_done[i];
  out += s->overrides_done.empty() ? "],\n" : "\n  ],\n";
  const auto strings = [](const auto& items) {
    std::string list = "[";
    for (std::size_t i = 0; i < items.size(); ++i) list += (i ? ", " : "") + json::quote(items[i]);
    return list + "]";
  };
  std::vector<std::string> configured;
  for (const auto& name : s->hidden)
    if (s->grant_probe_folder.empty() || name != L"nlloadaccel") configured.push_back(narrow(name));
  const auto counts = [&](int n) {
    return n < 0 ? std::string("[]") : strings(std::vector<std::string>{"filesystem_stdio.dll (" + std::to_string(n) + " imports)"});
  };
  out += "  \"hidden_addons\": {\"folders\": " + strings(configured) + ", \"left_out\": " + strings(s->hidden_seen) +
         ", \"search_hooks\": " + counts(s->search_count.load()) + "},\n";
  std::vector<std::string> dependent;
  for (const auto& item : s->dependencies) dependent.push_back(narrow(item.first));
  out += "  \"module_dependencies\": {\"modules\": " + strings(dependent) + ", \"loaded\": [";
  for (std::size_t i = 0; i < s->dependencies_done.size(); ++i) out += (i ? ", " : "") + s->dependencies_done[i];
  out += "]},\n";
  std::vector<std::string> presented;
  for (const auto& item : s->read_redirects) presented.push_back(narrow(item.source));
  out += "  \"package_presentation\": {\"configured\": " + strings(presented) + ", \"read\": " + strings(s->reads_seen) +
         ", \"hooks\": " + counts(s->read_count.load()) + "},\n";
  std::vector<std::string> notes;
  if (s->writer_error.load()) notes.emplace_back("an earlier session report write failed");
  if (s->imports_full.load()) notes.emplace_back("module import hooks were incomplete");
  if (s->search_count.load() == 0) notes.emplace_back("no file-search imports found to hook");
  if (s->read_count.load() == 0) notes.emplace_back("no filesystem read imports found");
  out += "  \"notes\": " + strings(notes) + ",\n";
  out += "  \"hooked_modules\": " + std::to_string(s->seen.load()) + "\n}\n";
  return out;
}

// Serialize from snapshot capture through atomic rename, including across a rolled-back watcher.
SRWLOCK disk_writer = SRWLOCK_INIT;
void write_report(State& s) noexcept {
  AcquireSRWLockExclusive(&disk_writer);
  struct Release { ~Release() { ReleaseSRWLockExclusive(&disk_writer); } } release;
  if (&s != state() || !s.active.load()) return;
  try {
    const auto folder = fs::join(s.setup.root, status::kDirectory);
    if (!fs::stat(folder).directory) return;  // status::write signals again after creating it
    constexpr std::string_view file = "garrysmod/data/native-loader/session.json";
    const auto tmp = std::string(file) + ".tmp-" + std::to_string(GetCurrentProcessId());
    fs::refuse_links(s.setup.root, file);
    fs::refuse_links(s.setup.root, tmp);
    auto& disk = fs::win32();
    const auto path = fs::join(s.setup.root, tmp);
    if (fs::stat(path).exists) disk.remove_file(path);
    const auto json = snapshot(&s);
#ifdef NL_TEST_HOOKS
    if (auto ready = barrier_ready.exchange(nullptr)) {
      SetEvent(ready);
      WaitForSingleObject(barrier_resume.load(), 10000);
    }
#endif
    auto stream = disk.create_file(path);
    stream->write(json.data(), json.size());
    stream->close();
    // A rollback can retire this watcher during I/O. The next writer uses the same PID and
    // temporary file, so discard our own stale data while still holding disk_writer.
    if (&s != state() || !s.active.load()) {
      disk.remove_file(path);
      return;
    }
    disk.move(path, fs::join(s.setup.root, file), true);
  } catch (...) {
    if (!s.writer_error.exchange(true)) {
      try {
        constexpr auto log = "native-loader/logs/loader.log";
        fs::refuse_links(s.setup.root, log);
        HANDLE h = CreateFileW(fs::long_path(fs::join(s.setup.root, log)).c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE,
                               nullptr, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
        if (h != INVALID_HANDLE_VALUE) {
          constexpr char line[] = "session.report_error=could not write session.json\r\n";
          DWORD n{}; WriteFile(h, line, sizeof(line) - 1, &n, nullptr); CloseHandle(h);
        }
      } catch (...) {}
    }
  }
}
DWORD WINAPI writer_main(void* opaque) noexcept {
  auto& s = *static_cast<State*>(opaque);
  while (WaitForSingleObject(s.wake, INFINITE) == WAIT_OBJECT_0 && s.active.load()) {
    const auto generation = s.requested.load(std::memory_order_acquire);
    write_report(s);
    s.written.store(generation, std::memory_order_release);
    SetEvent(s.flushed);
  }
  SetEvent(s.flushed);
  return 0;
}
}  // namespace
#ifdef NL_TEST_HOOKS
bool inside_notification_for_test() noexcept { return notifying; }
void writer_barrier_for_test(void* ready, void* resume) noexcept {
  barrier_resume.store(resume);
  barrier_ready.store(ready);
}
#endif
std::string results_json() { return state() ? snapshot(state()) : "{}"; }
void write_session_json() noexcept {
  if (auto* s = state(); s && s->active.load()) request_write(*s);
}
bool flush_session_json(unsigned long timeout_ms) noexcept {
  auto* s = state();
  if (!s || !s->active.load()) return false;
  request_write(*s);
  const auto target = s->requested.load(std::memory_order_acquire);
  const auto deadline = GetTickCount64() + timeout_ms;
  while (s->written.load(std::memory_order_acquire) < target) {
    const auto now = GetTickCount64();
    if (now >= deadline || !s->active.load()) return false;
    WaitForSingleObject(s->flushed, static_cast<DWORD>(deadline - now));
  }
  return true;
}
}  // namespace nl::proxy::modules
