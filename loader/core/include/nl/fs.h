#pragma once
// File-system access for the deployer. Every change it makes to the disk goes through a FileSystem,
// so tests can count, fail or interrupt any single change (fault injection, docs/TESTING.md); reads
// and checks are free functions. Every Win32 call uses the extended-length (\\?\) form of the path,
// so deep package paths work, and nothing here follows a link.

#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace nl::fs {

using Path = std::filesystem::path;

// A file-system call failed; code() is the Windows error (0 if none applies).
class Error : public std::runtime_error {
 public:
  Error(const std::string& what, unsigned long code) : std::runtime_error(what), code_(code) {}
  unsigned long code() const noexcept { return code_; }

 private:
  unsigned long code_;
};

// A new file being written. close() flushes it to disk and closes it; a writer destroyed without
// close() only closes the handle.
class StableFile;
class Parents;
class Writer {
 public:
  virtual ~Writer() = default;
  virtual void write(const void* data, std::size_t size) = 0;
  virtual void close() = 0;
  // Flush the verified output and transfer its original handle for placement. A filesystem
  // without handle transfer returns null; placement must then verify the reopened file.
  virtual std::unique_ptr<StableFile> seal();
};

struct Space {
  std::uint64_t available;
  std::uint64_t total;
};

class FileSystem {
 public:
  virtual ~FileSystem() = default;
  virtual void create_directory(const Path& dir) = 0;  // the parent must exist; fails if it exists
  virtual void remove_directory(const Path& dir) = 0;  // must be empty
  virtual void remove_file(const Path& file) = 0;
  // Renames a file or folder within its volume (never copies), write-through. With `replace` a file
  // may replace an existing file, atomically.
  virtual void move(const Path& from, const Path& to, bool replace) = 0;
  virtual std::unique_ptr<Writer> create_file(const Path& file) = 0;  // fails if it exists
  virtual std::unique_ptr<Writer> create_staged_file(const Path& file) { return create_file(file); }
  // Operate on the opened source. Pin its parents before opening it for verification.
  // Rename never replaces. Its durability follows `parents` (see Parents). Changed means the
  // rename completed before a flush error.
  virtual void rename(StableFile& file, const Path& destination, Parents& parents);
  virtual void erase(StableFile& file, Parents& parents, bool disposable = false);
  // The durability barrier of a transaction: every directory a deferred rename changed since the
  // last barrier is flushed, once each.
  virtual void flush(Parents& parents);
  // Whether the volume holding this open directory makes each rename atomic through a metadata
  // log (NTFS). Anything else, or a volume that cannot say, is treated as not journaled.
  virtual bool journaled_volume(void* directory);
  virtual std::string identity(const StableFile& file);
  // Makes `link` a second name (a hard link) of the file `existing`, on the same volume; fails if
  // `link` exists, and on volumes without hard links (FAT32, exFAT). ADR 0312.
  virtual void link(const Path& existing, const Path& link) = 0;
  virtual std::optional<Space> space(const Path& dir);
};

// The real file system. While another process has a file open (typically an antivirus scanner
// looking at a new DLL) it retries for about two seconds.
FileSystem& win32();

// Counts every change it passes to `inner` (writes and closes included). `before(n, what)` runs
// just before change n (from 1) is made and may throw to make it fail, or end the process.
class Counting final : public FileSystem {
 public:
  using Hook = std::function<void(std::uint64_t change, std::string_view what)>;
  explicit Counting(FileSystem& inner, Hook before = {});
  std::uint64_t operations() const noexcept { return count_; }
  void note(std::string_view what);  // counts one change (used by the writers it hands out)

  void create_directory(const Path& dir) override;
  void remove_directory(const Path& dir) override;
  void remove_file(const Path& file) override;
  void move(const Path& from, const Path& to, bool replace) override;
  std::unique_ptr<Writer> create_file(const Path& file) override;
  std::unique_ptr<Writer> create_staged_file(const Path& file) override;
  void rename(StableFile& file, const Path& destination, Parents& parents) override;
  void erase(StableFile& file, Parents& parents, bool disposable = false) override;
  void flush(Parents& parents) override;
  bool journaled_volume(void* directory) override { return inner_.journaled_volume(directory); }
  std::string identity(const StableFile& file) override { return inner_.identity(file); }
  void link(const Path& existing, const Path& link) override;
  std::optional<Space> space(const Path& dir) override { return inner_.space(dir); }

