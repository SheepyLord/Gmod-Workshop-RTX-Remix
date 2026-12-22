// The two package layouts (ADR 0391): layout 1 keeps a package under native/, layout 2 in a folder of its own under
// data_static/native-loader-package/ with ".dat" added to every name but the manifest's, which vanilla Garry's Mod
// mounts. The reader presents layout 2 under layout 1's names, so everything after it works unchanged, and a package
// already deployed from one layout is unchanged when its source switches to the other.
#include "gma_fixture.h"
#include "nl/config.h"
#include "nl/content.h"
#include "nl/core.h"
#include "nl/deploy.h"
#include "nl/discovery.h"
#include "nl/fs.h"
#include "nl/gma.h"
#include "nl/journal.h"
#include "nl/manifest.h"
#include "nl/package.h"
#include "nl/paths.h"
#include "nl/planner.h"
#include "nl/sha256.h"
#include "nl/startup.h"
#include "nl_test.h"

#include <windows.h>

#include <algorithm>
#include <exception>
#include <filesystem>
#include <fstream>
#include <functional>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <tuple>
#include <vector>

namespace sfs = std::filesystem;

namespace {

using Files = std::map<std::string, std::string>;  // package path (native/...) -> bytes
using nl::test::FixtureArchive;
using nl::test::FixtureFile;

struct Pkg {
  std::string id;
  std::string version;
  std::string kinds;  // JSON array
  std::string extra;  // further manifest members, each starting with ", "
  Files files;        // native/... -> bytes
};

std::string manifest_of(const Pkg& p) {
  std::string listed;
  for (const auto& file : p.files) {
    listed += (listed.empty() ? "" : ", ") + std::string("\"") + file.first + "\": {\"size\": " +
              std::to_string(file.second.size()) + ", \"sha256\": \"" + nl::sha256::of(file.second) + "\"}";
  }
  return "{\"schema\": 1, \"id\": \"" + p.id + "\", \"version\": \"" + p.version + "\", \"kinds\": " + p.kinds +
         ", \"files\": {" + listed + "}" + p.extra + "}";
}

const std::string kPrefix = "data_static/native-loader-package/";
const std::string kMod = "native/root/rtx-remix/mods/test_mod/";
const std::string kModDir = "rtx-remix/mods/test_mod/";
const std::string kRuntimeDir = "native-loader/packages/test-runtime/";

// Layout 2's name of a package path, written out here rather than taken from the reader under test.
std::string vanilla_name(const std::string& folder, const std::string& path) {
  if (path == "native/manifest.json") return kPrefix + folder + "/manifest.json";
  return kPrefix + folder + "/" + path.substr(std::string("native/").size()) + ".dat";
}

// Garry's Mod's own content beside a layout-2 package (the in-game notice): the loader never presents it.
const FixtureFile kNotice{"lua/autorun/client/nativeloader_notice_test.lua", "print('notice')\n"};
const FixtureFile kPicture{"materials/nativeloader_notice/test/notice.png", "PNG picture"};

enum class Layout { one, two };

// A package's archive in either layout; layout 2's folder is the id unless `folder` names another.
FixtureArchive archive_of(const Pkg& p, Layout layout, const std::string& folder = {}) {
  FixtureArchive archive;
  if (layout == Layout::one) {
    archive.files.push_back({"native/manifest.json", manifest_of(p)});
    for (const auto& [path, bytes] : p.files) archive.files.push_back({path, bytes});
    return archive;
  }
  const std::string name = folder.empty() ? p.id : folder;
  archive.files.push_back(kNotice);
  archive.files.push_back({vanilla_name(name, "native/manifest.json"), manifest_of(p)});
  for (const auto& [path, bytes] : p.files) archive.files.push_back({vanilla_name(name, path), bytes});
  archive.files.push_back(kPicture);
  return archive;
}

void write_file(const sfs::path& file, const std::string& bytes) {
  sfs::create_directories(file.parent_path());
  std::ofstream(file, std::ios::binary).write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
}

sfs::path write_archive(const sfs::path& file, const FixtureArchive& archive) {
  write_file(file, nl::test::build_gma(archive));
  return file;
}

sfs::path write_archive(const sfs::path& file, const Pkg& p, Layout layout) {
  return write_archive(file, archive_of(p, layout));
}

// The same files as a development folder.
sfs::path write_folder(const sfs::path& folder, const FixtureArchive& archive) {
  for (const FixtureFile& f : archive.files) write_file(folder / sfs::path(f.path), f.data);
  return folder;
}

Pkg runtime(const std::string& version, const Files& payload) {
  Pkg p{"test-runtime", version, "[\"remix-runtime\"]",
        ", \"remix\": {\"entry\": \"runtime/d3d9.dll\", \"rtx_conf_layers\": [\"config/rtx.conf\"]}", {}};
  for (const auto& [path, bytes] : payload) p.files["native/payload/" + path] = bytes;
  return p;
}

// A runtime with root files of its own: payload and root files from one package.
Pkg runtime_with_mod(const std::string& version, const Files& payload, const Files& mod) {
  Pkg p = runtime(version, payload);
  p.kinds = "[\"remix-runtime\", \"root-files\"]";
  p.extra += ", \"root_files\": [{\"path\": \"rtx-remix/mods/test_mod\"}]";
  for (const auto& [path, bytes] : mod) p.files[kMod + path] = bytes;
  return p;
}

Pkg mods(const std::string& version, const Files& files) {
  Pkg p{"test-mods", version, "[\"root-files\"]", ", \"root_files\": [{\"path\": \"rtx-remix/mods/test_mod\"}]", {}};
  for (const auto& [path, bytes] : files) p.files[kMod + path] = bytes;
  return p;
}

const Files kPayload = {{"runtime/d3d9.dll", "MZ-one"}, {"runtime/dlss.dll", "DLSS"}, {"runtime/nrd.dll", "NRD"},
                        {"config/rtx.conf", "rtx.a = 1\n"}};

// How an action failed: the reader's own error, a manifest check, anything else; empty if it did not fail.
struct Failure {
  std::string kind;
  std::string what;
};

Failure failure_of(const std::function<void()>& action) {
  try {
    action();
  } catch (const nl::package::Error& e) {
    return {"package", e.what()};
  } catch (const nl::manifest::Error& e) {
    return {"manifest", e.what()};
  } catch (const std::exception& e) {
    return {"other", e.what()};
  }
  return {};
}

bool refused(const Failure& f, const std::string& kind, const std::string& part) {
  if (f.kind == kind && f.what.find(part) != std::string::npos) return true;
  std::printf("  expected a %s error with \"%s\", got %s: %s\n", kind.c_str(), part.c_str(),
              f.kind.empty() ? "no error" : f.kind.c_str(), f.what.c_str());
  return false;
}

Failure load_failure(const sfs::path& location) {
  return failure_of([&] {
    nl::package::load(sfs::is_directory(location) ? nl::package::open_folder(location) : nl::package::open_archive(location));
  });
}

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

std::set<std::string> folded(const std::vector<std::string>& paths) {
  std::set<std::string> out;
  for (const auto& path : paths) out.insert(nl::paths::fold(path));
  return out;
}

std::set<std::string> names_of(const nl::package::Contents& contents) {
  std::set<std::string> out;
  for (const auto& entry : contents.entries()) out.insert(entry.path);
  return out;
}

// A package's contents with every extraction written down: which files deployment unpacked from it.
class Watched final : public nl::package::Contents {
 public:
  Watched(std::unique_ptr<nl::package::Contents> inner, std::set<std::string>& extracted)
      : inner_(std::move(inner)), extracted_(&extracted) {}
  const std::vector<nl::package::Entry>& entries() const override { return inner_->entries(); }
  std::string read(std::string_view path, std::size_t max) const override { return inner_->read(path, max); }
  void extract(const std::set<std::string>& wanted, nl::package::Sink& sink) const override {
    extracted_->insert(wanted.begin(), wanted.end());
    inner_->extract(wanted, sink);
  }
  sfs::path location() const override { return inner_->location(); }
  nl::package::LayoutInfo layout() const override { return inner_->layout(); }

