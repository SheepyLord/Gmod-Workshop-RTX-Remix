// SPDX-License-Identifier: GPL-2.0-only
#pragma once

#include "game_root_policy.h"
#include <Windows.h>

namespace GameRoot {
inline const std::optional<std::filesystem::path>& Get() {
    static const auto root = []() -> std::optional<std::filesystem::path> {
        static const wchar_t moduleAnchor = 0;
        HMODULE self = nullptr;
        if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, &moduleAnchor, &self)) return std::nullopt;
        std::wstring path(32768, L'\0');
        const DWORD length = GetModuleFileNameW(self, path.data(), static_cast<DWORD>(path.size()));
        if (length == 0 || length >= path.size()) return std::nullopt;
        path.resize(length);
        return FromModulePath(path);
    }();
    return root;
}
} // namespace GameRoot
