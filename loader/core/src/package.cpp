#include "nl/package.h"

#include "nl/fs.h"
#include "nl/gma.h"
#include "nl/paths.h"
#include "nl/sha256.h"

#include <windows.h>

#include <mutex>
#include <numeric>
#include <unordered_map>
#include <unordered_set>

namespace nl::package {

namespace {

namespace fs = std::filesystem;

constexpr std::string_view kNative = "native/";

std::string utf8_path(const fs::path& path) {
  const std::u8string text = path.u8string();
  return std::string(text.begin(), text.end());
}

fs::path from_utf8(const std::string& text) {
  return fs::path(std::u8string(reinterpret_cast<const char8_t*>(text.data()), text.size()));
}

// A stored name safe to put in a message (archive names are untrusted bytes): control bytes become '?', long names are
// cut, as gma.cpp does.
std::string printable(std::string_view path) {
  std::string out;
  for (const unsigned char c : path.substr(0, 200)) out.push_back(c < 0x20 || c == 0x7F ? '?' : static_cast<char>(c));
  if (path.size() > 200) out += "...";
  return out;
}

// What a container presents (ADR 0391): its stored files, or a layout-2 package's files under layout 1's names.
struct View {
  std::vector<Entry> entries;       // as Contents::entries() presents them
  std::vector<std::size_t> stored;  // entries[i] is the stored file stored[i]
  LayoutInfo layout;
};

View as_stored(const std::vector<Entry>& stored, std::string problem = {}) {
  View view;
  view.entries = stored;
  view.stored.resize(stored.size());
  std::iota(view.stored.begin(), view.stored.end(), std::size_t{0});
  view.layout.problem = std::move(problem);  // load() throws it; the files stay readable under their stored names
  return view;
}

// Decides the layout from the stored names (ADR 0391). Layout 1 is recognised by native/manifest.json, layout 2 by
// exactly one data_static/native-loader-package/<id>/manifest.json; a container holds one layout or none. In layout 2,
// every file under the prefix belongs to the manifest's folder and is manifest.json or <name>.dat; it is presented as
// native/manifest.json or native/<name>. Names compare folded (paths::fold), as everywhere in the loader.
View present(const std::vector<Entry>& stored) {
  bool native_manifest = false;
  std::size_t native_files = 0, prefixed = 0;
  std::string first_native, first_prefixed;
  std::vector<std::size_t> manifests;
  for (std::size_t i = 0; i < stored.size(); ++i) {
    const std::string folded = paths::fold(stored[i].path);
    if (std::string_view(folded).starts_with(kNative)) {
      if (!native_files++) first_native = stored[i].path;
      if (folded == manifest::kManifestPath) native_manifest = true;
    } else if (std::string_view(folded).starts_with(manifest::kDataStaticPrefix)) {
      if (!prefixed++) first_prefixed = stored[i].path;
      if (manifest::manifest_name(folded)) manifests.push_back(i);
    }
  }
  if (manifests.empty()) {
    // Layout 1, or no package at all: every file under its stored name, as before layout 2.
    if (native_manifest && prefixed) {
      return as_stored(stored, "it holds both package layouts, native/manifest.json and " + printable(first_prefixed) +
                                   "; a package archive uses one of them");
    }
    return as_stored(stored);
  }
  if (native_files) {
    return as_stored(stored, "it holds both package layouts, " + printable(first_native) + " and " +
                                 printable(stored[manifests.front()].path) + "; a package archive uses one of them");
  }
  if (manifests.size() > 1) {
    return as_stored(stored, std::to_string(manifests.size()) + " package manifests under " +
                                 std::string(manifest::kDataStaticPrefix) + " (" + printable(stored[manifests[0]].path) +
                                 " and " + printable(stored[manifests[1]].path) + "); a package archive holds one package");
  }

  View view;
  view.layout.layout = Layout::data_static;
  const std::size_t start = manifest::kDataStaticPrefix.size();
  const std::string& manifest_path = stored[manifests.front()].path;
  view.layout.folder = manifest_path.substr(start, manifest_path.find('/', start) - start);
  const std::string folder_key = paths::fold(view.layout.folder) + "/";
  const std::string_view suffix = manifest::kDataStaticSuffix;
  std::unordered_set<std::string> names;
  for (std::size_t i = 0; i < stored.size(); ++i) {
    const std::string& path = stored[i].path;
    const std::string folded = paths::fold(path);
    if (!std::string_view(folded).starts_with(manifest::kDataStaticPrefix)) continue;  // Garry's Mod's own content
    const std::string_view rest = std::string_view(folded).substr(start);
    if (!rest.starts_with(folder_key)) {
      return as_stored(stored, printable(path) + " is under " + std::string(manifest::kDataStaticPrefix) +
                                   " but outside the package's folder " + printable(view.layout.folder) + "/");
    }
    const std::string_view inner = rest.substr(folder_key.size());  // folded; the stored spelling has the same offsets
    std::string presented;
    if (inner == manifest::kDataStaticManifest) {
      presented = std::string(manifest::kManifestPath);
    } else if (inner.size() > suffix.size() && inner.ends_with(suffix) && inner[inner.size() - suffix.size() - 1] != '/') {
      presented = std::string(kNative) + path.substr(start + folder_key.size(), inner.size() - suffix.size());
    } else {
      return as_stored(stored, printable(path) + " is not <name>" + std::string(suffix) +
                                   ": in a package's folder under " + std::string(manifest::kDataStaticPrefix) +
                                   " every file but manifest.json ends in " + std::string(suffix));
    }
    if (!names.insert(paths::fold(presented)).second) {
      return as_stored(stored, printable(path) + " stands for " + printable(presented) +
                                   ", which another file of the package's folder already stands for");
    }
    view.entries.push_back({std::move(presented), stored[i].size});
    view.stored.push_back(i);
  }
  return view;
}

class ArchiveContents final : public Contents {
 public:
  ArchiveContents(fs::path file, const gma::FileSource& archive) : file_(std::move(file)), archive_(archive) {
    archive_.rewind();
    const auto source = gma::open_archive(archive_, &container_);
    index_ = gma::read_index(*source);
    std::vector<Entry> stored;
    stored.reserve(index_.entries.size());
    for (const gma::Entry& e : index_.entries) stored.push_back({e.path, e.size});
    view_ = present(stored);
  }

