#pragma once
#include <windows.h>
#include <optional>

namespace nl::proxy::wer {
struct Api {
  HRESULT (WINAPI* get)(HANDLE, DWORD*);
  HRESULT (WINAPI* set)(DWORD);
};
struct Flags {
  DWORD both;
  DWORD crash_only;
};
std::optional<Flags> snapshot_flags(std::optional<DWORD> current) noexcept;
const char* apply(Api api) noexcept;
const char* disable_snapshots() noexcept;
}  // namespace nl::proxy::wer
