#include "nl/capabilities.h"
#include "nl/signatures.h"
#include "nl/update_http.h"
#include <algorithm>

namespace nl::capabilities {
std::vector<std::string> available() {
  std::vector<std::string> names;
  if (signatures::trusts(signatures::Purpose::render_recipes)) names.emplace_back(signed_render_recipes);
  names.emplace_back(accelerator_without_rtx);  // ADR 0318
  names.emplace_back(processor_set);            // ADR 0316
  if (update::available()) names.emplace_back(self_update);  // ADR 0317
  std::sort(names.begin(), names.end());
  return names;
}
}  // namespace nl::capabilities
