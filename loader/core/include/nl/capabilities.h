#pragma once
#include <string>
#include <string_view>
#include <vector>

namespace nl::capabilities {
inline constexpr std::string_view signed_render_recipes = "signed-render-recipes";
inline constexpr std::string_view account_subscriptions = "account-subscriptions";
inline constexpr std::string_view self_update = "self-update";
inline constexpr std::string_view accelerator_without_rtx = "accelerator-without-rtx";
inline constexpr std::string_view processor_set = "processor-set";
// Only implemented features that this binary can authorize. Status writes the names in sorted order.
std::vector<std::string> available();
}  // namespace nl::capabilities
