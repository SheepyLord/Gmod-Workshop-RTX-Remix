#include "gma_fixture.h"
#include "nl/gma.h"
#include "nl/fs.h"
#include "nl/package.h"
#include "nl_test.h"

#include <windows.h>
#include <winioctl.h>

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <limits>
#include <map>
#include <set>
#include <string>
#include <utility>
#include <vector>

namespace fs = std::filesystem;

namespace {

using Files = std::vector<std::pair<std::string, std::string>>;  // path -> bytes

const Files kPayload = {
    {"native/payload/runtime/d3d9.dll", "MZ-not-a-dll"},
    {"native/payload/config/rtx.conf", "rtx.x = 1\n"},
    {"native/root/rtx-remix/mods/base_mod/mod.usda", "#usda 1.0\n"},
    {"lua/autorun/rtx_status.lua", "print('status')\n"},
};

std::string manifest_for(const Files& files) {
  std::string listed;
  for (const auto& [path, bytes] : files) {
    if (path.rfind("native/", 0) != 0) continue;
    listed += (listed.empty() ? "" : ",\n    ") + std::string("\"") + path + "\": {\"size\": " +
              std::to_string(bytes.size()) + ", \"sha256\": \"" + std::string(64, '0') + "\"}";
  }
  return R"({"schema": 1, "id": "test-runtime", "version": "1.0.0", "kinds": ["remix-runtime", "root-files"],
  "files": {
    )" + listed + R"(
  },
  "remix": {"entry": "runtime/d3d9.dll", "rtx_conf_layers": ["config/rtx.conf"]},
  "root_files": [{"path": "rtx-remix/mods/base_mod"}]})";
}

Files with_manifest(Files files, std::string manifest) {
  files.insert(files.begin(), {"native/manifest.json", std::move(manifest)});
  return files;
}

fs::path write_gma(const fs::path& dir, const std::string& name, const Files& files) {
  nl::test::FixtureArchive archive;
  for (const auto& [path, bytes] : files) archive.files.push_back({path, bytes});
  const std::string data = nl::test::build_gma(archive);
  const fs::path path = dir / name;
  std::ofstream(path, std::ios::binary).write(data.data(), static_cast<std::streamsize>(data.size()));
  return path;
}

fs::path write_folder(const fs::path& dir, const Files& files) {
  for (const auto& [path, bytes] : files) {
    const fs::path target = (dir / fs::path(path)).make_preferred();
    fs::create_directories(target.parent_path());
    std::ofstream(target, std::ios::binary).write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
  }
  return dir;
}

}  // namespace

TEST_CASE("package: a .gma package loads and its files can be read") {
  const auto dir = nl::test::scratch_dir("package_gma");
  const auto files = with_manifest(kPayload, manifest_for(kPayload));
  {
    auto package = nl::package::load(nl::package::open_archive(write_gma(dir, "runtime.gma", files)));
    CHECK(package.manifest.id == "test-runtime");
    CHECK(package.contents->entries().size() == files.size());
    CHECK(package.contents->read("native/payload/config/rtx.conf", 1024) == "rtx.x = 1\n");
    CHECK(package.contents->read("NATIVE/PAYLOAD/CONFIG/RTX.CONF", 1024) == "rtx.x = 1\n");
    CHECK_THROWS_AS(package.contents->read("native/payload/config/rtx.conf", 3), nl::gma::FormatError);
    CHECK_THROWS_AS(package.contents->read("native/nothing", 1024), nl::package::Error);
  }
  nl::test::remove_scratch(dir);
}

