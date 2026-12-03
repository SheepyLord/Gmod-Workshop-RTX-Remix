#pragma once
// Steam's read-only, per-account list for app 4000. Results contain no account identifier or path.
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <map>
#include <optional>
#include <string>
#include <string_view>

namespace nl::account {

enum class State { enabled, disabled, not_listed, unknown };
const char* name(State state);
const char* explanation(State state);

struct Subscriptions {
  bool known = false;
  std::string reason = "the signed-in account's subscriptions have not been read";
  std::map<std::string, State, std::less<>> items;
  State state(std::string_view id) const;
};

inline constexpr std::size_t kMaxBytes = 4u << 20;
Subscriptions parse(std::string_view vdf);
Subscriptions read(const std::filesystem::path& steam, std::uint32_t account);
std::optional<std::filesystem::path> steam_folder();
Subscriptions signed_in();

}  // namespace nl::account
