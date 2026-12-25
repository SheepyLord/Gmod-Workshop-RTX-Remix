#include "nl/fs.h"

#include "nl/sha256.h"
#include "nl/wine.h"

#include <windows.h>

#include <algorithm>
#include <atomic>
#include <cstring>
#include <cwchar>
#include <set>
#include <utility>

namespace nl::fs {

namespace {

std::string message(const std::string& what, const Path& path, DWORD code) {
  return what + " " + utf8(path) + " (Windows error " + std::to_string(code) + ")";
}

[[noreturn]] void fail(const std::string& what, const Path& path, DWORD code) {
  throw Error(message(what, path, code), code);
}

// Errors that go away once another process (an antivirus scanner, the indexer) closes the file.
bool transient(DWORD code) {
  return code == ERROR_SHARING_VIOLATION || code == ERROR_LOCK_VIOLATION || code == ERROR_ACCESS_DENIED;
}

// Runs `call` until it succeeds, fails for a lasting reason, or about two seconds have passed.
// Returns 0 on success, otherwise the last Windows error.
template <class Call>
DWORD with_retries(Call&& call) {
  DWORD code = 0;
  for (int attempt = 0; attempt < 12; ++attempt) {
    if (call()) return 0;
    code = GetLastError();
    if (!transient(code)) return code;
    Sleep(attempt < 4 ? 25u << attempt : 250u);
  }
  return code;
}

struct Handle {
  HANDLE value = INVALID_HANDLE_VALUE;
  ~Handle() {
    if (value != INVALID_HANDLE_VALUE) CloseHandle(value);
  }
};

class Win32Writer final : public Writer {
 public:
  Win32Writer(HANDLE handle, Path path) : handle_(handle), path_(std::move(path)) {}
  ~Win32Writer() override {
    if (handle_ != INVALID_HANDLE_VALUE) CloseHandle(handle_);
  }
  Win32Writer(const Win32Writer&) = delete;
  Win32Writer& operator=(const Win32Writer&) = delete;

  void write(const void* data, std::size_t size) override {
    const auto* bytes = static_cast<const unsigned char*>(data);
    while (size) {
      const DWORD chunk = static_cast<DWORD>(std::min<std::size_t>(size, std::size_t{1} << 30));
      DWORD written = 0;
      if (!WriteFile(handle_, bytes, chunk, &written, nullptr) || written == 0) fail("cannot write", path_, GetLastError());
      bytes += written;
      size -= written;
    }
  }

  void close() override {
    if (handle_ == INVALID_HANDLE_VALUE) return;
    const BOOL flushed = FlushFileBuffers(handle_);
    const DWORD code = flushed ? 0 : GetLastError();
    CloseHandle(handle_);
    handle_ = INVALID_HANDLE_VALUE;
    if (!flushed) fail("cannot flush", path_, code);
  }
  std::unique_ptr<StableFile> seal() override {
    FILETIME time{};
    GetSystemTimeAsFileTime(&time);
    // The journal needs the final timestamp while this writer is still open. Assign it after
    // the last write; it survives rename and close. Flush before publishing any intent.
    if (!SetFileTime(handle_, nullptr, nullptr, &time) || !FlushFileBuffers(handle_))
      fail("cannot seal staged file", path_, GetLastError());
    auto file = std::make_unique<StableFile>(path_, static_cast<void*>(handle_));
    handle_ = INVALID_HANDLE_VALUE;
    return file;
  }

 private:
  HANDLE handle_;
  Path path_;
};

class Win32 final : public FileSystem {
 public:
  void create_directory(const Path& dir) override {
    if (!CreateDirectoryW(long_path(dir).c_str(), nullptr)) fail("cannot create folder", dir, GetLastError());
  }

  void remove_directory(const Path& dir) override {
    const std::wstring path = long_path(dir);
    if (const DWORD code = with_retries([&] { return RemoveDirectoryW(path.c_str()) != 0; })) fail("cannot remove folder", dir, code);
  }

  void remove_file(const Path& file) override {
    const std::wstring path = long_path(file);
    if (const DWORD code = with_retries([&] { return DeleteFileW(path.c_str()) != 0; })) fail("cannot delete", file, code);
  }

  void move(const Path& from, const Path& to, bool replace) override {
    const std::wstring source = long_path(from);
    const std::wstring target = long_path(to);
    const DWORD flags = replace ? MOVEFILE_WRITE_THROUGH | MOVEFILE_REPLACE_EXISTING : MOVEFILE_WRITE_THROUGH;
    if (const DWORD code = with_retries([&] { return MoveFileExW(source.c_str(), target.c_str(), flags) != 0; })) {
      throw Error(message("cannot move " + utf8(from) + " to", to, code), code);
    }
  }

