#pragma once
#include "nl/json.h"
#include <algorithm>
#include <initializer_list>

namespace nl::project_json {
inline void fields(const json::Value& object, std::initializer_list<std::string_view> allowed) {
  for (const auto& [name, value] : object.as_object())
    if (std::find(allowed.begin(), allowed.end(), name) == allowed.end()) throw std::runtime_error("unknown JSON field");
}
inline const json::Value& need(const json::Value& object, std::string_view name) {
  const auto value = object.find(name);
  if (!value) throw std::runtime_error("missing " + std::string(name));
  return *value;
}
}  // namespace nl::project_json