TEST_CASE("package: raw ranges use presented names and pinned zero-based cursors in both layouts") {
  const auto dir = nl::test::scratch_dir("package_ranges");
  const std::string requested = "native/root/rtx-remix/mods/base_mod/texture.dds";
  const std::string data("A\0BCD", 5);
  auto payload = kPayload;
  payload.emplace_back(requested, data);
  for (const bool vanilla : {false, true}) {
    Files stored;
    const std::string prefix = "data_static/native-loader-package/test-runtime/";
    for (const auto& [key, bytes] : with_manifest(payload, manifest_for(payload))) {
      if (!vanilla || !key.starts_with("native/")) {
        stored.emplace_back(key, bytes);
      } else {
        const auto path = key == "native/manifest.json" ? "manifest.json" : key.substr(7) + ".dat";
        stored.emplace_back(prefix + path, bytes);
      }
    }
    // A layout-2 notice between the manifest and the last file shifts its stored index.
    const auto file = write_gma(dir, vanilla ? "second.gma" : "first.gma", stored);
    nl::gma::FileSource opened(file);
    REQUIRE(opened.skip(3));
    auto pack = nl::package::load(nl::package::open_archive(file, opened));
    auto range = pack.contents->member("NATIVE/ROOT/RTX-REMIX/MODS/BASE_MOD/Texture.DDS");
    REQUIRE(range);
    CHECK(range->offset > 0 && range->size == data.size());
    CHECK(range->crc32 == nl::crc32(data.data(), data.size()));
    CHECK(range->archive.native_handle() == opened.native_handle());
    CHECK(!pack.contents->member(requested + ".dat"));
    CHECK(!pack.contents->member("native/root/absent.dds"));
    if (vanilla) {
      CHECK(!pack.contents->member("lua/autorun/rtx_status.lua"));
      CHECK(!pack.contents->member(prefix + requested.substr(7) + ".dat"));
    }
    REQUIRE(range->archive.skip(range->offset));
    auto second = pack.contents->member(requested);
    REQUIRE(second && second->offset == range->offset);
    pack.contents.reset();
    std::string received(data.size(), '\0');
    REQUIRE(range->archive.read(received.data(), received.size()) == data.size());
    CHECK(received == data);
    REQUIRE(second->archive.read(received.data(), 4) == 4);
    CHECK(received.substr(0, 4) == "GMAD");
    REQUIRE(opened.read(received.data(), 1) == 1);
    CHECK(received[0] == 'D');
  }
  nl::test::remove_scratch(dir);
}

TEST_CASE("package: only complete and unambiguous raw ranges are addressable") {
  const auto dir = nl::test::scratch_dir("package_bad_ranges");
  const auto file = dir / "short.gma";
  nl::test::FixtureArchive archive;
  archive.crc_trailer = false;
  archive.files = {{"one", "x"}, {"last", "abc", 0u}};
  std::ofstream(file, std::ios::binary) << nl::test::build_gma(archive);
  {
    auto range = nl::package::open_archive(file)->member("last");
    REQUIRE(range);
    CHECK(range->crc32 == 0 && range->offset + range->size == range->archive.size());
  }
  for (const auto size : {std::int64_t{4}, std::int64_t{1} << 32, std::numeric_limits<std::int64_t>::max()}) {
    archive.files.back().size = size;
    std::ofstream(file, std::ios::binary) << nl::test::build_gma(archive);
    const auto incomplete = nl::package::open_archive(file);
    CHECK(!incomplete->member("one"));
    CHECK(!incomplete->member("last"));
  }
  archive.files.front().size = std::numeric_limits<std::int64_t>::max();
  std::ofstream(file, std::ios::binary) << nl::test::build_gma(archive);
  CHECK_THROWS_AS(nl::package::open_archive(file), nl::gma::FormatError);
  {
    const auto mixed = nl::package::open_archive(write_gma(dir, "both.gma",
        {{"native/manifest.json", "{}"}, {"data_static/native-loader-package/test/manifest.json", "{}"}}));
    CHECK(!mixed->layout().problem.empty());
    CHECK(!mixed->member("native/manifest.json"));
  }
  nl::test::remove_scratch(dir);
}

TEST_CASE("package: wrapped archives remain readable without exposing decoded offsets as file offsets") {
  const auto dir = nl::test::scratch_dir("package_wrapped_ranges");
  const auto file = dir / "wrapper.bin";
  // Minimal GMAD v3 with a single seven-byte member, encoded by Python's lzma.FORMAT_ALONE.
  const char wrapped[] =
      "\x5d\x00\x00\x80\x00\xff\xff\xff\xff\xff\xff\xff\xff\x00\x23\x93\x44\x25\xc8\xa5\xba\xe9\x50\x31"
      "\x33\x25\x1a\xce\xd5\x19\x2e\xdd\x84\x29\x88\x68\xee\xc5\x4d\x04\xe1\xcb\x56\x2a\x03\xb3\xf4\xec"
      "\xa0\x93\x0f\xbc\xd0\x15\x99\xbb\x4f\xd8\xa3\xbe\xbf\x0d\x26\xb4\x26\x57\x80\x86\x37\xf3\x3f\x33"
      "\x6d\x06\x76\xf2\xea\x1c\xff\xff\x66\xcc\xc0\x00";
  std::ofstream(file, std::ios::binary).write(wrapped, sizeof(wrapped) - 1);
  {
    const auto packed = nl::package::open_archive(file);
    const char* path = "native/root/rtx-remix/mods/m/t.dds";
    CHECK(packed->read(path, 7) == "payload");
    CHECK(!packed->member(path));
  }
  nl::test::remove_scratch(dir);
}