 private:
  FileSystem& inner_;
  Hook before_;
  std::uint64_t count_ = 0;
};

// Writes `bytes` to `file`: a temporary file beside it (a stale one is removed first), flushed, then
// moved over the target, so a reader sees the old or the new content, never a mix.
void write_atomic(FileSystem& disk, const Path& file, std::string_view bytes);

// Deletes `dir` and everything below it. Links inside are removed, never followed.
void remove_tree(FileSystem& disk, const Path& dir);
// Dispose of scratch names below an anchored root, including read-only hard links.
void discard_staging(FileSystem& disk, const Path& root, const Path& dir);

struct Stat {
  bool exists = false;
  bool directory = false;
  bool link = false;        // a reparse point: junction, symbolic link, ...
  bool readonly = false;    // the read-only attribute (Windows refuses to delete such a file)
  std::uint64_t size = 0;
  std::uint64_t mtime = 0;  // last write time in 100 ns units since 1601 (FILETIME)
};
// Never follows links. A missing path gives exists = false; other failures throw Error.
Stat stat(const Path& path);

struct Hash {
  std::string sha256;  // hex
  std::uint64_t size = 0;
};
// SHA-256 of a file's contents, read with full sharing. Links and folders are refused.
Hash hash_file(const Path& file);
// Bytes this process has read to hash files (hash_file and StableFile::hash), for reports and tests
// (ADR 0392).
std::uint64_t hashed_bytes() noexcept;

// An owned Win32 handle. The read and mutation constructors exclude concurrent writers.
// Mutations request DELETE access; their durability is the Parents' (below). A disposable entry instead opens the
// name itself, including a reparse point, with deletion access and full sharing. A sealed
// writer transfers the original data handle to the deployer.
class StableFile {
 public:
  enum class Access { mutate, directory, disposable_entry };
  explicit StableFile(const Path& file, bool allow_rename = true);
  StableFile(const Path& file, Access access);
  StableFile(Path file, void* owned_handle);
  ~StableFile();
  StableFile(const StableFile&) = delete;
  StableFile& operator=(const StableFile&) = delete;
  Stat info() const;
  Hash hash() const;  // reads this handle from its beginning
  std::string identity() const;  // volume and 128-bit file ID, empty if unavailable
  unsigned long links() const;
  std::wstring canonical_name() const;
  const Path& path() const { return path_; }
 private:
  friend class FileSystem;
  Path path_;
  void* handle_;
  bool sealed_writer_ = false;
};

// Pin the install root and each parent below it before opening a mutation source. A parent
// cannot be renamed/deleted during the operation. Release pins before undoing directories.
//
// Durability of renames (ADR 0312). By default a rename flushes both of its directories before it
// returns. A transaction's Parents (`deferred`) leaves that to its barriers instead: a rename only
// records its two directories, and flush() writes every recorded directory once, so the
// transaction can make a batch of independent renames durable with one barrier before its commit
// record. That relies on each rename being atomic on disk, which a metadata log gives (NTFS). On
// any other volume, or one that cannot say, a deferred rename is also write-through, as every move
// of loader 0.16.0 was, and its directories are still flushed at the barrier.
class Parents {
 public:
  explicit Parents(const Path& root, bool deferred = false);
  ~Parents();
  Parents(const Parents&) = delete;
  Parents& operator=(const Parents&) = delete;
  void pin(const Path& file);
  void flush();
  bool needs_flush() const { return !dirty_.empty(); }
  std::uint64_t flushed() const { return flushed_; }  // directory flushes made so far
  unsigned long reopen_error() const { return reopen_error_; }
 private:
  friend class FileSystem;
  void* writable(const Path& file);  // the flushable handle of the file's parent
  Path root_;
  std::map<Path, void*> dirs_, writable_;
  std::map<Path, void*> dirty_;  // directories changed since the last flush
  void* root_link_ = nullptr;
  bool deferred_;
  int journaled_ = -1;  // the volume's answer, once asked: 1 journaled, 0 not
  std::uint64_t flushed_ = 0;
  unsigned long reopen_error_ = 0;
};

// The kernel mutation succeeded, but the subsequent durability barrier failed.
class Changed : public Error { public: using Error::Error; };

