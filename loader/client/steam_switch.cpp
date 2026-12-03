#include "steam_switch.h"
#include "nl/account_subscriptions.h"

namespace nl::client {
namespace {
std::optional<SteamItem> item_state(const account::Subscriptions& list, std::string_view item) {
  const auto state = list.state(item);
  if (state == account::State::unknown) return std::nullopt;
  return state;
}
}  // namespace

std::optional<SteamItem> steam_item(std::string_view subscriptions_vdf, std::string_view item) {
  return item_state(account::parse(subscriptions_vdf), item);
}

std::optional<SteamItem> steam_item_in(const std::filesystem::path& steam_root, std::uint32_t account_id,
                                       std::string_view item) {
  return item_state(account::read(steam_root, account_id), item);
}

std::optional<SteamItem> signed_in_steam_item(std::string_view item) {
  return item_state(account::signed_in(), item);
}
}  // namespace nl::client
