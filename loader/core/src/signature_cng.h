#pragma once
#include "nl/signatures.h"
#include "project_json.h"
#include "system_crypto.h"
#include <windows.h>
#include <bcrypt.h>
#include <algorithm>
#include <initializer_list>
#include <stdexcept>

namespace nl::signatures::detail {
// The cryptography provider as a whole cannot be used (its library or an entry point is missing).
struct ProviderError : std::runtime_error {
  using std::runtime_error::runtime_error;
};
template<typename Function>
Function bind(HMODULE module, const char* name) {
  const auto proc = GetProcAddress(module, name);
  if (!proc) throw ProviderError(std::string("Windows lacks ") + name);
  return reinterpret_cast<Function>(proc);
}
template<std::size_t N>
HMODULE system_dll(const wchar_t (&name)[N]) {
  const auto module = crypto::system_library(name);
  if (!module) throw ProviderError("cannot load the system cryptography library (Windows error " +
                                   std::to_string(GetLastError()) + ")");
  return module;
}
inline HMODULE bcrypt() {
  static const HMODULE dll = system_dll(L"bcrypt.dll");
  return dll;
}
inline void checked(NTSTATUS status, const char* operation) {
  if (!BCRYPT_SUCCESS(status)) throw std::runtime_error(std::string(operation) + " failed (CNG " + std::to_string(status) + ")");
}
struct Key {
  decltype(&BCryptDestroyKey) destroy = bind<decltype(destroy)>(bcrypt(), "BCryptDestroyKey");
  BCRYPT_KEY_HANDLE handle = nullptr;
  Key() = default;
  Key(const Key&) = delete;
  Key& operator=(const Key&) = delete;
  ~Key() { if (handle) destroy(handle); }
};
template<class Buffer> void import(Key& key, LPCWSTR type, Buffer& blob) {
  static const auto import_key = bind<decltype(&BCryptImportKeyPair)>(bcrypt(), "BCryptImportKeyPair");
  checked(import_key(BCRYPT_ECDSA_P256_ALG_HANDLE, nullptr, type, &key.handle,
                     reinterpret_cast<PUCHAR>(blob.data()), static_cast<ULONG>(blob.size()), 0), "P-256 key import");
}
constexpr bool valid_id(std::string_view id) {
  const auto alnum = [](char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9'); };
  return !id.empty() && id.size() <= 64 && alnum(id.front()) &&
         std::all_of(id.begin(), id.end(), [&](char c) { return alnum(c) || c == '-' || c == '_' || c == '.'; });
}
}  // namespace nl::signatures::detail
