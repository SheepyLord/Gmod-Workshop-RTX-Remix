#include "signature_cng.h"
#include <array>

namespace nl::signatures {
namespace {
constexpr unsigned render_recipes = static_cast<unsigned>(Purpose::render_recipes);
constexpr unsigned loader_update = static_cast<unsigned>(Purpose::loader_update);
constexpr unsigned both = render_recipes | loader_update;
constexpr PublicKey table[] = {
#define NL_KEY(id, purposes, point, kind) {id, purposes, point, Kind::kind},
#ifdef NL_TEST_HOOKS
#include "../../tests/keys/test_keys.inc"
#else
#include "project_keys.inc"
#endif
#undef NL_KEY
  {}  // permits an empty table
};
constexpr bool permitted(const PublicKey& key) {
#ifdef NL_RELEASE_BUILD
  return !key.id.empty() && key.kind == Kind::release;
#else
  return !key.id.empty();
#endif
}
constexpr bool encoded_point(std::string_view point) {
  constexpr std::string_view alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  return point.size() == 88 && point.ends_with("==") && (alphabet.find(point[85]) & 15) == 0 &&
         std::all_of(point.begin(), point.end() - 2, [&](char c) { return alphabet.find(c) != alphabet.npos; });
}
static_assert([] {
  for (std::size_t i = 0; i + 1 < std::size(table); ++i) {
    const auto& key = table[i];
    if (!detail::valid_id(key.id) || !encoded_point(key.point) ||
        !(key.purposes & both) || (key.purposes & ~both)) return false;
    for (std::size_t j = 0; j < i; ++j) if (key.id == table[j].id) return false;
  }
  return true;
}(), "Invalid or duplicate project public key");
constexpr auto count = std::count_if(std::begin(table), std::end(table), permitted);
#ifdef NL_RELEASE_BUILD
static_assert(count > 0, "NL_RELEASE_BUILD requires a release public key in loader/core/src/project_keys.inc. "
                         "Enroll the release key before building a v* tag.");
#endif
constexpr auto keys = [] {
  std::array<PublicKey, count> out{};
  if constexpr (count > 0) std::copy_if(std::begin(table), std::end(table), out.begin(), permitted);
  return out;
}();
}  // namespace
std::span<const PublicKey> trusted_keys() noexcept { return keys; }
}  // namespace nl::signatures