 private:
  std::unique_ptr<nl::package::Contents> inner_;
  std::set<std::string>* extracted_;
};

nl::deploy::Options with(nl::fs::FileSystem* disk) {
  nl::deploy::Options options;
  options.filesystem = disk;
  options.allow_running_game = true;  // no game runs from a scratch folder; deploy_faults.py tests the refusal
  return options;
}

// What one apply unpacked and from which layouts it read its packages.
struct Watch {
  std::set<std::string> extracted;  // folded package paths
  std::vector<nl::package::Layout> layouts;
};

// nlctl apply's deployment, with each loaded package's extraction watched.
nl::deploy::Report apply_watched(const sfs::path& root, const nl::discovery::Environment& env, Watch& watch,
                                 nl::fs::FileSystem* disk = nullptr) {
  const nl::config::Config config = nl::config::load(root);
  auto items = nl::planner::consider(nl::discovery::discover(config, env));
  for (auto& item : items) {
    if (!item.package) continue;
    const sfs::path location = item.package->contents->location();
    auto contents = sfs::is_directory(location) ? nl::package::open_folder(location) : nl::package::open_archive(location);
    auto package = nl::package::load(std::make_unique<Watched>(std::move(contents), watch.extracted));
    watch.layouts.push_back(package.layout);
    item.package = std::make_shared<const nl::package::Package>(std::move(package));
  }
  return nl::deploy::apply(root, std::move(items), config, *nl::manifest::parse_version(nl::version()), with(disk));
}

std::string json_list(const std::vector<std::string>& items) {
  std::string out;
  for (const auto& item : items) out += (out.empty() ? "\"" : ", \"") + item + "\"";
  return "[" + out + "]";
}

// A fake game folder in the test's scratch folder.
struct Game {
  explicit Game(const char* name) : dir(nl::test::scratch_dir(name)), root(dir / "game") {
    write_file(root / "bin" / "win64" / "gmod.exe", "");
    sfs::create_directories(root / "garrysmod" / "cfg");
    sfs::create_directories(root / "native-loader");
  }
  ~Game() {
    std::error_code ec;
    sfs::remove_all(dir, ec);
  }
  Game(const Game&) = delete;
  Game& operator=(const Game&) = delete;

  void allow(const std::vector<std::string>& local, const std::vector<std::string>& dev = {}) const {
    write_file(root / "native-loader" / "config.json",
               "{\"schema\": 1, \"allow\": {\"local\": " + json_list(local) + ", \"dev_folders\": " + json_list(dev) + "}}");
  }
  std::string read(const std::string& relative) const { return nl::fs::read_file(nl::fs::join(root, relative), 1 << 20); }
  bool has(const std::string& relative) const { return nl::fs::stat(nl::fs::join(root, relative)).exists; }
  nl::journal::Journal journal() const {
    const auto j = nl::journal::load(root);
    REQUIRE(j.has_value());
    return *j;
  }
  nl::deploy::Report apply(nl::fs::FileSystem* disk = nullptr) const {
    const nl::config::Config config = nl::config::load(root);
    const auto env = nl::discovery::environment_for(root, root / "no-steam");
    return nl::deploy::apply(root, nl::planner::consider(nl::discovery::discover(config, env)), config,
                             *nl::manifest::parse_version(nl::version()), with(disk));
  }

  sfs::path dir;
  sfs::path root;
};

// Workshop items beside a fake game: their folders and Steam's record of them, every item subscribed.
struct Workshop {
  explicit Workshop(const Game& g) : content(g.dir / "content"), acf(g.dir / "appworkshop_4000.acf") {}
  void record(const std::vector<std::string>& ids) const {
    std::string installed, details;
    for (const std::string& id : ids) {
      installed += "\"" + id + "\" { \"size\" \"1\" } ";
      details += "\"" + id + "\" { \"subscribedby\" \"12345678\" } ";
    }
    write_file(acf, "\"AppWorkshop\" { \"WorkshopItemsInstalled\" { " + installed + "} \"WorkshopItemDetails\" { " + details + "} }");
  }
  // Steam's update of an item: the folder holds the new archive alone, under the name its upload had.
  void publish(const std::string& id, const std::string& name, const FixtureArchive& archive) const {
    std::error_code ec;
    sfs::remove_all(content / id, ec);
    write_archive(content / id / name, archive);
  }
  nl::discovery::Environment env(const sfs::path& root) const {
    nl::discovery::Environment e;
    e.game_root = root;
    e.workshop_content = content;
    e.appworkshop_acf = acf;
    return e;
  }

