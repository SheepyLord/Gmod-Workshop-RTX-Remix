#include "update_request.h"
#include "nl/capabilities.h"
#include "nl/fs.h"
#include "nl/json.h"
#include "nl/memory.h"
#include "nl/status.h"
#include <windows.h>
#include <algorithm>

namespace nl::client {
ReviewUpdate update_request(const std::filesystem::path& root, bool check) noexcept {
  try {
    fs::refuse_links(root, status::kPath);
    const auto report = json::parse(fs::read_file(fs::join(root, status::kPath), 1 << 20));
    const auto *token = report.find("session_token"), *caps = report.find("capabilities"),
               *activation = report.find("activation");
    const auto* outcome = activation ? activation->find("outcome") : nullptr;
    const auto current = memory::process_token();
    if (current.empty() || !token || token->as_string() != current || !outcome || outcome->as_string() != "active" ||
        !caps)
      return nullptr;
    const auto& names = caps->as_array();
    if (std::none_of(names.begin(), names.end(),
                     [](const auto& n) { return n.is_string() && n.as_string() == capabilities::self_update; }))
      return nullptr;
    wchar_t proxy[16]{};
    const auto size = GetEnvironmentVariableW(L"NATIVE_LOADER_UPDATE_PROXY", proxy, 16);
    if (!size || size >= 16 || (std::wstring_view(proxy) != L"winmm.dll" && std::wstring_view(proxy) != L"wsock32.dll"))
      return nullptr;
    const auto path = root / L"bin/win64" / proxy;
    HMODULE module{};
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, path.c_str(), &module)) return nullptr;
    auto proc = GetProcAddress(module, check ? "NativeLoaderCheckForUpdate" : "NativeLoaderReviewUpdate");
    HMODULE owner{};
    if (!proc ||
        !GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            reinterpret_cast<LPCWSTR>(proc), &owner) ||
        owner != module)
      return nullptr;
    return reinterpret_cast<ReviewUpdate>(proc);
  } catch (...) {
    return nullptr;
  }
}
}  // namespace nl::client
