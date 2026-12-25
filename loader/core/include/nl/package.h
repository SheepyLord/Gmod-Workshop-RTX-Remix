#pragma once
// A package's files, from a .gma archive (plain or LZMA-wrapped) or an unpacked development folder
// with the same layout, and load(), which reads native/manifest.json and checks it against them.
//
// A package has one of two layouts (docs/PACKAGE_FORMAT.md, ADR 0391): layout 1 keeps it under native/, which every
// released loader reads and vanilla Garry's Mod refuses to mount; layout 2 keeps it in a folder of its own under
// data_static/native-loader-package/ with ".dat" added to every name but the manifest's, which vanilla Garry's Mod
// mounts. The reader presents both under layout 1's names, so the manifest checks, planning, deployment, the journal
// and activation never see the difference.

#include "nl/manifest.h"
#include "nl/gma.h"

#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <memory>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace nl::package {

// The package cannot be used: no manifest, unreadable folder, a file too large to read.
class Error : public std::runtime_error {
 public:
  using std::runtime_error::runtime_error;
};

using Entry = manifest::ContentEntry;

inline constexpr std::size_t kMaxManifestBytes = manifest::kMaxBytes;
inline constexpr std::size_t kMaxFolderEntries = 100000;

enum class Layout {
  native,       // layout 1: native/manifest.json, native/payload/..., native/root/...
  data_static,  // layout 2: data_static/native-loader-package/<id>/manifest.json and <id>/<x>.dat for native/<x>
};
const char* layout_name(Layout layout);  // "native" or "data_static"

// What a container holds: its layout and, in layout 2, its package's folder; or why it cannot be a package.
struct LayoutInfo {
  Layout layout = Layout::native;
  std::string folder;   // layout 2: the folder under data_static/native-loader-package/, as the container spells it
  std::string problem;  // both layouts, two manifests, a file under the prefix outside its rules; empty if none
};

// Receives the files Contents::extract delivers.
class Sink {
 public:
  virtual ~Sink() = default;
  virtual void begin(const Entry& entry) = 0;  // the path as the package presents it (layout 1's name), and its size
  virtual void data(const unsigned char* bytes, std::size_t size) = 0;
  virtual void end() = 0;  // every byte delivered; the archive's CRC for it (if any) matched
};

// A byte range in the original, uncompressed GMAD file. The independent cursor starts
// at byte zero of the archive. Its owner must bound reads to [offset, offset + size)
// and verify the member against the package manifest before serving its bytes.
struct ArchiveMember {
  gma::FileSource archive;
  std::uint64_t offset{};
  std::uint64_t size{};
  std::uint32_t crc32{};  // zero if the archive omitted this CRC
};

class Contents {
 public:
  virtual ~Contents() = default;
  // The files under the names the package presents. In layout 1 (and in a container without a package, or one whose
  // layout the reader refuses) that is every file as stored. In layout 2 it is only the package's folder, under
  // layout 1's names: <id>/manifest.json as native/manifest.json and <id>/<x>.dat as native/<x>; Garry's Mod's own
  // content beside it is not presented.
  virtual const std::vector<Entry>& entries() const = 0;
  // Bytes of one file (paths compare without case); throws Error if missing or over `max_bytes`.
  virtual std::string read(std::string_view path, std::size_t max_bytes) const = 0;
  // Streams the files whose folded path (paths::fold) is in `wanted` to `sink` in one pass, in the
  // order cheapest for the container (archive order), with bounded memory however large they are.
  // Throws Error if one is missing; gma::FormatError for a damaged archive or a CRC mismatch.
  virtual void extract(const std::set<std::string>& wanted, Sink& sink) const = 0;
  virtual std::filesystem::path location() const = 0;
  // The layout, decided once from the stored names (ADR 0391). Layout 1 unless a container says otherwise.
  virtual LayoutInfo layout() const { return {}; }
  // Lookup by presented name, as in read(). Folders, wrapped archives, missing files and
  // containers without addressable ranges use the ordinary extraction path.
  virtual std::optional<ArchiveMember> member(std::string_view) const { return std::nullopt; }
  const Entry* find(std::string_view path) const;
};

// Index of a .gma; throws gma::FormatError for a malformed archive.
std::unique_ptr<Contents> open_archive(const std::filesystem::path& gma, gma::Links links = gma::Links::refuse);

std::unique_ptr<Contents> open_archive(const std::filesystem::path& file, const gma::FileSource& archive);

// Files below an ordinary folder, with '/'-separated relative names even for extended-length
// inputs. Refuses a linked root, reparse points below it and more than kMaxFolderEntries files.
struct FolderLimits {
  std::size_t entries = 200000;  // files and directories together
  unsigned depth = 64;          // immediate children have depth one
};
std::unique_ptr<Contents> open_folder(const std::filesystem::path& folder);
#ifdef NL_TEST_HOOKS
std::unique_ptr<Contents> open_folder(const std::filesystem::path& folder, FolderLimits limits);
#endif

struct Package {
  std::unique_ptr<Contents> contents;
  manifest::Manifest manifest;
  std::string manifest_sha256;  // of the manifest bytes that were parsed: the package version's identity, in either layout
  Layout layout = Layout::native;
};

// Reads native/manifest.json (in layout 2 its folder's manifest.json), parses it and checks it against the contents.
// Throws Error (not a native package, a layout the reader refuses, a layout-2 folder that is not the manifest's id),
// manifest::Error (invalid manifest) or gma::FormatError (damaged archive).
Package load(std::unique_ptr<Contents> contents);

}  // namespace nl::package