  sfs::path content;
  sfs::path acf;
};

using State = std::map<std::string, std::string>;

// Every file (path -> SHA-256) and folder below a game folder, except the journal, the lock and the config, which
// names the sources.
State snapshot(const sfs::path& root) {
  State out;
  for (const auto& entry : sfs::recursive_directory_iterator(root)) {
    const std::string relative = sfs::relative(entry.path(), root).generic_string();
    if (relative == "native-loader/state.json" || relative == "native-loader/lock" || relative == "native-loader/config.json") continue;
    out[relative] = entry.is_directory() ? std::string("<folder>") : nl::fs::hash_file(entry.path()).sha256;
  }
  return out;
}

// The current generation's files: (path, package, SHA-256, size).
std::set<std::tuple<std::string, std::string, std::string, std::uint64_t>> files_of(const nl::journal::Journal& j) {
  std::set<std::tuple<std::string, std::string, std::string, std::uint64_t>> out;
  for (const auto& f : j.current->files) out.emplace(f.path, f.package, f.sha256, f.size);
  return out;
}

bool has_change(const nl::deploy::Report& r, const std::string& action, const std::string& path) {
  return std::any_of(r.changes.begin(), r.changes.end(),
                     [&](const nl::deploy::Change& c) { return c.action == action && c.path == path; });
}

bool skipped_because(const nl::deploy::Report& r, const std::string& part) {
  return std::any_of(r.skipped.begin(), r.skipped.end(),
                     [&](const nl::deploy::Skipped& s) { return s.reason.find(part) != std::string::npos; });
}

// The two paths name the same file (hard links of one another).
bool same_file(const sfs::path& a, const sfs::path& b) {
  const auto id = [](const sfs::path& p, BY_HANDLE_FILE_INFORMATION& info) {
    const HANDLE h = CreateFileW(nl::fs::long_path(p).c_str(), 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                                 OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    const bool ok = GetFileInformationByHandle(h, &info) != 0;
    CloseHandle(h);
    return ok;
  };
  BY_HANDLE_FILE_INFORMATION x{}, y{};
  return id(a, x) && id(b, y) && x.dwVolumeSerialNumber == y.dwVolumeSerialNumber && x.nFileIndexHigh == y.nFileIndexHigh &&
         x.nFileIndexLow == y.nFileIndexLow;
}

std::string from_hex(const std::vector<const char*>& lines) {
  std::string bytes;
  for (const char* line : lines) {
    for (const char* p = line; p[0] && p[1]; p += 2) {
      const auto nibble = [](char c) { return c <= '9' ? c - '0' : c - 'a' + 10; };
      bytes.push_back(static_cast<char>(nibble(p[0]) << 4 | nibble(p[1])));
    }
  }
  return bytes;
}

}  // namespace

TEST_CASE("layouts: a layout-2 archive presents its package under layout 1's names (ADR 0391)") {
  const auto dir = nl::test::scratch_dir("layouts_present");
  const Pkg p = runtime_with_mod("1.0.0", kPayload, {{"mod.usda", "#usda v1\n"}, {"textures/a.dds", "A"}});
  const auto one = write_archive(dir / "one.gma", p, Layout::one);
  const auto two = write_archive(dir / "two.gma", p, Layout::two);
  std::set<std::string> listed{"native/manifest.json"};
  for (const auto& file : p.files) listed.insert(file.first);
  {
    const auto contents = nl::package::open_archive(two);
    const auto layout = contents->layout();
    CHECK(layout.layout == nl::package::Layout::data_static);
    CHECK(layout.folder == "test-runtime");
    CHECK(layout.problem.empty());
    // Only the package's folder, under layout 1's names: GMod's own content beside it is not presented.
    CHECK(names_of(*contents) == listed);
    for (const auto& entry : contents->entries()) {
      if (entry.path != "native/manifest.json") CHECK(entry.size == p.files.at(entry.path).size());
    }
    CHECK(contents->read("native/payload/config/rtx.conf", 1024) == "rtx.a = 1\n");
    CHECK(contents->read("NATIVE/PAYLOAD/RUNTIME/D3D9.DLL", 1024) == "MZ-one");
    CHECK(contents->read("native/manifest.json", 1 << 20) == manifest_of(p));
    CHECK_THROWS_AS(contents->read(vanilla_name("test-runtime", "native/manifest.json"), 1 << 20), nl::package::Error);
    CHECK_THROWS_AS(contents->read(kNotice.path, 1024), nl::package::Error);
    // Extraction takes and delivers the presented names.
    Collect c;
    contents->extract(folded({"native/payload/runtime/dlss.dll", kMod + "textures/a.dds"}), c);
    CHECK(c.ended == 2);
    CHECK(c.got.size() == 2);
    CHECK(c.got["native/payload/runtime/dlss.dll"] == "DLSS");
    CHECK(c.got[kMod + "textures/a.dds"] == "A");
    Collect stored;
    CHECK_THROWS_AS(contents->extract(folded({vanilla_name("test-runtime", "native/payload/runtime/dlss.dll")}), stored),
                    nl::package::Error);
  }
  // load() reads the same manifest, so the package version (id@manifest SHA-256) is the same in both layouts.
  const auto from_one = nl::package::load(nl::package::open_archive(one));
  const auto from_two = nl::package::load(nl::package::open_archive(two));
  CHECK(from_one.layout == nl::package::Layout::native);
  CHECK(from_two.layout == nl::package::Layout::data_static);
  CHECK(from_two.manifest.id == "test-runtime");
  CHECK(from_two.manifest_sha256 == nl::sha256::of(manifest_of(p)));
  CHECK(from_two.manifest_sha256 == from_one.manifest_sha256);
  CHECK(names_of(*from_one.contents) == listed);  // layout 1 presents every stored file; this archive has nothing else
  CHECK(std::string(nl::package::layout_name(from_two.layout)) == "data_static");

  // A development folder in layout 2 reads the same way.
  const auto folder = write_folder(dir / "dev", archive_of(p, Layout::two));
  write_file(folder / "addon.json", "{\"title\": \"dev\"}");
  {
    const auto package = nl::package::load(nl::package::open_folder(folder));
    CHECK(package.layout == nl::package::Layout::data_static);
    CHECK(package.manifest_sha256 == from_one.manifest_sha256);
    CHECK(names_of(*package.contents) == listed);
    CHECK(package.contents->read("native/payload/runtime/nrd.dll", 64) == "NRD");
    Collect c;
    package.contents->extract(folded({kMod + "mod.usda"}), c);
    CHECK(c.ended == 1 && c.got[kMod + "mod.usda"] == "#usda v1\n");
  }
  // The folder's name may differ in case from the id: names compare as the loader's always do.
  {
    FixtureArchive upper = archive_of(p, Layout::two, "Test-Runtime");
    CHECK(load_failure(write_archive(dir / "upper.gma", upper)).kind.empty());
  }
  nl::test::remove_scratch(dir);
}

TEST_CASE("layouts: an archive is refused for both layouts, two packages or a file outside layout 2's rules") {
  const auto dir = nl::test::scratch_dir("layouts_refused");
  const Pkg p = mods("1.0.0", {{"mod.usda", "#usda v1\n"}, {"a.dds", "A"}});
  const auto refuse = [&](const std::string& name, const FixtureArchive& archive, const std::string& part) {
    const bool ok = refused(load_failure(write_archive(dir / (name + ".gma"), archive)), "package", part);
    if (!ok) std::printf("  (case %s)\n", name.c_str());
    CHECK(ok);
  };

  // Both layouts in one archive, either way round.
  FixtureArchive both = archive_of(p, Layout::one);
  for (const auto& file : archive_of(p, Layout::two).files) both.files.push_back(file);
  refuse("both", both, "both package layouts");
  {
    // The refusal is load()'s: the archive still opens, and lists what it stores under the stored names.
    const auto contents = nl::package::open_archive(dir / "both.gma");
    CHECK(contents->entries().size() == both.files.size());
    CHECK(contents->layout().layout == nl::package::Layout::native);
    CHECK(contents->layout().problem.find("both package layouts") != std::string::npos);
  }
  FixtureArchive stray_prefixed = archive_of(p, Layout::one);
  stray_prefixed.files.push_back({kPrefix + "test-mods/root/x.dat", "x"});
  refuse("layout1-with-prefixed", stray_prefixed, "both package layouts");
  FixtureArchive stray_native = archive_of(p, Layout::two);
  stray_native.files.push_back({"native/readme.txt", "x"});
  refuse("layout2-with-native", stray_native, "both package layouts");

  // Two packages' manifests under the prefix.
  FixtureArchive twice = archive_of(p, Layout::two);
  Pkg other = p;
  other.id = "other-mods";
  twice.files.push_back({vanilla_name("other-mods", "native/manifest.json"), manifest_of(other)});
  refuse("two-manifests", twice, "2 package manifests under data_static/native-loader-package/");

  // A file of the package's folder without .dat, also a manifest.json deeper down, and names that are only ".dat".
  for (const auto& [name, path] : std::vector<std::pair<std::string, std::string>>{
           {"no-dat", kPrefix + "test-mods/root/rtx-remix/mods/test_mod/extra.dds"},
           {"nested-manifest", kPrefix + "test-mods/root/manifest.json"},
           {"only-dat", kPrefix + "test-mods/.dat"},
           {"folder-dat", kPrefix + "test-mods/root/.dat"}}) {
    FixtureArchive archive = archive_of(p, Layout::two);
    archive.files.push_back({path, "x"});
    refuse(name, archive, "every file but manifest.json ends in .dat");
  }
  // A file under the prefix outside the package's folder: another folder, or none.
  for (const auto& [name, path] : std::vector<std::pair<std::string, std::string>>{
           {"other-folder", kPrefix + "other-mods/root/x.dat"}, {"no-folder", kPrefix + "readme.dat"}}) {
    FixtureArchive archive = archive_of(p, Layout::two);
    archive.files.push_back({path, "x"});
    refuse(name, archive, "outside the package's folder test-mods/");
  }
  // A .dat file that would stand for the manifest.
  FixtureArchive shadow = archive_of(p, Layout::two);
  shadow.files.push_back({kPrefix + "test-mods/manifest.json.dat", manifest_of(p)});
  refuse("manifest-dat", shadow, "which another file of the package's folder already stands for");

  // The folder is the manifest's id, checked once the manifest is read.
  refuse("wrong-folder", archive_of(p, Layout::two, "test-mods-2"),
         "its folder data_static/native-loader-package/test-mods-2/ is not named after its manifest's id \"test-mods\"");

  // A folder of a development package follows the same rules.
  const auto folder = write_folder(dir / "dev-both", both);
  CHECK(refused(load_failure(folder), "package", "both package layouts"));
  const auto wrong = write_folder(dir / "dev-wrong", archive_of(p, Layout::two, "elsewhere"));
  CHECK(refused(load_failure(wrong), "package", "is not named after its manifest's id"));

  // Neither layout's manifest: not a package, whatever else is under the prefix.
  FixtureArchive none;
  none.files = {kNotice, {kPrefix + "test-mods/root/x.dat", "x"}};
  CHECK(refused(load_failure(write_archive(dir / "none.gma", none)), "package",
                "not a native package: no native/manifest.json or data_static/native-loader-package/<id>/manifest.json"));
  nl::test::remove_scratch(dir);
}

TEST_CASE("layouts: the manifest's checks and the content-only rules hold in layout 2") {
  const auto dir = nl::test::scratch_dir("layouts_checks");
  const Pkg p = mods("1.0.0", {{"mod.usda", "#usda v1\n"}, {"a.dds", "A"}});

  // check_contents sees layout 2's files under their package names: nothing unlisted rides along, nothing is missing.
  FixtureArchive unlisted = archive_of(p, Layout::two);
  unlisted.files.push_back({vanilla_name("test-mods", kMod + "sneaky.dds"), "x"});
  CHECK(refused(load_failure(write_archive(dir / "unlisted.gma", unlisted)), "manifest",
                "\"" + kMod + "sneaky.dds\" is in the package but not listed in the manifest"));
  FixtureArchive missing = archive_of(p, Layout::two);
  missing.files.erase(std::remove_if(missing.files.begin(), missing.files.end(),
                                     [](const FixtureFile& f) { return f.path.ends_with("/a.dds.dat"); }),
                      missing.files.end());
  CHECK(refused(load_failure(write_archive(dir / "missing.gma", missing)), "manifest",
                "\"" + kMod + "a.dds\" is listed but not in the package"));
  FixtureArchive resized = archive_of(p, Layout::two);
  for (auto& f : resized.files) {
    if (f.path.ends_with("/a.dds.dat")) f.data = "AAAA";
  }
  CHECK(refused(load_failure(write_archive(dir / "resized.gma", resized)), "manifest", "is 4 bytes, the manifest says 1"));

  // The content-only rules read the manifest, which is the same in both layouts.
  const auto content = nl::package::load(nl::package::open_archive(write_archive(dir / "content.gma", p, Layout::two)));
  CHECK(content.layout == nl::package::Layout::data_static);
  CHECK(nl::content::problem(content.manifest).empty());
  const auto native = nl::package::load(nl::package::open_archive(write_archive(dir / "native.gma", runtime("1.0.0", kPayload), Layout::two)));
  CHECK(nl::content::problem(native.manifest) == "it is a remix-runtime package");
  // A content package in layout 2 is its own content too: an add-on file is judged by its deployed name.
  Pkg addon{"test-addon", "1.0.0", "[\"lua-addon\"]", ", \"root_files\": [{\"path\": \"garrysmod/addons/test_addon\"}]",
            {{"native/root/garrysmod/addons/test_addon/lua/autorun/a.lua", "-- a\n"},
             {"native/root/garrysmod/addons/test_addon/bin/evil.dll", "MZ"}}};
  const auto mixed = nl::package::load(nl::package::open_archive(write_archive(dir / "addon.gma", addon, Layout::two)));
  CHECK(nl::content::problem(mixed.manifest) ==
        "its add-on file garrysmod/addons/test_addon/bin/evil.dll is not one GMod's Workshop allows");
  nl::test::remove_scratch(dir);
}

TEST_CASE("layouts: discovery takes layout-2 archives and development folders (ADR 0391)") {
  const auto dir = nl::test::scratch_dir("layouts_discovery");
  const sfs::path steamapps = dir / "lib" / "steamapps";
  const sfs::path game = steamapps / "common" / "GarrysMod";
  const sfs::path content = steamapps / "workshop" / "content" / "4000";
  write_file(game / "bin" / "win64" / "gmod.exe", "");
  const Pkg pack = mods("1.0.0", {{"mod.usda", "#usda v1\n"}});
  write_archive(content / "3000" / "pack.gma", pack, Layout::two);
  write_archive(content / "3001" / "pack.gma", pack, Layout::one);
  FixtureArchive stray;  // an ordinary add-on with a file under the prefix and no manifest: not a package
  stray.files = {kNotice, {kPrefix + "test-mods/root/x.dat", "x"}};
  write_archive(content / "3002" / "addon.gma", stray);
  FixtureArchive twice = archive_of(pack, Layout::two);  // a candidate that load() refuses, and says why
  twice.files.push_back({vanilla_name("other-mods", "native/manifest.json"), manifest_of(pack)});
  write_archive(content / "3003" / "twice.gma", twice);
  write_file(steamapps / "workshop" / "appworkshop_4000.acf",
             R"("AppWorkshop" { "WorkshopItemsInstalled" { "3000" { "size" "1" } "3001" { "size" "1" } "3002" { "size" "1" }
                 "3003" { "size" "1" } } "WorkshopItemDetails" { "3000" { "subscribedby" "12345678" }
                 "3001" { "subscribedby" "12345678" } "3002" { "subscribedby" "12345678" } "3003" { "subscribedby" "12345678" } } })");

  CHECK(nl::manifest::manifest_name("native/manifest.json"));
  CHECK(nl::manifest::manifest_name("DATA_STATIC/Native-Loader-Package/Some-Id/Manifest.JSON"));
  CHECK(!nl::manifest::manifest_name("data_static/native-loader-package/manifest.json"));
  CHECK(!nl::manifest::manifest_name("data_static/native-loader-package/a/b/manifest.json"));
  CHECK(!nl::manifest::manifest_name("data_static/native-loader-package/a/manifest.json.dat"));
  CHECK(!nl::manifest::manifest_name("data_static/native-loader/packages/3000.json"));  // the loader's display archive
  CHECK(nl::discovery::lists_native_manifest(content / "3000" / "pack.gma"));
  CHECK(nl::discovery::lists_native_manifest(content / "3001" / "pack.gma"));
  CHECK(!nl::discovery::lists_native_manifest(content / "3002" / "addon.gma"));
  CHECK(nl::discovery::lists_native_manifest(content / "3003" / "twice.gma"));

  // Development folders: either layout, or neither.
  write_folder(dir / "dev" / "two", archive_of(pack, Layout::two));
  write_folder(dir / "dev" / "one", archive_of(pack, Layout::one));
  write_folder(dir / "dev" / "stray", stray);
  FixtureArchive nested;
  nested.files = {{kPrefix + "test-mods/root/manifest.json", manifest_of(pack)}};
  write_folder(dir / "dev" / "nested", nested);

  nl::config::Config config;
  config.workshop_account = nl::config::WorkshopAccount::off;  // the shared-record policy (ADR 0313)
  for (const char* name : {"two", "one", "stray", "nested"}) config.dev_folders.push_back((dir / "dev" / name).string());
  const auto candidates = nl::discovery::discover(config, nl::discovery::environment_for(game, dir / "no-steam"));
  REQUIRE(candidates.size() == 7);
  CHECK(candidates[0].problem.empty());
  CHECK(candidates[1].problem.empty());
  const std::string no_manifest = "no native/manifest.json or data_static/native-loader-package/<id>/manifest.json in the folder";
  CHECK(candidates[2].problem == no_manifest);
  CHECK(candidates[3].problem == no_manifest);
  // The subscribed items whose archive lists a manifest in either layout, in item order.
  CHECK(candidates[4].label == "3000" && candidates[4].content_only && candidates[4].problem.empty());
  CHECK(candidates[5].label == "3001" && candidates[5].content_only && candidates[5].problem.empty());
  CHECK(candidates[6].label == "3003" && candidates[6].content_only);

  const auto considered = nl::planner::consider(candidates);
  REQUIRE(considered[0].package);
  CHECK(considered[0].package->layout == nl::package::Layout::data_static);
  REQUIRE(considered[1].package);
  CHECK(considered[1].package->layout == nl::package::Layout::native);
  REQUIRE(considered[4].package);
  CHECK(considered[4].package->layout == nl::package::Layout::data_static);
  CHECK(considered[4].package->manifest_sha256 == considered[5].package->manifest_sha256);
  CHECK(!considered[6].package);
  CHECK(considered[6].problem.find("2 package manifests") != std::string::npos);
  nl::test::remove_scratch(dir);
}

