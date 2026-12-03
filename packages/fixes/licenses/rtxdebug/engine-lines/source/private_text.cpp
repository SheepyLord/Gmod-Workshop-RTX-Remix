#include "private_text.h"
#include <Windows.h>
#include <string>

namespace RTXDebug {
bool PrivateText(std::string_view value) {
    struct Account { char bytes[1024]{}; };
    static const Account account = [] {
        Account name;
        wchar_t wide[257]{};
        const DWORD count = GetEnvironmentVariableW(L"USERNAME", wide, 257);
        if (count && count < 257) WideCharToMultiByte(CP_UTF8, 0, wide, count, name.bytes, sizeof(name.bytes) - 1, nullptr, nullptr);
        return name;
    }();
    return HostText(value, account.bytes);
}
}