struct Item {
  std::wstring name;
  bool directory = false;
  bool link = false;
};
// Stream entries until the callback rejects one (false) or enumeration completes (true).
bool visit(const Path& dir, const std::function<bool(const Item&)>& accept);
// As visit(), reading the folder through a handle of its own (FILE_LIST_DIRECTORY, sharing reading,
// writing and deletion) with GetFileInformationByHandleEx instead of FindFirstFileW. visit() calls it
// under Wine only, after a sharing violation: Wine's FindFirstFileW opens the folder without
// FILE_SHARE_DELETE, so it cannot list a folder the loader itself holds open for a rename, which
// Windows' can (GitHub issue 33, ADR 0379). Errors are visit()'s: "cannot list <dir> (Windows error N)".
bool visit_by_handle(const Path& dir, const std::function<bool(const Item&)>& accept);
// How many times visit_by_handle() has been called in this process. On Windows visit() never calls it.
std::uint64_t handle_listings() noexcept;
std::vector<Item> list(const Path& dir);  // the folder's entries, not recursive
bool empty_directory(const Path& dir);    // an ordinary folder that holds nothing

std::string read_file(const Path& file, std::size_t max_bytes);  // whole file; throws Error

// `root` joined with a relative '/'-separated UTF-8 path.
Path join(const Path& root, std::string_view relative);

// Throws Error if `root`/`relative` passes through a link at any level below `root`, so a junction
// cannot redirect what the loader writes out of the game folder. Missing components are fine.
void refuse_links(const Path& root, std::string_view relative);

// One snapshot per folder during read-only checks. Ambiguous or absent names, non-ASCII paths
// and incomplete listings use direct queries. Call forget() before a mutation. An entry's size
// and time can lag an open writer or an edit through another hard link. Callers query private
// payload files directly and verify bytes before moving or retiring a file (ADR 0312).
class Listings {
 public:
  explicit Listings(Path root);
  Listings(const Listings&) = delete;
  Listings& operator=(const Listings&) = delete;

  Stat stat(std::string_view relative);           // as stat(join(root, relative))
  void refuse_links(std::string_view relative);   // as fs::refuse_links(root, relative)
  bool empty_directory(std::string_view relative);  // as list(join(root, relative)).empty()
  // Exact membership and types under schema 1's ASCII case rules. A repeated folded name,
  // a reparse point or an unrecorded entry disqualifies the folder at that entry.
  using Children = std::map<std::string, bool>;  // folded child name -> directory
  bool exactly(std::string_view relative, const Children& expected);
  void forget() noexcept;                         // drops every listing
  const std::string& fallback_note() const noexcept { return fallback_; }

  struct Counts {
    std::uint64_t listings = 0;  // folders listed
    std::uint64_t answers = 0;   // stat() answered from a listing
    std::uint64_t asked = 0;     // stat() asked of Windows instead
    std::uint64_t inventory_entries = 0;
  };
  const Counts& counts() const noexcept { return counts_; }

 private:
  struct Entry {
    std::uint32_t attributes = 0;
    std::uint64_t size = 0;
    std::uint64_t mtime = 0;
  };
  struct TextHash {
    using is_transparent = void;
    std::size_t operator()(std::string_view text) const noexcept { return std::hash<std::string_view>{}(text); }
  };
  using Names = std::unordered_map<std::string, Entry, TextHash, std::equal_to<>>;
  struct Folder {
    bool listed = false;        // false: it could not be listed, so Windows answers for its names
    std::vector<Item> other_names;  // exact wide spellings for inventory, including non-UTF-8 names
    Names names;                // ASCII names, exactly as listed
    std::unordered_map<std::string, unsigned, TextHash, std::equal_to<>> lowered;
  };
  Folder& folder(std::string_view relative);
  void failed(std::string_view relative, unsigned long code);
  Stat ask(std::string_view relative);

  Path root_;
  std::unordered_map<std::string, Folder, TextHash, std::equal_to<>> folders_;
  Counts counts_;
  Folder unavailable_;
  std::size_t cached_entries_ = 0, cached_name_bytes_ = 0;
  std::string fallback_;
};

// The \\?\ form of a path, made absolute and normalised, for Win32 calls.
std::wstring long_path(const Path& path);

// UTF-8 text of a path, for messages and the journal.
std::string utf8(const Path& path);

}  // namespace nl::fs