TEST_CASE("layouts: a package with a payload and root files deploys from layout 2 exactly as from layout 1") {
  const Pkg p = runtime_with_mod("1.0.0", kPayload, {{"mod.usda", "#usda v1\n"}, {"textures/a.dds", "A"}});
  Game one("layouts_deploy_one"), two("layouts_deploy_two"), dev("layouts_deploy_dev");
  const auto archive_one = write_archive(one.dir / "archives" / "runtime.gma", p, Layout::one);
  const auto archive_two = write_archive(two.dir / "archives" / "runtime.gma", p, Layout::two);
  const auto folder = write_folder(dev.dir / "package", archive_of(p, Layout::two));
  one.allow({archive_one.generic_string()});
  two.allow({archive_two.generic_string()});
  dev.allow({}, {folder.generic_string()});

  const auto r1 = one.apply();
  const auto r2 = two.apply();
  const auto r3 = dev.apply();
  REQUIRE(r1.outcome == "deployed");
  CHECK(r2.outcome == "deployed");
  CHECK(r3.outcome == "deployed");
  CHECK(has_change(r2, "payload", kRuntimeDir + "1.0.0_1"));
  CHECK(has_change(r2, "add", kModDir + "mod.usda"));
  CHECK(r2.changes.size() == r1.changes.size());
  CHECK(r3.changes.size() == r1.changes.size());
  CHECK(two.read(kRuntimeDir + "1.0.0_1/runtime/d3d9.dll") == "MZ-one");
  CHECK(two.read(kRuntimeDir + "1.0.0_1/config/rtx.conf") == "rtx.a = 1\n");
  CHECK(two.read(kModDir + "mod.usda") == "#usda v1\n");
  CHECK(two.read(kModDir + "textures/a.dds") == "A");
  CHECK(!two.has("lua") && !two.has("garrysmod/lua") && !two.has("materials") && !two.has("data_static"));
  // Every placed file and folder, and the journal's record of them, are the same whichever layout they came from.
  CHECK(snapshot(two.root) == snapshot(one.root));
  CHECK(snapshot(dev.root) == snapshot(one.root));
  const auto j1 = one.journal(), j2 = two.journal(), j3 = dev.journal();
  REQUIRE(j2.current && j2.current->packages.size() == 1);
  CHECK(j2.current->packages[0].manifest_sha256 == nl::sha256::of(manifest_of(p)));
  CHECK(j2.current->packages[0].manifest_sha256 == j1.current->packages[0].manifest_sha256);
  CHECK(j2.current->packages[0].payload == j1.current->packages[0].payload);
  CHECK(j2.current->packages[0].remix.has_value());
  CHECK(files_of(j2) == files_of(j1));
  CHECK(files_of(j3) == files_of(j1));
  CHECK(nl::deploy::status(two.root, true).drift.empty());

  // The next start has nothing to do.
  nl::fs::Counting counting(nl::fs::win32());
  const auto again = two.apply(&counting);
  CHECK(again.outcome == "unchanged");
  CHECK(again.operations == 0);
  CHECK(counting.operations() == 0);
}

