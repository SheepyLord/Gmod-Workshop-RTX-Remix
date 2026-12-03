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
#ifndef NL_TEST_HOOKS
static_assert([] {
  for (const auto& key : table) {
    // Retired public QA point from the first review round.
    if (key.point == "t/Zx0ucMmp/n0hsCmjmJ/E/W4Tv3hX654FDlkhu+olLJRE+gommkVXDmCWLpVjH7Ky6Pw0VCzY2qpA/4Mw8Yaw==") return false;
#define NL_KEY(fixture_id, purposes, fixture_point, kind) if (key.id == fixture_id || key.point == fixture_point) return false;
#include "fixture_points.inc"
#undef NL_KEY
  }
  return true;
}(), "A production key table must never enroll a fixture id or public point");
#endif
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
#ifdef NL_TEST_HOOKS
constexpr std::string_view tier = "test";
#elif defined(NL_RELEASE_BUILD)
constexpr std::string_view tier = "release";
#else
constexpr std::string_view tier = "development";
#endif
constexpr std::string_view header = "NL-PROJECT-KEYS/1\n";
constexpr auto mark = [] {
  constexpr auto size = [] {
    std::size_t len = header.size() + tier.size() + 1 + 4;
    for (const auto& k : keys) len += k.id.size() + k.point.size() + 6;
    return len;
  }();
  std::array<char, size> data{};
  auto at = data.begin();
  const auto append = [&](std::string_view value) { at = std::copy(value.begin(), value.end(), at); };
  append(header); append(tier); append("\n");
  for (const auto& k : keys) {
    append(k.id); *at++ = '|'; *at++ = static_cast<char>('0' + k.purposes); *at++ = '|';
    *at++ = k.kind == Kind::release ? 'R' : 'D'; *at++ = '|'; append(k.point); *at++ = '\n';
  }
  append("END\n");
  return data;
}();
}  // namespace
#pragma section(".nltrust", read)
extern "C" { __declspec(allocate(".nltrust")) extern const decltype(mark) nl_linked_key_table = mark; }
#pragma comment(linker, "/include:nl_linked_key_table")
std::span<const PublicKey> trusted_keys() noexcept { return keys; }
}  // namespace nl::signatures
