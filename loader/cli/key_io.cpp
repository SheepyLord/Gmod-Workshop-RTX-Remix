#include "key_io.h"
#include "nl/fs.h"
#include <aclapi.h>
#include <cstring>
#include <vector>

namespace nl::key_io {
namespace {
[[noreturn]] void failed(const char* operation) { throw Error{operation, GetLastError()}; }
}
#ifdef NL_TEST_HOOKS
// Synchronize interruption and sharing tests at the exact point where the OS owns the handles.
void test_pause() noexcept {
  wchar_t tag[96]{};
  const auto n = GetEnvironmentVariableW(L"NL_TEST_SIGNING_EVENTS", tag, 96);
  if (!n || n >= 96) return;
  const std::wstring base(tag);
  Handle ready(OpenEventW(EVENT_MODIFY_STATE, FALSE, (base + L".ready").c_str()));
  Handle resume(OpenEventW(SYNCHRONIZE, FALSE, (base + L".resume").c_str()));
  if (ready.value && resume.value) { SetEvent(ready.value); WaitForSingleObject(resume.value, 15000); }
}
#endif
void create_private(const std::filesystem::path& path, std::string_view data) {
  HANDLE token{};
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) failed("key owner lookup");
  Handle close_token(token);
  DWORD size{};
  GetTokenInformation(token, TokenUser, nullptr, 0, &size);
  if (!size) failed("key owner lookup");
  std::vector<BYTE> user(size);
  if (!GetTokenInformation(token, TokenUser, user.data(), size, &size)) failed("key owner lookup");
  const auto sid = reinterpret_cast<TOKEN_USER*>(user.data())->User.Sid;
  std::vector<BYTE> storage(sizeof(ACL) + sizeof(ACCESS_ALLOWED_ACE) + GetLengthSid(sid));
  auto* acl = reinterpret_cast<ACL*>(storage.data());
  SECURITY_DESCRIPTOR descriptor{};
  if (!InitializeAcl(acl, static_cast<DWORD>(storage.size()), ACL_REVISION) ||
      !AddAccessAllowedAce(acl, ACL_REVISION, FILE_ALL_ACCESS, sid) ||
      !InitializeSecurityDescriptor(&descriptor, SECURITY_DESCRIPTOR_REVISION) ||
      !SetSecurityDescriptorOwner(&descriptor, sid, FALSE) ||
      !SetSecurityDescriptorDacl(&descriptor, TRUE, acl, FALSE) ||
      !SetSecurityDescriptorControl(&descriptor, SE_DACL_PROTECTED, SE_DACL_PROTECTED))
    failed("private key security descriptor");
  SECURITY_ATTRIBUTES attributes{sizeof(attributes), &descriptor, FALSE};
  auto dest = fs::long_path(path);
  auto temp = dest + L".tmp-" + std::to_wstring(GetCurrentProcessId());
  const auto n = static_cast<DWORD>(dest.size() * sizeof(wchar_t));
  std::vector<BYTE> name(sizeof(FILE_RENAME_INFO) + n);
  auto* rename = reinterpret_cast<FILE_RENAME_INFO*>(name.data());
  rename->FileNameLength = n;
  std::memcpy(rename->FileName, dest.data(), n);
  Handle file(CreateFileW(temp.c_str(), GENERIC_WRITE | DELETE, 0, &attributes, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr));
  if (file.value == INVALID_HANDLE_VALUE) failed("private key creation");
  try {
#ifdef NL_TEST_HOOKS
    test_pause();
#endif
    DWORD written{};
    if (!WriteFile(file.value, data.data(), static_cast<DWORD>(data.size()), &written, nullptr) ||
        written != data.size() || !FlushFileBuffers(file.value)) failed("private key write");
    if (!SetFileInformationByHandle(file.value, FileRenameInfo, rename, static_cast<DWORD>(name.size()))) failed("private key publication");
  } catch (...) {
    FILE_DISPOSITION_INFO remove{TRUE};
    SetFileInformationByHandle(file.value, FileDispositionInfo, &remove, sizeof(remove));
    throw;
  }
}
signatures::Secret read_private(const wchar_t* path) {
  const DWORD required = GetFullPathNameW(path, 0, nullptr, nullptr);
  if (!required || required > 32768) throw Error{"--key path", ERROR_INVALID_NAME};
  signatures::SecretBuffer<wchar_t> full(required);
  const auto length = GetFullPathNameW(path, required, full.data(), nullptr);
  if (!length || length >= required) failed("--key path");
  std::wstring_view plain(full.data(), length);
  signatures::SecretBuffer<wchar_t> extended;
  if (plain.starts_with(L"\\\\?\\")) extended.append(plain);
  else if (plain.starts_with(L"\\\\")) { extended.append(L"\\\\?\\UNC\\"); extended.append(plain.substr(2)); }
  else { extended.append(L"\\\\?\\"); extended.append(plain); }
  extended.push_back(0);
  Handle file(CreateFileW(extended.data(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr));
  if (file.value == INVALID_HANDLE_VALUE) failed("--key open");
  BY_HANDLE_FILE_INFORMATION info{};
  if (!GetFileInformationByHandle(file.value, &info)) failed("--key information");
  if (info.nFileSizeHigh || info.nFileSizeLow > signatures::kMaxSidecar ||
      (info.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY)))
    throw Error{"--key input", ERROR_INVALID_DATA};
  signatures::Secret bytes(info.nFileSizeLow);
  DWORD count{};
  if (!ReadFile(file.value, bytes.data(), info.nFileSizeLow, &count, nullptr) || count != info.nFileSizeLow) failed("--key read");
  return bytes;
}
Handle lock_sidecar(const std::filesystem::path& sidecar) {
  const auto path = fs::long_path(sidecar.native() + L".lock");
  for (unsigned i = 0;; ++i) {
    HANDLE file = CreateFileW(path.c_str(), GENERIC_READ | GENERIC_WRITE | DELETE, 0, nullptr, OPEN_ALWAYS,
                              FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    if (file != INVALID_HANDLE_VALUE) {
      BY_HANDLE_FILE_INFORMATION info{};
      FILE_DISPOSITION_INFO remove{TRUE};
      if (!GetFileInformationByHandle(file, &info) || info.nFileSizeLow || info.nFileSizeHigh ||
          (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ||
          !SetFileInformationByHandle(file, FileDispositionInfo, &remove, sizeof(remove))) {
        CloseHandle(file);
        throw Error{"sidecar lock", ERROR_INVALID_DATA};
      }
      return Handle(file);
    }
    if ((GetLastError() != ERROR_SHARING_VIOLATION && GetLastError() != ERROR_ACCESS_DENIED) || i == 100) failed("sidecar lock");
    Sleep(25);
  }
}
Handle hold_input(const std::filesystem::path& path) {
  const auto file = CreateFileW(fs::long_path(path).c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                                FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
  if (file == INVALID_HANDLE_VALUE) failed("signed input open");
#ifdef NL_TEST_HOOKS
  test_pause();
#endif
  return Handle(file);
}
}  // namespace nl::key_io