TEST_CASE("layouts: a content-only package deploys from layout 2; native code still needs the allowlist (ADR 0027)") {
  const auto dir = nl::test::scratch_dir("layouts_subscribed");
  const sfs::path steamapps = dir / "lib" / "steamapps";
  const sfs::path root = steamapps / "common" / "game";  // where discovery finds the library's Workshop folder
  const sfs::path content = steamapps / "workshop" / "content" / "4000";
  write_file(root / "bin" / "win64" / "gmod.exe", "");
  sfs::create_directories(root / "garrysmod" / "cfg");
  write_file(root / "native-loader" / "config.json", R"({"schema": 1, "workshop": {"account": "off"}})");
  write_file(steamapps / "workshop" / "appworkshop_4000.acf",
             R"("AppWorkshop" { "WorkshopItemsInstalled" { "700" { "size" "1" } "701" { "size" "1" } }
                 "WorkshopItemDetails" { "700" { "subscribedby" "12345678" } "701" { "subscribedby" "12345678" } } })");
  const Pkg pack = mods("1.0.0", {{"mod.usda", "#usda v1\n"}, {"a.dds", "A"}});
  write_archive(content / "700" / "pack.gma", pack, Layout::two);
  write_archive(content / "701" / "runtime.gma", runtime("1.0.0", kPayload), Layout::two);
  const auto has = [&](const std::string& relative) { return nl::fs::stat(nl::fs::join(root, relative)).exists; };

  const auto first = nl::startup::prepare(root, GetCurrentProcessId());
  REQUIRE(first.deployment.outcome == "deployed");
  REQUIRE(first.deployment.packages.size() == 1);
  CHECK(first.deployment.packages[0].rfind("test-mods ", 0) == 0);
  CHECK(nl::fs::read_file(nl::fs::join(root, kModDir + "mod.usda"), 1 << 20) == "#usda v1\n");
  CHECK(skipped_because(first.deployment, "add Workshop item 701 to allow.workshop"));
  CHECK(!has("native-loader/packages/test-runtime"));
  const auto second = nl::startup::prepare(root, GetCurrentProcessId());
  CHECK(second.deployment.outcome == "unchanged");
  nl::test::remove_scratch(dir);
}

