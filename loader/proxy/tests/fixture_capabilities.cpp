// For the tests only, never shipped: capabilities::available() as it reads once worker B's two names are registered
// in loader/core/src/capabilities.cpp at integration. Linked into the test proxies as an object, it takes the place of
// the core library's definition, so accelerator_grant.py can run the real status.json a start writes through the real
// add-on autorun (review finding I-2).
#include "nl/capabilities.h"
#include "nl/signatures.h"
#include <algorithm>

namespace nl::capabilities {
std::vector<std::string> available() {
  std::vector<std::string> names;
  if (signatures::trusts(signatures::Purpose::render_recipes)) names.emplace_back(signed_render_recipes);
  names.emplace_back(accelerator_without_rtx);
  names.emplace_back(processor_set);
  std::sort(names.begin(), names.end());
  return names;
}
}  // namespace nl::capabilities