  const std::vector<Entry>& entries() const override { return view_.entries; }
  LayoutInfo layout() const override { return view_.layout; }

  std::optional<ArchiveMember> member(std::string_view path) const override {
    if (container_ != gma::Container::gmad || !view_.layout.problem.empty() || index_.data_end > archive_.size())
      return std::nullopt;
    // One index for many texture lookups. Ordinary extraction never pays for it.
    std::call_once(member_index_once_, [this] {
      member_index_.reserve(view_.entries.size());
      for (std::size_t i = 0; i < view_.entries.size(); ++i)
        member_index_.emplace(paths::fold(view_.entries[i].path), view_.stored[i]);
    });
    const auto found = member_index_.find(paths::fold(path));
    if (found == member_index_.end()) return std::nullopt;
    const auto& e = index_.entries[found->second];
    if (e.offset < index_.data_offset || e.offset > index_.data_end || e.size > index_.data_end - e.offset)
      return std::nullopt;
    return ArchiveMember{archive_, e.offset, e.size, e.crc32};
  }

  std::string read(std::string_view path, std::size_t max_bytes) const override {
    const std::string key = paths::fold(path);
    for (std::size_t i = 0; i < view_.entries.size(); ++i) {
      if (paths::fold(view_.entries[i].path) == key) return gma::read_entry(archive_, index_.entries[view_.stored[i]], max_bytes);
    }
    throw Error(utf8_path(file_) + " has no " + std::string(path));
  }

  void extract(const std::set<std::string>& wanted, Sink& sink) const override {
    // The stored files to deliver, by their folded stored name (unique in an archive), each with the name it presents.
    std::unordered_map<std::string, const Entry*> chosen;
    for (std::size_t i = 0; i < view_.entries.size(); ++i) {
      if (wanted.count(paths::fold(view_.entries[i].path))) {
        chosen.emplace(paths::fold(index_.entries[view_.stored[i]].path), &view_.entries[i]);
      }
    }
    class Adapter final : public gma::EntrySink {
     public:
      Adapter(Sink& out, const std::unordered_map<std::string, const Entry*>& chosen) : out_(&out), chosen_(&chosen) {}
      void begin(const gma::Entry& e) override {
        const auto found = chosen_->find(paths::fold(e.path));
        if (found == chosen_->end()) throw Error("the archive delivered " + printable(e.path) + ", which was not asked for");
        out_->begin({found->second->path, e.size});
      }
      void data(const unsigned char* bytes, std::size_t size) override { out_->data(bytes, size); }
      void end(const gma::Entry&) override {
        out_->end();
        ++delivered;
      }
      std::size_t delivered = 0;

     private:
      Sink* out_;
      const std::unordered_map<std::string, const Entry*>* chosen_;
    } adapter(sink, chosen);
    gma::extract(archive_, [&](const gma::Entry& e) { return chosen.count(paths::fold(e.path)) > 0; }, adapter);
    if (adapter.delivered != wanted.size()) throw Error(utf8_path(file_) + " no longer holds every file its manifest lists");
  }