TEST_CASE("layouts: switching a deployed package to layout 2 and back unpacks nothing; a new version only what changed") {
  Game g("layouts_switch");
  Workshop w(g);
  write_file(g.root / "native-loader" / "config.json",
             R"({"schema": 1, "workshop": {"account": "off"}, "allow": {"workshop": ["123", "124"]}})");
  w.record({"123", "124"});
  const auto env = w.env(g.root);
  const std::string usda = "rtx-remix/mods/test_mod/mod.usda";

  // Deployed from layout 1, as every released loader reads it.
  const Pkg rt1 = runtime("1.0.0", kPayload);
  const Pkg mods1 = mods("1.0.0", {{"mod.usda", "#usda v1\n"}, {"a.dds", "A"}});
  w.publish("123", "gmod-rtx-remix-1.0.0.gma", archive_of(rt1, Layout::one));
  w.publish("124", "test-mods-1.0.0.gma", archive_of(mods1, Layout::one));
  {
    Watch watch;
    REQUIRE(apply_watched(g.root, env, watch).outcome == "deployed");
    CHECK(watch.extracted.size() == rt1.files.size() + mods1.files.size());
  }
  const auto placed = snapshot(g.root);

  // The switch: the same manifests in layout 2, under the new uploads' names. Nothing to do, nothing unpacked; the
  // records take the new archives' names (ADR 0392), so the journal is all that is written.
  w.publish("123", "gmod-rtx-remix-1.0.0-vanilla.gma", archive_of(rt1, Layout::two));
  w.publish("124", "test-mods-1.0.0-vanilla.gma", archive_of(mods1, Layout::two));
  {
    Watch watch;
    nl::fs::Counting counting(nl::fs::win32());
    const auto switched = apply_watched(g.root, env, watch, &counting);
    CHECK(switched.outcome == "unchanged");
    CHECK(switched.packages.size() == 2);
    CHECK(switched.unpacked_bytes == 0);
    CHECK(switched.verified_bytes == 0);
    CHECK(watch.extracted.empty());
    CHECK(watch.layouts == std::vector<nl::package::Layout>(2, nl::package::Layout::data_static));
    CHECK(snapshot(g.root) == placed);
    const auto j = g.journal();
    CHECK(j.current->number == 1);
    for (const auto& package : j.current->packages) CHECK(package.location.ends_with("-vanilla.gma"));
    CHECK(nl::deploy::status(g.root, true).drift.empty());
    Watch again;
    nl::fs::Counting quiet(nl::fs::win32());
    CHECK(apply_watched(g.root, env, again, &quiet).outcome == "unchanged");
    CHECK(quiet.operations() == 0);  // the next start writes nothing
    CHECK(again.extracted.empty());
  }

  // A new version in layout 2 that changes one root file unpacks that file alone; the unchanged root file stays as
  // placed, and the runtime, still the same manifest, is not touched.
  const Pkg mods2 = mods("1.1.0", {{"mod.usda", "#usda v2\n"}, {"a.dds", "A"}});
  w.publish("124", "test-mods-1.1.0.gma", archive_of(mods2, Layout::two));
  const auto a_dds = [&] {
    const auto j = g.journal();
    return *std::find_if(j.current->files.begin(), j.current->files.end(),
                         [](const nl::journal::File& f) { return f.path == kModDir + "a.dds"; });
  };
  const auto a_before = a_dds();
  {
    Watch watch;
    const auto updated = apply_watched(g.root, env, watch);
    CHECK(updated.outcome == "deployed");
    CHECK(watch.extracted == folded({kMod + "mod.usda"}));
    CHECK(updated.changes.size() == 1);
    CHECK(has_change(updated, "replace", usda));
    CHECK(g.read(usda) == "#usda v2\n");
    const auto a_after = a_dds();
    CHECK(a_after.mtime == a_before.mtime);  // kept by size and time: never rewritten
    CHECK(a_after.sha256 == a_before.sha256);
    CHECK(nl::deploy::status(g.root, true).drift.empty());
  }

  // A new runtime in layout 2 that changes one payload file unpacks that file alone: the unchanged payload files are
  // linked from the deployed folder (ADR 0312).
  const Pkg rt2 = runtime("1.1.0", {{"runtime/d3d9.dll", "MZ-two"}, {"runtime/dlss.dll", "DLSS"}, {"runtime/nrd.dll", "NRD"},
                                    {"config/rtx.conf", "rtx.a = 1\n"}});
  w.publish("123", "gmod-rtx-remix-1.1.0.gma", archive_of(rt2, Layout::two));
  const auto payload_folder = [&] {
    const auto j = g.journal();
    const auto record = std::find_if(j.current->packages.begin(), j.current->packages.end(),
                                     [](const nl::journal::Package& p) { return p.id == "test-runtime"; });
    REQUIRE(record != j.current->packages.end());
    return record->payload;
  };
  {
    const std::string before = payload_folder();
    Watch watch;
    const auto updated = apply_watched(g.root, env, watch);
    CHECK(updated.outcome == "deployed");
    CHECK(watch.extracted == folded({"native/payload/runtime/d3d9.dll"}));
    const std::string after = payload_folder();
    CHECK(before == kRuntimeDir + "1.0.0_1");
    CHECK(after.rfind(kRuntimeDir + "1.1.0_", 0) == 0);
    CHECK(has_change(updated, "payload", after));
    CHECK(g.read(after + "/runtime/d3d9.dll") == "MZ-two");
    for (const char* same : {"runtime/dlss.dll", "runtime/nrd.dll", "config/rtx.conf"})
      CHECK(same_file(g.root / (before + "/" + same), g.root / (after + "/" + same)));
    CHECK(nl::deploy::status(g.root, true).drift.empty());
  }

  // And back: the same manifests in layout 1 again, then a version in layout 1 that changes one root file.
  w.publish("123", "gmod-rtx-remix-1.1.0-native.gma", archive_of(rt2, Layout::one));
  w.publish("124", "test-mods-1.1.0-native.gma", archive_of(mods2, Layout::one));
  {
    Watch watch;
    nl::fs::Counting counting(nl::fs::win32());
    const auto back = apply_watched(g.root, env, watch, &counting);
    CHECK(back.outcome == "unchanged");
    CHECK(back.unpacked_bytes == 0);
    CHECK(watch.extracted.empty());
    CHECK(watch.layouts == std::vector<nl::package::Layout>(2, nl::package::Layout::native));
    const auto j = g.journal();
    for (const auto& package : j.current->packages) CHECK(package.location.ends_with("-native.gma"));
  }
  const Pkg mods3 = mods("1.2.0", {{"mod.usda", "#usda v2\n"}, {"a.dds", "A3"}});
  w.publish("124", "test-mods-1.2.0.gma", archive_of(mods3, Layout::one));
  {
    Watch watch;
    const auto updated = apply_watched(g.root, env, watch);
    CHECK(updated.outcome == "deployed");
    CHECK(watch.extracted == folded({kMod + "a.dds"}));
    CHECK(has_change(updated, "replace", kModDir + "a.dds"));
    CHECK(!has_change(updated, "replace", usda));
    CHECK(g.read(kModDir + "a.dds") == "A3");
    CHECK(nl::deploy::status(g.root, true).drift.empty());
  }
}