  std::unique_ptr<Writer> create_file(const Path& file) override {
    const HANDLE handle =
        CreateFileW(long_path(file).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (handle == INVALID_HANDLE_VALUE) fail("cannot create", file, GetLastError());
    return std::make_unique<Win32Writer>(handle, file);
  }
  std::unique_ptr<Writer> create_staged_file(const Path& file) override {
    const HANDLE h = CreateFileW(long_path(file).c_str(), GENERIC_WRITE | DELETE,
        FILE_SHARE_READ | FILE_SHARE_DELETE, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) fail("cannot create staged file", file, GetLastError());
    return std::make_unique<Win32Writer>(h, file);
  }

  // A new name in a staging folder's index. The file's data is already on disk; the transaction's
  // barrier flushes this folder after the rename that places the name (ADR 0312).
  void link(const Path& existing, const Path& link) override {
    const std::wstring source = long_path(existing);
    const std::wstring target = long_path(link);
    if (const DWORD code = with_retries([&] { return CreateHardLinkW(target.c_str(), source.c_str(), nullptr) != 0; })) {
      throw Error(message("cannot link " + utf8(link) + " to", existing, code), code);
    }
  }
};

class CountingWriter final : public Writer {
 public:
  CountingWriter(Counting& owner, std::unique_ptr<Writer> inner) : owner_(&owner), inner_(std::move(inner)) {}
  void write(const void* data, std::size_t size) override {
    owner_->note("write");
    inner_->write(data, size);
  }
  void close() override {
    owner_->note("close");
    inner_->close();
  }
  std::unique_ptr<StableFile> seal() override {
    owner_->note("close");
    return inner_->seal();
  }

