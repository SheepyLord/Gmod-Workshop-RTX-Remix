#include "nl/capabilities.h"
#include "nl/signatures.h"
#include <algorithm>

namespace nl::capabilities {
std::vector<std::string> available() {
  std::vector<std::string> names;
  names.emplace_back(account_subscriptions);
  if (signatures::trusts(signatures::Purpose::render_recipes)) names.emplace_back(signed_render_recipes);
  std::sort(names.begin(), names.end());
  return names;
}
}  // namespace nl::capabilities