TEST_CASE("layouts: start-up takes the switch as nothing to do, and keeps the deployment when it refuses an archive") {
  Game g("layouts_startup");
  const auto archive = g.dir / "archives" / "mods.gma";
  const Pkg p = mods("1.0.0", {{"mod.usda", "#usda v1\n"}});
  write_archive(archive, p, Layout::one);
  g.allow({archive.generic_string()});
  const auto first = nl::startup::prepare(g.root, GetCurrentProcessId());
  REQUIRE(first.deployment.outcome == "deployed");
  const auto journal = g.read("native-loader/state.json");

  write_archive(archive, p, Layout::two);
  const auto switched = nl::startup::prepare(g.root, GetCurrentProcessId());
  CHECK(switched.deployment.outcome == "unchanged");
  CHECK(switched.deployment.generation == first.deployment.generation);
  CHECK(g.read("native-loader/state.json") == journal);

  // An archive the reader refuses (both layouts) is an unusable source: start-up keeps what is deployed (ADR 0009).
  FixtureArchive both = archive_of(mods("1.1.0", {{"mod.usda", "#usda v2\n"}}), Layout::two);
  both.files.push_back({"native/manifest.json", manifest_of(mods("1.1.0", {{"mod.usda", "#usda v2\n"}}))});
  write_archive(archive, both);
  const auto kept = nl::startup::prepare(g.root, GetCurrentProcessId());
  CHECK(kept.deployment.outcome == "kept");
  CHECK(kept.deployment.generation == first.deployment.generation);
  CHECK(skipped_because(kept.deployment, "both package layouts"));
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");
  CHECK(g.read("native-loader/state.json") == journal);
}

