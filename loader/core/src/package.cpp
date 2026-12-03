#include "nl/package.h"

#include "nl/fs.h"
#include "nl/gma.h"
#include "nl/paths.h"
#include "nl/sha256.h"

#include <windows.h>

namespace nl::package {

namespace {

namespace fs = std::filesystem;

std::string utf8_path(const fs::path& path) {
  const std::u8string text = path.u8string();
  return std::string(text.begin(), text.end());
}

fs::path from_utf8(const std::string& text) {
  return fs::path(std::u8string(reinterpret_cast<const char8_t*>(text.data()), text.size()));
}

class ArchiveContents final : public Contents {
 public:
  ArchiveContents(fs::path file, const gma::FileSource& archive) : file_(std::move(file)), archive_(archive) {
    const auto source = gma::open_archive(archive_);
    index_ = gma::read_index(*source);
    for (const gma::Entry& e : index_.entries) entries_.push_back({e.path, e.size});
  }

  const std::vector<Entry>& entries() const override { return entries_; }

  std::string read(std::string_view path, std::size_t max_bytes) const override {
    const std::string key = paths::fold(path);
    for (const gma::Entry& e : index_.entries) {
      if (paths::fold(e.path) == key) return gma::read_entry(archive_, e, max_bytes);
    }
    throw Error(utf8_path(file_) + " has no " + std::string(path));
  }

  void extract(const std::set<std::string>& wanted, Sink& sink) const override {
    class Adapter final : public gma::EntrySink {
     public:
      explicit Adapter(Sink& out) : out_(&out) {}
      void begin(const gma::Entry& e) override { out_->begin({e.path, e.size}); }
      void data(const unsigned char* bytes, std::size_t size) override { out_->data(bytes, size); }
      void end(const gma::Entry&) override {
        out_->end();
        ++delivered;
      }
      std::size_t delivered = 0;

     private:
      Sink* out_;
    } adapter(sink);
    gma::extract(archive_, [&](const gma::Entry& e) { return wanted.count(paths::fold(e.path)) > 0; }, adapter);
    if (adapter.delivered != wanted.size()) throw Error(utf8_path(file_) + " no longer holds every file its manifest lists");
  }

  fs::path location() const override { return file_; }

 private:
  fs::path file_;
  gma::FileSource archive_;
  gma::Index index_;
  std::vector<Entry> entries_;
};

class FolderContents final : public Contents {
 public:
  FolderContents(fs::path folder, FolderLimits limits) : folder_(std::move(folder)) {
    const auto root = nl::fs::stat(folder_);
    if (root.link) throw Error(utf8_path(folder_) + " is a link or reparse point; use the real folder");
    if (!root.directory) throw Error(utf8_path(folder_) + " is not a folder");
    const fs::path extended(nl::fs::long_path(folder_));
    // Inspect each entry before the iterator descends. The throwing overloads also report
    // enumeration errors that advance the iterator straight to end.
    std::size_t visited = 0;
    for (fs::recursive_directory_iterator it(extended), end; it != end; ++it) {
      if (++visited > limits.entries) throw Error(utf8_path(folder_) + " exceeds the package entry count limit");
      if (static_cast<unsigned>(it.depth()) >= limits.depth) throw Error(utf8_path(folder_) + " exceeds the package depth limit");
      const auto& item = *it;
      const auto info = nl::fs::stat(item.path());
      if (!info.exists) throw Error("cannot list missing package entry " + utf8_path(item.path()));
      if (info.link) throw Error(utf8_path(item.path()) + " is a link or reparse point; packages may not contain them");
      if (info.directory) continue;
      if (entries_.size() >= kMaxFolderEntries) throw Error(utf8_path(folder_) + " has too many files");
      const auto relative = item.path().lexically_relative(extended).generic_u8string();
      entries_.push_back({std::string(relative.begin(), relative.end()), info.size});
    }
  }

  const std::vector<Entry>& entries() const override { return entries_; }

