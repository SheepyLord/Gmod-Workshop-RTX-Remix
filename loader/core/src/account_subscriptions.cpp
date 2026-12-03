#include "nl/account_subscriptions.h"
#include "nl/fs.h"
#include "nl/paths.h"
#include "nl/vdf.h"
#include <windows.h>
#include <algorithm>
#include <charconv>

namespace nl::account {
namespace {

Subscriptions unknown(const char* reason, bool transient = false) {
  Subscriptions result;
  result.known = false;
  result.reason = reason;
  result.transient = transient;
  return result;
}

#ifndef NL_TEST_HOOKS
bool registry_value(const wchar_t* key, const wchar_t* name, DWORD flags, void* buffer, DWORD size) {
  wchar_t system[MAX_PATH]{};
  const UINT length = GetSystemDirectoryW(system, MAX_PATH);
  if (!length || length >= MAX_PATH) return false;
  const HMODULE library = LoadLibraryW((std::filesystem::path(system) / L"advapi32.dll").c_str());
  if (!library) return false;
  const auto get_value = reinterpret_cast<decltype(&RegGetValueW)>(GetProcAddress(library, "RegGetValueW"));
  const LSTATUS result = get_value ? get_value(HKEY_CURRENT_USER, key, name, flags, nullptr, buffer, &size) : ERROR_PROC_NOT_FOUND;
  FreeLibrary(library);
  return result == ERROR_SUCCESS;
}
#endif

std::uint32_t active_user(bool recheck) {
#ifdef NL_TEST_HOOKS
  wchar_t value[16]{};
  const DWORD count = GetEnvironmentVariableW(recheck ? L"NL_TEST_STEAM_ACCOUNT_AFTER" : L"NL_TEST_STEAM_ACCOUNT", value, 16);
  if (recheck && !count && GetLastError() == ERROR_ENVVAR_NOT_FOUND) return active_user(false);
  if (!count || count >= 16) return 0;
  std::uint64_t id = 0;
  for (wchar_t c : std::wstring_view(value, count)) {
    if (c < L'0' || c > L'9') return 0;
    id = id * 10 + (c - L'0');
    if (id > UINT32_MAX) return 0;
  }
  return static_cast<std::uint32_t>(id);
#else
  (void)recheck;
  DWORD id = 0;
  return registry_value(L"Software\\Valve\\Steam\\ActiveProcess", L"ActiveUser", RRF_RT_REG_DWORD, &id, sizeof(id)) ? id : 0;
#endif
}

#ifdef NL_TEST_HOOKS
// Test hook: Steam rewriting the list while the loader reads it. Once per process, after the first
// read's bytes and before its second look at the file, the list is replaced by the named file.
void rewrite_during_read(const std::filesystem::path& list) {
  static bool done = false;
  wchar_t replacement[1024]{};
  const DWORD length = GetEnvironmentVariableW(L"NL_TEST_STEAM_REWRITE", replacement, 1024);
  if (done || !length || length >= 1024) return;
  done = true;
  CopyFileW(replacement, list.c_str(), FALSE);
}
#endif

bool item_id(std::string_view value) {
  std::uint64_t parsed = 0;
  if (value.empty() || value.front() == '0') return false;
  const auto [end, error] = std::from_chars(value.data(), value.data() + value.size(), parsed);
  return error == std::errc{} && end == value.data() + value.size();
}

bool digits(std::string_view text) {
  return !text.empty() && std::all_of(text.begin(), text.end(), [](char c) { return c >= '0' && c <= '9'; });
}

}  // namespace

const char* name(State state) {
  switch (state) {
    case State::enabled: return "enabled";
    case State::disabled: return "disabled";
    case State::not_listed: return "not listed";
    default: return "unknown";
  }
}

const char* explanation(State state) {
  switch (state) {
    case State::enabled: return "subscribed and enabled for this Steam account";
    case State::disabled: return "switched off for this Steam account";
    case State::not_listed: return "not subscribed with this Steam account";
    default: return "this Steam account's entry for the item could not be read";
  }
}

State Subscriptions::state(std::string_view id) const {
  if (!known) return State::unknown;
  const auto found = items.find(id);
  return found == items.end() ? State::not_listed : found->second;
}

// Tolerant of what the loader does not need (ADR 0313): other values beside the list, other scalars
// in it and other fields in an entry are ignored, and a block without an item identifier under a key
// that is not a number is not a subscription. What cannot be attributed to one item (a numbered entry
// without a readable identifier) makes the whole list unknown; what can (an unfamiliar switch, two
// entries that disagree) makes only that item unknown.
Subscriptions parse(std::string_view text) {
  if (text.size() > kMaxBytes) return unknown("the subscriptions file exceeds 4 MiB");
  if (text.find('\0') != text.npos) return unknown("the subscriptions file contains invalid text", true);
  if (text.find_first_not_of(" \t\r\n") == text.npos) return unknown("the subscriptions file is empty", true);
  vdf::Node top;
  try {
    top = vdf::parse_strict(text);
  } catch (const vdf::Error&) {
    return unknown("the subscriptions file is incomplete or malformed", true);
  }
  const vdf::Node* list = nullptr;
  for (const auto& [root_name, node] : top.children) {
    if (paths::fold(root_name) != "subscribedfiles") continue;
    if (list || !node.block) return unknown("the subscriptions file has an unfamiliar format");
    list = &node;
  }
  if (!list) return unknown("the subscriptions file has an unfamiliar format");
  bool app = false;
  Subscriptions result;
  result.known = true;
  result.reason = "read the signed-in account's subscriptions for Garry's Mod";
  for (const auto& [key, entry] : list->children) {
    if (paths::fold(key) == "appid") {
      if (app || entry.block || entry.value != "4000") return unknown("the subscriptions file does not identify app 4000 unambiguously");
      app = true;
      continue;
    }
    if (!entry.block) continue;  // time_last_updated, or a value a later Steam adds: no item's state
    std::optional<std::string_view> id;
    bool readable_id = true;
    std::optional<State> state;
    bool unfamiliar_switch = false;
    for (const auto& [field, value] : entry.children) {
      const auto folded = paths::fold(field);
      if (folded == "publishedfileid") {
        if (value.block || !item_id(value.value) || (id && *id != value.value)) readable_id = false;
        else id = value.value;
      } else if (folded == "disabled_locally") {
        if (value.block || (value.value != "0" && value.value != "1")) {
          unfamiliar_switch = true;
          continue;
        }
        const auto next = value.value == "1" ? State::disabled : State::enabled;
        if (state && *state != next) unfamiliar_switch = true;
        state = next;
      }
    }
    if (!readable_id || (!id && digits(key))) return unknown("a subscription has no readable item identifier");
    if (!id) continue;  // a block of another kind
    const auto value = unfamiliar_switch ? State::unknown : state.value_or(State::enabled);
    const auto [found, inserted] = result.items.emplace(std::string(*id), value);
    if (!inserted && found->second != value) found->second = State::unknown;  // two entries disagree
  }
  if (!app) return unknown("the subscriptions file does not identify app 4000");
  return result;
}

Subscriptions read(const std::filesystem::path& steam, std::uint32_t account) {
  if (!account) return unknown("Steam has no signed-in account (Steam is closed or nobody is signed in)");
  if (!steam.is_absolute()) return unknown("Steam's folder could not be read");
  try {
    // The folders on the way may be junctions (players move Steam's folders with them): only the
    // list itself must be an ordinary file, which open_for_reading also checks.
    const auto folder = fs::join(steam, "userdata/" + std::to_string(account));
    if (!fs::stat(folder).directory) return unknown("the signed-in account's folder is missing or unreadable");
    const auto ugc = fs::stat(folder / L"ugc");
    if (ugc.exists && !ugc.directory) return unknown("the account's subscriptions folder is not a directory");
    const auto path = folder / L"ugc" / L"4000_subscriptions.vdf";
    const auto file = fs::stat(path);
    if (!file.exists) {
      if (!fs::stat(folder).directory) return unknown("the signed-in account's folder disappeared during the read", true);
      Subscriptions none;
      none.known = true;
      none.reason = "the account folder exists and contains no subscriptions file for Garry's Mod";
      return none;
    }
    if (file.directory || file.link) return unknown("the subscriptions file is not an ordinary file");
    if (file.size > kMaxBytes) return unknown("the subscriptions file exceeds 4 MiB");
    const auto bytes = fs::read_file(path, kMaxBytes);
#ifdef NL_TEST_HOOKS
    rewrite_during_read(path);
#endif
    const auto after = fs::stat(path);
    if (!after.exists || after.link || after.directory || after.size != file.size || after.mtime != file.mtime)
      return unknown("the subscriptions file changed during the read", true);
    return parse(bytes);
  } catch (const std::exception&) {
    // Filesystem exceptions include the user's path. Reports may be posted publicly. A list Steam
    // holds open while it writes it fails here too, so another read may succeed.
    return unknown("the subscriptions file or its folder could not be read as an ordinary file or folder", true);
  }
}

Subscriptions settle(const std::function<Subscriptions()>& attempt, const std::function<void(std::uint32_t)>& wait) {
  auto result = attempt();
  for (const auto ms : kRetryWaitsMs) {
    if (result.known || !result.transient) return result;
    wait(ms);
    result = attempt();
  }
  if (!result.known && result.transient) result.reason += " (read " + std::to_string(kRetryWaitsMs.size() + 1) + " times)";
  return result;
}

std::optional<std::filesystem::path> steam_folder() {
  wchar_t path[32768]{};
#ifdef NL_TEST_HOOKS
  const DWORD length = GetEnvironmentVariableW(L"NL_TEST_STEAM_FOLDER", path, 32768);
  if (!length || length >= 32768) return std::nullopt;
#else
  if (!registry_value(L"Software\\Valve\\Steam", L"SteamPath", RRF_RT_REG_SZ, path, sizeof(path))) return std::nullopt;
#endif
  std::filesystem::path folder(path);
  return folder.is_absolute() ? std::optional(folder) : std::nullopt;
}

Subscriptions signed_in() {
  const auto folder = steam_folder();
  if (!folder) return unknown("Steam's folder could not be read");
  return settle([&] {
    const auto before = active_user(false);
    if (!before) return unknown("Steam has no signed-in account (Steam is closed or nobody is signed in)");
    auto result = read(*folder, before);
    if (active_user(true) != before) return unknown("the signed-in Steam account changed while its subscriptions were read", true);
    return result;
  }, [](std::uint32_t ms) { Sleep(ms); });
}
}  // namespace nl::account