TEST_CASE("layouts: an LZMA-wrapped layout-2 archive, the Workshop's *_legacy.bin form, reads and deploys") {
  // The archive gma_fixture.h's build_gma writes for `plain` below, wrapped as the Workshop's *_legacy.bin: LZMA-alone
  // with its size declared, then GMod's 8-byte footer. There is no encoder here; it was made with Python's
  //   s = bytearray(lzma.compress(gma, format=lzma.FORMAT_ALONE)); s[5:13] = struct.pack('<Q', len(gma))
  //   bytes(s) + struct.pack('<II', len(gma), 0xBEEFCACE)
  // and the test checks that it decodes to exactly that archive.
  const std::vector<const char*> hex = {
      "5d000080008f020000000000000023934425c8a5baca703660be6001153569116585c88e9e66d353b6433cfdd212f4b60fe0",
      "097247dad7a5712b14521ff6763c5f8c9dae6fa05cb94393e1694175b4a05fa3f3f4c27b7b823f64fb5685141e8213153225",
      "564876680ce14b13e7a6a427157fb4c5babb7188f901d51288f8f547d579483800692757b45401a7a89069fd3b7f932d3ee8",
      "b48e1eade1c4ed79c812f1978558f75423c97d9e181dad5415fa2b473243aa129bf75f8559fe415c88ac2d5d6201dba6836f",
      "5a9da03a47a5d57b5213f3b95868893513a0e21b0b5d7116652ed5671013462fc80c9b67907179854f57e4d38dacb90661dd",
      "80895f655294971f7f9a337c7d551c04c4bcf745903f10732c232ba29ad153c557c5c8f5075aec0890c48f8ebcb2a671f9f9",
      "beb3b9a0065d418a7099c265242514dbbb8a53889b1cb403c70d02f5a1f9d551f2bd3c4a764631ebe67ecf269512854b80a9",
      "614b390d1be50b1736bcb7def2a46a950423e3babf43f03c8e15bceecb4487147004605b94c6b18acce51d1cad3d9b654ffe",
      "3bf0467ab8202a3ac8890b1735a3296c36c3759affb5bd20008f020000cecaefbe",
  };
  const Pkg lz{"lz-pack", "1.0.0", "[\"root-files\"]", ", \"root_files\": [{\"path\": \"rtx-remix/mods/lz_mod\"}]",
               {{"native/root/rtx-remix/mods/lz_mod/mod.usda", "#usda 1.0\n"}}};
  FixtureArchive plain;
  plain.files = {{"lua/autorun/client/nativeloader_notice_lz.lua", "print('notice')\n"},
                 {vanilla_name("lz-pack", "native/manifest.json"), manifest_of(lz)},
                 {vanilla_name("lz-pack", "native/root/rtx-remix/mods/lz_mod/mod.usda"), "#usda 1.0\n"}};

  Game g("layouts_lzma");
  Workshop w(g);
  const sfs::path bin = w.content / "125" / "387671470694828055_legacy.bin";
  write_file(bin, from_hex(hex));
  {
    nl::gma::Container kind{};
    const auto source = nl::gma::open_archive(bin, &kind);
    CHECK(kind == nl::gma::Container::lzma);
    std::string decoded;
    char buffer[4096];
    for (std::size_t n; (n = source->read(buffer, sizeof(buffer))) != 0;) decoded.append(buffer, n);
    REQUIRE(decoded == nl::test::build_gma(plain));
  }
  {
    const auto package = nl::package::load(nl::package::open_archive(bin));
    CHECK(package.layout == nl::package::Layout::data_static);
    CHECK(package.manifest.id == "lz-pack");
    CHECK(package.manifest_sha256 == nl::sha256::of(manifest_of(lz)));
    Collect c;
    package.contents->extract(folded({"native/root/rtx-remix/mods/lz_mod/mod.usda"}), c);
    CHECK(c.ended == 1 && c.got["native/root/rtx-remix/mods/lz_mod/mod.usda"] == "#usda 1.0\n");
  }
  // The subscribed scan reads plain .gma files only; an allowlisted item may be a *_legacy.bin in either layout.
  write_file(g.root / "native-loader" / "config.json", R"({"schema": 1, "workshop": {"account": "off"}, "allow": {"workshop": ["125"]}})");
  w.record({"125"});
  Watch watch;
  const auto deployed = apply_watched(g.root, w.env(g.root), watch);
  CHECK(deployed.outcome == "deployed");
  CHECK(watch.layouts == std::vector<nl::package::Layout>{nl::package::Layout::data_static});
  CHECK(g.read("rtx-remix/mods/lz_mod/mod.usda") == "#usda 1.0\n");
}
