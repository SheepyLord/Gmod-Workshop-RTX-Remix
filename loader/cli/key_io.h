#pragma once
#include "nl/signatures.h"
#include <filesystem>
#include <windows.h>

namespace nl::key_io {
struct Handle {
  HANDLE value = INVALID_HANDLE_VALUE;
  explicit Handle(HANDLE h) : value(h) {}
  Handle(const Handle&) = delete;
  Handle& operator=(const Handle&) = delete;
  ~Handle() { if (value && value != INVALID_HANDLE_VALUE) CloseHandle(value); }
};
struct Error { const char* operation; DWORD code; };
void create_private(const std::filesystem::path& path, std::string_view data);
signatures::Secret read_private(const wchar_t* path);
Handle lock_sidecar(const std::filesystem::path& sidecar);
Handle hold_input(const std::filesystem::path& path);
}  // namespace nl::key_io