 private:
  Counting* owner_;
  std::unique_ptr<Writer> inner_;
};

}  // namespace

FileSystem& win32() {
  static Win32 instance;
  return instance;
}

Counting::Counting(FileSystem& inner, Hook before) : inner_(inner), before_(std::move(before)) {}

void Counting::note(std::string_view what) {
  ++count_;
  if (before_) before_(count_, what);
}

void Counting::create_directory(const Path& dir) {
  note("create_directory");
  inner_.create_directory(dir);
}

void Counting::remove_directory(const Path& dir) {
  note("remove_directory");
  inner_.remove_directory(dir);
}

void Counting::remove_file(const Path& file) {
  note("remove_file");
  inner_.remove_file(file);
}

void Counting::move(const Path& from, const Path& to, bool replace) {
  note("move");
  inner_.move(from, to, replace);
}

std::unique_ptr<Writer> Counting::create_file(const Path& file) {
  note("create_file");
  return std::make_unique<CountingWriter>(*this, inner_.create_file(file));
}
std::unique_ptr<Writer> Counting::create_staged_file(const Path& file) {
  note("create_file");
  return std::make_unique<CountingWriter>(*this, inner_.create_staged_file(file));
}
std::unique_ptr<StableFile> Writer::seal() { close(); return nullptr; }
void Counting::rename(StableFile& file, const Path& to, Parents& parents) {
  note("move");
  inner_.rename(file, to, parents);
}
void Counting::erase(StableFile& file, Parents& parents, bool disposable) {
  note("remove_file");
  inner_.erase(file, parents, disposable);
}
void Counting::flush(Parents& parents) {
  if (parents.needs_flush()) note("flush_directories");
  inner_.flush(parents);
}
void FileSystem::flush(Parents& parents) { parents.flush(); }

void Counting::link(const Path& existing, const Path& link) {
  note("link");
  inner_.link(existing, link);
}

std::optional<Space> FileSystem::space(const Path& dir) {
  std::wstring path = long_path(dir);
  if (path.back() != L'\\') path += L'\\';
  ULARGE_INTEGER available{}, total{};
  if (!GetDiskFreeSpaceExW(path.c_str(), &available, &total, nullptr)) return std::nullopt;
  return Space{available.QuadPart, total.QuadPart};
}

void write_atomic(FileSystem& disk, const Path& file, std::string_view bytes) {
  Path temp = file;
  temp += L".tmp";
  if (stat(temp).exists) disk.remove_file(temp);  // left by an interrupted earlier write
  {
    const auto writer = disk.create_file(temp);
    writer->write(bytes.data(), bytes.size());
    writer->close();
  }
  disk.move(temp, file, true);
}

void remove_tree(FileSystem& disk, const Path& dir) {
  const Stat top = stat(dir);
  if (!top.exists) return;
  if (!top.directory || top.link) throw Error(utf8(dir) + " is not an ordinary folder; contents left in place", 0);
  for (const Item& item : list(dir)) {
    const Path child = dir / item.name;
    const Stat now = stat(child);
    if (!now.exists) continue;
    if (!now.directory) disk.remove_file(child);
    else if (now.link) disk.remove_directory(child);
    else remove_tree(disk, child);
  }
  disk.remove_directory(dir);
}

namespace {
void discard_entry(FileSystem& disk, const Path& root, const Path& path, bool top) {
  Parents parents(root);
  parents.pin(path);
  const auto s = stat(path);
  if (!s.exists) return;
  if (top && (!s.directory || s.link)) throw Error("staging is not an ordinary directory", 0);
  if (s.directory && !s.link) {
    // Pin this directory too while reading its child names. Never descend into a reparse entry.
    Parents traversal(root);
    traversal.pin(path / L"child");
    visit(path, [&](const Item& item) {
      discard_entry(disk, root, path / item.name, false);
      return true;
    });
  }
  StableFile entry(path, StableFile::Access::disposable_entry);
  const auto actual = entry.info();
  if (top && (!actual.directory || actual.link)) throw Error("staging was replaced during cleanup", 0);
  disk.erase(entry, parents, true);  // a nonempty directory cannot be removed
}
}  // namespace

void discard_staging(FileSystem& disk, const Path& root, const Path& dir) {
  discard_entry(disk, root, dir, true);
}

namespace {

// What stat() reports for an entry with these attributes, size and last write time.
Stat described(std::uint32_t attributes, std::uint64_t size, std::uint64_t mtime) {
  Stat s;
  s.exists = true;
  s.directory = (attributes & FILE_ATTRIBUTE_DIRECTORY) != 0;
  s.link = (attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0;
  s.readonly = (attributes & FILE_ATTRIBUTE_READONLY) != 0;
  s.size = size;
  s.mtime = mtime;
  return s;
}

std::uint64_t join_halves(DWORD high, DWORD low) {
  return std::uint64_t{high} << 32 | low;
}

}  // namespace

Stat stat(const Path& path) {
  WIN32_FILE_ATTRIBUTE_DATA data{};
  if (!GetFileAttributesExW(long_path(path).c_str(), GetFileExInfoStandard, &data)) {
    const DWORD code = GetLastError();
    if (code == ERROR_FILE_NOT_FOUND || code == ERROR_PATH_NOT_FOUND) return Stat{};
    fail("cannot read the attributes of", path, code);
  }
  return described(data.dwFileAttributes, join_halves(data.nFileSizeHigh, data.nFileSizeLow),
                   join_halves(data.ftLastWriteTime.dwHighDateTime, data.ftLastWriteTime.dwLowDateTime));
}

namespace {

// Opens an existing file for reading with full sharing, refusing links and folders.
HANDLE open_for_reading(const Path& file, DWORD sharing = FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE) {
  const HANDLE handle = CreateFileW(long_path(file).c_str(), GENERIC_READ, sharing,
                                    nullptr, OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (handle == INVALID_HANDLE_VALUE) fail("cannot open", file, GetLastError());
  BY_HANDLE_FILE_INFORMATION info{};
  if (!GetFileInformationByHandle(handle, &info)) {
    const DWORD code = GetLastError();
    CloseHandle(handle);
    fail("cannot read", file, code);
  }
  if (info.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY)) {
    CloseHandle(handle);
    throw Error(utf8(file) + " is a link or a folder, not a file", 0);
  }
  return handle;
}

std::atomic<std::uint64_t> g_hashed_bytes{0};

Hash read_hash(HANDLE handle, const Path& file) {
  sha256::Hasher hasher;
  std::vector<unsigned char> buffer(1024 * 1024);
  Hash out;
  for (;;) {
    DWORD got = 0;
    if (!ReadFile(handle, buffer.data(), static_cast<DWORD>(buffer.size()), &got, nullptr)) {
      fail("cannot read", file, GetLastError());
    }
    if (got == 0) break;
    hasher.update(buffer.data(), got);
    out.size += got;
    g_hashed_bytes.fetch_add(got, std::memory_order_relaxed);
  }
  out.sha256 = hasher.finish_hex();
  return out;
}

}  // namespace

Hash hash_file(const Path& file) {
  const Handle handle{open_for_reading(file)};
  return read_hash(handle.value, file);
}

std::uint64_t hashed_bytes() noexcept { return g_hashed_bytes.load(std::memory_order_relaxed); }

StableFile::StableFile(const Path& file, bool allow_rename)
    : path_(file), handle_(open_for_reading(file, FILE_SHARE_READ | (allow_rename ? FILE_SHARE_DELETE : 0))) {}

StableFile::StableFile(Path path, void* h) : path_(std::move(path)), handle_(h), sealed_writer_(true) {}

StableFile::StableFile(const Path& file, Access access) : path_(file) {
  const bool directory = access == Access::directory;
  const bool disposable = access == Access::disposable_entry;
  // No write-through on the handle: a rename through it is as durable as its Parents make it.
  const DWORD flags = FILE_FLAG_OPEN_REPARSE_POINT |
                      (directory || disposable ? FILE_FLAG_BACKUP_SEMANTICS : FILE_FLAG_SEQUENTIAL_SCAN);
  handle_ = CreateFileW(long_path(file).c_str(), DELETE | (directory || disposable ? FILE_READ_ATTRIBUTES : GENERIC_READ),
                        FILE_SHARE_READ | FILE_SHARE_DELETE | (disposable ? FILE_SHARE_WRITE : 0),
                        nullptr, OPEN_EXISTING, flags, nullptr);
  if (handle_ == INVALID_HANDLE_VALUE) fail("cannot open for a verified change", file, GetLastError());
  BY_HANDLE_FILE_INFORMATION data{};
  const bool read = GetFileInformationByHandle(handle_, &data) != 0;
  if (!read || (!disposable && ((data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ||
      bool(data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != directory))) {
    const DWORD code = read ? ERROR_INVALID_DATA : GetLastError();
    CloseHandle(handle_);
    fail("cannot verify type for", file, code);
  }
}

StableFile::~StableFile() { CloseHandle(handle_); }

Stat StableFile::info() const {
  BY_HANDLE_FILE_INFORMATION data{};
  if (!GetFileInformationByHandle(handle_, &data)) fail("cannot read file information for", path_, GetLastError());
  return described(data.dwFileAttributes, join_halves(data.nFileSizeHigh, data.nFileSizeLow),
                   join_halves(data.ftLastWriteTime.dwHighDateTime, data.ftLastWriteTime.dwLowDateTime));
}

Hash StableFile::hash() const {
  if (!SetFilePointerEx(handle_, {}, nullptr, FILE_BEGIN)) fail("cannot seek in", path_, GetLastError());
  return read_hash(handle_, path_);
}

std::string StableFile::identity() const {
  FILE_ID_INFO id{};
  if (!GetFileInformationByHandleEx(handle_, FileIdInfo, &id, sizeof(id)) ||
      std::all_of(std::begin(id.FileId.Identifier), std::end(id.FileId.Identifier), [](BYTE b) { return b == 0; })) return {};
  static constexpr char hex[] = "0123456789abcdef";
  std::string result;
  const auto append = [&](const BYTE* p, std::size_t n) {
    for (std::size_t i = 0; i < n; ++i) { result += hex[p[i] >> 4]; result += hex[p[i] & 15]; }
  };
  append(reinterpret_cast<const BYTE*>(&id.VolumeSerialNumber), sizeof(id.VolumeSerialNumber));
  append(id.FileId.Identifier, sizeof(id.FileId.Identifier));
  return result;
}
std::string FileSystem::identity(const StableFile& file) { return file.identity(); }

unsigned long StableFile::links() const {
  BY_HANDLE_FILE_INFORMATION info{};
  if (!GetFileInformationByHandle(handle_, &info)) fail("cannot count names of", path_, GetLastError());
  return info.nNumberOfLinks;
}

std::wstring StableFile::canonical_name() const {
  const DWORD flags = VOLUME_NAME_NONE | FILE_NAME_NORMALIZED;
  const DWORD n = GetFinalPathNameByHandleW(handle_, nullptr, 0, flags);
  if (!n || n > 32768) return {};
  std::wstring name(n, L'\0');
  const DWORD got = GetFinalPathNameByHandleW(handle_, name.data(), n, flags);
  if (!got || got >= n) return {};
  name.resize(got);
  return name;
}

namespace {
void* open_parent(const Path& dir, DWORD access, bool follow_root = false) {
  const auto path = long_path(dir);
  const HANDLE h = CreateFileW(path.c_str(), access | FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE,
      nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | (follow_root ? 0 : FILE_FLAG_OPEN_REPARSE_POINT), nullptr);
  if (h == INVALID_HANDLE_VALUE) fail("cannot pin parent directory", dir, GetLastError());
  BY_HANDLE_FILE_INFORMATION info{};
  const bool read = GetFileInformationByHandle(h, &info) != 0;
  if (!read || !(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) || (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) {
    const DWORD code = read ? ERROR_INVALID_DATA : GetLastError();
    CloseHandle(h);
    fail("unsafe parent directory", dir, code);
  }
  return h;
}
void flush_directory(HANDLE h, const Path& file) {
  if (!FlushFileBuffers(h)) {
    const DWORD code = GetLastError();
    throw Changed(message("cannot flush directory after changing", file, code), code);
  }
}
}  // namespace

Parents::Parents(const Path& root, bool deferred)
    : root_(std::filesystem::absolute(root).lexically_normal()), deferred_(deferred) {
  if (!root_.has_filename() && root_ != root_.root_path()) root_ = root_.parent_path();
}

void Parents::flush() {
  // A directory leaves the set only once its flush succeeded, so a failed barrier is retried whole.
  while (!dirty_.empty()) {
    const auto first = dirty_.begin();
    flush_directory(first->second, first->first);
    ++flushed_;
    dirty_.erase(first);
  }
}

Parents::~Parents() {
  for (const auto& dir : writable_) CloseHandle(dir.second);
  for (const auto& dir : dirs_) CloseHandle(dir.second);
  if (root_link_) CloseHandle(root_link_);
}

void Parents::pin(const Path& file) {
  const Path parent = std::filesystem::absolute(file).lexically_normal().parent_path();
  if (dirs_.contains(parent)) return;
  const Path rel = parent.lexically_relative(root_);
  if (rel.empty() || *rel.begin() == L"..") throw Error("mutation parent outside the install", 0);
  if (parent != root_) pin(parent);
  else if (stat(root_).link) {
    // The explicitly chosen install may itself be a junction. Pin its reparse entry against
    // edits and removal as well as the directory it denotes. Children still refuse all links.
    HANDLE h = CreateFileW(long_path(root_).c_str(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                           FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS, nullptr);
    if (h == INVALID_HANDLE_VALUE) fail("cannot pin the install junction", root_, GetLastError());
    root_link_ = h;
  }
  dirs_.emplace(parent, open_parent(parent, 0, parent == root_ && root_link_));
}

void* Parents::writable(const Path& file) {
  const auto parent = std::filesystem::absolute(file).lexically_normal().parent_path();
  const auto found = writable_.find(parent);
  if (found != writable_.end()) return found->second;
  const bool follow = parent == root_ && root_link_;
  HANDLE h;
  try {
    h = open_parent(parent, FILE_ADD_FILE, follow);
  } catch (const Error& e) {
    if (e.code() != ERROR_ACCESS_DENIED) throw;
    h = open_parent(parent, FILE_ADD_SUBDIRECTORY, follow);  // append access also permits FlushFileBuffers
  }
  return writable_.emplace(parent, h).first->second;
}

bool FileSystem::journaled_volume(void* directory) {
  wchar_t name[MAX_PATH + 1] = {};
  if (!GetVolumeInformationByHandleW(directory, nullptr, 0, nullptr, nullptr, nullptr, name, MAX_PATH + 1)) return false;
  // A share reports its server's file system; the server's ordering is not this machine's to know.
  FILE_REMOTE_PROTOCOL_INFO remote{};
  if (GetFileInformationByHandleEx(directory, FileRemoteProtocolInfo, &remote, sizeof(remote))) return false;
  return std::wcscmp(name, L"NTFS") == 0;  // ReFS, FAT32, exFAT and unknown volumes: write-through
}

void FileSystem::rename(StableFile& file, const Path& destination, Parents& parents) {
  parents.pin(file.path_);
  parents.pin(destination);
  const HANDLE from_dir = parents.writable(file.path_), to_dir = parents.writable(destination);
  if (parents.deferred_ && parents.journaled_ < 0) parents.journaled_ = journaled_volume(to_dir) ? 1 : 0;
  Path next_path(destination);
  const auto name = long_path(destination);
  const auto bytes = name.size() * sizeof(wchar_t);
  std::vector<unsigned char> buffer(sizeof(FILE_RENAME_INFO) + bytes);
  auto* info = reinterpret_cast<FILE_RENAME_INFO*>(buffer.data());
  info->ReplaceIfExists = FALSE;
  info->RootDirectory = nullptr;
  info->FileNameLength = static_cast<DWORD>(bytes);
  std::memcpy(info->FileName, name.data(), bytes);
  // A deferred rename on a volume without a metadata log is write-through, as loader 0.16.0's
  // MOVEFILE_WRITE_THROUGH moves were. ReOpenFile requests that on the already-open object, which
  // still excludes writers (a sealed writer's data was flushed before the intent).
  Handle write_through;
  const bool through = parents.deferred_ && parents.journaled_ == 0;
  if (through) {
    write_through.value = ReOpenFile(file.handle_, DELETE | FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, FILE_FLAG_WRITE_THROUGH);
    if (write_through.value == INVALID_HANDLE_VALUE) parents.reopen_error_ = GetLastError();
  }
  const HANDLE source = write_through.value != INVALID_HANDLE_VALUE ? write_through.value : file.handle_;
  if (const DWORD code = with_retries([&] {
        return SetFileInformationByHandle(source, FileRenameInfo, info, static_cast<DWORD>(buffer.size())) != 0;
      })) fail("cannot rename verified file to", destination, code);
  file.path_.swap(next_path);
  const auto parent = [](const Path& p) { return std::filesystem::absolute(p).lexically_normal().parent_path(); };
  parents.dirty_.emplace(parent(destination), to_dir);
  parents.dirty_.emplace(parent(next_path), from_dir);
  // Not deferred, or write-through refused on a volume that needs it: durable before returning.
  if (!parents.deferred_ || (through && write_through.value == INVALID_HANDLE_VALUE)) parents.flush();
}

void FileSystem::erase(StableFile& file, Parents& parents, bool disposable) {
  parents.pin(file.path_);
  if (disposable && file.info().readonly) {
    FILE_DISPOSITION_INFO_EX info{FILE_DISPOSITION_FLAG_DELETE | FILE_DISPOSITION_FLAG_POSIX_SEMANTICS |
                                  FILE_DISPOSITION_FLAG_IGNORE_READONLY_ATTRIBUTE};
    if (!SetFileInformationByHandle(file.handle_, FileDispositionInfoEx, &info, sizeof(info)))
      fail("cannot unlink read-only staging name", file.path_, GetLastError());
    return;
  }
  // The name goes at once, although another program (a virus scanner, the search indexer) has the file open. The classic
  // way keeps it until that program lets go, and its folder with it. A loaded DLL is refused in both.
  FILE_DISPOSITION_INFO_EX at_once{FILE_DISPOSITION_FLAG_DELETE | FILE_DISPOSITION_FLAG_POSIX_SEMANTICS |
                                   FILE_DISPOSITION_FLAG_FORCE_IMAGE_SECTION_CHECK};
  if (SetFileInformationByHandle(file.handle_, FileDispositionInfoEx, &at_once, sizeof(at_once))) return;
  // Refused, or a file system or a Wine that does not know it: the classic way decides, and names the error.
  FILE_DISPOSITION_INFO info{TRUE};
  if (!SetFileInformationByHandle(file.handle_, FileDispositionInfo, &info, sizeof(info)))
    fail("cannot delete verified file", file.path_, GetLastError());
}

namespace {
std::atomic<std::uint64_t> g_handle_listings{0};
}  // namespace

std::uint64_t handle_listings() noexcept { return g_handle_listings.load(); }

bool visit_by_handle(const Path& dir, const std::function<bool(const Item&)>& accept) {
  ++g_handle_listings;
  Handle folder{CreateFileW(long_path(dir).c_str(), FILE_LIST_DIRECTORY | SYNCHRONIZE,
                            FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING,
                            FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr)};
  if (folder.value == INVALID_HANDLE_VALUE) fail("cannot list", dir, GetLastError());
  // FILE_ID_BOTH_DIR_INFO entries are 8-byte aligned; a buffer of 64-bit words keeps the first one so.
  std::vector<std::uint64_t> buffer(64 * 1024 / sizeof(std::uint64_t));
  const std::size_t size = buffer.size() * sizeof(std::uint64_t);
  const auto* bytes = reinterpret_cast<const unsigned char*>(buffer.data());
  FILE_INFO_BY_HANDLE_CLASS kind = FileIdBothDirectoryRestartInfo;
  for (;;) {
    if (!GetFileInformationByHandleEx(folder.value, kind, buffer.data(), static_cast<DWORD>(size))) {
      const DWORD code = GetLastError();
      if (code == ERROR_NO_MORE_FILES) return true;
      fail("cannot list", dir, code);
    }
    kind = FileIdBothDirectoryInfo;
    for (std::size_t offset = 0;;) {
      constexpr std::size_t header = offsetof(FILE_ID_BOTH_DIR_INFO, FileName);
      const auto* entry = reinterpret_cast<const FILE_ID_BOTH_DIR_INFO*>(bytes + offset);
      if (size - offset < header || entry->FileNameLength > size - offset - header || entry->FileNameLength % 2)
        fail("cannot list", dir, ERROR_INVALID_DATA);
      const std::wstring name(entry->FileName, entry->FileNameLength / sizeof(wchar_t));
      if (name != L"." && name != L"..") {
        if (!accept({name, (entry->FileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0,
                     (entry->FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0})) return false;
      }
      if (!entry->NextEntryOffset) break;
      if (entry->NextEntryOffset > size - offset) fail("cannot list", dir, ERROR_INVALID_DATA);
      offset += entry->NextEntryOffset;
    }
  }
}

bool visit(const Path& dir, const std::function<bool(const Item&)>& accept) {
  std::wstring pattern = long_path(dir);
  if (pattern.back() != L'\\') pattern += L'\\';
  pattern += L'*';
  WIN32_FIND_DATAW data{};
  const HANDLE find = FindFirstFileW(pattern.c_str(), &data);
  if (find == INVALID_HANDLE_VALUE) {
    const DWORD code = GetLastError();
    if (code == ERROR_FILE_NOT_FOUND) return true;
    // Under Wine only (GitHub issue 33, ADR 0379): Wine's FindFirstFileW opens the folder without
    // FILE_SHARE_DELETE, so a folder the loader holds open for a rename is read through a handle of its
    // own. On Windows wine::active() is false and a sharing violation fails here as it always has.
    if (code == ERROR_SHARING_VIOLATION && wine::active()) return visit_by_handle(dir, accept);
    fail("cannot list", dir, code);
  }
  struct CloseFind { HANDLE h; ~CloseFind() { FindClose(h); } } close{find};
  do {
    const std::wstring name = data.cFileName;
    if (name == L"." || name == L"..") continue;
    if (!accept({name, (data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0,
                       (data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0})) return false;
  } while (FindNextFileW(find, &data));
  const DWORD code = GetLastError();
  if (code != ERROR_NO_MORE_FILES) fail("cannot list", dir, code);
  return true;
}
std::vector<Item> list(const Path& dir) {
  std::vector<Item> items;
  visit(dir, [&](const Item& item) { items.push_back(item); return true; });
  return items;
}

bool empty_directory(const Path& dir) {
  const Stat s = stat(dir);
  return s.exists && s.directory && !s.link && visit(dir, [](const Item&) { return false; });
}

std::string read_file(const Path& file, std::size_t max_bytes) {
  const Handle handle{open_for_reading(file)};
  LARGE_INTEGER size{};
  if (!GetFileSizeEx(handle.value, &size)) fail("cannot read the size of", file, GetLastError());
  if (static_cast<std::uint64_t>(size.QuadPart) > max_bytes) {
    throw Error(utf8(file) + " is larger than " + std::to_string(max_bytes) + " bytes", 0);
  }
  std::string bytes(static_cast<std::size_t>(size.QuadPart), '\0');
  std::size_t have = 0;
  while (have < bytes.size()) {
    DWORD got = 0;
    const DWORD want = static_cast<DWORD>(std::min<std::size_t>(bytes.size() - have, std::size_t{1} << 30));
    if (!ReadFile(handle.value, bytes.data() + have, want, &got, nullptr)) fail("cannot read", file, GetLastError());
    if (got == 0) throw Error(utf8(file) + " became shorter while it was read", 0);
    have += got;
  }
  return bytes;
}

Path join(const Path& root, std::string_view relative) {
  return root / Path(std::u8string(reinterpret_cast<const char8_t*>(relative.data()), relative.size()));
}

void refuse_links(const Path& root, std::string_view relative) {
  Path current = root;
  std::size_t start = 0;
  for (;;) {
    const std::size_t slash = relative.find('/', start);
    current = join(current, relative.substr(start, slash == std::string_view::npos ? std::string_view::npos : slash - start));
    const Stat s = stat(current);
    if (!s.exists) return;
    if (s.link) throw Error(utf8(current) + " is a link or junction; the loader does not write through links", 0);
    if (slash == std::string_view::npos) return;
    start = slash + 1;
  }
}

namespace {

// A relative path the listings answer for: '/'-separated ASCII components, none empty, "." or "..",
// none ending in a dot or a space (Windows drops those in ordinary paths), and no character Windows
// reserves in names. Anything else is asked of Windows as it is.
bool plain(std::string_view relative) {
  if (relative.empty()) return false;
  std::size_t start = 0;
  for (std::size_t i = 0; i <= relative.size(); ++i) {
    if (i == relative.size() || relative[i] == '/') {
      const std::string_view part = relative.substr(start, i - start);
      if (part.empty() || part == "." || part == ".." || part.back() == '.' || part.back() == ' ') return false;
      start = i + 1;
      continue;
    }
    const auto c = static_cast<unsigned char>(relative[i]);
    if (c < 0x20 || c > 0x7E || c == '\\' || c == ':' || c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|') {
      return false;
    }
  }
  return true;
}

std::string ascii_lower(std::string_view name) {
  std::string out(name);
  for (char& c : out) {
    if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
  }
  return out;
}

}  // namespace

Listings::Listings(Path root) : root_(std::move(root)) {}

void Listings::failed(std::string_view relative, unsigned long code) {
  if (fallback_.empty() && code != ERROR_FILE_NOT_FOUND && code != ERROR_PATH_NOT_FOUND) {
    fallback_ = "folder listing unavailable for " + std::string(relative.empty() ? "." : relative) +
                " (Windows error " + std::to_string(code) + "); using direct filesystem queries";
  }
}

// One folder's listing, taken on first use. A folder that cannot be listed (missing, a file, access
// denied, a listing cut short) stays unlisted, and Windows answers for the names in it.
Listings::Folder& Listings::folder(std::string_view relative) {
  if (const auto found = folders_.find(relative); found != folders_.end()) return found->second;
  constexpr std::size_t per_directory = 1024, total_entries = 32768, total_names = 2u << 20;
  if (folders_.size() >= 2048 || cached_entries_ >= total_entries || cached_name_bytes_ >= total_names) {
    failed(relative, ERROR_BUFFER_OVERFLOW);
    return unavailable_;
  }
  Folder& out = folders_.emplace(std::string(relative), Folder{}).first->second;
  std::wstring pattern = long_path(relative.empty() ? root_ : join(root_, relative));
  if (pattern.back() != L'\\') pattern += L'\\';
  pattern += L'*';
  WIN32_FIND_DATAW data{};
  const HANDLE find = FindFirstFileExW(pattern.c_str(), FindExInfoBasic, &data, FindExSearchNameMatch, nullptr,
                                       FIND_FIRST_EX_LARGE_FETCH);
  if (find == INVALID_HANDLE_VALUE) {
    failed(relative, GetLastError());
    return out;
  }
  ++counts_.listings;
  std::size_t count = 0, name_bytes = 0;
  do {
    const wchar_t* name = data.cFileName;
    if (name[0] == L'.' && (name[1] == L'\0' || (name[1] == L'.' && name[2] == L'\0'))) continue;
    name_bytes += std::wcslen(name) * sizeof(wchar_t);
    if (++count > per_directory || count + cached_entries_ > total_entries || name_bytes + cached_name_bytes_ > total_names) {
      FindClose(find);
      out = Folder{};
      failed(relative, ERROR_BUFFER_OVERFLOW);
      return out;
    }
    std::string narrow;
    for (const wchar_t* c = name; *c; ++c) {
      if (*c >= 0x80) {
        narrow.clear();
        out.other_names.push_back({name, (data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0,
                                   (data.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0});
        break;
      }
      narrow.push_back(static_cast<char>(*c));
    }
    if (narrow.empty()) continue;
    ++out.lowered[ascii_lower(narrow)];
    const Entry entry{data.dwFileAttributes, join_halves(data.nFileSizeHigh, data.nFileSizeLow),
                      join_halves(data.ftLastWriteTime.dwHighDateTime, data.ftLastWriteTime.dwLowDateTime)};
    if (!out.names.emplace(std::move(narrow), entry).second) {
      FindClose(find);
      out = Folder{};
      failed(relative, ERROR_INVALID_DATA);
      return out;  // an inconsistent enumeration cannot establish membership or absence
    }
  } while (FindNextFileW(find, &data));
  const DWORD code = GetLastError();
  FindClose(find);
  if (code != ERROR_NO_MORE_FILES) {
    failed(relative, code);
    out.names.clear();
    out.lowered.clear();
    out.other_names.clear();
    return out;
  }
  out.listed = true;
  cached_entries_ += count;
  cached_name_bytes_ += name_bytes;
  return out;
}

Stat Listings::ask(std::string_view relative) {
  ++counts_.asked;
  return fs::stat(join(root_, relative));
}

Stat Listings::stat(std::string_view relative) {
  if (!plain(relative)) return ask(relative);
  const std::size_t slash = relative.rfind('/');
  const std::string_view parent = slash == std::string_view::npos ? std::string_view() : relative.substr(0, slash);
  const std::string_view name = slash == std::string_view::npos ? relative : relative.substr(slash + 1);
  Folder& f = folder(parent);
  if (!f.listed || !f.other_names.empty()) return ask(relative);
  if (const auto found = f.names.find(name); found != f.names.end()) {
    if (f.lowered.at(ascii_lower(name)) != 1) return ask(relative);
    ++counts_.answers;
    return described(found->second.attributes, found->second.size, found->second.mtime);
  }
  // Not under this exact name. Windows may still find it under another case (folders compare without
  // case unless made case-sensitive), as a short name, or by a case rule for names that are not ASCII:
  // only Windows can tell.
  return ask(relative);  // even a manually assigned short name need not contain '~'
}

void Listings::refuse_links(std::string_view relative) {
  if (!plain(relative)) return fs::refuse_links(root_, relative);
  for (std::size_t start = 0;;) {
    const std::size_t slash = relative.find('/', start);
    const Stat s = stat(relative.substr(0, slash));
    if (!s.exists) return;
    if (s.link) {
      // Named as fs::refuse_links names it: the root, then one component at a time.
      Path current = root_;
      const std::string_view through = relative.substr(0, slash);
      for (std::size_t from = 0;;) {
        const std::size_t next = through.find('/', from);
        current = join(current, through.substr(from, next == std::string_view::npos ? std::string_view::npos : next - from));
        if (next == std::string_view::npos) break;
        from = next + 1;
      }
      throw Error(utf8(current) + " is a link or junction; the loader does not write through links", 0);
    }
    if (slash == std::string_view::npos) return;
    start = slash + 1;
  }
}

bool Listings::empty_directory(std::string_view relative) {
  if (plain(relative)) {
    const Folder& f = folder(relative);
    if (f.listed) return f.names.empty() && f.other_names.empty();
  }
  return visit(join(root_, relative), [](const Item&) { return false; });
}

bool Listings::exactly(std::string_view relative, const Children& expected) {
  std::set<std::string> seen;
  const bool complete = visit(join(root_, relative), [&](const Item& item) {
    ++counts_.inventory_entries;
    std::string key;
    try {
      key = ascii_lower(utf8(item.name));
    } catch (const std::system_error&) { return false; }  // an unrepresentable name is an extra
    const auto it = expected.find(key);
    return !item.link && it != expected.end() && it->second == item.directory && seen.insert(key).second;
  });
  return complete && seen.size() == expected.size();
}

void Listings::forget() noexcept {
  folders_.clear();
  cached_entries_ = cached_name_bytes_ = 0;
}

std::wstring long_path(const Path& path) {
  std::wstring text = std::filesystem::absolute(path).lexically_normal().native();
  while (text.size() > 3 && text.back() == L'\\') text.pop_back();
  if (text.rfind(L"\\\\?\\", 0) == 0) return text;
  if (text.rfind(L"\\\\", 0) == 0) return L"\\\\?\\UNC\\" + text.substr(2);
  return L"\\\\?\\" + text;
}

std::string utf8(const Path& path) {
  const std::u8string text = path.u8string();
  return std::string(text.begin(), text.end());
}

}  // namespace nl::fs
