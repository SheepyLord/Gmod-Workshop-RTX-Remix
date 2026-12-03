// SPDX-License-Identifier: GPL-2.0-only
#pragma once

#include <filesystem>
#include <optional>
#include <string_view>

namespace GameRoot {
inline bool ComponentEquals(std::wstring_view component, std::wstring_view lower) {
    if (component.size() != lower.size()) return false;
    for (std::size_t i = 0; i < component.size(); ++i) {
        wchar_t c = component[i];
        if (c >= L'A' && c <= L'Z') c += L'a' - L'A';
        if (c != lower[i]) return false;
    }
    return true;
}

// Windows filesystem paths accept either slash. Validate the entire suffix
// before making any root-relative path, including when the root is a drive.
inline std::optional<std::filesystem::path> FromModulePath(const std::filesystem::path& module) {
    if (!module.is_absolute() || module.stem().empty() ||
        !ComponentEquals(module.extension().wstring(), L".dll")) return std::nullopt;
    for (const auto& part : module) {
        if (part == L"." || part == L"..") return std::nullopt;
    }
    auto parent = module.parent_path();
    for (const auto component : {L"bin", L"lua", L"garrysmod"}) {
        if (!ComponentEquals(parent.filename().wstring(), component)) return std::nullopt;
        parent = parent.parent_path();
    }
    return parent;
}
} // namespace GameRoot