  fs::path location() const override { return file_; }

 private:
  fs::path file_;
  gma::FileSource archive_;
  gma::Container container_ = gma::Container::unknown;
  gma::Index index_;
  View view_;
  mutable std::once_flag member_index_once_;
  mutable std::unordered_map<std::string, std::size_t> member_index_;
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
      if (stored_.size() >= kMaxFolderEntries) throw Error(utf8_path(folder_) + " has too many files");
      const auto relative = item.path().lexically_relative(extended).generic_u8string();
      stored_.push_back({std::string(relative.begin(), relative.end()), info.size});
    }
    view_ = present(stored_);
  }

  const std::vector<Entry>& entries() const override { return view_.entries; }
  LayoutInfo layout() const override { return view_.layout; }

  std::string read(std::string_view path, std::size_t max_bytes) const override {
    const std::size_t at = position(path);
    if (at == kNone) throw Error(utf8_path(folder_) + " has no " + std::string(path));
    const Entry& entry = view_.entries[at];
    const std::string& relative = stored_[view_.stored[at]].path;
    if (entry.size > max_bytes) throw Error(std::string(path) + " is larger than " + std::to_string(max_bytes) + " bytes");
    check_path(relative);
    auto bytes = nl::fs::read_file(folder_ / from_utf8(relative), max_bytes);
    if (bytes.size() != entry.size) throw Error(relative + " changed size since the package was indexed");
    return bytes;
  }

  void extract(const std::set<std::string>& wanted, Sink& sink) const override {
    std::size_t delivered = 0;
    std::vector<unsigned char> buffer(std::size_t{1} << 20);
    for (std::size_t i = 0; i < view_.entries.size(); ++i) {
      const Entry& entry = view_.entries[i];
      if (!wanted.count(paths::fold(entry.path))) continue;
      const std::string& relative = stored_[view_.stored[i]].path;
      check_path(relative);
      const fs::path file = folder_ / from_utf8(relative);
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
      if (size != entry.size) throw Error(relative + " changed size since the package was indexed");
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
  static constexpr std::size_t kNone = static_cast<std::size_t>(-1);
  // The presented entry with this name (folded), or kNone.
  std::size_t position(std::string_view path) const {
    const std::string key = paths::fold(path);
    for (std::size_t i = 0; i < view_.entries.size(); ++i) {
      if (paths::fold(view_.entries[i].path) == key) return i;
    }
    return kNone;
  }
  void check_path(const std::string& relative) const {
    if (nl::fs::stat(folder_).link) throw Error(utf8_path(folder_) + " is a link or reparse point");
    nl::fs::refuse_links(folder_, relative);
  }
  fs::path folder_;
  std::vector<Entry> stored_;  // every file below the folder, '/'-separated and relative to it
  View view_;
};

}  // namespace

const char* layout_name(Layout layout) {
  switch (layout) {
    case Layout::native: return "native";
    case Layout::data_static: return "data_static";
  }
  return "?";
}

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
  const LayoutInfo layout = contents->layout();
  if (!layout.problem.empty()) throw Error("not a usable native package: " + layout.problem);
  if (!contents->find(manifest::kManifestPath)) {
    throw Error("not a native package: no " + std::string(manifest::kManifestPath) + " or " +
                std::string(manifest::kDataStaticPrefix) + "<id>/" + std::string(manifest::kDataStaticManifest));
  }
  Package package;
  const std::string text = contents->read(manifest::kManifestPath, kMaxManifestBytes);
  package.manifest = manifest::parse(text);
  package.manifest_sha256 = sha256::of(text);
  package.layout = layout.layout;
  // Layout 2: the package's folder is its id, so two packages never mount the same files in Garry's Mod (ADR 0391).
  if (layout.layout == Layout::data_static && paths::fold(layout.folder) != paths::fold(package.manifest.id)) {
    throw Error("its folder " + std::string(manifest::kDataStaticPrefix) + printable(layout.folder) +
                "/ is not named after its manifest's id \"" + package.manifest.id + "\"");
  }
  manifest::check_contents(package.manifest, contents->entries());
  package.contents = std::move(contents);
  return package;
}

}  // namespace nl::package
