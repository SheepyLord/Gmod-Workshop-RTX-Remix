#include "nl/update_files.h"
#include "nl/sha256.h"
#include "update_json.h"
#include <windows.h>
#include <memory>

namespace nl::update {
namespace {
using Path = fs::Path;
struct Close {
  void operator()(void* h) const {
    if (h && h != INVALID_HANDLE_VALUE) CloseHandle(h);
  }
};
using Handle = std::unique_ptr<void, Close>;
[[noreturn]] void failure(const char* message) { throw fs::Error(message, GetLastError()); }
bool missing(DWORD error) { return error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND; }
struct PinnedPath {
  Path file;
  bool parents_exist = true;
  std::vector<Handle> folders;
  PinnedPath(const Path& root, std::string_view relative, bool create) {
    const Path rel = fs::join({}, relative);
    detail::require(!rel.empty() && !rel.has_root_path() && relative.find(':') == relative.npos &&
                        relative.find('\\') == relative.npos,
                    "An update path is invalid.");
    for (const auto& part : rel) detail::require(part != ".." && part != ".", "An update path escapes its folder.");
    file = root / rel;
    auto folder = file.root_path();
    for (const auto& part : file.parent_path().relative_path()) {
      folder /= part;
      const auto path = fs::long_path(folder);
      auto open = [&] {
        return CreateFileW(path.c_str(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                           OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
      };
      Handle h(open());
      if (h.get() == INVALID_HANDLE_VALUE && missing(GetLastError())) {
        if (!create) {
          parents_exist = false;
          break;
        }
        if (!CreateDirectoryW(path.c_str(), nullptr) && GetLastError() != ERROR_ALREADY_EXISTS)
          failure("The update folder could not be created.");
        h.reset(open());
      }
      BY_HANDLE_FILE_INFORMATION info{};
      if (h.get() == INVALID_HANDLE_VALUE || !GetFileInformationByHandle(h.get(), &info))
        failure("An update folder could not be inspected.");
      detail::require((info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ==
                          FILE_ATTRIBUTE_DIRECTORY,
                      "An update folder is a link or is not a directory.");
      folders.push_back(std::move(h));
    }
  }
};
Handle open_read(const Path& path, DWORD access = GENERIC_READ, DWORD share = FILE_SHARE_READ | FILE_SHARE_DELETE) {
  Handle h(CreateFileW(fs::long_path(path).c_str(), access, share, nullptr, OPEN_EXISTING,
                       FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_SEQUENTIAL_SCAN, nullptr));
  if (h.get() == INVALID_HANDLE_VALUE) {
    if (missing(GetLastError())) return {};
    failure("An update file could not be opened safely.");
  }
  BY_HANDLE_FILE_INFORMATION info{};
  if (!GetFileInformationByHandle(h.get(), &info)) failure("An update file could not be inspected.");
  detail::require(
      !(info.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY)) && info.nNumberOfLinks == 1,
      "An update file is a directory or has a filesystem link.");
  return h;
}
void output(HANDLE h, const void* p, DWORD size) {
  DWORD wrote = 0;
  if (!WriteFile(h, p, size, &wrote, nullptr) || wrote != size) failure("An update file could not be written.");
}
std::string scan(HANDLE h, std::size_t cap, std::string* bytes = nullptr, HANDLE copy = nullptr) {
  if (!h) return {};
  LARGE_INTEGER size{};
  if (!GetFileSizeEx(h, &size)) failure("An update file's size could not be read.");
  detail::require(size.QuadPart >= 0 && static_cast<std::uint64_t>(size.QuadPart) <= cap,
                  "An update file exceeds its size limit.");
  sha256::Hasher hasher;
  std::array<char, 32768> buf;
  std::size_t total = 0;
  while (true) {
    DWORD n{};
    if (!ReadFile(h, buf.data(), static_cast<DWORD>(buf.size()), &n, nullptr))
      failure("An update file could not be read.");
    if (!n) break;
    total += n;
    detail::require(total <= cap, "An update file grew past its size limit.");
    hasher.update(buf.data(), n);
    if (bytes) bytes->append(buf.data(), n);
    if (copy) output(copy, buf.data(), n);
  }
  detail::require(total == static_cast<std::size_t>(size.QuadPart), "An update file changed while it was being read.");
  return hasher.finish_hex();
}
class Temporary {
 public:
  explicit Temporary(const Path& root) : path_(root, std::string(base) + "work/" + id(), true) {
    file_.reset(CreateFileW(fs::long_path(path_.file).c_str(), GENERIC_WRITE | DELETE,
                            FILE_SHARE_READ | FILE_SHARE_DELETE, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr));
    if (file_.get() == INVALID_HANDLE_VALUE) failure("An update temporary file could not be created.");
  }
  ~Temporary() {
    file_.reset();
    if (!moved_) DeleteFileW(fs::long_path(path_.file).c_str());
  }
  HANDLE get() const { return file_.get(); }
  void seal(const std::string& expected, std::size_t cap) {
    if (!FlushFileBuffers(file_.get())) failure("The update file could not be flushed.");
    file_.reset();
    // Publish a read-only image. A racing game may map it immediately after the rename.
    file_ = open_read(path_.file);
    detail::require(file_ && scan(file_.get(), cap) == expected,
                    "The temporary update file changed before publication.");
  }
  void move(const Path& to, bool replace) {
    if (!MoveFileExW(fs::long_path(path_.file).c_str(), fs::long_path(to).c_str(),
                     MOVEFILE_WRITE_THROUGH | (replace ? MOVEFILE_REPLACE_EXISTING : 0)))
      failure("Windows could not replace the update file. It may still be in use.");
    moved_ = true;
  }

 private:
  static std::string id() {
    static volatile LONG counter{};
    return std::to_string(GetCurrentProcessId()) + "-" + std::to_string(GetTickCount64()) + "-" +
           std::to_string(InterlockedIncrement(&counter)) + ".tmp";
  }
  PinnedPath path_;
  Handle file_;
  bool moved_{};
};
}  // namespace
struct Lease::Data {
  PinnedPath path;
  Handle file;
  Data(const Path& root, std::string_view rel, bool shared, bool create) : path(root, rel, create) {
    if (!path.parents_exist) throw fs::Error("The update folder does not exist.", ERROR_PATH_NOT_FOUND);
    file.reset(CreateFileW(fs::long_path(path.file).c_str(), shared ? GENERIC_READ : GENERIC_READ | GENERIC_WRITE,
                           shared ? FILE_SHARE_READ : 0, nullptr, create ? OPEN_ALWAYS : OPEN_EXISTING,
                           FILE_FLAG_OPEN_REPARSE_POINT, nullptr));
    if (file.get() == INVALID_HANDLE_VALUE) {
      const auto code = GetLastError();
      if (code != ERROR_SHARING_VIOLATION && code != ERROR_LOCK_VIOLATION)
        throw fs::Error("Windows could not lock the update file.", code);
      file.reset();
      return;
    }
    BY_HANDLE_FILE_INFORMATION info{};
    detail::require(GetFileInformationByHandle(file.get(), &info) && info.nNumberOfLinks == 1 &&
                        !(info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)),
                    "The update lock or image is not an ordinary file.");
  }
};
Lease::Lease(const Path& root, std::string_view rel, bool shared, bool create)
    : data_(std::make_unique<Data>(root, rel, shared, create)) {}
Lease::~Lease() = default;
Lease::operator bool() const { return static_cast<bool>(data_->file); }
void* Lease::handle() const { return data_->file.get(); }
std::optional<std::string> WindowsStore::read(std::string_view name, std::size_t cap) {
  PinnedPath path(root_, name, false);
  if (!path.parents_exist) return {};
  const auto h = open_read(path.file);
  if (!h) return {};
  std::string data;
  scan(h.get(), cap, &data);
  return data;
}
std::string WindowsStore::digest(std::string_view name, std::size_t cap) {
  PinnedPath path(root_, name, false);
  return path.parents_exist ? scan(open_read(path.file).get(), cap) : std::string{};
}
void WindowsStore::write(std::string_view name, std::string_view bytes) {
  detail::require(bytes.size() <= dll_cap && name.starts_with(base), "The update write is outside its staging area.");
  PinnedPath path(root_, name, true);
  auto old = open_read(path.file);
  Temporary temp(root_);
  output(temp.get(), bytes.data(), static_cast<DWORD>(bytes.size()));
  temp.seal(sha256::of(bytes), bytes.size());
  const bool replace = static_cast<bool>(old);
  old.reset();  // MoveFileEx cannot replace an open destination, even one shared for deletion.
  temp.move(path.file, replace);
}
void WindowsStore::place(std::string_view from, std::string_view to, const std::string& before,
                         const std::string& after, std::size_t cap) {
  PinnedPath dest(root_, to, true);
  auto current = open_read(dest.file, GENERIC_READ | (after.empty() ? DELETE : 0), FILE_SHARE_READ);
  detail::require(scan(current.get(), cap) == before, "The destination changed before an update file could be placed.");
  if (before == after) return;
  if (after.empty()) {
    FILE_DISPOSITION_INFO discard{TRUE};
    if (!SetFileInformationByHandle(current.get(), FileDispositionInfo, &discard, sizeof(discard)))
      failure("A backed-up file is still in use.");
    return;
  }
  PinnedPath source(root_, from, false);
  detail::require(source.parents_exist, "The update source folder disappeared.");
  auto input = open_read(source.file);
  Temporary temp(root_);
  detail::require(scan(input.get(), cap, nullptr, temp.get()) == after,
                  "The source changed before an update file could be placed.");
  temp.seal(after, cap);
  const bool replace = static_cast<bool>(current);
  if (replace) {
    auto named = open_read(dest.file);
    BY_HANDLE_FILE_INFORMATION first{}, last{};
    detail::require(named && GetFileInformationByHandle(current.get(), &first) &&
                        GetFileInformationByHandle(named.get(), &last) &&
                        first.dwVolumeSerialNumber == last.dwVolumeSerialNumber &&
                        first.nFileIndexHigh == last.nFileIndexHigh && first.nFileIndexLow == last.nFileIndexLow,
                    "The destination was moved during the update.");
  }
  current.reset();
  temp.move(dest.file, replace);
}
}  // namespace nl::update