TEST_CASE("package: a raw entry can start beyond four GiB without allocating the gap") {
  const auto dir = nl::test::scratch_dir("package_large_range");
  const auto file = dir / "large.gma";
  const std::int64_t gap = (std::int64_t{1} << 32) + 101;
  nl::test::FixtureArchive archive;
  archive.crc_trailer = false;
  archive.files = {{"gap", "", 0u, gap}, {"end", "end"}};
  std::uint64_t start = 0;
  const auto data = nl::test::build_gma(archive, &start);
  std::ofstream(file, std::ios::binary).write(data.data(), static_cast<std::streamsize>(start));
  HANDLE h = CreateFileW(nl::fs::long_path(file).c_str(), GENERIC_WRITE, 0, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  REQUIRE(h != INVALID_HANDLE_VALUE);
  DWORD returned{};
  const bool sparse = DeviceIoControl(h, FSCTL_SET_SPARSE, nullptr, 0, nullptr, 0, &returned, nullptr) != FALSE;
  CloseHandle(h);
  if (sparse) {
    std::fstream out(file, std::ios::binary | std::ios::in | std::ios::out);
    out.seekp(static_cast<std::streamoff>(start) + gap);
    out.write("end", 3);
    out.close();
    REQUIRE(out);
    auto range = nl::package::open_archive(file)->member("end");
    REQUIRE(range && range->offset == start + gap && range->size == 3);
    REQUIRE(range->archive.skip(range->offset));
    char bytes[3]{};
    REQUIRE(range->archive.read(bytes, 3) == 3);
    CHECK(std::string_view(bytes, 3) == "end");
  } else {
    std::printf("  (large-range fixture needs a sparse file system)\n");
  }
  nl::test::remove_scratch(dir);
}

TEST_CASE("package: a development folder with the same layout loads") {
  const auto dir = nl::test::scratch_dir("package_folder");
  const auto folder = write_folder(dir / "runtime", with_manifest(kPayload, manifest_for(kPayload)));
  auto package = nl::package::load(nl::package::open_folder(folder));
  CHECK(package.manifest.id == "test-runtime");
  CHECK(!package.contents->member("native/payload/runtime/d3d9.dll"));
  CHECK(package.contents->read("native/payload/runtime/d3d9.dll", 1024) == "MZ-not-a-dll");
  CHECK_THROWS_AS(package.contents->read("native/payload/runtime/d3d9.dll", 2), nl::package::Error);
  package.contents.reset();
  nl::test::remove_scratch(dir);
}

TEST_CASE("package: archives without a manifest or with a wrong one are refused") {
  const auto dir = nl::test::scratch_dir("package_bad");
  CHECK_THROWS_AS(nl::package::load(nl::package::open_archive(write_gma(dir, "plain.gma", kPayload))), nl::package::Error);

  Files resized = kPayload;
  const std::string manifest = manifest_for(kPayload);
  resized[1].second += "extra";  // rtx.conf no longer matches its listed size
  CHECK_THROWS_AS(nl::package::load(nl::package::open_archive(write_gma(dir, "resized.gma", with_manifest(resized, manifest)))),
                  nl::manifest::Error);

  Files unlisted = kPayload;
  unlisted.push_back({"native/payload/runtime/sneaky.dll", "x"});
  CHECK_THROWS_AS(nl::package::load(nl::package::open_archive(write_gma(dir, "unlisted.gma", with_manifest(unlisted, manifest)))),
                  nl::manifest::Error);
  nl::test::remove_scratch(dir);
}

namespace {

class Collect final : public nl::package::Sink {
 public:
  void begin(const nl::package::Entry& entry) override {
    current_ = entry.path;
    got[current_];
  }
  void data(const unsigned char* bytes, std::size_t size) override { got[current_].append(reinterpret_cast<const char*>(bytes), size); }
  void end() override { ++ended; }

  std::map<std::string, std::string> got;
  int ended = 0;

 private:
  std::string current_;
};

}  // namespace

TEST_CASE("package: extract streams the wanted files from an archive and from a folder") {
  const auto dir = nl::test::scratch_dir("package_extract");
  const auto files = with_manifest(kPayload, manifest_for(kPayload));
  const std::set<std::string> wanted = {"native/payload/runtime/d3d9.dll", "native/root/rtx-remix/mods/base_mod/mod.usda"};
  {
    const auto archive = nl::package::open_archive(write_gma(dir, "runtime.gma", files));
    Collect c;
    archive->extract(wanted, c);
    CHECK(c.ended == 2);
    CHECK(c.got["native/payload/runtime/d3d9.dll"] == "MZ-not-a-dll");
    CHECK(c.got["native/root/rtx-remix/mods/base_mod/mod.usda"] == "#usda 1.0\n");
    Collect missing;
    CHECK_THROWS_AS(archive->extract({"native/payload/nothing.dll"}, missing), nl::package::Error);
  }
  {
    const auto folder = nl::package::open_folder(write_folder(dir / "runtime", files));
    Collect c;
    folder->extract(wanted, c);
    CHECK(c.ended == 2);
    CHECK(c.got["native/payload/runtime/d3d9.dll"] == "MZ-not-a-dll");
  }
  const auto package = nl::package::load(nl::package::open_archive(dir / "runtime.gma"));
  CHECK(package.manifest_sha256.size() == 64);
  nl::test::remove_scratch(dir);
}

TEST_CASE("package: folders containing junctions are refused") {
  const auto dir = nl::test::scratch_dir("package_junction");
  const auto folder = write_folder(dir / "runtime", with_manifest(kPayload, manifest_for(kPayload)));
  fs::create_directories(dir / "elsewhere");
  // Directory junctions need no special rights; mklink is the simplest way to make one.
  const std::string command = "cmd /c mklink /J \"" + (folder / "native" / "payload" / "escape").string() + "\" \"" +
                              (dir / "elsewhere").string() + "\" >nul";
  if (std::system(command.c_str()) == 0) {
    CHECK_THROWS_AS(nl::package::open_folder(folder), nl::package::Error);
    fs::remove(folder / "native" / "payload" / "escape");  // removes the junction, not its target
  } else {
    std::printf("  (skipped: could not create a junction)\n");
  }
  nl::test::remove_scratch(dir);
}

TEST_CASE("package: ordinary unprefixed long folder and archive paths support indexing, reading and extraction") {
  const auto dir = nl::test::scratch_dir("package_deep");
  struct Cleanup {
    fs::path extended;
    ~Cleanup() { std::error_code ignored; fs::remove_all(extended, ignored); }
  } cleanup{nl::fs::long_path(dir)};
  auto deep = fs::absolute(dir);
  while (deep.native().size() < 270) deep /= "ordinary-directory-at-depth";
  const fs::path extended(nl::fs::long_path(deep));
  const auto files = with_manifest(kPayload, manifest_for(kPayload));
  write_folder(extended / "package", files);
  write_gma(extended, "runtime.gma", files);
  for (bool archive : {false, true}) {
    const auto package = nl::package::load(archive ? nl::package::open_archive(deep / "runtime.gma") :
                                                     nl::package::open_folder(deep / "package"));
    CHECK(package.manifest.id == "test-runtime");
    CHECK(package.contents->read("native/payload/config/rtx.conf", 32) == "rtx.x = 1\n");
    Collect sink;
    package.contents->extract({"native/payload/runtime/d3d9.dll"}, sink);
    CHECK(sink.ended == 1 && sink.got["native/payload/runtime/d3d9.dll"] == "MZ-not-a-dll");
  }
}

TEST_CASE("package: reads and extraction keep the indexed archive across a Workshop replacement") {
  const auto dir = nl::test::scratch_dir("pinned_archive");
  const auto file = write_gma(dir, "item.gma", {{"version.txt", "first"}});
  auto indexed = nl::package::open_archive(file);
  const auto update = write_gma(dir, "next.gma", {{"version.txt", "later"}});
  fs::rename(file, dir / "previous.gma");
  fs::rename(update, file);
  CHECK(indexed->read("version.txt", 32) == "first");
  Collect sink;
  indexed->extract({"version.txt"}, sink);
  CHECK(sink.got["version.txt"] == "first");
  CHECK(nl::package::open_archive(file)->read("version.txt", 32) == "later");
  indexed.reset();
  nl::test::remove_scratch(dir);
}

TEST_CASE("package: directory-only trees obey separate visit and depth bounds") {
  const auto dir = nl::test::scratch_dir("bounded_folders");
  for (const char* leaf : {"a", "b", "c"}) fs::create_directory(dir / leaf);
  const auto error = [&](nl::package::FolderLimits limits) -> std::string {
    try { nl::package::open_folder(dir, limits); return {}; }
    catch (const nl::package::Error& e) { return e.what(); }
  };
  CHECK(error({3, 1}).empty());
  CHECK(error({2, 4}).find("entry count limit") != std::string::npos);
  fs::create_directories(dir / "a" / "child" / "leaf");
  CHECK(error({8, 2}).find("depth limit") != std::string::npos);
  CHECK(error({5, 3}).empty());
  nl::test::remove_scratch(dir);
}

TEST_CASE("package: a folder entry changed since enumeration is refused by both readers") {
  const auto dir = nl::test::scratch_dir("folder_size");
  write_folder(dir, {{"file.txt", "first"}});
  const auto package = nl::package::open_folder(dir);
  std::ofstream(dir / "file.txt", std::ios::binary) << "different length";
  CHECK_THROWS_AS(package->read("file.txt", 128), nl::package::Error);
  Collect output;
  CHECK_THROWS_AS(package->extract({"file.txt"}, output), nl::package::Error);
  CHECK(output.got.empty());
  nl::test::remove_scratch(dir);
}
