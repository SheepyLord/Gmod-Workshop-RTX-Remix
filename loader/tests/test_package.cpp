#include "gma_fixture.h"
#include "nl/gma.h"
#include "nl/fs.h"
#include "nl/package.h"
#include "nl_test.h"

#include <cstdlib>
#include <filesystem>
#include <fstream>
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

TEST_CASE("package: a development folder with the same layout loads") {
  const auto dir = nl::test::scratch_dir("package_folder");
  const auto folder = write_folder(dir / "runtime", with_manifest(kPayload, manifest_for(kPayload)));
  auto package = nl::package::load(nl::package::open_folder(folder));
  CHECK(package.manifest.id == "test-runtime");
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
