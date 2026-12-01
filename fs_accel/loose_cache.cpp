// A: the loose-folder negative cache and its watcher (R26, ADR 0140; links and junctions, ADR 0239).
#include "fs_accel.h"

#include <windows.h>
#include <winioctl.h>

#include <algorithm>
#include <cstring>
#include <map>

namespace nl::fs_accel {

struct LooseCache::Root {
  struct Entry {
    std::string name;  // lower case
    bool directory = false;
    bool reparse = false;
  };
  struct Listing {
    std::vector<Entry> entries;  // sorted by name
    bool unsafe = false;         // a name outside printable ASCII: Windows' case folding could match it; pass
  };

  std::string key;    // "addons\<folder>" or "workshop", normalized
  std::wstring dir;   // the folder on disk (a link's own path: listings go through it)
  bool missing = false;  // the folder (a link's target) does not exist: every path under it is a missing path
  bool link = false;     // a junction or directory link (ADR 0239)
  std::wstring watch;    // a link's: the folder its watch is on (the target, or where a missing target would appear)
  bool watch_subtree = false;
  std::wstring target;   // a link's target
  std::atomic<bool> dropped{false};
  SRWLOCK lock = SRWLOCK_INIT;
  std::map<std::string, std::unique_ptr<const Listing>, std::less<>> listings;  // "" is the folder itself
};

namespace {

// ---- Links and junctions (ADR 0239) --------------------------------------------------------------------------------

constexpr std::size_t kMaxLinks = 48;  // a watch each; WaitForMultipleObjects takes 64 handles in all
constexpr ULONG kSymlinkRelative = 1;  // SYMLINK_FLAG_RELATIVE (ntifs.h)

// REPARSE_DATA_BUFFER's two layouts this cache reads (ntifs.h).
struct ReparseData {
  ULONG tag;
  USHORT data_length;
  USHORT reserved;
  USHORT substitute_offset;
  USHORT substitute_length;
  USHORT print_offset;
  USHORT print_length;
  // A symbolic link has ULONG Flags here, then its PathBuffer; a mount point (junction) its PathBuffer at once.
};

// The local fixed drive "X:\" of an absolute path ("X:\..." or "\\?\X:\..."), or false.
bool local_fixed(std::wstring_view path) noexcept {
  if (path.substr(0, 4) == L"\\\\?\\") path.remove_prefix(4);
  if (path.size() < 3 || path[1] != L':' || path[2] != L'\\') return false;
  const wchar_t letter = path[0];
  if (!((letter >= L'A' && letter <= L'Z') || (letter >= L'a' && letter <= L'z'))) return false;
  const wchar_t root[4] = {letter, L':', L'\\', 0};
  return GetDriveTypeW(root) == DRIVE_FIXED;
}

// What a junction or directory symbolic link at `link` points at, as a plain "X:\..." path (a relative link resolved
// against its folder). False for any other kind of reparse point, a volume or network target, or one not read.
bool read_link_target(const std::wstring& link, std::wstring& target) {
  const HANDLE handle = CreateFileW(link.c_str(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                    nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (handle == INVALID_HANDLE_VALUE) return false;
  std::vector<std::byte> buffer(MAXIMUM_REPARSE_DATA_BUFFER_SIZE);
  DWORD got = 0;
  const bool ok = DeviceIoControl(handle, FSCTL_GET_REPARSE_POINT, nullptr, 0, buffer.data(),
                                  static_cast<DWORD>(buffer.size()), &got, nullptr) != FALSE;
  CloseHandle(handle);
  if (!ok || got < sizeof(ReparseData)) return false;
  const auto* data = reinterpret_cast<const ReparseData*>(buffer.data());
  std::size_t names = 0;
  bool relative = false;
  if (data->tag == IO_REPARSE_TAG_MOUNT_POINT) {
    names = sizeof(ReparseData);
  } else if (data->tag == IO_REPARSE_TAG_SYMLINK) {
    if (got < sizeof(ReparseData) + sizeof(ULONG)) return false;
    ULONG flags = 0;
    std::memcpy(&flags, buffer.data() + sizeof(ReparseData), sizeof(flags));
    relative = (flags & kSymlinkRelative) != 0;
    names = sizeof(ReparseData) + sizeof(ULONG);
  } else {
    return false;  // a cloud file, deduplication, an app execution alias...: not ours to read
  }
  const std::size_t start = names + data->substitute_offset;
  if (data->substitute_length % 2 || start + data->substitute_length > got) return false;
  std::wstring name(data->substitute_length / 2, L'\0');
  std::memcpy(name.data(), buffer.data() + start, data->substitute_length);
  if (relative) {
    const std::wstring joined = link.substr(0, link.find_last_of(L'\\') + 1) + name;
    wchar_t full[1024];
    const DWORD size = GetFullPathNameW(joined.c_str(), 1024, full, nullptr);
    if (size == 0 || size >= 1024) return false;
    target.assign(full, size);
  } else {
    if (name.substr(0, 4) != L"\\??\\") return false;
    target = name.substr(4);
  }
  // A plain drive path: no volume GUID, UNC share or device namespace.
  if (target.size() < 3 || target[1] != L':' || target[2] != L'\\') return false;
  while (target.size() > 3 && target.back() == L'\\') target.pop_back();
  return true;
}

struct LinkInfo {
  bool cached = false;
  bool missing = false;
  std::wstring watch;
  bool subtree = false;
  std::wstring target;
};

// A junction or directory link directly in garrysmod\addons: cached when it leads to a directory on a local fixed drive,
// or when its target is missing and the nearest folder on the way to it is on one.
LinkInfo classify_link(const std::wstring& link) {
  LinkInfo info;
  std::wstring target;
  if (!read_link_target(link, target)) return info;
  const HANDLE handle = CreateFileW(link.c_str(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                    nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  if (handle != INVALID_HANDLE_VALUE) {
    BY_HANDLE_FILE_INFORMATION file{};
    wchar_t resolved[1024];
    const bool directory = GetFileInformationByHandle(handle, &file) && (file.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY);
    const DWORD size = GetFinalPathNameByHandleW(handle, resolved, 1024, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
    CloseHandle(handle);
    if (!directory || size == 0 || size >= 1024) return info;
    info.watch.assign(resolved, size);
    if (!local_fixed(info.watch)) return info;
    info.cached = true;
    info.subtree = true;
    info.target = info.watch;
    return info;
  }
  const DWORD error = GetLastError();
  if (error != ERROR_FILE_NOT_FOUND && error != ERROR_PATH_NOT_FOUND) return info;  // denied, or anything else
  // The target is missing: the nearest folder that exists on the way to it is where it would appear.
  std::wstring parent = target;
  for (;;) {
    const std::size_t slash = parent.find_last_of(L'\\');
    if (slash == std::wstring::npos || slash < 2) return info;
    parent.resize(slash == 2 ? 3 : slash);  // "X:\" keeps its backslash
    const DWORD attributes = GetFileAttributesW(parent.c_str());
    if (attributes != INVALID_FILE_ATTRIBUTES) {
      if (!(attributes & FILE_ATTRIBUTE_DIRECTORY) || (attributes & FILE_ATTRIBUTE_REPARSE_POINT)) return info;
      break;
    }
    if (parent.size() <= 3) return info;
  }
  if (!local_fixed(parent)) return info;
  info.cached = true;
  info.missing = true;
  info.watch = parent;
  info.subtree = false;
  info.target = target;
  return info;
}

bool target_present(const std::wstring& link) noexcept {
  const HANDLE handle = CreateFileW(link.c_str(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                    nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  if (handle == INVALID_HANDLE_VALUE) return false;
  CloseHandle(handle);
  return true;
}

// A folder's identity (its volume and 128-bit file id), which a rename keeps and a new folder of the same name has not.
bool folder_identity(HANDLE handle, FILE_ID_INFO& id) noexcept {
  return GetFileInformationByHandleEx(handle, FileIdInfo, &id, sizeof(id)) != FALSE;
}

// The identity of the folder a link leads to now; false when it leads nowhere.
bool link_identity(const std::wstring& link, FILE_ID_INFO& id) noexcept {
  const HANDLE handle = CreateFileW(link.c_str(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                    nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  if (handle == INVALID_HANDLE_VALUE) return false;
  const bool known = folder_identity(handle, id);
  CloseHandle(handle);
  return known;
}

bool same_identity(const FILE_ID_INFO& a, const FILE_ID_INFO& b) noexcept { return std::memcmp(&a, &b, sizeof(a)) == 0; }

bool ascii_name(std::wstring_view name) noexcept {
  for (const wchar_t c : name) {
    if (c < 0x20 || c >= 0x7f) return false;
  }
  return !name.empty();
}

std::string lower_ascii(std::wstring_view name) {
  std::string out;
  out.reserve(name.size());
  for (const wchar_t c : name) {
    const char ch = static_cast<char>(c);
    out.push_back((ch >= 'A' && ch <= 'Z') ? static_cast<char>(ch - 'A' + 'a') : ch);
  }
  return out;
}

std::wstring widen(std::string_view text) { return std::wstring(text.begin(), text.end()); }

// The listing of one directory, or nullptr when it cannot be listed (it went away, or access is denied).
std::unique_ptr<const LooseCache::Root::Listing> list_directory(const std::wstring& dir) {
  auto listing = std::make_unique<LooseCache::Root::Listing>();
  WIN32_FIND_DATAW data{};
  const std::wstring pattern = dir + L"\\*";
  const HANDLE search = FindFirstFileExW(pattern.c_str(), FindExInfoBasic, &data, FindExSearchNameMatch, nullptr,
                                         FIND_FIRST_EX_LARGE_FETCH);
  if (search == INVALID_HANDLE_VALUE) return nullptr;  // even an empty directory lists "." and ".."
  do {
    const std::wstring_view name(data.cFileName);
    if (name == L"." || name == L"..") continue;
    if (!ascii_name(name)) {
      listing->unsafe = true;
      continue;
    }
    LooseCache::Root::Entry entry;
    entry.name = lower_ascii(name);
    entry.directory = (data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0;
    entry.reparse = (data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0;
    listing->entries.push_back(std::move(entry));
  } while (FindNextFileW(search, &data));
  const DWORD end = GetLastError();
  FindClose(search);
  if (end != ERROR_NO_MORE_FILES) return nullptr;
  std::sort(listing->entries.begin(), listing->entries.end(),
            [](const auto& a, const auto& b) { return a.name < b.name; });
  // Two names that fold to the same lower case (a case-sensitive directory): not ours to decide.
  for (std::size_t i = 1; i < listing->entries.size(); ++i) {
    if (listing->entries[i].name == listing->entries[i - 1].name) listing->unsafe = true;
  }
  return listing;
}

const LooseCache::Root::Entry* find_entry(const LooseCache::Root::Listing& listing, std::string_view name) noexcept {
  const auto it = std::lower_bound(listing.entries.begin(), listing.entries.end(), name,
                                   [](const auto& entry, std::string_view key) { return entry.name < key; });
  return it != listing.entries.end() && it->name == name ? &*it : nullptr;
}

// The listing of `relative` ("" or "a\b") in `root`, listed on first use. nullptr: pass.
const LooseCache::Root::Listing* listing_of(LooseCache::Root& root, std::string_view relative, Counters* counters) noexcept {
  try {
    AcquireSRWLockShared(&root.lock);
    const auto found = root.listings.find(relative);
    const LooseCache::Root::Listing* existing = found != root.listings.end() ? found->second.get() : nullptr;
    ReleaseSRWLockShared(&root.lock);
    if (existing) return existing;
    std::wstring dir = root.dir;
    if (!relative.empty()) dir += L"\\" + widen(relative);
    auto listed = list_directory(dir);
    if (!listed) return nullptr;
    AcquireSRWLockExclusive(&root.lock);
    const LooseCache::Root::Listing* result = nullptr;
    try {
      auto [it, inserted] = root.listings.try_emplace(std::string(relative), std::move(listed));
      result = it->second.get();
      if (inserted && counters) counters->listed.fetch_add(1, std::memory_order_relaxed);
    } catch (...) {
      result = nullptr;
    }
    ReleaseSRWLockExclusive(&root.lock);
    return result;
  } catch (...) {
    return nullptr;
  }
}

// The cache key of a normalized path below "<root>\garrysmod\" ("addons\<folder>" or "workshop") and the rest.
bool split_key(std::string_view rest, std::string_view& key, std::string_view& tail) noexcept {
  constexpr std::string_view kAddons = "addons\\";
  constexpr std::string_view kWorkshop = "workshop";
  if (rest.substr(0, kAddons.size()) == kAddons) {
    const std::string_view after = rest.substr(kAddons.size());
    const std::size_t slash = after.find('\\');
    if (slash == std::string_view::npos) {
      key = rest;  // the add-on folder itself
      tail = {};
      return true;
    }
    key = rest.substr(0, kAddons.size() + slash);
    tail = after.substr(slash + 1);
    return true;
  }
  if (rest == kWorkshop) {
    key = rest;
    tail = {};
    return true;
  }
  if (rest.substr(0, kWorkshop.size() + 1) == "workshop\\") {
    key = rest.substr(0, kWorkshop.size());
    tail = rest.substr(kWorkshop.size() + 1);
    return true;
  }
  return false;
}

}  // namespace

LooseCache::LooseCache() = default;
LooseCache::~LooseCache() = default;

bool LooseCache::init(const std::wstring& garrysmod, Counters* counters, std::string* reason) {
  counters_ = counters;
  PathBuffer normalized;
  if (!normalize(std::wstring_view(garrysmod), normalized)) {
    if (reason) *reason = "the game's folder is not a plain ASCII path";
    return false;
  }
  prefix_ = std::string(normalized.view()) + "\\";
  const std::wstring addons = garrysmod + L"\\addons";
  WIN32_FIND_DATAW data{};
  const HANDLE search = FindFirstFileExW((addons + L"\\*").c_str(), FindExInfoBasic, &data, FindExSearchNameMatch,
                                         nullptr, FIND_FIRST_EX_LARGE_FETCH);
  std::size_t links = 0;
  if (search != INVALID_HANDLE_VALUE) {
    do {
      const std::wstring_view name(data.cFileName);
      if (name == L"." || name == L"..") continue;
      if (!(data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) continue;
      if (!ascii_name(name)) continue;
      // The Model Hotloader's character packs (mmdhl_*) are content the loader deploys before the game starts; nothing
      // writes there while it runs (R26 left them out on that assumption; ADR 0239).
      const std::string folder = lower_ascii(name);
      PathBuffer check;
      if (!normalize(std::wstring_view(addons + L"\\" + std::wstring(name)), check)) continue;
      auto root = std::make_unique<Root>();
      root->key = "addons\\" + folder;
      root->dir = addons + L"\\" + std::wstring(name);
      if (data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) {
        // A junction or link: its target gets a watch of its own (a subtree watch of addons does not follow it).
        if (links >= kMaxLinks) continue;
        const LinkInfo link = classify_link(root->dir);
        if (!link.cached) continue;
        root->link = true;
        root->missing = link.missing;
        root->watch = link.watch;
        root->watch_subtree = link.subtree;
        root->target = link.target;
        ++links;
      }
      roots_.push_back(std::move(root));
    } while (FindNextFileW(search, &data));
    FindClose(search);
  }
  const std::wstring workshop = garrysmod + L"\\workshop";
  const DWORD attributes = GetFileAttributesW(workshop.c_str());
  if (attributes == INVALID_FILE_ATTRIBUTES) {
    const DWORD error = GetLastError();
    if (error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND) {
      auto root = std::make_unique<Root>();
      root->key = "workshop";
      root->dir = workshop;
      root->missing = true;
      roots_.push_back(std::move(root));
    }
  } else if ((attributes & FILE_ATTRIBUTE_DIRECTORY) && !(attributes & FILE_ATTRIBUTE_REPARSE_POINT)) {
    auto root = std::make_unique<Root>();
    root->key = "workshop";
    root->dir = workshop;
    roots_.push_back(std::move(root));
  }
  std::sort(roots_.begin(), roots_.end(), [](const auto& a, const auto& b) { return a->key < b->key; });
  // Two folders whose names differ only in case (a folder with case-sensitive names): which one a lookup means is
  // not known here, so neither is cached.
  std::vector<std::unique_ptr<Root>> kept;
  for (std::size_t i = 0; i < roots_.size();) {
    std::size_t j = i + 1;
    while (j < roots_.size() && roots_[j]->key == roots_[i]->key) ++j;
    if (j == i + 1) kept.push_back(std::move(roots_[i]));
    i = j;
  }
  roots_ = std::move(kept);
  if (counters_) {
    counters_->roots.store(static_cast<std::uint32_t>(roots_.size()), std::memory_order_relaxed);
    std::uint32_t cached_links = 0;
    for (const auto& root : roots_) cached_links += root->link ? 1 : 0;
    counters_->links.store(cached_links, std::memory_order_relaxed);
  }
  return true;
}

std::vector<LooseCache::LinkWatch> LooseCache::link_watches() const {
  std::vector<LinkWatch> out;
  for (const auto& root : roots_) {
    if (!root->link || root->dropped.load(std::memory_order_acquire)) continue;
    out.push_back({root->key, root->watch, root->watch_subtree, root->missing, root->dir});
  }
  return out;
}

LooseCache::Root* LooseCache::find_root(std::string_view key) const noexcept {
  const auto it = std::lower_bound(roots_.begin(), roots_.end(), key,
                                   [](const auto& root, std::string_view k) { return root->key < k; });
  return it != roots_.end() && (*it)->key == key ? it->get() : nullptr;
}

std::vector<std::string> LooseCache::keys() const {
  std::vector<std::string> out;
  for (const auto& root : roots_) {
    if (!root->dropped.load(std::memory_order_acquire)) out.push_back(root->key);
  }
  return out;
}

Verdict LooseCache::lookup(std::string_view path) noexcept {
  if (path.size() <= prefix_.size() || path.substr(0, prefix_.size()) != prefix_) return Verdict::Pass;
  std::string_view key, tail;
  if (!split_key(path.substr(prefix_.size()), key, tail)) return Verdict::Pass;
  Root* root = find_root(key);
  if (!root || root->dropped.load(std::memory_order_acquire)) return Verdict::Pass;
  const auto pass = [&] {
    if (counters_) counters_->passed.fetch_add(1, std::memory_order_relaxed);
    return Verdict::Pass;
  };
  const PendingProbe probe = probe_.load(std::memory_order_acquire);
  if (probe && probe(probe_context_)) return pass();
  if (root->missing) {
    // A missing workshop folder is missing itself; a link to a missing target exists (Windows answers for it), and
    // every path through it is a missing path.
    if (tail.empty()) return root->link ? pass() : Verdict::MissingFile;
    return Verdict::MissingPath;
  }
  if (tail.empty()) return pass();  // the folder itself
  std::size_t start = 0;
  for (;;) {
    const std::size_t slash = tail.find('\\', start);
    const bool last = slash == std::string_view::npos;
    const std::string_view name = tail.substr(start, last ? std::string_view::npos : slash - start);
    const std::string_view directory = start ? tail.substr(0, start - 1) : std::string_view();
    const Root::Listing* listing = listing_of(*root, directory, counters_);
    if (!listing || listing->unsafe) return pass();
    const Root::Entry* entry = find_entry(*listing, name);
    if (!entry) {
      // Checked again after the listing: a change the watcher has not read yet makes it pass.
      if (probe && probe(probe_context_)) return pass();
      if (root->dropped.load(std::memory_order_acquire)) return pass();
      return last ? Verdict::MissingFile : Verdict::MissingPath;
    }
    if (last) return pass();                            // it exists: Windows opens it
    if (!entry->directory || entry->reparse) return pass();  // a file as a folder, or a link: Windows decides
    start = slash + 1;
  }
}

void LooseCache::drop_key(std::string_view key) noexcept {
  Root* root = find_root(key);
  if (root && !root->dropped.exchange(true, std::memory_order_acq_rel) && counters_) {
    counters_->dropped.fetch_add(1, std::memory_order_relaxed);
    counters_->roots.fetch_sub(1, std::memory_order_relaxed);
    if (root->link) counters_->links.fetch_sub(1, std::memory_order_relaxed);
  }
}

void LooseCache::drop_path(std::string_view path) noexcept {
  if (path.size() <= prefix_.size() || path.substr(0, prefix_.size()) != prefix_) return;
  std::string_view key, tail;
  if (split_key(path.substr(prefix_.size()), key, tail)) drop_key(key);
}

void LooseCache::drop_all() noexcept {
  for (const auto& root : roots_) drop_key(root->key);
}

// ---- The watcher ---------------------------------------------------------------------------------------------------

struct Watcher::Impl {
  struct Watch {
    HANDLE directory = INVALID_HANDLE_VALUE;
    OVERLAPPED overlapped{};
    alignas(DWORD) std::byte buffer[64 * 1024];
    bool subtree = false;
    std::atomic<bool> live{false};
    std::string key;                  // a link's watch: the root it stands for ("" for the two of garrysmod)
    std::atomic<bool> retired{false};  // a link's watch once its root is dropped: no longer waited on or asked
    std::wstring link;                // a link's watch: the link in garrysmod\addons
    bool missing = false;             // its target was missing (the watch is where it would appear)
    FILE_ID_INFO target{};            // its target's identity, for one that was there
  };
  // The code validation of 2026-12-01 (A1): a link's target renamed, moved or replaced by another folder of its name, or
  // the link pointed elsewhere, changes nothing inside the folder its watch holds open, so no notification comes. Every
  // kLinkCheckMs each link is followed again: one that leads to another folder (or nowhere), or whose missing target
  // appeared, is dropped, as a change at its watch drops it.
  static constexpr DWORD kLinkCheckMs = 500;
  Watch addons;  // garrysmod\addons, the subtree
  Watch game;    // garrysmod, its own entries (a new workshop folder)
  std::vector<std::unique_ptr<Watch>> links;  // one per cached link (ADR 0239); fixed before the probe is set
  LooseCache* cache = nullptr;

  static bool open(Watch& watch, const std::wstring& dir, bool subtree) {
    watch.directory = CreateFileW(dir.c_str(), FILE_LIST_DIRECTORY, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                  nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OVERLAPPED, nullptr);
    if (watch.directory == INVALID_HANDLE_VALUE) return false;
    watch.overlapped.hEvent = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    watch.subtree = subtree;
    return watch.overlapped.hEvent != nullptr && arm(watch);
  }

  static bool arm(Watch& watch) {
    ResetEvent(watch.overlapped.hEvent);
    const DWORD filter = FILE_NOTIFY_CHANGE_FILE_NAME | FILE_NOTIFY_CHANGE_DIR_NAME | FILE_NOTIFY_CHANGE_ATTRIBUTES;
    const bool armed = ReadDirectoryChangesW(watch.directory, watch.buffer, sizeof(watch.buffer),
                                             watch.subtree ? TRUE : FALSE, filter, nullptr, &watch.overlapped,
                                             nullptr) != FALSE;
    watch.live.store(armed, std::memory_order_release);
    return armed;
  }

  // True while a notification has arrived and is not read yet (or a watch broke): the cache answers nothing then.
  static bool pending(const void* context) noexcept {
    const auto* self = static_cast<const Impl*>(context);
    const auto waiting = [](const Watch& watch) {
      if (watch.retired.load(std::memory_order_acquire)) return false;
      return !watch.live.load(std::memory_order_acquire) ||
          watch.overlapped.Internal != static_cast<ULONG_PTR>(STATUS_PENDING);
    };
    if (waiting(self->addons) || waiting(self->game)) return true;
    for (const auto& link : self->links) {
      if (waiting(*link)) return true;
    }
    return false;
  }

  // A link's root is dropped (any change at its watch, an overflow or an error there): its watch stops.
  void retire(Watch& watch) {
    cache->drop_key(watch.key);  // before the watch stops counting as pending
    watch.retired.store(true, std::memory_order_release);
    ResetEvent(watch.overlapped.hEvent);
    CloseHandle(watch.directory);
    watch.directory = INVALID_HANDLE_VALUE;
  }

  // A1 (kLinkCheckMs): each live link followed again; its read still pending is cancelled and waited for before its
  // watch closes (the kernel writes the buffer and the OVERLAPPED until then). Only this thread retires watches.
  void check_links() {
    for (const auto& link : links) {
      if (link->retired.load(std::memory_order_acquire)) continue;
      bool elsewhere = false;
      if (link->missing) {
        elsewhere = target_present(link->link);
      } else {
        FILE_ID_INFO now{};
        elsewhere = !link_identity(link->link, now) || !same_identity(now, link->target);
      }
      if (!elsewhere) continue;
      cache->drop_key(link->key);  // first: from here the cache answers nothing for it
      if (link->live.load(std::memory_order_acquire)) {
        CancelIoEx(link->directory, &link->overlapped);
        DWORD ignored = 0;
        GetOverlappedResult(link->directory, &link->overlapped, &ignored, TRUE);
      }
      retire(*link);
    }
  }

  bool has_live_links() const {
    for (const auto& link : links) {
      if (!link->retired.load(std::memory_order_acquire)) return true;
    }
    return false;
  }

  void handle(Watch& watch, DWORD bytes) {
    if (bytes == 0) {  // the buffer overflowed: anything may have changed
      cache->drop_all();
      return;
    }
    const std::byte* at = watch.buffer;
    for (;;) {
      const auto* info = reinterpret_cast<const FILE_NOTIFY_INFORMATION*>(at);
      const std::wstring_view name(info->FileName, info->FileNameLength / sizeof(wchar_t));
      const std::wstring_view first = name.substr(0, name.find(L'\\'));
      if (ascii_name(first)) {
        const std::string folder = lower_ascii(first);
        if (&watch == &addons) {
          cache->drop_key("addons\\" + folder);
        } else if (folder == "workshop") {
          cache->drop_key("workshop");
        } else if (folder == "addons") {
          cache->drop_all();
        }
      }
      if (!info->NextEntryOffset) break;
      at += info->NextEntryOffset;
    }
  }

  void loop() {
    for (;;) {
      HANDLE events[MAXIMUM_WAIT_OBJECTS];
      Watch* watches[MAXIMUM_WAIT_OBJECTS];
      DWORD count = 0;
      events[count] = addons.overlapped.hEvent;
      watches[count++] = &addons;
      events[count] = game.overlapped.hEvent;
      watches[count++] = &game;
      for (const auto& link : links) {
        if (link->retired.load(std::memory_order_acquire) || count >= MAXIMUM_WAIT_OBJECTS) continue;
        events[count] = link->overlapped.hEvent;
        watches[count++] = link.get();
      }
      const DWORD which = WaitForMultipleObjects(count, events, FALSE, has_live_links() ? kLinkCheckMs : INFINITE);
      if (which == WAIT_TIMEOUT) {
        check_links();
        continue;
      }
      if (which >= WAIT_OBJECT_0 + count) {
        cache->drop_all();
        return;
      }
      Watch& watch = *watches[which - WAIT_OBJECT_0];
      DWORD bytes = 0;
      const bool read = GetOverlappedResult(watch.directory, &watch.overlapped, &bytes, FALSE) != FALSE;
      if (!watch.key.empty()) {
        // A link's watch: whatever it saw (a change, an overflow) or an error there, that link alone is dropped.
        retire(watch);
        continue;
      }
      if (!read) {
        watch.live.store(false, std::memory_order_release);
        cache->drop_all();
        return;
      }
      handle(watch, bytes);
      if (!arm(watch)) {
        cache->drop_all();
        return;
      }
    }
  }

  static DWORD WINAPI thread(void* context) {
    static_cast<Impl*>(context)->loop();
    return 0;
  }
};

bool Watcher::arm(const std::wstring& garrysmod, std::string* reason) {
  impl_ = new Impl();
  if (!Impl::open(impl_->addons, garrysmod + L"\\addons", true) || !Impl::open(impl_->game, garrysmod, false)) {
    if (reason) *reason = "the add-on folders cannot be watched (error " + std::to_string(GetLastError()) + ")";
    return false;
  }
  return true;
}

bool Watcher::run(LooseCache* cache, std::string* reason) {
  if (!impl_) return false;
  impl_->cache = cache;
  // Each link's watch, armed before anything is listed through it (ADR 0239). One that cannot be watched is not
  // cached; nor is a missing target that appeared between the classification and its watch.
  for (const auto& link : cache->link_watches()) {
    auto watch = std::make_unique<Impl::Watch>();
    watch->key = link.key;
    const auto discard = [&](Impl::Watch& w) {
      if (w.directory != INVALID_HANDLE_VALUE) {
        if (w.live.load()) {  // a read is pending on its buffer: cancel it and wait before the buffer goes
          CancelIoEx(w.directory, &w.overlapped);
          DWORD ignored = 0;
          GetOverlappedResult(w.directory, &w.overlapped, &ignored, TRUE);
        }
        CloseHandle(w.directory);
      }
      if (w.overlapped.hEvent) CloseHandle(w.overlapped.hEvent);
      cache->drop_key(link.key);
    };
    if (!Impl::open(*watch, link.watch, link.subtree)) {
      discard(*watch);
      continue;
    }
    if (link.missing && target_present(link.link)) {
      discard(*watch);
      continue;
    }
    // A1: what the link leads to, checked again every kLinkCheckMs. A target whose identity cannot be read (or that the
    // link no longer leads to) is not cached.
    watch->link = link.link;
    watch->missing = link.missing;
    if (!link.missing) {
      FILE_ID_INFO now{};
      if (!folder_identity(watch->directory, watch->target) || !link_identity(link.link, now) ||
          !same_identity(now, watch->target)) {
        discard(*watch);
        continue;
      }
    }
    impl_->links.push_back(std::move(watch));
  }
  cache->set_pending_probe(&Impl::pending, impl_);
  const HANDLE thread = CreateThread(nullptr, 0, &Impl::thread, impl_, 0, nullptr);
  if (!thread) {
    if (reason) *reason = "the watcher thread could not start";
    return false;
  }
  SetThreadPriority(thread, THREAD_PRIORITY_ABOVE_NORMAL);
  CloseHandle(thread);
  return true;
}

}  // namespace nl::fs_accel
