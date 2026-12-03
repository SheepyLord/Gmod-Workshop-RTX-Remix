#include "nl/game_claim.h"
#include "nl/fs.h"
#include "nl/game.h"
#include "nl/sha256.h"
#include <windows.h>
#include <tlhelp32.h>
#include <winternl.h>
#include <algorithm>
#include <cstddef>
#include <cstring>
#include <map>
#include <memory>
#include <stdexcept>
#include <vector>

namespace nl::game_claim {
namespace {
struct Close { void operator()(void* value) const { CloseHandle(value); } };
using Handle = std::unique_ptr<void, Close>;
// Keep both proxy import tables intact. All calls are made after the loader lock is free.
struct MappingApi {
  decltype(&CreateFileMappingW) create;
  decltype(&OpenFileMappingW) open;
  decltype(&MapViewOfFile) map;
  decltype(&UnmapViewOfFile) unmap;
  decltype(&ReadProcessMemory) copy;
  decltype(&OpenMutexW) open_mutex;
  explicit operator bool() const { return create && open && map && unmap && copy && open_mutex; }
};
const MappingApi& mapping_api() {
  static const auto api = [] {
    const auto kernel = GetModuleHandleW(L"kernel32.dll");
    return MappingApi{
        reinterpret_cast<decltype(MappingApi::create)>(GetProcAddress(kernel, "CreateFileMappingW")),
        reinterpret_cast<decltype(MappingApi::open)>(GetProcAddress(kernel, "OpenFileMappingW")),
        reinterpret_cast<decltype(MappingApi::map)>(GetProcAddress(kernel, "MapViewOfFile")),
        reinterpret_cast<decltype(MappingApi::unmap)>(GetProcAddress(kernel, "UnmapViewOfFile")),
        reinterpret_cast<decltype(MappingApi::copy)>(GetProcAddress(kernel, "ReadProcessMemory")),
        reinterpret_cast<decltype(MappingApi::open_mutex)>(GetProcAddress(kernel, "OpenMutexW"))};
  }();
  return api;
}
struct Unmap { void operator()(void* value) const { mapping_api().unmap(value); } };
using View = std::unique_ptr<void, Unmap>;
constexpr DWORD kPathChars = 32768;
constexpr size_t kHeader = 40;
static_assert(kLocatorBytes == kHeader + kPathChars * sizeof(wchar_t));
constexpr std::uint32_t kMagic = 0x43474C4Eu;  // "NLGC"
constexpr std::uint32_t kHasFolder = 1;

std::filesystem::path normalized(const std::filesystem::path& path) {
  auto name = std::filesystem::absolute(path).make_preferred().wstring();
  if (name.size() > 8 && CompareStringOrdinal(name.data(), 8, L"\\\\?\\UNC\\", 8, TRUE) == CSTR_EQUAL)
    name = L"\\\\" + name.substr(8);
  else if (name.starts_with(L"\\\\?\\") && name.size() > 6 && name[5] == L':' && name[6] == L'\\')
    name.erase(0, 4);
  auto result = std::filesystem::path(name).lexically_normal();
  if (!result.has_filename() && result != result.root_path()) result = result.parent_path();
  return result;
}
bool equal(const std::filesystem::path& a, const std::filesystem::path& b) {
  return CompareStringOrdinal(a.c_str(), -1, b.c_str(), -1, TRUE) == CSTR_EQUAL;
}
std::uint64_t creation(HANDLE process) {
  FILETIME start{}, exit{}, kernel{}, user{};
  if (!GetProcessTimes(process, &start, &exit, &kernel, &user)) return 0;
  return (std::uint64_t(start.dwHighDateTime) << 32) | start.dwLowDateTime;
}
template<class T> void put(std::vector<unsigned char>& bytes, size_t at, const T& value) {
  std::memcpy(bytes.data() + at, &value, sizeof(value));
}
template<class T> T get(const unsigned char* bytes, size_t at) {
  T value;
  std::memcpy(&value, bytes + at, sizeof(value));
  return value;
}

// M-5: a locator is the publisher's page-file section. A section backed by a file (a squatter's, perhaps on a slow
// share) is refused before a byte of it is read, so reading a claim never waits on a disk or a network.
bool memory_backed(HANDLE section) {
  struct Basic { void* base; ULONG attributes; LARGE_INTEGER size; } info{};
  using Query = NTSTATUS (NTAPI*)(HANDLE, int, void*, SIZE_T, SIZE_T*);
  const auto query = reinterpret_cast<Query>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQuerySection"));
  SIZE_T size = 0;
  if (!query || query(section, 0 /* SectionBasicInformation */, &info, sizeof(info), &size) != 0) return false;
  constexpr ULONG file_backed = 0x800000 /* SEC_FILE */ | 0x1000000 /* SEC_IMAGE */;
  return !(info.attributes & file_backed) && info.size.QuadPart >= static_cast<LONGLONG>(kLocatorBytes);
}

// Toolhelp gives names, parents and PIDs but no birth times. Read the x64 system process list
// once, and cross-check the creation-time field against this process's
// documented GetProcessTimes result. An unfamiliar layout or an incomplete list proves nothing.
std::map<DWORD, std::uint64_t> creation_times() {
  using Query = NTSTATUS (NTAPI*)(SYSTEM_INFORMATION_CLASS, void*, ULONG, ULONG*);
  const auto query = reinterpret_cast<Query>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQuerySystemInformation"));
  if (!query) return {};
  constexpr size_t born_offset = 32;
  static_assert(born_offset + sizeof(std::uint64_t) <= offsetof(SYSTEM_PROCESS_INFORMATION, ImageName));
  std::vector<unsigned char> data(256 * 1024);
  for (int attempt = 0; attempt < 4; ++attempt) {
    ULONG used = 0;
    const auto status = query(SystemProcessInformation, data.data(), static_cast<ULONG>(data.size()), &used);
    if (status == static_cast<NTSTATUS>(0xC0000004u)) {  // STATUS_INFO_LENGTH_MISMATCH
      if (used <= data.size() || used > 32 * 1024 * 1024) return {};
      data.resize(used + 65536u);
      continue;
    }
    if (status != 0 || used > data.size()) return {};
    std::map<DWORD, std::uint64_t> births;
    for (size_t offset = 0; offset < used;) {
      if (used - offset < sizeof(SYSTEM_PROCESS_INFORMATION)) return {};
      const auto* item = reinterpret_cast<const SYSTEM_PROCESS_INFORMATION*>(data.data() + offset);
      std::uint64_t born;
      std::memcpy(&born, data.data() + offset + born_offset, sizeof(born));
      const auto id = reinterpret_cast<ULONG_PTR>(item->UniqueProcessId);
      if (id > MAXDWORD || !births.emplace(static_cast<DWORD>(id), born).second) return {};
      const auto next = item->NextEntryOffset;
      if (!next) break;
      if (next < sizeof(*item) || next % alignof(SYSTEM_PROCESS_INFORMATION) || next >= used - offset) return {};
      offset += next;
    }
    const auto mine = births.find(GetCurrentProcessId());
    if (mine != births.end() && mine->second && mine->second == creation(GetCurrentProcess())) return births;
    return {};
  }
  return {};
}

std::filesystem::path image_path(HANDLE process) {
  std::wstring path(kPathChars, L'\0');
  DWORD count = static_cast<DWORD>(path.size());
  if (!QueryFullProcessImageNameW(process, 0, path.data(), &count) || !count || count >= path.size()) return {};
  path.resize(count);
  const std::filesystem::path image(path);
  if (!image.is_absolute() || !image.has_filename() || path.find(L'\0') != path.npos) return {};
  const auto result = normalized(image);
  if (result.native().starts_with(L"\\\\?\\") || result.native().starts_with(L"\\\\.\\")) return {};
  return result;
}

// Folder identities read during one check: each folder is opened at most once.
class Identities {
 public:
  std::optional<FolderId> of(const std::filesystem::path& folder) {
    if (folder.empty()) return {};
    const auto key = normalized(folder).wstring();
    for (const auto& [name, id] : seen_)
      if (CompareStringOrdinal(name.c_str(), -1, key.c_str(), -1, TRUE) == CSTR_EQUAL) return id;
    auto id = folder_identity(key);
    seen_.emplace_back(key, id);
    return id;
  }
 private:
  std::vector<std::pair<std::wstring, std::optional<FolderId>>> seen_;
};
}  // namespace

std::wstring locator(Identity id) {
  return L"Local\\GModNativeLoader.Game.1." + std::to_wstring(id.pid) + L"." + std::to_wstring(id.created);
}

Encoded encode(Identity process, const std::wstring& root, const std::optional<FolderId>& folder) {
  if (root.empty() || root.size() >= kPathChars || root.find(L'\0') != root.npos) throw std::runtime_error("game root unusable");
  Encoded out;
  out.bytes.assign(kHeader + (root.size() + 1) * sizeof(wchar_t), 0);
  put(out.bytes, 0, kMagic);
  put(out.bytes, 4, folder ? kHasFolder : 0u);
  if (folder) {
    put(out.bytes, 8, folder->volume);
    std::memcpy(out.bytes.data() + 16, folder->file.data(), folder->file.size());
  }
  std::memcpy(out.bytes.data() + kHeader, root.c_str(), root.size() * sizeof(wchar_t));
  // The mutex is named for exactly these bytes: the root's spelling and its identity.
  const auto digest = sha256::of({reinterpret_cast<const char*>(out.bytes.data()), out.bytes.size()});
  out.mutex = locator(process) + L"." + std::wstring(digest.begin(), digest.end());
  return out;
}

std::optional<FolderId> folder_identity(const std::filesystem::path& folder) try {
  const auto path = normalized(folder);
  const auto& text = path.native();
  // Never open a network path: no wait on a server, and a file id from another machine is not comparable.
  if (text.size() < 3 || text[1] != L':' || text[2] != L'\\') return {};
  const wchar_t drive[] = {text[0], L':', L'\\', L'\0'};
  const auto kind = GetDriveTypeW(drive);
  if (kind != DRIVE_FIXED && kind != DRIVE_REMOVABLE && kind != DRIVE_RAMDISK && kind != DRIVE_CDROM) return {};
  const HANDLE raw = CreateFileW(fs::long_path(path).c_str(), FILE_READ_ATTRIBUTES,
                                 FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING,
                                 FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  if (raw == INVALID_HANDLE_VALUE) return {};
  Handle handle(raw);
  // A local spelling may still lead to a share (a symbolic link to a UNC path): not comparable either.
  FILE_REMOTE_PROTOCOL_INFO remote{};
  if (GetFileInformationByHandleEx(raw, FileRemoteProtocolInfo, &remote, sizeof(remote))) return {};
  FILE_BASIC_INFO basic{};
  if (!GetFileInformationByHandleEx(raw, FileBasicInfo, &basic, sizeof(basic)) ||
      !(basic.FileAttributes & FILE_ATTRIBUTE_DIRECTORY)) return {};
  FILE_ID_INFO info{};
  if (!GetFileInformationByHandleEx(raw, FileIdInfo, &info, sizeof(info))) return {};
  FolderId id;
  id.volume = info.VolumeSerialNumber;
  static_assert(sizeof(info.FileId.Identifier) == sizeof(id.file));
  std::memcpy(id.file.data(), info.FileId.Identifier, id.file.size());
  if (id.file == FolderId{}.file) return {};
  return id;
} catch (const std::exception&) {
  return {};
}

Decision decide(const std::filesystem::path& root, const std::optional<FolderId>& root_id, Identity process, bool exited,
                Image image, const std::optional<Claim>& claim) {
  if (exited) return Decision::clear;
  if (image == Image::here) return Decision::same_root;
  if (process.created && claim && claim->process == process && claim->root.is_absolute()) {
    if (equal(normalized(root), normalized(claim->root))) return Decision::same_root;
    // I-1: another spelling is another root only when both identities were read and differ.
    if (root_id && claim->folder) return *root_id == *claim->folder ? Decision::same_root : Decision::clear;
  }
  // A readable image elsewhere keeps the released loader's verdict (Image::elsewhere already failed the identity test
  // wherever both folders could be read); without one, nothing identifies the place.
  return image == Image::elsewhere ? Decision::clear : Decision::unknown;
}

void publish(const std::filesystem::path& root) {
  const auto& api = mapping_api();
  if (!api) throw std::runtime_error("Windows game claim APIs unavailable");
  const Identity id{GetCurrentProcessId(), creation(GetCurrentProcess())};
  if (!id.created) throw std::runtime_error("game identity unavailable");
  const auto encoded = encode(id, normalized(root).wstring(), folder_identity(root));
  const auto name = locator(id);
  // The section is a locator only. Never accept a pre-created object or ask a reader to trust
  // its bytes until Windows identifies the owner of the mutex named for exactly those bytes.
  Handle section(api.create(INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE, 0, static_cast<DWORD>(kLocatorBytes), name.c_str()));
  if (!section || GetLastError() == ERROR_ALREADY_EXISTS) throw std::runtime_error("game claim locator unavailable");
  View view(api.map(section.get(), FILE_MAP_WRITE, 0, 0, kLocatorBytes));
  if (!view) throw std::runtime_error("game claim locator could not be mapped");
  std::memcpy(view.get(), encoded.bytes.data(), encoded.bytes.size());
  Handle mutex(CreateMutexW(nullptr, TRUE, encoded.mutex.c_str()));
  if (!mutex || GetLastError() == ERROR_ALREADY_EXISTS) throw std::runtime_error("game claim ownership unavailable");
  // Non-inheritable, process-lifetime handles. There is no worker, wait or loader-lock cleanup.
  section.release();
  mutex.release();
}

std::optional<Claim> read(Identity process) try {
  const auto& api = mapping_api();
  if (!process.pid || !process.created || !api) return {};
  const auto name = locator(process);
  Handle section(api.open(FILE_MAP_READ | SECTION_QUERY, FALSE, name.c_str()));
  if (!section || !memory_backed(section.get())) return {};
  View view(api.map(section.get(), FILE_MAP_READ, 0, 0, kLocatorBytes));
  if (!view) return {};
  // A squatter may have reserved pages it never committed. Let the kernel copy the untrusted view;
  // interpret only the local snapshot.
  std::vector<unsigned char> data(kLocatorBytes);
  SIZE_T bytes = 0;
  if (!api.copy(GetCurrentProcess(), view.get(), data.data(), data.size(), &bytes) || bytes != data.size()) return {};
  const auto flags = get<std::uint32_t>(data.data(), 4);
  if (get<std::uint32_t>(data.data(), 0) != kMagic || flags > kHasFolder || get<std::uint64_t>(data.data(), 32)) return {};
  std::wstring path(kPathChars, L'\0');
  std::memcpy(path.data(), data.data() + kHeader, kPathChars * sizeof(wchar_t));
  const auto length = path.find(L'\0');
  if (!length || length == path.npos) return {};
  path.resize(length);
  if (!std::filesystem::path(path).is_absolute()) return {};
  std::optional<FolderId> folder;
  if (flags & kHasFolder) {
    folder.emplace();
    folder->volume = get<std::uint64_t>(data.data(), 8);
    std::memcpy(folder->file.data(), data.data() + 16, folder->file.size());
  }
  // The seal covers the header as read: zero fields where no identity was published.
  const auto expected = encode(process, path, folder);
  if (std::memcmp(expected.bytes.data(), data.data(), expected.bytes.size())) return {};
  // MUTANT_QUERY_STATE / MutantOwnerInformation on Windows. An abandoned mutex, a squatter or
  // a new system which cannot attest its owner cannot identify this process.
  Handle mutex(api.open_mutex(0x0001, FALSE, expected.mutex.c_str()));
  if (!mutex) return {};
  struct Owner { HANDLE process; HANDLE thread; } owner{};
  using Query = NTSTATUS (NTAPI*)(HANDLE, ULONG, void*, ULONG, ULONG*);
  const auto query = reinterpret_cast<Query>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQueryMutant"));
  ULONG size = 0;
  if (!query || query(mutex.get(), 1, &owner, sizeof(owner), &size) != 0 || size != sizeof(owner) ||
      !owner.thread || reinterpret_cast<ULONG_PTR>(owner.process) != process.pid) return {};
  return Claim{process, path, folder};
} catch (const std::exception&) {
  return {};  // an unreadable locator or unavailable hash provider supplies no evidence
}

std::string blocker(const std::filesystem::path& game_root, std::uint32_t excluded_process) {
  const auto root = normalized(game_root);
  const HANDLE raw = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (raw == INVALID_HANDLE_VALUE) return "cannot list running processes; deployment deferred";
  Handle snapshot(raw);
  std::vector<PROCESSENTRY32W> entries;
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  if (!Process32FirstW(raw, &entry)) return "cannot read the running process list; deployment deferred";
  do { entries.push_back(entry); } while (Process32NextW(raw, &entry));
  if (GetLastError() != ERROR_NO_MORE_FILES) return "incomplete running process list; deployment deferred";
  // This root and its bin\win64 as Windows knows them, whatever they are called (I-1).
  Identities identities;
  const auto root_id = identities.of(root);
  const auto bin = root / L"bin" / L"win64";
  const auto bin_id = identities.of(bin);
  const auto same_folder = [&](const std::filesystem::path& folder, const std::filesystem::path& text,
                               const std::optional<FolderId>& id) {
    if (equal(folder, text)) return true;
    if (!id) return false;
    const auto other = identities.of(folder);
    return other && *other == *id;
  };
  const auto is = [](const std::filesystem::path& image, const wchar_t* name) { return equal(image.filename(), name); };
  // root\gmod.exe, under any spelling of the root.
  const auto root_gmod = [&](const std::filesystem::path& image) {
    return !image.empty() && is(image, L"gmod.exe") && same_folder(image.parent_path(), root, root_id);
  };
  DWORD launcher = 0;
  std::uint64_t own_creation = 0;
  std::filesystem::path own_image;
  if (excluded_process) {
    for (const auto& item : entries) if (item.th32ProcessID == excluded_process) launcher = item.th32ParentProcessID;
    Handle own(OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, excluded_process));
    if (own) {
      own_creation = creation(own.get());
      auto path = image_path(own.get());
      if (!path.empty() && (same_folder(path.parent_path(), root, root_id) || same_folder(path.parent_path(), bin, bin_id)))
        own_image = path;
    }
  }
  // A game of this install under any spelling: the layouts' executables, or this game's own executable's name.
  const auto here = [&](const std::filesystem::path& image) {
    if (image.empty()) return false;
    if (game::layout_of_image(root, image.native()) != game::Layout::none || game::is_root_gmod(root, image.native()) ||
        (!own_image.empty() && equal(image, own_image)))
      return true;
    const bool own_name = !own_image.empty() && equal(image.filename(), own_image.filename());
    if ((is(image, L"gmod.exe") || is(image, L"gmod_win64.exe") || own_name) && same_folder(image.parent_path(), root, root_id))
      return true;
    return (is(image, L"gmod.exe") || own_name) && same_folder(image.parent_path(), bin, bin_id);
  };
  const auto births = creation_times();
  for (const auto& item : entries) {
    const auto pid = item.th32ProcessID;
    if (!pid || pid == excluded_process) continue;
    const auto observed = births.find(pid);
    Identity id{pid, observed != births.end() ? observed->second : 0};
    auto claim = read(id);
    if (!claim && !game::is_game_process_name(item.szExeFile) &&
        (own_image.empty() || !equal(own_image.filename(), item.szExeFile))) continue;
    Handle process(OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid));
    const DWORD open_error = process ? ERROR_SUCCESS : GetLastError();
    if (open_error == ERROR_INVALID_PARAMETER) continue;  // vanished after the snapshot
    DWORD code = STILL_ACTIVE;
    if (process && GetExitCodeProcess(process.get(), &code) && code != STILL_ACTIVE) continue;
    const auto image = process ? image_path(process.get()) : std::filesystem::path{};
    // Only a positively identified root launcher is part of this start.
    if (process) {
      const auto born = creation(process.get());
      if (born != id.created) {
        id.created = born;
        claim = read(id);
      }
    }
    if (pid == launcher && id.created && id.created < own_creation && root_gmod(image)) continue;
    const auto place = image.empty() ? Image::unreadable : here(image) ? Image::here : Image::elsewhere;
    const auto decision = decide(root, root_id, id, false, place, claim);
    if (decision == Decision::same_root)
      return "Garry's Mod is running from this folder (process " + std::to_string(pid) + "); close it first";
    if (decision == Decision::unknown)
      return "game process " + std::to_string(pid) +
             " has no readable image path or a live loader claim that identifies its folder; deployment deferred";
  }
  return {};
}
}  // namespace nl::game_claim
