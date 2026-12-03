#pragma once

#include <string_view>

namespace RTXDebug {
inline bool HostText(std::string_view value, std::string_view account) {
    const auto letter = [](unsigned char c) { return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z'); };
    const auto word = [&](unsigned char c) { return letter(c) || (c >= '0' && c <= '9') || c == '_' || c >= 128; };
    const auto lower = [](unsigned char c) { return c >= 'A' && c <= 'Z' ? c + ('a' - 'A') : c; };
    for (size_t i = 0; i < value.size(); ++i) {
        const auto c = value[i];
        if ((letter(c) && value.substr(i + 1, 2) == ":\\") ||
            (letter(c) && value.substr(i + 1, 2) == ":/") ||
            value.substr(i, 2) == "\\\\" || value.substr(i, 2) == "//") return true;
        if ((c == '/' || c == '\\') && (!i || value[i - 1] == '@' || value[i - 1] == '"' ||
                value[i - 1] == '\'' || value[i - 1] == ' ')) return true;
        if (account.empty() || (i && word(value[i - 1])) || account.size() > value.size() - i) continue;
        const size_t end = i + account.size();
        if (end != value.size() && word(value[end])) continue;
        size_t j = 0;
        while (j < account.size() && lower(value[i + j]) == lower(account[j])) ++j;
        if (j == account.size()) return true;
    }
    return false;
}
bool PrivateText(std::string_view value);
bool CanMutate();
} // namespace RTXDebug