  std::string read(std::string_view path, std::size_t max_bytes) const override {
    const Entry* entry = find(path);
    if (!entry) throw Error(utf8_path(folder_) + " has no " + std::string(path));
    if (entry->size > max_bytes) throw Error(std::string(path) + " is larger than " + std::to_string(max_bytes) + " bytes");
    check_path(entry->path);
    auto bytes = nl::fs::read_file(folder_ / from_utf8(entry->path), max_bytes);
    if (bytes.size() != entry->size) throw Error(entry->path + " changed size since the package was indexed");
    return bytes;
  }

  void extract(const std::set<std::string>& wanted, Sink& sink) const override {
    std::size_t delivered = 0;
    std::vector<unsigned char> buffer(std::size_t{1} << 20);
    for (const Entry& entry : entries_) {
      if (!wanted.count(paths::fold(entry.path))) continue;
      check_path(entry.path);
      const fs::path file = folder_ / from_utf8(entry.path);
      struct Handle {
        HANDLE value;
        ~Handle() {
          if (value != INVALID_HANDLE_VALUE) CloseHandle(value);
        }
      } handle{CreateFileW(nl::fs::long_path(file).c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                           FILE_FLAG_SEQUENTIAL_SCAN | FILE_FLAG_OPEN_REPARSE_POINT, nullptr)};
      if (handle.value == INVALID_HANDLE_VALUE) throw Error("cannot open " + utf8_path(file));
      BY_HANDLE_FILE_INFORMATION info{};
      if (!GetFileInformationByHandle(handle.value, &info)) {
        const DWORD error = GetLastError();
        throw Error("cannot read attributes of " + utf8_path(file) + " (Windows error " + std::to_string(error) + ")");
      }
      if (info.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY))
        throw Error(utf8_path(file) + " is a folder or reparse point");
      const auto size = (std::uint64_t{info.nFileSizeHigh} << 32) | info.nFileSizeLow;
      if (size != entry.size) throw Error(entry.path + " changed size since the package was indexed");
      sink.begin(entry);
      for (;;) {
        DWORD got = 0;
        if (!ReadFile(handle.value, buffer.data(), static_cast<DWORD>(buffer.size()), &got, nullptr)) {
          throw Error("cannot read " + utf8_path(file));
        }
        if (got == 0) break;
        sink.data(buffer.data(), got);
      }
      sink.end();
      ++delivered;
    }
    if (delivered != wanted.size()) throw Error(utf8_path(folder_) + " no longer holds every file its manifest lists");
  }

  fs::path location() const override { return folder_; }

 private:
  void check_path(const std::string& relative) const {
    if (nl::fs::stat(folder_).link) throw Error(utf8_path(folder_) + " is a link or reparse point");
    nl::fs::refuse_links(folder_, relative);
  }
  fs::path folder_;
  std::vector<Entry> entries_;
};

}  // namespace

const Entry* Contents::find(std::string_view path) const {
  const std::string key = paths::fold(path);
  for (const Entry& e : entries()) {
    if (paths::fold(e.path) == key) return &e;
  }
  return nullptr;
}

std::unique_ptr<Contents> open_archive(const std::filesystem::path& file, gma::Links links) {
  try { return open_archive(file, gma::FileSource(file, links)); }
  catch (const gma::LinkedFile& error) { throw Error(error.what()); }
}

std::unique_ptr<Contents> open_archive(const std::filesystem::path& file, const gma::FileSource& archive) {
  return std::make_unique<ArchiveContents>(file, archive);
}

std::unique_ptr<Contents> open_folder(const std::filesystem::path& folder) {
  return std::make_unique<FolderContents>(folder, FolderLimits{});
}
#ifdef NL_TEST_HOOKS
std::unique_ptr<Contents> open_folder(const std::filesystem::path& folder, FolderLimits limits) {
  return std::make_unique<FolderContents>(folder, limits);
}
#endif

Package load(std::unique_ptr<Contents> contents) {
  if (!contents->find(manifest::kManifestPath)) {
    throw Error("not a native package: no " + std::string(manifest::kManifestPath));
  }
  Package package;
  const std::string text = contents->read(manifest::kManifestPath, kMaxManifestBytes);
  package.manifest = manifest::parse(text);
  package.manifest_sha256 = sha256::of(text);
  manifest::check_contents(package.manifest, contents->entries());
  package.contents = std::move(contents);
  return package;
}

}  // namespace nl::package
