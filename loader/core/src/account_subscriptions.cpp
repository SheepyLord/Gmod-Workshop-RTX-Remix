#include "nl/account_subscriptions.h"
#include "nl/fs.h"
#include "nl/paths.h"
#include "nl/vdf.h"
#include <windows.h>
#include <algorithm>
#include <charconv>

namespace nl::account {
namespace {

Subscriptions unknown(const char* reason) { return {false, reason, {}}; }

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

bool item_id(std::string_view value) {
  std::uint64_t parsed = 0;
  if (value.empty() || value.front() == '0') return false;
  const auto [end, error] = std::from_chars(value.data(), value.data() + value.size(), parsed);
  return error == std::errc{} && end == value.data() + value.size();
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
    default: return "this Steam account's subscriptions could not be read";
  }
}

State Subscriptions::state(std::string_view id) const {
  if (!known) return State::unknown;
  const auto found = items.find(id);
  return found == items.end() ? State::not_listed : found->second;
}

Subscriptions parse(std::string_view text) {
  if (text.size() > kMaxBytes) return unknown("the subscriptions file exceeds 4 MiB");
  if (text.find('\0') != text.npos) return unknown("the subscriptions file contains invalid text");
  vdf::Node top;
  try {
    top = vdf::parse_strict(text);
  } catch (const vdf::Error&) {
    return unknown("the subscriptions file is incomplete or malformed");
  }
  if (top.children.size() != 1) return unknown("the subscriptions file has an unfamiliar format");
  const auto& [root_name, list] = top.children.front();
  if (paths::fold(root_name) != "subscribedfiles" || !list.block) return unknown("the subscriptions file has an unfamiliar format");
  bool app = false;
  Subscriptions result{true, "read the signed-in account's subscriptions for Garry's Mod", {}};
  for (const auto& [key, entry] : list.children) {
    if (paths::fold(key) == "appid") {
      if (app || entry.block || entry.value != "4000") return unknown("the subscriptions file does not identify app 4000 unambiguously");
      app = true;
      continue;
    }
    if (!entry.block) {
      if (paths::fold(key) == "time_last_updated") continue;
      return unknown("the subscriptions list contains an unfamiliar entry");
    }
    if (key.empty() || !std::all_of(key.begin(), key.end(), [](char c) { return c >= '0' && c <= '9'; }))
      return unknown("the subscriptions list contains an unfamiliar entry");
    std::string_view id;
    std::optional<State> state;
    for (const auto& [field, value] : entry.children) {
      const auto folded = paths::fold(field);
      if (folded == "publishedfileid") {
        if (value.block || !item_id(value.value) || (!id.empty() && id != value.value))
          return unknown("a subscription has an invalid item identifier");
        id = value.value;
      } else if (folded == "disabled_locally") {
        if (value.block || (value.value != "0" && value.value != "1")) return unknown("a subscription has an unfamiliar local switch");
        const auto next = value.value == "1" ? State::disabled : State::enabled;
        if (state && *state != next) return unknown("a subscription has conflicting local switches");
        state = next;
      }
    }
    if (id.empty()) return unknown("a subscription has no item identifier");
    const auto value = state.value_or(State::enabled);
    const auto [found, inserted] = result.items.emplace(id, value);
    if (!inserted && found->second != value) return unknown("two subscriptions disagree about the same item");
  }
  if (!app) return unknown("the subscriptions file does not identify app 4000");
  return result;
}

Subscriptions read(const std::filesystem::path& steam, std::uint32_t account) {
  if (!account) return unknown("Steam has no signed-in account");
  if (!steam.is_absolute()) return unknown("Steam's folder could not be read");
  try {
    const auto relative = "userdata/" + std::to_string(account);
    const auto folder = fs::join(steam, relative);
    fs::refuse_links(steam, relative + "/ugc/4000_subscriptions.vdf");
    if (!fs::stat(folder).directory) return unknown("the signed-in account's folder is missing or unreadable");
    const auto ugc = fs::stat(folder / L"ugc");
    if (ugc.exists && !ugc.directory) return unknown("the account's subscriptions folder is not a directory");
    const auto path = folder / L"ugc" / L"4000_subscriptions.vdf";
    const auto file = fs::stat(path);
    if (!file.exists) {
      if (!fs::stat(folder).directory) return unknown("the signed-in account's folder disappeared during the read");
      return {true, "the account folder exists and contains no subscriptions file for Garry's Mod", {}};
    }
    if (file.size > kMaxBytes) return unknown("the subscriptions file exceeds 4 MiB");
    const auto bytes = fs::read_file(path, kMaxBytes);
    const auto after = fs::stat(path);
    if (!after.exists || after.link || after.directory || after.size != file.size || after.mtime != file.mtime)
      return unknown("the subscriptions file changed during the read");
    return parse(bytes);
  } catch (const std::exception&) {
    // Filesystem exceptions include the user's path. Reports may be posted publicly.
    return unknown("the subscriptions file or its folder could not be read as an ordinary file or folder");
  }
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
  const auto before = active_user(false);
  if (!before) return unknown("Steam has no readable signed-in account");
  auto result = read(*folder, before);
  if (active_user(true) != before) return unknown("the signed-in Steam account changed while its subscriptions were read");
  return result;
}
}  // namespace nl::account
