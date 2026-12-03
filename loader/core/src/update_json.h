#pragma once
#include "nl/loader_update.h"
#include <algorithm>
#include <limits>
#include <stdexcept>

namespace nl::update::detail {
using V = json::Value;
inline void require(bool ok, const char* why) {
  if (!ok) throw std::runtime_error(why);
}
inline const V& field(const V& obj, std::string_view name) {
  if (const auto* v = obj.find(name)) return *v;
  throw std::runtime_error("The update data is missing the required field " + std::string(name) + ".");
}
inline void keys(const V& obj, std::initializer_list<std::string_view> allowed) {
  for (const auto& [name, value] : obj.as_object())
    require(std::find(allowed.begin(), allowed.end(), name) != allowed.end(), "The update data has an unknown field.");
}
inline std::int64_t positive(const V& v) {
  const auto n = v.as_int();
  require(n > 0, "The update data requires a positive integer.");
  return n;
}
inline std::string hash(const V& v) {
  auto s = v.as_string();
  require(valid_hash(s), "An update file has an invalid SHA-256 digest.");
  return s;
}
inline std::string version(const V& v) {
  auto s = v.as_string();
  require(valid_version(s), "The loader version is invalid.");
  return s;
}
inline std::string utc(const V& v) {
  auto s = v.as_string();
  require(valid_time(s), "The update time is invalid.");
  return s;
}
inline std::string nullable(const std::string& value) { return value.empty() ? "null" : json::quote(value); }
inline std::string maybe_hash(const V& v) { return v.is_null() ? "" : hash(v); }
inline V document(std::string_view bytes) { return json::parse(bytes, {record_cap, 8, 512, 6000}); }
inline void schema(const V& obj) {
  require(field(obj, "schema").as_int() == 1, "The update data has an unsupported schema.");
}
}  // namespace nl::update::detail
