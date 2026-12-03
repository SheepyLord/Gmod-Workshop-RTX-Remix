#pragma once
#include <windows.h>
#include <algorithm>
#include <cstddef>

namespace nl::crypto {
// The absolute path also identifies the intended image if a module of the same basename is
// already mapped. Its dependencies use the System32 search. Call only outside the loader lock.
template<std::size_t N>
HMODULE system_library(const wchar_t (&name)[N]) noexcept {
  wchar_t path[32768];
  constexpr UINT capacity = sizeof(path) / sizeof(path[0]);
  const UINT length = GetSystemDirectoryW(path, capacity);
  if (!length) return nullptr;
  if (length >= capacity || N >= capacity - length) {
    SetLastError(ERROR_INSUFFICIENT_BUFFER);
    return nullptr;
  }
  path[length] = L'\\';
  std::copy_n(name, N, path + length + 1);  // includes the terminating NUL
  return LoadLibraryExW(path, nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
}
}  // namespace nl::crypto
