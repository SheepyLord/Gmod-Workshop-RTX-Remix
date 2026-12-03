#include "nl/pinned_file.h"
#include "nl/fs.h"
#include "nl/paths.h"
#include <windows.h>
#include <winternl.h>
#include <algorithm>

namespace nl {
namespace {
// What an ordinary reader shares (fs::read_file): the loader rewrites status.json and session.json while
// others read them, and scanners open every file. Each handle stays bound to the object it opened, so a
// rename or replacement after the open cannot redirect the read; a writer can change the bytes, which a
// reader of a signed file then fails to verify and a reader of a report fails to parse.
constexpr DWORD kShare = FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE;
}  // namespace
PinnedFile::PinnedFile(const std::filesystem::path& root, std::string_view relative) {
  if (!paths::is_safe(relative)) throw std::runtime_error("unsafe project file path");
  const auto parts = fs::join({}, relative);
  chain_.reserve(relative.size() / 2 + 2);
  static const auto open = reinterpret_cast<decltype(&NtCreateFile)>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtCreateFile"));
  if (!open) throw std::runtime_error("Windows relative file open unavailable");
  try {
    // `links_refused`: below the root. The root and what lies above it are followed: players move Steam
    // libraries and game folders with junctions, as fs::refuse_links never looked at the root either.
    auto pin = [&](HANDLE h, bool directory, bool links_refused) {
      chain_.push_back(h);
      BY_HANDLE_FILE_INFORMATION info{};
      if (!GetFileInformationByHandle(h, &info) || (links_refused && (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) ||
          ((info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0) != directory)
        throw std::runtime_error("project file path contains a link or an unexpected file type");
    };
    HANDLE h = CreateFileW(fs::long_path(root).c_str(), FILE_TRAVERSE | FILE_READ_ATTRIBUTES, kShare, nullptr,
                           OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
    if (h == INVALID_HANDLE_VALUE) throw std::runtime_error("cannot open the game root");
    pin(h, true, false);
    for (auto it = parts.begin(); it != parts.end(); ++it) {
      const bool directory = std::next(it) != parts.end();
      auto name = it->native();
      UNICODE_STRING component{};
      component.Buffer = name.data();
      component.Length = component.MaximumLength = static_cast<USHORT>(name.size() * sizeof(wchar_t));
      OBJECT_ATTRIBUTES attr{};
      InitializeObjectAttributes(&attr, &component, OBJ_CASE_INSENSITIVE, chain_.back(), nullptr);
      IO_STATUS_BLOCK io{};
      HANDLE child{};
      const auto status = open(&child, SYNCHRONIZE | FILE_READ_ATTRIBUTES | (directory ? FILE_TRAVERSE : FILE_READ_DATA),
                               &attr, &io, nullptr, 0, kShare, FILE_OPEN, FILE_OPEN_REPARSE_POINT |
                               FILE_SYNCHRONOUS_IO_NONALERT | (directory ? FILE_DIRECTORY_FILE : FILE_NON_DIRECTORY_FILE),
                               nullptr, 0);
      if (status < 0) throw std::runtime_error("project file component unavailable (NTSTATUS " + std::to_string(status) + ")");
      pin(child, directory, true);
    }
  } catch (...) { close(); throw; }
}
void PinnedFile::close() noexcept {
  for (auto it = chain_.rbegin(); it != chain_.rend(); ++it) CloseHandle(*it);
}
PinnedFile::~PinnedFile() { close(); }
#ifdef NL_TEST_HOOKS
namespace { thread_local std::size_t reads{}; }
std::size_t PinnedFile::test_read_count() noexcept { return reads; }
#endif
std::string PinnedFile::read(std::size_t limit) const {
#ifdef NL_TEST_HOOKS
  ++reads;
#endif
  LARGE_INTEGER length{};
  if (!GetFileSizeEx(chain_.back(), &length) || length.QuadPart < 0) throw std::runtime_error("cannot read project file size");
  if (static_cast<unsigned long long>(length.QuadPart) > limit) throw std::runtime_error("project file exceeds its size limit");
  std::string data(static_cast<std::size_t>(length.QuadPart), '\0');
  std::size_t at = 0;
  while (at < data.size()) {
    DWORD got{};
    if (!ReadFile(chain_.back(), data.data() + at, static_cast<DWORD>(std::min<std::size_t>(data.size() - at, 1 << 20)), &got, nullptr) || !got)
      throw std::runtime_error("cannot read pinned project file");
    at += got;
  }
  return data;
}
}  // namespace nl
