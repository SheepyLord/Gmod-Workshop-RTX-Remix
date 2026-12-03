#include "nl/game_claim.h"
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
struct Unmap { void operator()(wchar_t* value) const { mapping_api().unmap(value); } };
using View = std::unique_ptr<wchar_t, Unmap>;
constexpr DWORD kPathChars = 32768;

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
std::wstring locator(Identity id) {
  return L"Local\\GModNativeLoader.Game.1." + std::to_wstring(id.pid) + L"." + std::to_wstring(id.created);
}
std::wstring seal(const std::wstring& prefix, const std::wstring& path) {
  const auto digest = sha256::of({reinterpret_cast<const char*>(path.data()), path.size() * sizeof(wchar_t)});
  return prefix + L"." + std::wstring(digest.begin(), digest.end());
}
std::uint64_t creation(HANDLE process) {
  FILETIME start{}, exit{}, kernel{}, user{};
  if (!GetProcessTimes(process, &start, &exit, &kernel, &user)) return 0;
  return (std::uint64_t(start.dwHighDateTime) << 32) | start.dwLowDateTime;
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
}  // namespace

Decision decide(const std::filesystem::path& root, Identity process, bool exited, Image image,
                const std::optional<Claim>& claim) {
  if (exited) return Decision::clear;
  if (image == Image::here) return Decision::same_root;
  if (process.created && claim && claim->process == process && claim->root.is_absolute()) {
    if (equal(normalized(root), normalized(claim->root))) return Decision::same_root;
    return Decision::clear;
  }
  return image == Image::elsewhere ? Decision::clear : Decision::unknown;
}

void publish(const std::filesystem::path& root) {
  const auto& api = mapping_api();
  if (!api) throw std::runtime_error("Windows game claim APIs unavailable");
  const Identity id{GetCurrentProcessId(), creation(GetCurrentProcess())};
  const auto path = normalized(root).wstring();
  if (!id.created || path.empty() || path.size() >= kPathChars) throw std::runtime_error("game identity unavailable");
  const auto name = locator(id);
  // The section is a locator only. Never accept a pre-created object or ask a reader to trust
  // its bytes until Windows identifies the owner of the mutex named for exactly those bytes.
  Handle section(api.create(INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE, 0, kPathChars * sizeof(wchar_t), name.c_str()));
  if (!section || GetLastError() == ERROR_ALREADY_EXISTS) throw std::runtime_error("game claim locator unavailable");
  View view(static_cast<wchar_t*>(api.map(section.get(), FILE_MAP_WRITE, 0, 0, kPathChars * sizeof(wchar_t))));
  if (!view) throw std::runtime_error("game claim locator could not be mapped");
  std::memcpy(view.get(), path.c_str(), (path.size() + 1) * sizeof(wchar_t));
  Handle mutex(CreateMutexW(nullptr, TRUE, seal(name, path).c_str()));
  if (!mutex || GetLastError() == ERROR_ALREADY_EXISTS) throw std::runtime_error("game claim ownership unavailable");
  // Non-inheritable, process-lifetime handles. There is no worker, wait or loader-lock cleanup.
  section.release();
  mutex.release();
}

std::optional<Claim> read(Identity process) try {
  const auto& api = mapping_api();
  if (!process.pid || !process.created || !api) return {};
  const auto name = locator(process);
  Handle section(api.open(FILE_MAP_READ, FALSE, name.c_str()));
  if (!section) return {};
  View view(static_cast<wchar_t*>(api.map(section.get(), FILE_MAP_READ, 0, 0, kPathChars * sizeof(wchar_t))));
  if (!view) return {};
  // A squatter may have used an unreadable backing file instead of the page file. Let the kernel
  // copy the untrusted view; interpret only the local snapshot.
  std::wstring path(kPathChars, L'\0');
  SIZE_T bytes = 0;
  if (!api.copy(GetCurrentProcess(), view.get(), path.data(), kPathChars * sizeof(wchar_t), &bytes) ||
      bytes != kPathChars * sizeof(wchar_t)) return {};
  const auto length = path.find(L'\0');
  if (!length || length == path.npos) return {};
  path.resize(length);
  if (!std::filesystem::path(path).is_absolute()) return {};
  // MUTANT_QUERY_STATE / MutantOwnerInformation on Windows. An abandoned mutex, a squatter or
  // a new system which cannot attest its owner cannot identify this process.
  Handle mutex(api.open_mutex(0x0001, FALSE, seal(name, path).c_str()));
  if (!mutex) return {};
  struct Owner { HANDLE process; HANDLE thread; } owner{};
  using Query = NTSTATUS (NTAPI*)(HANDLE, ULONG, void*, ULONG, ULONG*);
  const auto query = reinterpret_cast<Query>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQueryMutant"));
  ULONG size = 0;
  if (!query || query(mutex.get(), 1, &owner, sizeof(owner), &size) != 0 || size != sizeof(owner) ||
      !owner.thread || reinterpret_cast<ULONG_PTR>(owner.process) != process.pid) return {};
  return Claim{process, path};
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
  DWORD launcher = 0;
  std::uint64_t own_creation = 0;
  std::filesystem::path own_image;
  if (excluded_process) {
    for (const auto& item : entries) if (item.th32ProcessID == excluded_process) launcher = item.th32ParentProcessID;
    Handle own(OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, excluded_process));
    if (own) {
      own_creation = creation(own.get());
      auto path = image_path(own.get());
      if (equal(path.parent_path(), root) || equal(path.parent_path(), root / L"bin" / L"win64")) own_image = path;
    }
  }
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
    if (pid == launcher && id.created && id.created < own_creation && game::is_root_gmod(root, image.native())) continue;
    const bool here = !image.empty() && (game::layout_of_image(root, image.native()) != game::Layout::none ||
        game::is_root_gmod(root, image.native()) || (!own_image.empty() && equal(image, own_image)));
    const auto place = image.empty() ? Image::unreadable : here ? Image::here : Image::elsewhere;
    const auto decision = decide(root, id, false, place, claim);
    if (decision == Decision::same_root)
      return "Garry's Mod is running from this folder (process " + std::to_string(pid) + "); close it first";
    if (decision == Decision::unknown)
      return "game process " + std::to_string(pid) + " has no readable image path or verifiable live loader claim; deployment deferred";
  }
  return {};
}
}  // namespace nl::game_claim
