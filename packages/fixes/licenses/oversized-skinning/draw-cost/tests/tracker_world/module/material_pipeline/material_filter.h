// Stand-in with the module's rule: names that are never scene geometry.
#pragma once
#include <string_view>

namespace MaterialPipeline { namespace MaterialFilter {
constexpr char Lower(char c) { return c == '\\' ? '/' : c >= 'A' && c <= 'Z' ? static_cast<char>(c - 'A' + 'a') : c; }
constexpr bool Starts(std::string_view value, std::string_view prefix) {
    if (value.size() < prefix.size()) return false;
    for (std::size_t i = 0; i < prefix.size(); ++i) if (Lower(value[i]) != prefix[i]) return false;
    return true;
}
constexpr bool IsNonSceneMaterialName(std::string_view name) {
    if (Starts(name, "materials/")) name.remove_prefix(10);
    for (const std::string_view prefix : {"__", "engine/", "spawnicons/", "vgui/", "vgui_", "gui/", "console/"})
        if (Starts(name, prefix)) return true;
    return false;
}
}}
