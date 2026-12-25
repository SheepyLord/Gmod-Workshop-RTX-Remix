#include "gma_fixture.h"
#include "legacy_fixture.h"
#include "nl/config.h"
#include "nl/core.h"
#include "nl/deploy.h"
#include "nl/discovery.h"
#include "nl/enhancements.h"
#include "nl/fs.h"
#include "nl/journal.h"
#include "nl/json.h"
#include "nl/legacy_migrate.h"
#include "nl/manifest.h"
#include "nl/paths.h"
#include "nl/planner.h"
#include "nl/sha256.h"
#include "nl/startup.h"
#include "nl_test.h"

#include <windows.h>

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <map>
#include <string>
#include <system_error>
#include <vector>

namespace sfs = std::filesystem;

namespace {

using Files = std::map<std::string, std::string>;  // package path -> bytes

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

void write_file(const sfs::path& file, const std::string& bytes) {
  sfs::create_directories(file.parent_path());
  std::ofstream(file, std::ios::binary).write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
}

void write_gma(const sfs::path& file, const Pkg& p) {
  nl::test::FixtureArchive archive;
  archive.files.push_back({"native/manifest.json", manifest_of(p)});
  for (const auto& entry : p.files) archive.files.push_back({entry.first, entry.second});
  write_file(file, nl::test::build_gma(archive));
}

const std::string kMod = "native/root/rtx-remix/mods/test_mod/";

Pkg runtime(const std::string& version, const std::string& dll) {
  return {"test-runtime", version, "[\"remix-runtime\"]",
          ", \"remix\": {\"entry\": \"runtime/d3d9.dll\", \"rtx_conf_layers\": [\"config/rtx.conf\"]}",
          {{"native/payload/runtime/d3d9.dll", dll}, {"native/payload/config/rtx.conf", "rtx.version = " + version + "\n"}}};
}

Pkg mods(const std::string& version, const Files& files) {
  return {"test-mods", version, "[\"root-files\"]", ", \"root_files\": [{\"path\": \"rtx-remix/mods/test_mod\"}]", files};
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
  void add(const std::string& archive, const Pkg& p) const { write_gma(root / "garrysmod" / "addons" / archive, p); }
  std::string read(const std::string& relative) const { return nl::fs::read_file(nl::fs::join(root, relative), 1 << 20); }
  bool has(const std::string& relative) const { return nl::fs::stat(nl::fs::join(root, relative)).exists; }
  nl::journal::Journal journal() const {
    const auto j = nl::journal::load(root);
    REQUIRE(j.has_value());
    return *j;
  }

  sfs::path dir;
  sfs::path root;
};

nl::deploy::Options with(nl::fs::FileSystem* disk, bool dry_run = false) {
  nl::deploy::Options options;
  options.filesystem = disk;
  options.dry_run = dry_run;
  // No game runs from a scratch folder; skipping the process scan keeps the loops below fast. The
  // refusal itself is tested end to end (loader/cli/tests/e2e_deploy.py).
  options.allow_running_game = true;
  return options;
}

nl::deploy::Report apply_at(const sfs::path& root, nl::fs::FileSystem* disk = nullptr, bool dry_run = false) {
  const nl::config::Config config = nl::config::load(root);
  const auto env = nl::discovery::environment_for(root, root / "no-steam");
  return nl::deploy::apply(root, nl::planner::consider(nl::discovery::discover(config, env)), config,
                           *nl::manifest::parse_version(nl::version()), with(disk, dry_run));
}

bool has_change(const nl::deploy::Report& r, const std::string& action, const std::string& path) {
  return std::any_of(r.changes.begin(), r.changes.end(),
                     [&](const nl::deploy::Change& c) { return c.action == action && c.path == path; });
}

bool mentions(const std::vector<std::string>& texts, const std::string& part) {
  return std::any_of(texts.begin(), texts.end(), [&](const std::string& t) { return t.find(part) != std::string::npos; });
}

bool skipped_because(const nl::deploy::Report& r, const std::string& part) {
  return std::any_of(r.skipped.begin(), r.skipped.end(),
                     [&](const nl::deploy::Skipped& s) { return s.reason.find(part) != std::string::npos; });
}

using State = std::map<std::string, std::string>;

// Every file (path -> SHA-256) and folder below a game folder, except the journal and the lock.
State snapshot(const sfs::path& root) {
  State out;
  for (const auto& entry : sfs::recursive_directory_iterator(root)) {
    const std::string relative = sfs::relative(entry.path(), root).generic_string();
    if (relative == "native-loader/state.json" || relative == "native-loader/lock") continue;
    out[relative] = entry.is_directory() ? std::string("<folder>") : nl::fs::hash_file(entry.path()).sha256;
  }
  return out;
}

void copy_tree(const sfs::path& from, const sfs::path& to) {
  sfs::remove_all(to);
  sfs::copy(from, to, sfs::copy_options::recursive);
}

// The real file-system calls without the flushes and write-through renames that make fs::win32()
// durable against power loss: these loops test the deployer's logic, run thousands of deployments,
// and would otherwise spend most of their time waiting for the disk. test_fs.cpp covers fs::win32(),
// and the kill CTest (deploy_faults.py) deploys through it.
class FastDisk : public nl::fs::FileSystem {
 public:
  void create_directory(const nl::fs::Path& dir) override { check(CreateDirectoryW(nl::fs::long_path(dir).c_str(), nullptr), dir); }
  void remove_directory(const nl::fs::Path& dir) override { check(RemoveDirectoryW(nl::fs::long_path(dir).c_str()), dir); }
  void remove_file(const nl::fs::Path& file) override { check(DeleteFileW(nl::fs::long_path(file).c_str()), file); }
  void move(const nl::fs::Path& from, const nl::fs::Path& to, bool replace) override {
    check(MoveFileExW(nl::fs::long_path(from).c_str(), nl::fs::long_path(to).c_str(), replace ? MOVEFILE_REPLACE_EXISTING : 0), from);
  }
  std::unique_ptr<nl::fs::Writer> create_file(const nl::fs::Path& file) override {
    const HANDLE handle =
        CreateFileW(nl::fs::long_path(file).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
    check(handle != INVALID_HANDLE_VALUE, file);
    return std::make_unique<Writer>(handle);
  }
  void link(const nl::fs::Path& existing, const nl::fs::Path& link) override {
    check(CreateHardLinkW(nl::fs::long_path(link).c_str(), nl::fs::long_path(existing).c_str(), nullptr), link);
  }

 private:
  class Writer final : public nl::fs::Writer {
   public:
    explicit Writer(HANDLE handle) : handle_(handle) {}
    ~Writer() override { close(); }
    Writer(const Writer&) = delete;
    Writer& operator=(const Writer&) = delete;
    void write(const void* data, std::size_t size) override {
      DWORD written = 0;
      if (!WriteFile(handle_, data, static_cast<DWORD>(size), &written, nullptr) || written != size) {
        throw nl::fs::Error("write failed", GetLastError());
      }
    }
    void close() override {
      if (handle_ != INVALID_HANDLE_VALUE) CloseHandle(handle_);
      handle_ = INVALID_HANDLE_VALUE;
    }

   private:
    HANDLE handle_;
  };

  static void check(BOOL ok, const nl::fs::Path& path) {
    if (!ok) throw nl::fs::Error("file-system call failed for " + nl::fs::utf8(path), GetLastError());
  }
};

FastDisk g_fast;

// Exercise the real call boundary after validation. Both the released pathname API and the
// handle API reach these callbacks, making the same race a regression test for either path.
class ObservedDisk final : public FastDisk {
 public:
  using Path = nl::fs::Path;
  std::function<void(const Path&)> before_place, after_place, before_erase;
  bool fail_publication = false, reached_publication = false;
  std::unique_ptr<nl::fs::Writer> create_staged_file(const Path& path) override {
    return fail_publication ? nl::fs::win32().create_staged_file(path) : FastDisk::create_staged_file(path);
  }
  void flush(nl::fs::Parents& parents) override {
    if (fail_publication && parents.needs_flush()) {
      reached_publication = true;
      throw nl::fs::Error("test publication flush failure", ERROR_WRITE_FAULT);
    }
    FileSystem::flush(parents);
  }
  void create_directory(const Path& dir) override {
    if (before_place) before_place(dir);
    FastDisk::create_directory(dir);
  }
  void move(const Path& from, const Path& to, bool replace) override {
    if (before_place) before_place(to);
    FastDisk::move(from, to, replace);
    if (after_place) after_place(to);
  }
  void rename(nl::fs::StableFile& file, const Path& to, nl::fs::Parents& parents) override {
    if (before_place) before_place(to);
    FileSystem::rename(file, to, parents);
    if (after_place) after_place(to);
  }
  void remove_file(const Path& file) override {
    if (before_erase) before_erase(file);
    FastDisk::remove_file(file);
  }
  void erase(nl::fs::StableFile& file, nl::fs::Parents& parents, bool disposable) override {
    if (before_erase) before_erase(file.path());
    FileSystem::erase(file, parents, disposable);
  }
};

using Command = std::function<nl::deploy::Report(const sfs::path& root, nl::fs::FileSystem* disk)>;

const Command kApply = [](const sfs::path& root, nl::fs::FileSystem* disk) { return apply_at(root, disk); };
const Command kRollback = [](const sfs::path& root, nl::fs::FileSystem* disk) { return nl::deploy::rollback(root, with(disk)); };
const Command kUninstall = [](const sfs::path& root, nl::fs::FileSystem* disk) { return nl::deploy::uninstall(root, with(disk)); };
const Command kRecover = [](const sfs::path& root, nl::fs::FileSystem* disk) { return nl::deploy::recover(root, with(disk)); };

// Thrown by the fault hook. Not a std::exception, so nothing in the deployer catches it: it unwinds
// the way a crash ends the process (handles close, nothing else of the deployer runs).
struct Killed {};

// Runs `command`, stopping it just before change `n`. False if it finished before change n.
bool interrupted(const sfs::path& root, const Command& command, std::uint64_t n) {
  nl::fs::Counting disk(g_fast, [n](std::uint64_t change, std::string_view) {
    if (change == n) throw Killed{};
  });
  try {
    command(root, &disk);
  } catch (const Killed&) {
    return true;
  }
  return false;
}

// Interrupts `command` before each of its changes in turn, every time on a fresh copy of `before`,
// runs recovery, and checks that the folder is then exactly as before the command or exactly as
// after it, with nothing pending. Up to `nested` of those recoveries, taken where a transaction is
// pending, are themselves interrupted before each of their changes. Returns how many changes the
// command makes.
std::uint64_t interrupt_everywhere(const sfs::path& scratch, const sfs::path& before, const Command& command, int nested) {
  sfs::create_directories(scratch);
  const sfs::path done = scratch / "after";
  copy_tree(before, done);
  REQUIRE(command(done, nullptr).ok());
  const State old_state = snapshot(before);
  const State new_state = snapshot(done);
  CHECK(old_state != new_state);
  const auto settled = [&](const sfs::path& work, std::uint64_t n, std::uint64_t m) {
    const auto report = kRecover(work, &g_fast);
    const State state = snapshot(work);
    const auto j = nl::journal::load(work);
    const bool ok = report.ok() && (state == old_state || state == new_state) && (!j || (!j->pending && j->retired.empty())) &&
                    !nl::fs::stat(work / "native-loader" / "staging").exists;
    if (!ok) std::printf("  interrupted before change %llu (recovery before its change %llu): %s\n", n, m, report.error.c_str());
    CHECK(ok);
  };
  std::uint64_t n = 1;
  for (;; ++n) {
    const sfs::path work = scratch / "work";
    copy_tree(before, work);
    if (!interrupted(work, command, n)) break;
    const auto j = nl::journal::load(work);
    if (nested > 0 && j && j->pending && n % 4 == 0) {
      --nested;
      for (std::uint64_t m = 1;; ++m) {
        const sfs::path again = scratch / "again";
        // A copied interrupted tree has new directory IDs. Recreate the interruption in this
        // replica so nested recovery sees the same objects that its intent actually reserved.
        copy_tree(before, again);
        REQUIRE(interrupted(again, command, n));
        if (!interrupted(again, kRecover, m)) break;
        settled(again, n, m);
      }
    }
    settled(work, n, 0);
  }
  return n - 1;
}

// Makes each change fail in turn (on a fresh copy of `before`). After recovery the folder must be as
// before (the failed deployment was undone) or, when the failure hit the clean-up after the commit,
// as after.
std::uint64_t fail_everywhere(const sfs::path& scratch, const sfs::path& before, const Command& command) {
  sfs::create_directories(scratch);
  const sfs::path done = scratch / "after";
  copy_tree(before, done);
  REQUIRE(command(done, nullptr).ok());
  const State old_state = snapshot(before);
  const State new_state = snapshot(done);
  std::uint64_t n = 1;
  for (;; ++n) {
    const sfs::path work = scratch / "work";
    copy_tree(before, work);
    nl::fs::Counting disk(g_fast, [n](std::uint64_t change, std::string_view) {
      if (change == n) throw nl::fs::Error("injected failure", 0);
    });
    const auto report = command(work, &disk);
    if (disk.operations() < n) break;  // finished before change n
    CHECK(kRecover(work, &g_fast).ok());
    const State state = snapshot(work);
    const bool ok = report.ok() ? state == new_state : state == old_state;
    if (!ok) std::printf("  failure at change %llu: %s %s\n", n, report.outcome.c_str(), report.error.c_str());
    CHECK(ok);
  }
  return n - 1;
}

// Two versions of a runtime and a root-files package; v2 replaces, adds and removes root files.
void version_1(const Game& g) {
  g.add("runtime.gma", runtime("1.0.0", "MZ-one"));
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}, {kMod + "a.dds", "A"}}));
  g.allow({"garrysmod/addons/runtime.gma", "garrysmod/addons/mods.gma"});
}

void version_2(const Game& g) {
  g.add("runtime.gma", runtime("1.1.0", "MZ-two"));
  g.add("mods.gma", mods("1.1.0", {{kMod + "mod.usda", "#usda v2\n"}, {kMod + "textures/b.dds", "B"}}));
}

const std::string kModDir = "rtx-remix/mods/test_mod/";

// Workshop items of a fake game: their folders, and Steam's record of them (appworkshop_4000.acf).
struct Workshop {
  explicit Workshop(const Game& g) : content(g.dir / "content"), acf(g.dir / "appworkshop_4000.acf") {}

  // Steam lists these items as subscribed and installed, and has forgotten every other one.
  void record(const std::vector<std::string>& ids) const {
    std::string items;
    for (const std::string& id : ids) items += "\"" + id + "\" { \"size\" \"1\" } ";
    write_file(acf, "\"AppWorkshop\" { \"WorkshopItemsInstalled\" { " + items + "} \"WorkshopItemDetails\" { " + items + "} }");
  }
  nl::deploy::Report apply(const sfs::path& root, nl::fs::FileSystem* disk = nullptr) const {
    const nl::config::Config config = nl::config::load(root);
    nl::discovery::Environment env;
    env.game_root = root;
    env.workshop_content = content;
    env.appworkshop_acf = acf;
    return nl::deploy::apply(root, nl::planner::consider(nl::discovery::discover(config, env)), config,
                             *nl::manifest::parse_version(nl::version()), with(disk));
  }

  sfs::path content;
  sfs::path acf;
};

// Two versions deployed from two Workshop items: a runtime (123, payload files) and a root-files
// package (124), so the journal keeps a rollback target with backups and an older payload folder.
void workshop_versions(const Game& g, const Workshop& w) {
  write_file(g.root / "native-loader" / "config.json", R"({"schema": 1, "workshop": {"account": "off"}, "allow": {"workshop": ["123", "124"]}})");
  w.record({"123", "124"});
  write_gma(w.content / "123" / "runtime.gma", runtime("1.0.0", "MZ-one"));
  write_gma(w.content / "124" / "mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}, {kMod + "a.dds", "A"}}));
  REQUIRE(w.apply(g.root).outcome == "deployed");
  write_gma(w.content / "123" / "runtime.gma", runtime("1.1.0", "MZ-two"));
  write_gma(w.content / "124" / "mods.gma", mods("1.1.0", {{kMod + "mod.usda", "#usda v2\n"}, {kMod + "textures/b.dds", "B"}}));
  REQUIRE(w.apply(g.root).outcome == "deployed");
  REQUIRE(nl::fs::stat(nl::fs::join(g.root, "native-loader/packages/test-runtime/1.0.0_1/runtime/d3d9.dll")).exists);
  REQUIRE(nl::fs::stat(nl::fs::join(g.root, "native-loader/backup/2/" + kModDir + "mod.usda")).exists);
}

// Steam's state after the user unsubscribed: the item's folder deleted, the item gone from its record.
void unsubscribe(const Workshop& w, const std::string& id, const std::vector<std::string>& still) {
  sfs::remove_all(w.content / id);
  w.record(still);
}

// A runtime package whose payload (path below native/payload -> bytes) does not depend on its version.
Pkg runtime_payload(const std::string& version, const Files& payload) {
  Pkg p{"test-runtime", version, "[\"remix-runtime\"]",
        ", \"remix\": {\"entry\": \"runtime/d3d9.dll\", \"rtx_conf_layers\": [\"config/rtx.conf\"]}", {}};
  for (const auto& file : payload) p.files["native/payload/" + file.first] = file.second;
  return p;
}

const Files kPayload = {{"runtime/d3d9.dll", "MZ-one"},
                        {"runtime/dlss.dll", "DLSS"},
                        {"runtime/nrd.dll", "NRD"},
                        {"config/rtx.conf", "rtx.a = 1\n"}};
const std::string kRuntimeDir = "native-loader/packages/test-runtime/";

const nl::journal::Package& package_in(const nl::journal::Generation& g, const std::string& id) {
  const auto found = std::find_if(g.packages.begin(), g.packages.end(), [&](const nl::journal::Package& p) { return p.id == id; });
  REQUIRE(found != g.packages.end());
  return *found;
}

bool has_action(const nl::deploy::Report& r, const std::string& action) {
  return std::any_of(r.changes.begin(), r.changes.end(), [&](const nl::deploy::Change& c) { return c.action == action; });
}

// The two paths name the same file (hard links of one another): the same volume and file index.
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

// A directory junction (mklink needs no special rights), its target made first.
bool junction_at(const sfs::path& link, const sfs::path& target) {
  sfs::create_directories(target);
  const std::string command = "cmd /c mklink /J \"" + link.string() + "\" \"" + target.string() + "\" >nul";
  return std::system(command.c_str()) == 0;
}

// A volume without hard links (FAT32, exFAT): every link fails, as CreateHardLinkW does there.
class NoLinks final : public nl::fs::FileSystem {
 public:
  DWORD error = ERROR_INVALID_FUNCTION;
  bool creates_before_error = false;
  bool identities = true;
  std::string identity(const nl::fs::StableFile& f) override { return identities ? f.identity() : std::string{}; }
  std::optional<nl::fs::Space> free_space = nl::fs::Space{1ull << 30, 1ull << 30};
  unsigned attempts = 0;
  std::optional<nl::fs::Space> space(const nl::fs::Path&) override { return free_space; }
  void create_directory(const nl::fs::Path& dir) override { g_fast.create_directory(dir); }
  void remove_directory(const nl::fs::Path& dir) override { g_fast.remove_directory(dir); }
  void remove_file(const nl::fs::Path& file) override { g_fast.remove_file(file); }
  void move(const nl::fs::Path& from, const nl::fs::Path& to, bool replace) override { g_fast.move(from, to, replace); }
  std::unique_ptr<nl::fs::Writer> create_file(const nl::fs::Path& file) override { return g_fast.create_file(file); }
  void link(const nl::fs::Path& source, const nl::fs::Path& link) override {
    ++attempts;
    if (creates_before_error) g_fast.link(source, link);
    throw nl::fs::Error("test volume refused link " + nl::fs::utf8(link), error);
  }
};

// Discovery receives the real manifest and index. Only the extraction stream lies about its
// advertised length, so this specifically exercises StagingSink after a refused private link.
class ShortStream final : public nl::package::Contents {
 public:
  explicit ShortStream(const sfs::path& archive) : source_(nl::package::open_archive(archive)) {}
  const std::vector<nl::package::Entry>& entries() const override { return source_->entries(); }
  std::string read(std::string_view path, std::size_t max) const override { return source_->read(path, max); }
  sfs::path location() const override { return source_->location(); }
  void extract(const std::set<std::string>& wanted, nl::package::Sink& sink) const override {
    for (const auto& entry : entries()) {
      if (!wanted.contains(nl::paths::fold(entry.path))) continue;
      auto bytes = read(entry.path, 4096);
      if (entry.path.ends_with("dlss.dll")) bytes.pop_back();
      sink.begin(entry);
      sink.data(reinterpret_cast<const unsigned char*>(bytes.data()), bytes.size());
      sink.end();
    }
  }
 private:
  std::unique_ptr<nl::package::Contents> source_;
};

}  // namespace

TEST_CASE("deploy: the first apply places payload and root files; the next one writes nothing") {
  Game g("deploy_first");
  version_1(g);
  const auto r = apply_at(g.root);
  CHECK(r.outcome == "deployed");
  CHECK(r.generation == 1);
  CHECK(r.packages.size() == 2);
  CHECK(has_change(r, "add", kModDir + "mod.usda"));
  CHECK(has_change(r, "payload", "native-loader/packages/test-runtime/1.0.0_1"));
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");
  CHECK(g.read("native-loader/packages/test-runtime/1.0.0_1/runtime/d3d9.dll") == "MZ-one");
  CHECK(!g.has("native-loader/staging"));
  const auto j = g.journal();
  REQUIRE(j.current.has_value());
  CHECK(j.current->files.size() == 4);
  CHECK(j.current->packages[0].remix.has_value());
  CHECK(!j.previous && !j.pending && j.retired.empty());
  CHECK(j.next == 2);

  nl::fs::Counting counting(nl::fs::win32());
  const auto again = apply_at(g.root, &counting);
  CHECK(again.outcome == "unchanged");
  CHECK(again.operations == 0);
  CHECK(counting.operations() == 0);
  const auto status = nl::deploy::status(g.root, true);
  CHECK(status.drift.empty());
}

TEST_CASE("deploy legacy: migration archives obsolete addon files and uninstall never reactivates old RTX") {
  Game g("deploy_legacy");
  const auto old_runtime = nl::test::legacy_fixture::fixture();
  write_file(g.root / "bin/win64/d3d9.dll", old_runtime);
  write_file(g.root / "rtx.conf", "old RTX config");
  write_file(g.root / "user.conf", "keep user settings");
  const std::string addon = "garrysmod/addons/remixbinary/lua/";
  write_file(nl::fs::join(g.root, addon + "old.lua"), "obsolete Lua");
  write_file(nl::fs::join(g.root, addon + "new.lua"), "old implementation");
  auto p = runtime("1.0.0", "new runtime");
  p.kinds = "[\"remix-runtime\", \"lua-addon\"]";
  p.extra += ", \"root_files\": [{\"path\": \"garrysmod/addons/remixbinary\"}]";
  p.files["native/root/" + addon + "new.lua"] = "new implementation";
  g.add("runtime.gma", p);
  g.allow({"garrysmod/addons/runtime.gma"});
  const State before = snapshot(g.root);
  const auto dry = apply_at(g.root, nullptr, true);
  if (dry.outcome != "planned") {
    std::printf("legacy dry run: %s %s\n", dry.outcome.c_str(), dry.error.c_str());
    for (const auto& s : dry.skipped) std::printf("skipped: %s\n", s.reason.c_str());
  }
  REQUIRE(dry.outcome == "planned");
  CHECK(dry.operations == 0);
  CHECK(snapshot(g.root) == before);
  CHECK(has_change(dry, "archive-legacy", "bin/win64/d3d9.dll"));
  const auto deployed = apply_at(g.root);
  REQUIRE(deployed.outcome == "deployed");
  CHECK(!g.has("bin/win64/d3d9.dll"));
  CHECK(!g.has(addon + "old.lua"));
  CHECK(g.read(addon + "new.lua") == "new implementation");
  const std::string backup = "native-loader/backup/legacy/1/";
  CHECK(g.read(backup + "bin/win64/d3d9.dll") == old_runtime);
  CHECK(g.read(backup + addon + "old.lua") == "obsolete Lua");
  CHECK(g.journal().originals.empty());
  CHECK(apply_at(g.root).operations == 0);
  REQUIRE(nl::deploy::uninstall(g.root, with(nullptr)).ok());
  CHECK(!g.has("bin/win64/d3d9.dll"));
  CHECK(!g.has(addon + "new.lua"));
  CHECK(g.read(backup + "bin/win64/d3d9.dll") == old_runtime);
  CHECK(g.read("user.conf") == "keep user settings");
}

TEST_CASE("deploy legacy: failed shipment integrity and disabled RTX never archive the old installation") {
  Game g("deploy_legacy_invalid");
  const auto old_runtime = nl::test::legacy_fixture::fixture();
  write_file(g.root / "bin/win64/d3d9.dll", old_runtime);
  version_1(g);
  write_file(g.root / "native-loader/config.json",
             R"({"schema":1,"allow":{"local":["garrysmod/addons/runtime.gma"]},"remix":{"enabled":false}})");
  CHECK(apply_at(g.root).ok());
  CHECK(g.read("bin/win64/d3d9.dll") == old_runtime);
  REQUIRE(nl::deploy::uninstall(g.root, with(nullptr)).ok());
  g.allow({"garrysmod/addons/runtime.gma"});
  auto bytes = g.read("garrysmod/addons/runtime.gma");
  const auto offset = bytes.find("MZ-one");
  REQUIRE(offset != std::string::npos);
  bytes.at(offset) = 'X';
  write_file(g.root / "garrysmod/addons/runtime.gma", bytes);
  CHECK(apply_at(g.root).ok());  // package is skipped; the legacy installation stays untouched
  CHECK(g.read("bin/win64/d3d9.dll") == old_runtime);
  CHECK(!g.has("native-loader/backup/legacy"));
}

TEST_CASE("deploy legacy: enabling RTX after an off deployment archives old uninstall originals") {
  Game g("deploy_legacy_off_first");
  write_file(g.root / "bin/win64/d3d9.dll", nl::test::legacy_fixture::fixture());
  const std::string file = "garrysmod/addons/remixbinary/lua/old.lua";
  write_file(nl::fs::join(g.root, file), "old legacy implementation");
  auto p = runtime("1.0.0", "new runtime");
  p.kinds = "[\"remix-runtime\", \"lua-addon\"]";
  p.extra += ", \"root_files\": [{\"path\": \"garrysmod/addons/remixbinary\"}]";
  p.files["native/root/" + file] = "new implementation";
  g.add("runtime.gma", p);
  write_file(g.root / "native-loader/config.json",
             R"({"schema":1,"allow":{"local":["garrysmod/addons/runtime.gma"]},"remix":{"enabled":false}})");
  REQUIRE(apply_at(g.root).ok());
  REQUIRE(g.journal().originals.size() == 1);
  g.allow({"garrysmod/addons/runtime.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");
  CHECK(g.journal().originals.empty());
  CHECK(g.read("native-loader/backup/legacy/2/native-loader/backup/originals/" + file) == "old legacy implementation");
  REQUIRE(nl::deploy::uninstall(g.root, with(nullptr)).ok());
  CHECK(!g.has(file));
  CHECK(!g.has("bin/win64/d3d9.dll"));
}

TEST_CASE("deploy faults: legacy migration recovers from interruption and failure before every filesystem operation") {
  Game g("deploy_legacy_faults");
  version_1(g);
  write_file(g.root / "bin/win64/d3d9.dll", nl::test::legacy_fixture::fixture());
  write_file(g.root / "rtx.conf", "old RTX config");
  write_file(g.root / "garrysmod/addons/remixbinary/lua/obsolete.lua", "obsolete");
  const Command command = [](const sfs::path& root, nl::fs::FileSystem* disk) { return apply_at(root, disk); };
  CHECK(interrupt_everywhere(g.dir / "interruptions", g.root, command, 1) > 25);
  CHECK(fail_everywhere(g.dir / "failures", g.root, command) > 25);
}

TEST_CASE("deploy: an upgrade replaces, adds and removes; rollback restores it exactly and holds it") {
  Game g("deploy_upgrade");
  version_1(g);
  REQUIRE(apply_at(g.root).ok());
  version_2(g);
  const auto up = apply_at(g.root);
  CHECK(up.outcome == "deployed");
  CHECK(up.generation == 2);
  CHECK(has_change(up, "replace", kModDir + "mod.usda"));
  CHECK(has_change(up, "add", kModDir + "textures/b.dds"));
  CHECK(has_change(up, "remove", kModDir + "a.dds"));
  CHECK(g.read(kModDir + "mod.usda") == "#usda v2\n");
  CHECK(!g.has(kModDir + "a.dds"));
  const auto j2 = g.journal();
  REQUIRE(j2.previous.has_value());
  CHECK(j2.previous->number == 1);
  CHECK(j2.previous_backup == "native-loader/backup/2");
  CHECK(g.read("native-loader/backup/2/" + kModDir + "mod.usda") == "#usda v1\n");
  CHECK(g.has("native-loader/packages/test-runtime/1.0.0_1/runtime/d3d9.dll"));  // kept for rollback
  CHECK(g.read("native-loader/packages/test-runtime/1.1.0_2/runtime/d3d9.dll") == "MZ-two");

  const auto back = nl::deploy::rollback(g.root);
  CHECK(back.outcome == "rolled-back");
  CHECK(back.generation == 3);
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");
  CHECK(g.read(kModDir + "a.dds") == "A");
  CHECK(!g.has(kModDir + "textures/b.dds"));
  const auto j3 = g.journal();
  CHECK(j3.current->packages[0].payload == "native-loader/packages/test-runtime/1.0.0_1");
  CHECK(j3.hold && j3.hold->size() == 2);

  nl::fs::Counting counting(nl::fs::win32());
  const auto held = apply_at(g.root, &counting);  // the archives are still version 2
  CHECK(held.outcome == "held");
  CHECK(counting.operations() == 0);
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");

  const auto forth = nl::deploy::rollback(g.root);  // rolling back twice returns
  CHECK(forth.outcome == "rolled-back");
  CHECK(g.read(kModDir + "mod.usda") == "#usda v2\n");
  CHECK(g.read(kModDir + "textures/b.dds") == "B");
  CHECK(apply_at(g.root).outcome == "unchanged");

  // A third version retires the oldest generation: its payload folder and backups are deleted.
  g.add("mods.gma", mods("1.2.0", {{kMod + "mod.usda", "#usda v3\n"}}));
  const auto v3 = apply_at(g.root);
  CHECK(v3.outcome == "deployed");
  CHECK(!g.has("native-loader/packages/test-runtime/1.0.0_1"));
  CHECK(g.has("native-loader/packages/test-runtime/1.1.0_2/runtime/d3d9.dll"));
  CHECK(!g.has("native-loader/backup/2"));
  CHECK(!g.has("native-loader/backup/3"));
  CHECK(!g.has("native-loader/backup/4"));
  CHECK(g.read("native-loader/backup/5/" + kModDir + "mod.usda") == "#usda v2\n");
  CHECK(!g.has(kModDir + "textures"));
  const auto j5 = g.journal();
  CHECK(j5.retired.empty());
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("deploy: an update whose payload did not change keeps its payload folder (ADR 0312)") {
  Game g("deploy_same_payload");
  g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}}));
  g.allow({"garrysmod/addons/runtime.gma", "garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");

  // A new version of both packages; the runtime's payload is byte for byte the same.
  g.add("runtime.gma", runtime_payload("1.0.1", kPayload));
  g.add("mods.gma", mods("1.0.1", {{kMod + "mod.usda", "#usda v2\n"}}));
  std::uint64_t created = 0;
  nl::fs::Counting counting(nl::fs::win32(), [&](std::uint64_t, std::string_view what) {
    if (what == "create_file") ++created;
  });
  const auto up = apply_at(g.root, &counting);
  CHECK(up.outcome == "deployed");
  CHECK(up.generation == 2);
  CHECK(!has_action(up, "payload"));  // nothing unpacked for the runtime
  CHECK(has_change(up, "replace", kModDir + "mod.usda"));
  CHECK(created == 4);  // root copy, directory-claim receipt, intent and commit
  auto j = g.journal();
  CHECK(package_in(*j.current, "test-runtime").version == "1.0.1");
  CHECK(package_in(*j.current, "test-runtime").payload == kRuntimeDir + "1.0.0_1");
  CHECK(package_in(*j.previous, "test-runtime").payload == kRuntimeDir + "1.0.0_1");
  CHECK(!g.has(kRuntimeDir + "1.0.1_2"));
  CHECK(g.read(kRuntimeDir + "1.0.0_1/runtime/d3d9.dll") == "MZ-one");
  CHECK(nl::deploy::status(g.root, true).drift.empty());
  CHECK(apply_at(g.root).outcome == "unchanged");

  // Rollback returns to 1.0.0, which uses the same folder; rolling back again returns to 1.0.1.
  CHECK(nl::deploy::rollback(g.root).outcome == "rolled-back");
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");
  CHECK(package_in(*g.journal().current, "test-runtime").version == "1.0.0");
  CHECK(nl::deploy::rollback(g.root).outcome == "rolled-back");
  CHECK(package_in(*g.journal().current, "test-runtime").version == "1.0.1");

  // A payload that changed gets a folder of its own; the shared one stays as the rollback target's.
  Files changed = kPayload;
  changed["runtime/d3d9.dll"] = "MZ-two";
  g.add("runtime.gma", runtime_payload("1.1.0", changed));
  const auto v3 = apply_at(g.root);
  CHECK(v3.outcome == "deployed");
  CHECK(has_change(v3, "payload", kRuntimeDir + "1.1.0_5"));
  j = g.journal();
  CHECK(package_in(*j.previous, "test-runtime").payload == kRuntimeDir + "1.0.0_1");
  CHECK(g.read(kRuntimeDir + "1.0.0_1/runtime/d3d9.dll") == "MZ-one");
  CHECK(g.read(kRuntimeDir + "1.1.0_5/runtime/d3d9.dll") == "MZ-two");
  CHECK(nl::deploy::status(g.root, true).drift.empty());

  // And once no generation refers to the shared folder, it goes like any other.
  g.add("mods.gma", mods("1.0.2", {{kMod + "mod.usda", "#usda v3\n"}}));
  CHECK(apply_at(g.root).outcome == "deployed");
  CHECK(!g.has(kRuntimeDir + "1.0.0_1"));
  CHECK(g.journal().retired.empty());
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("deploy: an update links the payload files that did not change and unpacks only the rest (ADR 0312)") {
  Game g("deploy_linked_payload");
  g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
  g.allow({"garrysmod/addons/runtime.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");

  Files two = kPayload;
  two["runtime/d3d9.dll"] = "MZ-two";
  two["runtime/new.dll"] = "NEW";
  g.add("runtime.gma", runtime_payload("1.1.0", two));
  const auto up = apply_at(g.root);
  CHECK(up.outcome == "deployed");
  CHECK(has_change(up, "payload", kRuntimeDir + "1.1.0_2"));
  const sfs::path one = g.root / "native-loader" / "packages" / "test-runtime" / "1.0.0_1";
  const sfs::path second = g.root / "native-loader" / "packages" / "test-runtime" / "1.1.0_2";
  CHECK(same_file(one / "runtime" / "dlss.dll", second / "runtime" / "dlss.dll"));
  CHECK(same_file(one / "runtime" / "nrd.dll", second / "runtime" / "nrd.dll"));
  CHECK(same_file(one / "config" / "rtx.conf", second / "config" / "rtx.conf"));
  CHECK(!same_file(one / "runtime" / "d3d9.dll", second / "runtime" / "d3d9.dll"));
  CHECK(g.read(kRuntimeDir + "1.1.0_2/runtime/d3d9.dll") == "MZ-two");
  CHECK(g.read(kRuntimeDir + "1.1.0_2/runtime/new.dll") == "NEW");
  CHECK(g.read(kRuntimeDir + "1.0.0_1/runtime/d3d9.dll") == "MZ-one");  // the rollback target as it was
  CHECK(nl::deploy::status(g.root, true).drift.empty());
  CHECK(apply_at(g.root).outcome == "unchanged");

  CHECK(nl::deploy::rollback(g.root).outcome == "rolled-back");
  CHECK(package_in(*g.journal().current, "test-runtime").payload == kRuntimeDir + "1.0.0_1");
  CHECK(nl::deploy::status(g.root, true).drift.empty());
  CHECK(nl::deploy::rollback(g.root).outcome == "rolled-back");

  // A third version retires 1.0.0's folder: its names go, the files linked into later folders stay.
  Files three = two;
  three["runtime/nrd.dll"] = "NRD-3";
  g.add("runtime.gma", runtime_payload("1.2.0", three));
  CHECK(apply_at(g.root).outcome == "deployed");
  CHECK(!g.has(kRuntimeDir + "1.0.0_1"));
  const sfs::path third = g.root / "native-loader" / "packages" / "test-runtime" / "1.2.0_5";
  CHECK(same_file(second / "runtime" / "dlss.dll", third / "runtime" / "dlss.dll"));
  CHECK(g.read(kRuntimeDir + "1.1.0_2/runtime/dlss.dll") == "DLSS");
  CHECK(g.read(kRuntimeDir + "1.2.0_5/runtime/nrd.dll") == "NRD-3");
  CHECK(g.read(kRuntimeDir + "1.1.0_2/runtime/nrd.dll") == "NRD");
  CHECK(g.journal().retired.empty());
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("deploy: on a volume without hard links the payload is unpacked as before (ADR 0312)") {
  Game g("deploy_no_links");
  g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
  g.allow({"garrysmod/addons/runtime.gma"});
  NoLinks disk;
  disk.creates_before_error = true;  // an ambiguous filesystem result must leave the extraction destination free
  REQUIRE(apply_at(g.root, &disk).outcome == "deployed");
  Files two = kPayload;
  two["runtime/d3d9.dll"] = "MZ-two";
  g.add("runtime.gma", runtime_payload("1.1.0", two));
  const auto up = apply_at(g.root, &disk);
  CHECK(up.outcome == "deployed");
  CHECK(has_change(up, "payload", kRuntimeDir + "1.1.0_2"));
  CHECK(!same_file(g.root / "native-loader/packages/test-runtime/1.0.0_1/runtime/dlss.dll",
                   g.root / "native-loader/packages/test-runtime/1.1.0_2/runtime/dlss.dll"));
  CHECK(g.read(kRuntimeDir + "1.1.0_2/runtime/dlss.dll") == "DLSS");
  CHECK(g.read(kRuntimeDir + "1.1.0_2/runtime/d3d9.dll") == "MZ-two");
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("deploy: a payload file changed through another of its names is found (payload checks ask Windows, ADR 0312)") {
  // The folders of two versions share a linked file. Changed through the older folder's name, it is
  // changed in the current one too; NTFS may still list the current name with its old size and time,
  // so the payload is checked file by file, and a fresh copy goes into a new folder.
  Game g("deploy_link_changed");
  g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
  g.allow({"garrysmod/addons/runtime.gma"});
  REQUIRE(apply_at(g.root).ok());
  Files two = kPayload;
  two["runtime/d3d9.dll"] = "MZ-two";
  g.add("runtime.gma", runtime_payload("1.1.0", two));
  REQUIRE(apply_at(g.root).outcome == "deployed");
  const sfs::path shared = g.root / "native-loader/packages/test-runtime/1.0.0_1/runtime/dlss.dll";
  REQUIRE(same_file(shared, g.root / "native-loader/packages/test-runtime/1.1.0_2/runtime/dlss.dll"));
  std::ofstream(shared, std::ios::binary | std::ios::app) << "-swapped";
  const auto repair = apply_at(g.root);
  CHECK(repair.outcome == "deployed");
  CHECK(has_change(repair, "payload", kRuntimeDir + "1.1.0_3"));
  CHECK(g.read(kRuntimeDir + "1.1.0_3/runtime/dlss.dll") == "DLSS");
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("deploy: refused links are charged as extraction, and unknown volume information uses extraction") {
  for (const DWORD code : {ERROR_NOT_SAME_DEVICE, ERROR_NOT_SUPPORTED, ERROR_TOO_MANY_LINKS, ERROR_ACCESS_DENIED}) {
    Game g("deploy_link_space");
    g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
    g.allow({"garrysmod/addons/runtime.gma"});
    REQUIRE(apply_at(g.root).outcome == "deployed");
    Files next = kPayload;
    next["runtime/d3d9.dll"] = "MZ-new";
    g.add("runtime.gma", runtime_payload("1.0.1", next));
    NoLinks disk;
    disk.error = code;
    // Only the changed DLL would fit above the reserve. Once the link fails the rest must fit too.
    disk.free_space->available = (64ull << 20) + next["runtime/d3d9.dll"].size();
    const auto full = apply_at(g.root, &disk);
    const auto attempts = disk.attempts;
    CHECK(attempts == (code == ERROR_NOT_SUPPORTED ? 1u : 3u));
    CHECK(full.outcome == "failed" && full.error.find("free disk space") != std::string::npos);
    CHECK(mentions(full.notes, "sharing unavailable"));
    CHECK(g.journal().current->number == 1);
    disk.free_space.reset();
    const auto extracted = apply_at(g.root, &disk);
    REQUIRE(extracted.outcome == "deployed");
    CHECK(mentions(extracted.notes, "volume space information unavailable"));
    CHECK(disk.attempts == attempts);  // unavailable volume information disabled linking
    CHECK(!same_file(g.root / (kRuntimeDir + "1.0.0_1/runtime/dlss.dll"),
                     g.root / (kRuntimeDir + "1.0.1_2/runtime/dlss.dll")));
  }
}

TEST_CASE("deploy: a root edit through another name during staging is rechecked before its backup move") {
  // A program already holds the file open for writing when the deployer looks at it, so the deployer
  // cannot hold it closed to writers (ADR 0392): it reads the file, and reads it again before the move.
  Game g("deploy_late_link_edit");
  version_1(g);
  REQUIRE(apply_at(g.root).outcome == "deployed");
  version_2(g);
  const std::string mod = kModDir + "mod.usda";
  const auto alias = g.dir / "writer.usda";
  sfs::create_hard_link(g.root / mod, alias);
  const HANDLE writer = CreateFileW(alias.c_str(), GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                    nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  REQUIRE(writer != INVALID_HANDLE_VALUE);
  FILETIME original_time{};
  REQUIRE(GetFileTime(writer, nullptr, nullptr, &original_time));
  bool edited = false;
  nl::fs::Counting disk(g_fast, [&](std::uint64_t, std::string_view op) {
    if (op == "create_file" && !edited) {
      edited = true;  // the planning pass has already selected this file for replacement
      const std::string bytes(g.read(mod).size(), 'X');
      DWORD written = 0;
      REQUIRE(WriteFile(writer, bytes.data(), static_cast<DWORD>(bytes.size()), &written, nullptr));
      REQUIRE(SetFileTime(writer, nullptr, nullptr, &original_time));
      CloseHandle(writer);
    }
  });
  const auto late = apply_at(g.root, &disk);
  CHECK(edited && late.outcome == "failed" && late.error.find(mod) != std::string::npos);
  CHECK(g.journal().current->number == 1 && !g.journal().pending);
  CHECK(g.read(mod).starts_with("X"));
  // The edit kept the file's size and its time, so the next update takes it for the loader's file, as
  // every start does (ADR 0392): it goes to the rollback copy, and its bytes are kept there. Deleting
  // that copy later reads it first and keeps it.
  const auto update = apply_at(g.root);
  CHECK(update.outcome == "deployed" && has_change(update, "replace", mod));
  CHECK(g.read(mod) == "#usda v2\n");
  const auto j = g.journal();
  CHECK(nl::fs::read_file(nl::fs::join(g.root, j.previous_backup + "/" + mod), 1 << 20).starts_with("X"));
}

TEST_CASE("deploy: a root file replaced by an update is held closed to writers until it moves (ADR 0392)") {
  Game g("deploy_held_replace");
  version_1(g);
  REQUIRE(apply_at(g.root).outcome == "deployed");
  version_2(g);
  const std::string mod = kModDir + "mod.usda";
  const auto alias = g.dir / "writer.usda";
  sfs::create_hard_link(g.root / mod, alias);
  bool tried = false, refused = false;
  nl::fs::Counting disk(g_fast, [&](std::uint64_t, std::string_view op) {
    if (op == "create_file" && !tried) {
      tried = true;  // the file is checked by size and time and held; a writer through another name is refused
      const HANDLE writer = CreateFileW(alias.c_str(), GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                        nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
      refused = writer == INVALID_HANDLE_VALUE && GetLastError() == ERROR_SHARING_VIOLATION;
      if (writer != INVALID_HANDLE_VALUE) CloseHandle(writer);
    }
  });
  const auto update = apply_at(g.root, &disk);
  CHECK(tried && refused);
  CHECK(update.outcome == "deployed" && has_change(update, "replace", mod));
  CHECK(g.read(mod) == "#usda v2\n");
  CHECK(nl::fs::read_file(nl::fs::join(g.root, "native-loader/backup/2/" + mod), 1 << 20) == "#usda v1\n");
}

TEST_CASE("review: verified deletion and backup rename do not take the new occupant of a name") {
  for (const bool deleting : {true, false}) {
    Game g("review_verified_handle");
    const auto mod = g.root / (kModDir + "mod.usda");
    g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "first"}}));
    g.allow({"garrysmod/addons/mods.gma"});
    REQUIRE(apply_at(g.root).ok());
    g.add("mods.gma", mods("2.0.0", {{kMod + "mod.usda", "second"}}));
    ObservedDisk disk;
    bool swapped = false;
    const auto at_boundary = [&](const sfs::path& path) {
      const auto expected = deleting ? mod : g.root / "native-loader/backup/2" / (kModDir + "mod.usda");
      if (swapped || path != expected) return;
      sfs::rename(mod, g.dir / "verified");
      write_file(mod, "player replacement");
      swapped = true;
    };
    if (deleting) disk.before_erase = at_boundary;
    else disk.before_place = at_boundary;
    if (deleting) nl::deploy::uninstall(g.root, with(&disk)); else apply_at(g.root, &disk);
    CHECK(swapped);
    CHECK(sfs::exists(mod) && g.read(kModDir + "mod.usda") == "player replacement");
  }
}

TEST_CASE("review: failed or interrupted directory claim leaves the competing directory unowned") {
  for (bool crash : {false, true}) {
    Game g("review_directory_claim");
    g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
    g.allow({"garrysmod/addons/runtime.gma"});
    const auto folder = g.root / (kRuntimeDir + "1.0.0_1");
    bool injected = false;
    ObservedDisk disk;
    struct Cut {};
    disk.before_place = [&](const sfs::path& to) {
      if (injected || to != folder) return;
      write_file(folder / "runtime/d3d9.dll", kPayload.at("runtime/d3d9.dll"));
      sfs::create_directories(folder / "config");  // even an empty foreign directory is not claimed
      injected = true;
      if (crash) throw Cut{};
    };
    try { CHECK(!apply_at(g.root, &disk).ok()); } catch (const Cut&) { CHECK(crash); }
    REQUIRE(injected);
    REQUIRE(nl::deploy::recover(g.root, with(nullptr)).ok());
    CHECK(sfs::exists(folder / "runtime/d3d9.dll") && sfs::is_directory(folder / "config"));
    const auto j = g.journal();
    CHECK(!j.current && !j.pending && j.retired.empty());
    CHECK(std::none_of(j.dirs.begin(), j.dirs.end(), [&](const auto& dir) {
      return dir.starts_with(kRuntimeDir + "1.0.0_1");
    }));
  }
}

TEST_CASE("review: a durability failure after rename undoes that completed step") {
  Game g("review_rename_barrier");
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "old"}}));
  g.allow({"garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).ok());
  g.add("mods.gma", mods("2.0.0", {{kMod + "mod.usda", "new"}}));
  ObservedDisk disk;
  bool injected = false;
  disk.after_place = [&](const sfs::path& to) {
    if (!injected && to == g.root / (kModDir + "mod.usda")) {
      injected = true;
      throw nl::fs::Changed("test directory flush failed after rename", ERROR_WRITE_FAULT);
    }
  };
  CHECK(!apply_at(g.root, &disk).ok());
  CHECK(injected && g.read(kModDir + "mod.usda") == "old");
  CHECK(!g.journal().pending && g.journal().current->number == 1);

  ObservedDisk fence;
  fence.fail_publication = true;
  CHECK(!apply_at(g.root, &fence).ok());
  CHECK(fence.reached_publication && g.read(kModDir + "mod.usda") == "old");
  CHECK(!g.journal().pending && g.journal().current->number == 1);
}

TEST_CASE("review: failed repair of same-time private damage vetoes startup until verified repair") {
  Game g("review_damaged_startup");
  g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
  g.allow({"garrysmod/addons/runtime.gma"});
  REQUIRE(apply_at(g.root).ok());
  const auto file = g.root / (kRuntimeDir + "1.0.0_1/runtime/d3d9.dll");
  const auto time = sfs::last_write_time(file);
  write_file(file, "MZ-bad");
  sfs::last_write_time(file, time);
  g.add("runtime.gma", runtime_payload("1.1.0", kPayload));
  NoLinks full;
  full.free_space->available = 0;
  const auto failed = apply_at(g.root, &full);
  REQUIRE(!failed.ok());
  const auto decision = nl::startup::after_deployment(failed, false);
  CHECK(!decision.may_activate && decision.reason.find("runtime/d3d9.dll") != std::string::npos);
  const auto pending = nl::startup::after_deployment(failed, true);
  CHECK(!pending.may_activate && pending.reason.find("runtime/d3d9.dll") != std::string::npos);
  REQUIRE(g.journal().current->number == 1);
  const auto repaired = nl::startup::prepare(g.root, GetCurrentProcessId());
  CHECK(repaired.may_activate && repaired.deployment.outcome == "deployed");
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("review: an unavailable file identity requires independent extraction") {
  Game g("review_missing_identity");
  g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
  g.allow({"garrysmod/addons/runtime.gma"});
  REQUIRE(apply_at(g.root).ok());
  g.add("runtime.gma", runtime_payload("2.0.0", kPayload));
  NoLinks unknown;
  unknown.identities = false;
  const auto result = apply_at(g.root, &unknown);
  REQUIRE(result.outcome == "deployed");
  CHECK(!unknown.attempts && mentions(result.notes, "cannot be shared"));
  CHECK(!same_file(g.root / (kRuntimeDir + "1.0.0_1/runtime/dlss.dll"),
                   g.root / (kRuntimeDir + "2.0.0_2/runtime/dlss.dll")));
}

TEST_CASE("review: a surviving staging name does not block the next update or change other names' attributes") {
  Game g("review_staging_residue");
  g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
  g.allow({"garrysmod/addons/runtime.gma"});
  const auto stale = g.root / "native-loader/staging/1/0/payload/runtime/d3d9.dll";
  write_file(stale, "busy disposable bytes");
  HANDLE busy = CreateFileW(stale.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
  REQUIRE(busy != INVALID_HANDLE_VALUE);
  const auto report = apply_at(g.root);
  CloseHandle(busy);
  REQUIRE(report.outcome == "deployed");
  CHECK(mentions(report.notes, "fresh staging"));
  REQUIRE(nl::deploy::recover(g.root, with(nullptr)).ok());
  const auto source = g.root / (package_in(*g.journal().current, "test-runtime").payload + "/config/rtx.conf");
  sfs::create_directories(stale.parent_path());
  sfs::create_hard_link(source, stale);
  REQUIRE(SetFileAttributesW(source.c_str(), FILE_ATTRIBUTE_READONLY));
  const auto clean = nl::deploy::recover(g.root, with(nullptr));
  CHECK(clean.ok() && !sfs::exists(stale));
  CHECK((GetFileAttributesW(source.c_str()) & FILE_ATTRIBUTE_READONLY) != 0);
  CHECK(SetFileAttributesW(source.c_str(), FILE_ATTRIBUTE_NORMAL));
}

TEST_CASE("review: an unreadable final private inventory cannot commit") {
  Game g("review_final_inventory");
  version_1(g);
  REQUIRE(apply_at(g.root).ok());
  version_2(g);
  const auto folder = g.root / (kRuntimeDir + "1.1.0_2/runtime");
  HANDLE block = INVALID_HANDLE_VALUE;
  ObservedDisk disk;
  disk.after_place = [&](const sfs::path& to) {
    if (to != g.root / (kModDir + "mod.usda") || block != INVALID_HANDLE_VALUE) return;
    write_file(folder / "extra.dll", "unlisted");
    block = CreateFileW(folder.c_str(), FILE_LIST_DIRECTORY, FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING,
                        FILE_FLAG_BACKUP_SEMANTICS, nullptr);
    REQUIRE(block != INVALID_HANDLE_VALUE);
    CHECK_THROWS_AS(nl::fs::visit(folder, [](const auto&) { return true; }), nl::fs::Error);
    CHECK(nl::fs::stat(folder / "d3d9.dll").exists);
  };
  const auto failed = apply_at(g.root, &disk);
  REQUIRE(block != INVALID_HANDLE_VALUE);
  CloseHandle(block);
  CHECK(!failed.ok() && failed.error.find("Cannot verify private directory " + kRuntimeDir + "1.1.0_2/runtime") != std::string::npos);
  REQUIRE(nl::deploy::recover(g.root, with(nullptr)).ok());
  CHECK(g.journal().current->number == 1);
  CHECK(sfs::exists(folder / "extra.dll"));
}

TEST_CASE("review: a staged private link is protected across a broken package replan and commit") {
  Game g("review_replan_link");
  g.add("a.gma", runtime_payload("1.0.0", kPayload));
  g.allow({"garrysmod/addons/a.gma"});
  REQUIRE(apply_at(g.root).ok());
  Files two = kPayload;
  two["runtime/d3d9.dll"] = "MZ-new";
  g.add("a.gma", runtime_payload("2.0.0", two));
  const auto bad = mods("1.0.0", {{kMod + "bad.dds", "normal"}});
  nl::test::FixtureArchive archive;
  archive.files = {{"native/manifest.json", manifest_of(bad)}, {kMod + "bad.dds", "broken"}};
  write_file(g.root / "garrysmod/addons/b.gma", nl::test::build_gma(archive));
  Pkg tail{"tail", "1.0.0", "[\"root-files\"]", ", \"root_files\":[{\"path\":\"rtx-remix/mods/tail\"}]",
           {{"native/root/rtx-remix/mods/tail/end.dds", "last"}}};
  g.add("z.gma", tail);
  g.allow({"garrysmod/addons/a.gma", "garrysmod/addons/b.gma", "garrysmod/addons/z.gma"});
  const auto shared = g.root / (kRuntimeDir + "2.0.0_2/runtime/dlss.dll");
  ObservedDisk disk;
  bool tried = false, denied = false;
  disk.before_place = [&](const sfs::path& path) {
    if (path != g.root / "rtx-remix/mods/tail/end.dds") return;
    tried = true;
    const auto h = CreateFileW(shared.c_str(), GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                               nullptr, OPEN_EXISTING, 0, nullptr);
    denied = h == INVALID_HANDLE_VALUE && GetLastError() == ERROR_SHARING_VIOLATION;
    if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
  };
  const auto result = apply_at(g.root, &disk);
  CHECK(result.outcome == "deployed" && !result.skipped.empty());
  CHECK(tried && denied);
  CHECK(same_file(shared, g.root / (kRuntimeDir + "1.0.0_1/runtime/dlss.dll")));
}

TEST_CASE("deploy: root and private files with identical content remain independent") {
  Game g("deploy_root_copy");
  g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
  g.add("mods.gma", mods("1.0.0", {{kMod + "data.dds", "DLSS"}}));
  g.allow({"garrysmod/addons/runtime.gma", "garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");
  Files next = kPayload;
  next["runtime/d3d9.dll"] = "changed";
  g.add("runtime.gma", runtime_payload("2.0.0", next));
  g.add("mods.gma", mods("2.0.0", {{kMod + "data.dds", "NRD"}, {kMod + "another.dds", "DLSS"}}));
  REQUIRE(apply_at(g.root).outcome == "deployed");
  const auto data = g.root / (kModDir + "another.dds");
  CHECK(!same_file(data, g.root / (kRuntimeDir + "2.0.0_2/runtime/dlss.dll")));
  CHECK(!same_file(data, g.root / ("native-loader/backup/2/" + kModDir + "data.dds")));
}

TEST_CASE("deploy: a private file open for writing or reached through a junction is extracted") {
  Game g("deploy_payload_writer");
  g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
  g.allow({"garrysmod/addons/runtime.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");
  const auto one = g.root / (kRuntimeDir + "1.0.0_1");
  const auto old_file = one / "runtime/dlss.dll";
  const HANDLE writer = CreateFileW(nl::fs::long_path(old_file).c_str(), GENERIC_WRITE,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr);
  REQUIRE(writer != INVALID_HANDLE_VALUE);
  g.add("runtime.gma", runtime_payload("1.1.0", kPayload));
  const auto up = apply_at(g.root);
  CloseHandle(writer);
  REQUIRE(up.outcome == "deployed");
  const auto second = g.root / (kRuntimeDir + "1.1.0_2");
  CHECK(!same_file(old_file, second / "runtime/dlss.dll"));
  // Replace both candidates' config directories with junctions to identically sized contents.
  const auto outside = g.dir / "outside";
  sfs::create_directory(outside);
  sfs::copy_file(one / "config/rtx.conf", outside / "rtx.conf");
  for (const auto& folder : {one, second}) {
    sfs::remove_all(folder / "config");
    REQUIRE(junction_at(folder / "config", outside));
  }
  g.add("runtime.gma", runtime_payload("1.2.0", kPayload));
  REQUIRE(apply_at(g.root).outcome == "deployed");
  CHECK(!same_file(outside / "rtx.conf", g.root / (kRuntimeDir + "1.2.0_3/config/rtx.conf")));
  CHECK(nl::deploy::rollback(g.root, with(nullptr)).outcome == "refused");
}

TEST_CASE("deploy: a folder that cannot be enumerated uses direct queries and logs the fallback once") {
  Game g("deploy_listing_fallback");
  g.add("mods.gma", mods("1.0.0", {{kMod + "a.dds", "A"}, {kMod + "b.dds", "B"}}));
  g.allow({"garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");
  const auto folder = g.root / "rtx-remix/mods/test_mod";
  const HANDLE held = CreateFileW(nl::fs::long_path(folder).c_str(), FILE_LIST_DIRECTORY, 0, nullptr,
                                   OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  REQUIRE(held != INVALID_HANDLE_VALUE);
  const auto report = apply_at(g.root);
  CloseHandle(held);
  CHECK(report.outcome == "unchanged" && report.operations == 0);
  CHECK(std::count_if(report.notes.begin(), report.notes.end(), [](const std::string& note) {
    return note.find("using direct filesystem queries") != std::string::npos;
  }) == 1);
}

TEST_CASE("deploy: unchanged startup parses once and the locked read rejects a new invalid journal") {
  Game g("deploy_locked_journal");
  version_1(g);
  REQUIRE(apply_at(g.root).outcome == "deployed");
  nl::journal::KeepParsed reads;
  const auto result = nl::startup::prepare(g.root, GetCurrentProcessId());
  REQUIRE(result.deployment.outcome == "unchanged");
  CHECK(reads.parses() == 1);
  const auto path = g.root / "native-loader/state.json";
  const auto time = sfs::last_write_time(path);
  auto bytes = g.read("native-loader/state.json");
  bytes[0] = '!';
  write_file(path, bytes);
  sfs::last_write_time(path, time);
  CHECK_THROWS_AS(apply_at(g.root), nl::journal::Error);
  CHECK(g.read("native-loader/state.json") == bytes);
  CHECK(reads.parses() == 2);
}

TEST_CASE("deploy: extraction after a refused link still checks archived size, CRC and manifest SHA-256") {
  for (const std::string defect : {"size", "CRC", "SHA"}) {
    Game g("deploy_fallback_integrity");
    g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
    g.allow({"garrysmod/addons/runtime.gma"});
    REQUIRE(apply_at(g.root).outcome == "deployed");
    Files two = kPayload;
    two["runtime/d3d9.dll"] = "MZ-new";
    const Pkg pkg = runtime_payload("2.0.0", two);
    nl::test::FixtureArchive archive;
    archive.files.push_back({"native/manifest.json", manifest_of(pkg)});
    for (const auto& [path, bytes] : pkg.files) {
      nl::test::FixtureFile file{path, bytes};
      if (path.ends_with("dlss.dll")) {
        if (defect == "CRC") file.crc = 1234567;
        if (defect == "SHA") file.data = "oops";
      }
      archive.files.push_back(file);
    }
    write_file(g.root / "garrysmod/addons/runtime.gma", nl::test::build_gma(archive));
    NoLinks disk;
    const auto config = nl::config::load(g.root);
    const auto env = nl::discovery::environment_for(g.root, g.root / "no-steam");
    auto items = nl::planner::consider(nl::discovery::discover(config, env));
    REQUIRE(items.size() == 1 && items.front().package);
    if (defect == "size") {
      auto contents = std::make_unique<ShortStream>(g.root / "garrysmod/addons/runtime.gma");
      items.front().package = std::make_shared<nl::package::Package>(nl::package::load(std::move(contents)));
    }
    const auto result = nl::deploy::apply(g.root, std::move(items), config, *nl::manifest::parse_version(nl::version()), with(&disk));
    CHECK(disk.attempts > 0);
    if (defect == "size") CHECK(skipped_because(result, "dlss.dll is smaller than its manifest says"));
    CHECK(!result.skipped.empty());
    CHECK(!g.has(kRuntimeDir + "2.0.0_2"));
    CHECK(nl::deploy::status(g.root, true).drift.empty());
  }
}

TEST_CASE("deploy: status and apply give the per-file verdicts from folder listings (ADR 0312)") {
  // Size changed, time changed with the same content, content changed with the same size, deleted,
  // a folder or a junction in a file's place: status() (from listings) reports what the per-file rule
  // of loader 0.16.0 (fs::stat of every file) reports, with and without hashes.
  Game g("deploy_listing_verdicts");
  Files files;
  for (int i = 0; i < 30; ++i) files[kMod + "textures/t" + std::to_string(i) + ".dds"] = "texture " + std::to_string(i);
  g.add("mods.gma", mods("1.0.0", files));
  g.allow({"garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");
  const auto at = [&](int i) { return nl::fs::join(g.root, kModDir + "textures/t" + std::to_string(i) + ".dds"); };
  const auto set_time = [&](int i, FILETIME time) {
    const HANDLE h = CreateFileW(nl::fs::long_path(at(i)).c_str(), FILE_WRITE_ATTRIBUTES, 0, nullptr, OPEN_EXISTING, 0, nullptr);
    REQUIRE(h != INVALID_HANDLE_VALUE);
    CHECK(SetFileTime(h, nullptr, nullptr, &time));
    CloseHandle(h);
  };
  write_file(at(1), "a longer texture than it was");
  set_time(2, FILETIME{0x12345678, 0x01D00000});
  write_file(at(3), "texture X");
  // The rule without hashes sees a change of content that keeps the size only by the file's time, as loader 0.16.0's
  // did. A rewrite within one tick of the clock keeps the time the deployment gave the file (15.6 ms on GitHub's
  // runner, where this test failed once in five runs); a player's edit comes later, so t3 gets a time of its own.
  set_time(3, FILETIME{0x23456789, 0x01D00000});
  sfs::remove(at(4));
  sfs::remove(at(5));
  sfs::create_directories(at(5));
  sfs::remove(at(6));
  const bool junction = junction_at(at(6), g.dir / "elsewhere");

  const auto reference = [&](bool hashes) {
    std::vector<std::string> out;
    const nl::journal::Journal journal = g.journal();
    for (const nl::journal::File& f : journal.current->files) {
      const nl::fs::Path file = nl::fs::join(g.root, f.path);
      const nl::fs::Stat s = nl::fs::stat(file);
      bool same = s.exists && !s.directory && !s.link && s.size == f.size;
      if (same && (hashes || s.mtime != f.mtime)) same = nl::fs::hash_file(file).sha256 == f.sha256;
      if (!s.exists) out.push_back(f.path + " missing");
      else if (!same) out.push_back(f.path + " changed");
    }
    return out;
  };
  for (const bool hashes : {false, true}) {
    std::vector<std::string> got;
    for (const auto& d : nl::deploy::status(g.root, hashes).drift) got.push_back(d.path + " " + d.problem);
    CHECK(got == reference(hashes));
    CHECK(got.size() == 5u);  // t1, t3, t4, t5 and t6 (a junction, or gone): t2 has the same content
  }
  if (!junction) std::printf("  (no junction could be made: t6 is checked as missing)\n");
  // apply (a dry run) decides the same way: t1 and t3 put back, t4 added, t2 kept; t5 and t6 stop the package.
  sfs::remove_all(at(5));
  if (junction) sfs::remove(at(6));
  write_file(at(6), "texture 6");  // as placed, but written again: a new time, the same content
  const auto plan = apply_at(g.root, nullptr, true);
  CHECK(plan.outcome == "planned");
  CHECK(has_change(plan, "put-back", kModDir + "textures/t1.dds"));
  CHECK(has_change(plan, "put-back", kModDir + "textures/t3.dds"));
  CHECK(has_change(plan, "add", kModDir + "textures/t4.dds"));
  CHECK(has_change(plan, "add", kModDir + "textures/t5.dds"));
  CHECK(!has_change(plan, "put-back", kModDir + "textures/t2.dds"));
  CHECK(!has_change(plan, "put-back", kModDir + "textures/t6.dds"));
  CHECK(plan.changes.size() == 4);
  const auto fixed = apply_at(g.root);
  CHECK(fixed.outcome == "deployed");
  CHECK(nl::deploy::status(g.root, true).drift.empty());
  CHECK(apply_at(g.root).outcome == "unchanged");
}

TEST_CASE("deploy: removing every package keeps a rollback target, and that rollback is held too") {
  Game g("deploy_empty");
  version_1(g);
  REQUIRE(apply_at(g.root).ok());
  g.allow({});  // nothing allowlisted any more
  const auto emptied = apply_at(g.root);
  CHECK(emptied.outcome == "deployed");
  CHECK(emptied.packages.empty());
  CHECK(!g.has(kModDir + "mod.usda"));
  const auto back = nl::deploy::rollback(g.root);
  CHECK(back.outcome == "rolled-back");
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");
  const auto j = g.journal();
  CHECK(j.hold && j.hold->empty());  // held: the empty set it rolled back from
  CHECK(apply_at(g.root).outcome == "held");
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");
}

TEST_CASE("deploy: a package whose Workshop item was unsubscribed is deleted, with no rollback copy (ADR 0025)") {
  Game g("deploy_unsubscribed");
  const Workshop w(g);
  workshop_versions(g, w);

  // The runtime's item is unsubscribed: Steam deleted its folder and forgot it.
  unsubscribe(w, "123", {"124"});
  const auto partial = w.apply(g.root);
  CHECK(partial.outcome == "deployed");
  CHECK(mentions(partial.notes, "test-runtime 1.1.0: its Workshop item was unsubscribed"));
  CHECK(skipped_because(partial, "not subscribed"));
  CHECK(!g.has("native-loader/packages/test-runtime"));  // both versions
  CHECK(!g.has("native-loader/backup/2"));               // the older generation's copies went too
  CHECK(g.read(kModDir + "mod.usda") == "#usda v2\n");   // the other item's package is untouched
  auto j = g.journal();
  REQUIRE(j.previous.has_value());
  REQUIRE(j.previous->packages.size() == 1);
  CHECK(j.previous->packages[0].id == "test-mods");
  CHECK(std::none_of(j.previous->files.begin(), j.previous->files.end(),
                     [](const nl::journal::File& f) { return f.package == "test-runtime"; }));
  CHECK(j.retired.empty());

  // Then the other one: nothing is left, not even for a rollback.
  unsubscribe(w, "124", {});
  const auto all = w.apply(g.root);
  CHECK(all.outcome == "deployed");
  CHECK(all.packages.empty());
  CHECK(has_change(all, "remove", kModDir + "mod.usda"));
  CHECK(!g.has("rtx-remix"));
  CHECK(!g.has("native-loader/packages"));
  CHECK(!g.has("native-loader/backup"));
  j = g.journal();
  CHECK(!j.previous);
  CHECK(j.previous_backup.empty());
  CHECK(j.retired.empty());
  CHECK(j.dirs.empty());
  CHECK(nl::deploy::rollback(g.root, with(nullptr)).outcome == "refused");

  // Subscribed again: deployed afresh.
  w.record({"123"});
  write_gma(w.content / "123" / "runtime.gma", runtime("1.1.0", "MZ-two"));
  const auto again = w.apply(g.root);
  CHECK(again.outcome == "deployed");
  CHECK(g.read("native-loader/packages/test-runtime/1.1.0_5/runtime/d3d9.dll") == "MZ-two");
}

TEST_CASE("deploy: unsubscribing puts back at once what the package had taken over (ADR 0025, ADR 0035)") {
  Game g("deploy_unsubscribed_original");
  const Workshop w(g);
  write_file(g.root / "rtx-remix" / "mods" / "test_mod" / "mod.usda", "someone else's");
  write_file(g.root / "native-loader" / "config.json", R"({"schema": 1, "workshop": {"account": "off"}, "allow": {"workshop": ["124"]}})");
  w.record({"124"});
  write_gma(w.content / "124" / "mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}}));
  const auto first = w.apply(g.root);
  REQUIRE(first.outcome == "deployed");
  REQUIRE(has_change(first, "take-over", kModDir + "mod.usda"));

  unsubscribe(w, "124", {});  // no rollback copy is kept (ADR 0025), so no generation names the path
  const auto gone = w.apply(g.root);
  CHECK(gone.outcome == "deployed");
  CHECK(has_change(gone, "restore-original", kModDir + "mod.usda"));
  CHECK(g.read(kModDir + "mod.usda") == "someone else's");
  CHECK(g.journal().originals.empty());
  CHECK(!g.has("native-loader/backup"));
}

TEST_CASE("deploy: a foreign file at a target is kept and put back at uninstall; an identical one is adopted (ADR 0035)") {
  Game g("deploy_foreign");
  write_file(g.root / "rtx-remix" / "mods" / "test_mod" / "mod.usda", "someone else's");
  write_file(g.root / "garrysmod" / "lua" / "bin" / "gmcl_test_win64.dll", "MZ-module");
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}}));
  g.add("lua.gma", {"test-lua", "1.0.0", "[\"lua-binary-module\"]",
                    ", \"root_files\": [{\"path\": \"garrysmod/lua/bin/gmcl_test_win64.dll\"}]",
                    {{"native/root/garrysmod/lua/bin/gmcl_test_win64.dll", "MZ-module"}}});
  g.allow({"garrysmod/addons/mods.gma", "garrysmod/addons/lua.gma"});
  const State with_files = snapshot(g.root);
  const auto r = apply_at(g.root);
  CHECK(r.outcome == "deployed");
  CHECK(r.packages.size() == 2);
  CHECK(has_change(r, "take-over", kModDir + "mod.usda"));
  CHECK(has_change(r, "adopt", "garrysmod/lua/bin/gmcl_test_win64.dll"));
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");  // the package's copy is in place
  CHECK(g.read("native-loader/backup/originals/" + kModDir + "mod.usda") == "someone else's");
  CHECK(mentions(r.notes, "was there before the loader"));
  const auto j = g.journal();
  REQUIRE(j.originals.size() == 1);
  CHECK(j.originals[0].path == kModDir + "mod.usda");
  CHECK(j.originals[0].sha256 == nl::sha256::of("someone else's"));
  CHECK(apply_at(g.root).outcome == "unchanged");  // kept while the loader manages the path
  CHECK(g.journal().originals.size() == 1);

  const auto removed = nl::deploy::uninstall(g.root);
  CHECK(removed.outcome == "removed");
  CHECK(has_change(removed, "restore-original", kModDir + "mod.usda"));
  CHECK(g.read("garrysmod/lua/bin/gmcl_test_win64.dll") == "MZ-module");  // was there before: stays
  CHECK(g.read(kModDir + "mod.usda") == "someone else's");                // put back
  CHECK(!g.has("native-loader/state.json"));
  CHECK(!g.has("native-loader/lock"));
  CHECK(!g.has("native-loader/backup"));
  CHECK(snapshot(g.root) == with_files);  // as it was before the first deployment
}

TEST_CASE("deploy: a changed file of the loader's is put back at the next start; the change is kept (ADR 0035)") {
  Game g("deploy_edited");
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}, {kMod + "a.dds", "A"}}));
  g.allow({"garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).ok());
  write_file(g.root / "rtx-remix" / "mods" / "test_mod" / "mod.usda", "#usda mine\n");
  write_file(g.root / "rtx-remix" / "mods" / "test_mod" / "a.dds", "mine too");
  CHECK(nl::deploy::status(g.root, false).drift.size() == 2);

  // The same version: both are put back, the changed copies kept where the note says.
  const auto same = apply_at(g.root);
  CHECK(same.outcome == "deployed");
  CHECK(has_change(same, "put-back", kModDir + "mod.usda"));
  CHECK(has_change(same, "put-back", kModDir + "a.dds"));
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");
  CHECK(g.read(kModDir + "a.dds") == "A");
  const std::string edits = "native-loader/backup/edits/" + std::to_string(same.generation) + "/";
  CHECK(g.read(edits + kModDir + "mod.usda") == "#usda mine\n");
  CHECK(g.read(edits + kModDir + "a.dds") == "mine too");
  CHECK(mentions(same.notes, "the package's copy is back"));
  CHECK(nl::deploy::status(g.root, true).drift.empty());
  CHECK(g.journal().originals.empty());  // a changed copy is no original: it is not put back later

  // A new version over a changed file: the new version goes in, the change is kept too.
  write_file(g.root / "rtx-remix" / "mods" / "test_mod" / "mod.usda", "#usda mine again\n");
  g.add("mods.gma", mods("1.1.0", {{kMod + "mod.usda", "#usda v2\n"}}));
  const auto r = apply_at(g.root);
  CHECK(r.outcome == "deployed");
  CHECK(has_change(r, "put-back", kModDir + "mod.usda"));
  CHECK(has_change(r, "remove", kModDir + "a.dds"));
  CHECK(g.read(kModDir + "mod.usda") == "#usda v2\n");
  CHECK(g.read("native-loader/backup/edits/" + std::to_string(r.generation) + "/" + kModDir + "mod.usda") ==
        "#usda mine again\n");
  REQUIRE(nl::deploy::rollback(g.root).ok());  // the rollback target never claims the changed copy
  CHECK(g.read(kModDir + "a.dds") == "A");

  // Uninstall deletes the loader's files; the kept copies stay, they are the user's.
  const auto removed = nl::deploy::uninstall(g.root);
  CHECK(removed.outcome == "removed");
  CHECK(!g.has(kModDir + "mod.usda"));
  CHECK(g.read(edits + kModDir + "mod.usda") == "#usda mine\n");
  CHECK(mentions(removed.notes, "folder kept"));
}

TEST_CASE("deploy: create-only files are created once and never replaced") {
  Game g("deploy_create_only");
  write_file(g.root / "garrysmod" / "data" / "nl_seed" / "user.txt", "mine");
  const auto seed = [](const std::string& version, const std::string& text) {
    return Pkg{"test-seed", version, "[\"root-files\"]",
               ", \"root_files\": [{\"path\": \"garrysmod/data/nl_seed/test.txt\", \"policy\": \"create-only\"}, "
               "{\"path\": \"garrysmod/data/nl_seed/user.txt\", \"policy\": \"create-only\"}]",
               {{"native/root/garrysmod/data/nl_seed/test.txt", text}, {"native/root/garrysmod/data/nl_seed/user.txt", "default"}}};
  };
  g.add("seed.gma", seed("1.0.0", "v1"));
  g.allow({"garrysmod/addons/seed.gma"});
  const auto r = apply_at(g.root);
  CHECK(r.outcome == "deployed");
  CHECK(g.read("garrysmod/data/nl_seed/test.txt") == "v1");
  CHECK(g.read("garrysmod/data/nl_seed/user.txt") == "mine");
  CHECK(mentions(r.notes, "create-only"));

  g.add("seed.gma", seed("1.1.0", "v2"));
  CHECK(apply_at(g.root).outcome == "deployed");
  CHECK(g.read("garrysmod/data/nl_seed/test.txt") == "v1");  // never replaced, not even by a new version
  sfs::remove(g.root / "garrysmod" / "data" / "nl_seed" / "test.txt");
  CHECK(apply_at(g.root).outcome == "deployed");
  CHECK(g.read("garrysmod/data/nl_seed/test.txt") == "v2");  // created again once it is gone
}

TEST_CASE("deploy: a package cannot create a missing Steam file in garrysmod/cfg (R1-007)") {
  Game g("deploy_no_cfg_area");
  // config_default.cfg is a depot file; here it is missing, as after an interrupted Steam update.
  g.add("cfg.gma", Pkg{"test-cfg", "1.0.0", "[\"root-files\"]",
                       ", \"root_files\": [{\"path\": \"garrysmod/cfg/config_default.cfg\", \"policy\": \"create-only\"}]",
                       {{"native/root/garrysmod/cfg/config_default.cfg", "package bytes"}}});
  g.allow({"garrysmod/addons/cfg.gma"});
  const auto r = apply_at(g.root);
  CHECK(!sfs::exists(g.root / "garrysmod" / "cfg" / "config_default.cfg"));
  CHECK(r.changes.empty());
}

TEST_CASE("deploy: a package that fails its checks is not deployed; a lower-precedence copy takes over") {
  Game g("deploy_fallback");
  const Pkg good = runtime("1.0.0", "MZ-one");
  g.add("runtime.gma", good);
  // A development copy whose d3d9.dll has the listed size but not the listed SHA-256.
  const sfs::path dev = g.dir / "dev" / "runtime";
  write_file(dev / "native" / "manifest.json", manifest_of(good));
  write_file(dev / "native" / "payload" / "runtime" / "d3d9.dll", "MZ-bad");
  write_file(dev / "native" / "payload" / "config" / "rtx.conf", good.files.at("native/payload/config/rtx.conf"));
  g.allow({"garrysmod/addons/runtime.gma"}, {dev.generic_string()});
  const auto r = apply_at(g.root);
  CHECK(r.outcome == "deployed");
  CHECK(skipped_because(r, "does not match its SHA-256"));
  const auto j = g.journal();
  REQUIRE(j.current.has_value() && j.current->packages.size() == 1);
  CHECK(j.current->packages[0].source == "local");
  CHECK(g.read(j.current->packages[0].payload + "/runtime/d3d9.dll") == "MZ-one");
  CHECK(!g.has("native-loader/staging"));
}

TEST_CASE("deploy: junctions under the game folder are never written through") {
  Game g("deploy_junction");
  sfs::create_directories(g.dir / "elsewhere");
  sfs::create_directories(g.root / "rtx-remix");
  const std::string command = "cmd /c mklink /J \"" + (g.root / "rtx-remix" / "mods").string() + "\" \"" +
                              (g.dir / "elsewhere").string() + "\" >nul";
  if (std::system(command.c_str()) != 0) {
    std::printf("  (skipped: could not create a junction)\n");
    return;
  }
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}}));
  g.allow({"garrysmod/addons/mods.gma"});
  const auto r = apply_at(g.root);
  CHECK(skipped_because(r, "link or junction"));
  CHECK(sfs::is_empty(g.dir / "elsewhere"));
  sfs::remove(g.root / "rtx-remix" / "mods");  // the junction, not its target
}

TEST_CASE("deploy: a dry run reports the changes and makes none") {
  Game g("deploy_dry_run");
  version_1(g);
  const State before = snapshot(g.root);
  const auto r = apply_at(g.root, nullptr, true);
  CHECK(r.outcome == "planned");
  CHECK(r.operations == 0);
  CHECK(has_change(r, "add", kModDir + "mod.usda"));
  CHECK(snapshot(g.root) == before);
  CHECK(!g.has("native-loader/state.json"));
  CHECK(!g.has("native-loader/lock"));
}

TEST_CASE("deploy: refused while another deployment holds the lock, not while a program reads it, and with an invalid journal") {
  Game g("deploy_refused");
  version_1(g);
  const auto beside = [&](DWORD access, DWORD share) {
    const HANDLE lock = CreateFileW((g.root / "native-loader" / "lock").c_str(), access, share, nullptr, OPEN_ALWAYS,
                                    FILE_ATTRIBUTE_NORMAL, nullptr);
    REQUIRE(lock != INVALID_HANDLE_VALUE);
    const auto r = apply_at(g.root);
    CloseHandle(lock);
    return r;
  };
  // A loader up to 1.1.0 shares nothing, one of this version reading.
  for (const DWORD share : {DWORD{0}, DWORD{FILE_SHARE_READ}}) {
    const auto r = beside(GENERIC_READ | GENERIC_WRITE, share);
    CHECK(r.outcome == "refused");
    CHECK(r.error.find("another deployment") != std::string::npos);
  }
  // A virus scanner reads the file in the moment after the last deployment closed it.
  CHECK(beside(GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE).outcome == "deployed");
  CHECK(g.has(kModDir + "mod.usda"));
  REQUIRE(nl::deploy::uninstall(g.root).outcome == "removed");
  write_file(g.root / "native-loader" / "state.json", "{\"schema\": 1}");
  CHECK_THROWS_AS(apply_at(g.root), nl::journal::Error);
  CHECK(!g.has(kModDir + "mod.usda"));
  CHECK(nl::deploy::rollback(sfs::path(g.dir / "nowhere")).outcome == "refused");
}

TEST_CASE("deploy: uninstall returns the folder to how it was before the first deployment") {
  Game g("deploy_uninstall");
  version_1(g);
  const State before = snapshot(g.root);
  REQUIRE(apply_at(g.root).ok());
  version_2(g);
  REQUIRE(apply_at(g.root).ok());
  version_1(g);  // put the archives back as they were
  const auto r = nl::deploy::uninstall(g.root);
  CHECK(r.outcome == "removed");
  CHECK(snapshot(g.root) == before);
  CHECK(!g.has("native-loader/state.json"));
  CHECK(!g.has("native-loader/lock"));
  CHECK(nl::deploy::uninstall(g.root).outcome == "unchanged");
}

namespace {

const nl::journal::File* record_of(const nl::journal::Generation& g, const std::string& path) {
  for (const nl::journal::File& f : g.files) {
    if (f.path == path) return &f;
  }
  return nullptr;
}

const Pkg kLua = {"test-lua", "1.0.0", "[\"lua-binary-module\"]",
                  ", \"root_files\": [{\"path\": \"garrysmod/lua/bin/gmcl_test_win64.dll\"}]",
                  {{"native/root/garrysmod/lua/bin/gmcl_test_win64.dll", "MZ-module"}}};

// A runtime that also ships files into one of RTXLauncher's add-on folders, as the RTX package does.
Pkg rtx_package(const std::string& version, const Files& addon_files) {
  Pkg p = runtime(version, "new runtime " + version);
  p.kinds = "[\"remix-runtime\", \"lua-addon\"]";
  p.extra += ", \"root_files\": [{\"path\": \"garrysmod/addons/remixbinary\"}]";
  for (const auto& [path, bytes] : addon_files) p.files["native/root/" + path] = bytes;
  return p;
}

const char* const kRtxOff = R"({"schema":1,"allow":{"local":["garrysmod/addons/runtime.gma"]},"remix":{"enabled":false}})";

// Directory junctions need no special rights; mklink is the simplest way to make one.
bool junction(const sfs::path& link, const sfs::path& target) {
  const std::string command = "cmd /c mklink /J \"" + link.string() + "\" \"" + target.string() + "\" >nul";
  return std::system(command.c_str()) == 0;
}

// apply_at with a synthetic stock catalog and an explicit vanilla root (no Steam discovery).
nl::deploy::Report apply_legacy(const sfs::path& root, const nl::legacy::Catalog& catalog, const sfs::path& vanilla,
                                nl::fs::FileSystem* disk = nullptr, bool dry_run = false) {
  const nl::config::Config config = nl::config::load(root);
  const auto env = nl::discovery::environment_for(root, root / "no-steam");
  nl::deploy::Options options = with(disk, dry_run);
  options.legacy_catalog = &catalog;
  options.legacy_source = vanilla;
  return nl::deploy::apply(root, nl::planner::consider(nl::discovery::discover(config, env)), config,
                           *nl::manifest::parse_version(nl::version()), options);
}

const std::string kBackupPatches = "backup_patches_20261030_120000/";

// A former installation whose three replaced Steam files can be restored: the launcher's bytes in
// place, stock copies in its backup_patches folder, beside the file (.bak) and in `vanilla`.
void legacy_depot(const Game& g, const nl::test::legacy_fixture::Depot& depot, const sfs::path& vanilla) {
  write_file(g.root / "bin" / "win64" / "d3d9.dll", nl::test::legacy_fixture::fixture());
  write_file(g.root / "rtx.conf", "old RTX config");
  for (const auto& [path, bytes] : depot.anchors) write_file(nl::fs::join(g.root, path), bytes);
  for (const auto& [path, bytes] : depot.legacy) write_file(nl::fs::join(g.root, path), bytes);
  write_file(nl::fs::join(g.root, kBackupPatches + "bin/win64/engine.dll"), depot.stock.at("bin/win64/engine.dll"));
  write_file(nl::fs::join(g.root, "garrysmod/gamemodes/sandbox/logo.png.bak"), depot.stock.at("garrysmod/gamemodes/sandbox/logo.png"));
  write_file(nl::fs::join(vanilla, "garrysmod/html/loading.png"), depot.stock.at("garrysmod/html/loading.png"));
}

}  // namespace

TEST_CASE("deploy legacy: Steam's replaced files go back to verified stock bytes in the transaction") {
  Game g("deploy_legacy_stock");
  const auto depot = nl::test::legacy_fixture::depot();
  const sfs::path vanilla = g.dir / "vanilla";
  legacy_depot(g, depot, vanilla);
  version_1(g);
  const State before = snapshot(g.root);
  const auto dry = apply_legacy(g.root, depot.catalog, vanilla, nullptr, true);
  REQUIRE(dry.outcome == "planned");
  CHECK(snapshot(g.root) == before);
  for (const auto& [path, bytes] : depot.stock) CHECK(has_change(dry, "restore-stock", path));
  const auto r = apply_legacy(g.root, depot.catalog, vanilla);
  if (r.outcome != "deployed") std::printf("  stock: %s %s\n", r.outcome.c_str(), r.error.c_str());
  REQUIRE(r.outcome == "deployed");
  const std::string archive = "native-loader/backup/legacy/" + std::to_string(r.generation) + "/";
  for (const auto& [path, bytes] : depot.stock) {
    CHECK(has_change(r, "archive-legacy", path));
    CHECK(has_change(r, "restore-stock", path));
    CHECK(g.read(path) == bytes);
    CHECK(g.read(archive + path) == depot.legacy.at(path));
  }
  CHECK(!g.has("bin/win64/d3d9.dll"));
  CHECK(g.read(archive + "rtx.conf") == "old RTX config");
  CHECK(g.read(kBackupPatches + "bin/win64/engine.dll") == depot.stock.at("bin/win64/engine.dll"));  // recovery material stays
  const auto manifest = nl::json::parse(g.read(archive + "manifest.json"));
  std::size_t restored = 0;
  for (const auto& file : manifest.find("files")->as_array()) {
    if (const auto* sha = file.find("restored_stock_sha256")) {
      ++restored;
      CHECK(sha->as_string("sha") == nl::sha256::of(depot.stock.at(file.find("path")->as_string("path"))));
    }
  }
  CHECK(restored == depot.stock.size());
  for (const auto& [path, bytes] : depot.anchors) CHECK(g.read(path) == bytes);  // never written
  CHECK(apply_legacy(g.root, depot.catalog, vanilla).operations == 0);  // migrated once, and only once
  REQUIRE(nl::deploy::uninstall(g.root, with(nullptr)).ok());
  for (const auto& [path, bytes] : depot.stock) CHECK(g.read(path) == bytes);  // uninstall restores no legacy file
  CHECK(!g.has("bin/win64/d3d9.dll"));
}

TEST_CASE("deploy legacy: without a verified stock copy the package deploys and the old installation waits for one") {
  // RTXLauncher overwrote five Lua and image files without a backup: an in-place install has no
  // vanilla copy of them until Steam verifies the game (or nlctl gets --legacy-source).
  Game g("deploy_legacy_no_stock");
  const auto depot = nl::test::legacy_fixture::depot();
  const sfs::path vanilla = g.dir / "vanilla";
  legacy_depot(g, depot, vanilla);
  const std::string logo = "garrysmod/gamemodes/sandbox/logo.png";
  sfs::remove(nl::fs::join(g.root, logo + ".bak"));
  version_1(g);
  const auto r = apply_legacy(g.root, depot.catalog, vanilla);
  CHECK(r.outcome == "deployed");
  CHECK(mentions(r.notes, "verified vanilla copy of " + logo));
  CHECK(mentions(r.notes, "the next start tries again"));
  CHECK(r.changes.end() == std::find_if(r.changes.begin(), r.changes.end(),
                                        [](const nl::deploy::Change& c) { return c.action == "archive-legacy"; }));
  CHECK(g.read("bin/win64/d3d9.dll") == nl::test::legacy_fixture::fixture());
  for (const auto& [path, bytes] : depot.legacy) CHECK(g.read(path) == bytes);
  CHECK(g.read("native-loader/packages/test-runtime/1.0.0_1/runtime/d3d9.dll") == "MZ-one");
  write_file(nl::fs::join(g.root, logo + ".bak"), depot.stock.at(logo));  // a copy is available now
  const auto next = apply_legacy(g.root, depot.catalog, vanilla);
  CHECK(next.outcome == "deployed");
  CHECK(has_change(next, "restore-stock", logo));
  CHECK(g.read(logo) == depot.stock.at(logo));
  CHECK(!g.has("bin/win64/d3d9.dll"));
}

TEST_CASE("deploy legacy: a legacy file or stock copy changed just before its move stops the transaction") {
  // These moves keep their SHA-256 check right before the move. The hook changes a file just before
  // the second move of the run: the first is the journal's commit of the pending transaction.
  Game g("deploy_legacy_changed");
  const auto depot = nl::test::legacy_fixture::depot();
  const sfs::path vanilla = g.dir / "vanilla";
  legacy_depot(g, depot, vanilla);
  version_1(g);
  const auto changed_before_steps = [&](const sfs::path& file) {
    int moves = 0;
    nl::fs::Counting disk(g_fast, [&](std::uint64_t, std::string_view what) {
      if (what == "move" && ++moves == 2) write_file(file, "changed at the last moment");
    });
    return apply_legacy(g.root, depot.catalog, vanilla, &disk);
  };
  const auto runtime_changed = changed_before_steps(g.root / "rtx.conf");
  CHECK(runtime_changed.outcome == "failed");
  CHECK(runtime_changed.error.find("changed before its move") != std::string::npos);
  CHECK(g.read("rtx.conf") == "changed at the last moment");  // undone, and the changed file never archived
  CHECK(g.has("bin/win64/d3d9.dll"));
  CHECK(!g.has("native-loader/backup/legacy"));
  CHECK(!g.journal().pending.has_value());
  write_file(g.root / "rtx.conf", "old RTX config");
  // The staged stock copy: transaction 2 now, since the failed one used up its number.
  const auto stock_changed = changed_before_steps(nl::fs::join(g.root, "native-loader/staging/2/legacy/stock/bin/win64/engine.dll"));
  CHECK(stock_changed.outcome == "failed");
  CHECK(stock_changed.error.find("changed before its move") != std::string::npos);
  CHECK(g.read("bin/win64/engine.dll") == depot.legacy.at("bin/win64/engine.dll"));
  CHECK(!g.has("native-loader/backup/legacy"));
  // Undisturbed, the next run migrates.
  const auto r = apply_legacy(g.root, depot.catalog, vanilla);
  CHECK(r.outcome == "deployed");
  CHECK(g.read("bin/win64/engine.dll") == depot.stock.at("bin/win64/engine.dll"));
}

TEST_CASE("deploy legacy: links in the former installation stay in place and never stop the package") {
  Game g("deploy_legacy_links");
  write_file(g.root / "bin/win64/d3d9.dll", nl::test::legacy_fixture::fixture());
  const std::string addon = "garrysmod/addons/mount-hl2rtx/";
  write_file(nl::fs::join(g.root, addon + "addon.json"), "{}");
  write_file(g.dir / "hl2rtx" / "models" / "headcrab.mdl", "another game's model");
  // RTXLauncher's Mount HL2 RTX links mount-hl2rtx/models (and materials, maps) to Half-Life 2 RTX.
  if (!junction(nl::fs::join(g.root, addon + "models"), g.dir / "hl2rtx" / "models")) {
    std::printf("  (skipped: could not create a junction)\n");
    return;
  }
  g.add("runtime.gma", rtx_package("1.0.0", {{"garrysmod/addons/remixbinary/lua/new.lua", "new"}}));
  g.allow({"garrysmod/addons/runtime.gma"});
  const auto r = apply_at(g.root);
  if (r.outcome != "deployed") std::printf("  links: %s %s\n", r.outcome.c_str(), r.error.c_str());
  CHECK(r.outcome == "deployed");
  CHECK(has_change(r, "archive-legacy", "bin/win64/d3d9.dll"));
  CHECK(has_change(r, "archive-legacy", addon + "addon.json"));
  CHECK(mentions(r.notes, addon + "models"));
  CHECK(g.read("garrysmod/addons/remixbinary/lua/new.lua") == "new");
  CHECK(nl::fs::stat(nl::fs::join(g.root, addon + "models")).link);
  CHECK(nl::fs::read_file(g.dir / "hl2rtx" / "models" / "headcrab.mdl", 64) == "another game's model");
  CHECK(apply_at(g.root).operations == 0);
  sfs::remove(nl::fs::join(g.root, addon + "models"));  // the junction, not its target
}

TEST_CASE("deploy legacy: a migration that cannot be planned leaves the old installation and deploys the package") {
  Game g("deploy_legacy_unplanned");
  const auto old_runtime = nl::test::legacy_fixture::fixture();
  write_file(g.root / "bin/win64/d3d9.dll", old_runtime);
  sfs::create_directories(g.dir / "elsewhere");
  sfs::create_directories(g.root / "native-loader" / "backup");
  // The archive's folder leads elsewhere, so no archive can be planned.
  if (!junction(g.root / "native-loader" / "backup" / "legacy", g.dir / "elsewhere")) {
    std::printf("  (skipped: could not create a junction)\n");
    return;
  }
  version_1(g);
  const auto r = apply_at(g.root);
  if (r.outcome != "deployed") std::printf("  unplanned: %s %s\n", r.outcome.c_str(), r.error.c_str());
  CHECK(r.outcome == "deployed");
  CHECK(mentions(r.notes, "left as it is"));
  CHECK(g.read("bin/win64/d3d9.dll") == old_runtime);
  CHECK(g.read("native-loader/packages/test-runtime/1.0.0_1/runtime/d3d9.dll") == "MZ-one");
  CHECK(sfs::is_empty(g.dir / "elsewhere"));
  sfs::remove(g.root / "native-loader" / "backup" / "legacy");  // the junction, not its target
  const auto next = apply_at(g.root);  // the next start migrates it
  CHECK(next.outcome == "deployed");
  CHECK(has_change(next, "archive-legacy", "bin/win64/d3d9.dll"));
  CHECK(!g.has("bin/win64/d3d9.dll"));
}

TEST_CASE("deploy legacy: a junctioned game root and a linked d3d9.dll deploy, and the root still migrates") {
  Game g("deploy_legacy_linked_root");
  version_1(g);
  const sfs::path linked = g.dir / "GarrysMod";
  if (!junction(linked, g.root)) {
    std::printf("  (skipped: could not create a junction)\n");
    return;
  }
  const auto first = apply_at(linked);
  if (first.outcome != "deployed") std::printf("  linked root: %s %s\n", first.outcome.c_str(), first.error.c_str());
  CHECK(first.outcome == "deployed");
  // A d3d9.dll that is a link: never followed, not Remix, left alone.
  sfs::create_directories(g.dir / "dxvk");
  REQUIRE(junction(g.root / "bin" / "win64" / "d3d9.dll", g.dir / "dxvk"));
  version_2(g);
  const auto second = apply_at(linked);
  if (second.outcome != "deployed") std::printf("  linked d3d9: %s %s\n", second.outcome.c_str(), second.error.c_str());
  CHECK(second.outcome == "deployed");
  CHECK(nl::fs::stat(g.root / "bin" / "win64" / "d3d9.dll").link);
  sfs::remove(g.root / "bin" / "win64" / "d3d9.dll");  // the junction, not its target
  // A symbolic link where Windows allows one without elevation (Developer Mode) or the test is elevated.
  write_file(g.dir / "dxvk" / "d3d9.dll", nl::test::legacy_fixture::fixture());
  if (CreateSymbolicLinkW((g.root / "bin" / "win64" / "d3d9.dll").c_str(), (g.dir / "dxvk" / "d3d9.dll").c_str(),
                          SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE)) {
    version_1(g);
    const auto third = apply_at(linked);
    CHECK(third.outcome == "deployed");
    CHECK(!has_change(third, "archive-legacy", "bin/win64/d3d9.dll"));
    CHECK(nl::fs::stat(g.root / "bin" / "win64" / "d3d9.dll").link);
    sfs::remove(g.root / "bin" / "win64" / "d3d9.dll");
  } else {
    std::printf("  (symbolic link part skipped: Windows error %lu)\n", GetLastError());
  }
  // A real legacy runtime below the junctioned root is found and archived through it.
  write_file(g.root / "bin" / "win64" / "d3d9.dll", nl::test::legacy_fixture::fixture());
  version_2(g);
  const auto migrated = apply_at(linked);
  CHECK(migrated.outcome == "deployed");
  CHECK(has_change(migrated, "archive-legacy", "bin/win64/d3d9.dll"));
  CHECK(!g.has("bin/win64/d3d9.dll"));
  sfs::remove(linked);
}

TEST_CASE("deploy legacy: files adopted before RTX was on are archived and become the loader's") {
  // RTX off (or loader 0.7.0) adopts a legacy file that matches the package byte for byte. The
  // migration must archive it all the same: left adopted, uninstall would leave it active, and a
  // later version would take it over as an original that uninstall puts back.
  Game g("deploy_legacy_adopted");
  write_file(g.root / "bin/win64/d3d9.dll", nl::test::legacy_fixture::fixture());
  const std::string same = "garrysmod/addons/remixbinary/lua/same.lua";
  const std::string gone = "garrysmod/addons/remixbinary/lua/gone.lua";
  write_file(nl::fs::join(g.root, same), "shared implementation");
  write_file(nl::fs::join(g.root, gone), "dropped later");
  g.add("runtime.gma", rtx_package("1.0.0", {{same, "shared implementation"}, {gone, "dropped later"}}));
  write_file(g.root / "native-loader" / "config.json", kRtxOff);
  REQUIRE(apply_at(g.root).ok());
  REQUIRE(record_of(*g.journal().current, same) != nullptr);
  REQUIRE(record_of(*g.journal().current, same)->adopted);
  REQUIRE(record_of(*g.journal().current, gone)->adopted);
  // RTX on with a version that no longer has gone.lua (so it is dropped, not placed).
  g.add("runtime.gma", rtx_package("1.1.0", {{same, "shared implementation"}}));
  g.allow({"garrysmod/addons/runtime.gma"});
  const auto on = apply_at(g.root);
  if (on.outcome != "deployed") std::printf("  adopted: %s %s\n", on.outcome.c_str(), on.error.c_str());
  REQUIRE(on.outcome == "deployed");
  const std::string archive = "native-loader/backup/legacy/" + std::to_string(on.generation) + "/";
  CHECK(g.read(archive + same) == "shared implementation");
  CHECK(g.read(archive + gone) == "dropped later");
  CHECK(g.read(same) == "shared implementation");
  CHECK(!g.has(gone));
  REQUIRE(record_of(*g.journal().current, same) != nullptr);
  CHECK(!record_of(*g.journal().current, same)->adopted);
  CHECK(record_of(*g.journal().current, gone) == nullptr);
  // A later version replaces the loader's copy; nothing of the former installation is an original.
  g.add("runtime.gma", rtx_package("1.2.0", {{same, "newer implementation"}}));
  const auto newer = apply_at(g.root);
  CHECK(newer.outcome == "deployed");
  CHECK(has_change(newer, "replace", same));
  CHECK(g.journal().originals.empty());
  REQUIRE(nl::deploy::uninstall(g.root, with(nullptr)).ok());
  CHECK(!g.has(same));
  CHECK(!g.has(gone));
  CHECK(!g.has("bin/win64/d3d9.dll"));
  CHECK(g.read(archive + same) == "shared implementation");
}

TEST_CASE("deploy: a file the loader adopted and later put back itself is the loader's after a rollback") {
  Game g("deploy_adopt_rollback");
  const std::string module = "garrysmod/lua/bin/gmcl_test_win64.dll";
  write_file(g.root / "garrysmod" / "lua" / "bin" / "gmcl_test_win64.dll", "MZ-module");  // the user's own copy
  g.add("lua.gma", kLua);
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}}));
  g.allow({"garrysmod/addons/lua.gma"});
  REQUIRE(apply_at(g.root).ok());  // adopts the module
  REQUIRE(record_of(*g.journal().current, module)->adopted);
  sfs::remove(g.root / "garrysmod" / "lua" / "bin" / "gmcl_test_win64.dll");  // the user deletes it
  g.allow({"garrysmod/addons/lua.gma", "garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).ok());  // the loader places the module itself
  REQUIRE(nl::deploy::rollback(g.root).ok());
  const auto rolled_back = g.journal();
  const nl::journal::File* back = record_of(*rolled_back.current, module);
  REQUIRE(back != nullptr);
  CHECK(!back->adopted);  // the file in place is the one the loader put there
  // A later deployment drops the generation that placed it; the file must stay, as listed.
  g.add("mods.gma", mods("1.1.0", {{kMod + "mod.usda", "#usda v2\n"}}));
  REQUIRE(apply_at(g.root).outcome == "deployed");
  CHECK(g.read(module) == "MZ-module");
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("deploy: a new version takes over a file the loader adopted, which goes back at uninstall (ADR 0035)") {
  Game g("deploy_adopted_upgrade");
  const std::string module = "garrysmod/lua/bin/gmcl_test_win64.dll";
  write_file(g.root / "garrysmod" / "lua" / "bin" / "gmcl_test_win64.dll", "MZ-module");  // the user's own copy
  g.add("lua.gma", kLua);
  g.allow({"garrysmod/addons/lua.gma"});
  REQUIRE(apply_at(g.root).ok());
  REQUIRE(record_of(*g.journal().current, module)->adopted);
  Pkg newer = kLua;
  newer.version = "1.1.0";
  newer.files = {{"native/root/" + module, "MZ-module two"}};
  g.add("lua.gma", newer);
  const auto r = apply_at(g.root);
  CHECK(r.outcome == "deployed");
  CHECK(has_change(r, "take-over", module));
  CHECK(g.read(module) == "MZ-module two");
  CHECK(g.read("native-loader/backup/originals/" + module) == "MZ-module");
  CHECK(!record_of(*g.journal().current, module)->adopted);  // the loader's own copy now

  // The user changes it: the next start puts the package's copy back, and the original stays the one put back later.
  write_file(g.root / "garrysmod" / "lua" / "bin" / "gmcl_test_win64.dll", "MZ-changed");
  const auto back = apply_at(g.root);
  CHECK(has_change(back, "put-back", module));
  CHECK(g.read(module) == "MZ-module two");
  CHECK(g.journal().originals.size() == 1);

  REQUIRE(nl::deploy::uninstall(g.root).outcome == "removed");
  CHECK(g.read(module) == "MZ-module");
}

TEST_CASE("deploy: an original goes back once no generation refers to its path (ADR 0035)") {
  Game g("deploy_original_dropped");
  write_file(g.root / "rtx-remix" / "mods" / "test_mod" / "mod.usda", "someone else's");
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}, {kMod + "a.dds", "A"}}));
  g.allow({"garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");  // takes mod.usda over
  REQUIRE(g.journal().originals.size() == 1);

  // A version without the file: its copy is kept for a rollback, so the original waits.
  g.add("mods.gma", mods("1.1.0", {{kMod + "a.dds", "A2"}}));
  REQUIRE(apply_at(g.root).outcome == "deployed");
  CHECK(!g.has(kModDir + "mod.usda"));
  CHECK(g.journal().originals.size() == 1);

  // The next one leaves no generation naming it: the original goes back.
  g.add("mods.gma", mods("1.2.0", {{kMod + "a.dds", "A3"}}));
  const auto r = apply_at(g.root);
  CHECK(r.outcome == "deployed");
  CHECK(has_change(r, "restore-original", kModDir + "mod.usda"));
  CHECK(g.read(kModDir + "mod.usda") == "someone else's");
  CHECK(g.journal().originals.empty());
  CHECK(!g.has("native-loader/backup/originals"));
}

TEST_CASE("deploy: an original stays kept while another file is at its path (ADR 0035)") {
  Game g("deploy_original_blocked");
  write_file(g.root / "rtx-remix" / "mods" / "test_mod" / "mod.usda", "someone else's");
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}}));
  g.allow({"garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");  // takes it over
  write_file(g.root / "rtx-remix" / "mods" / "test_mod" / "mod.usda", "#usda mine\n");  // then the loader's copy changes
  const auto removed = nl::deploy::uninstall(g.root);
  CHECK(removed.outcome == "removed");
  CHECK(g.read(kModDir + "mod.usda") == "#usda mine\n");  // a changed file is not the loader's to delete
  CHECK(mentions(removed.notes, "put it back by hand"));
  CHECK(g.read("native-loader/backup/originals/" + kModDir + "mod.usda") == "someone else's");

  // R19 M5: the next deployment takes the path over again, with a fresh journal. The original's place
  // holds that untracked file: never overwritten, and no reason to fail, now or at any later run. So is
  // the first changed-copy place (a copy kept before the uninstall reset the transaction numbers).
  write_file(g.root / "native-loader" / "backup" / "edits" / "1" / "rtx-remix" / "mods" / "test_mod" / "mod.usda", "an older edit");
  const auto again = apply_at(g.root);
  REQUIRE(again.outcome == "deployed");
  CHECK(has_change(again, "take-over", kModDir + "mod.usda"));
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");
  CHECK(g.read("native-loader/backup/originals/" + kModDir + "mod.usda") == "someone else's");
  CHECK(g.read("native-loader/backup/edits/1/" + kModDir + "mod.usda") == "an older edit");
  CHECK(g.read("native-loader/backup/edits/1-2/" + kModDir + "mod.usda") == "#usda mine\n");
  CHECK(mentions(again.notes, "already holds an older file the loader no longer tracks"));
  CHECK(g.journal().originals.empty());
  CHECK(apply_at(g.root).outcome == "unchanged");
  REQUIRE(nl::deploy::uninstall(g.root).outcome == "removed");
  CHECK(!g.has(kModDir + "mod.usda"));  // the kept copies stay where the notes said
  CHECK(g.read("native-loader/backup/edits/1-2/" + kModDir + "mod.usda") == "#usda mine\n");
  CHECK(g.read("native-loader/backup/originals/" + kModDir + "mod.usda") == "someone else's");
}

TEST_CASE("deploy: uninstall keeps listing a file it could not delete yet, until it is gone (NLCORE-01)") {
  Game g("deploy_uninstall_readonly");
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}}));
  g.allow({"garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");
  const auto locked = nl::fs::join(g.root, kModDir + "mod.usda");
  REQUIRE(SetFileAttributesW(locked.c_str(), FILE_ATTRIBUTE_READONLY));
  // The second run used to drop the record, and the journal with it, leaving the file in the game.
  for (int run = 0; run < 2; ++run) {
    const auto r = nl::deploy::uninstall(g.root);
    CHECK(r.outcome == "removed");
    CHECK(mentions(r.notes, "read-only"));
    CHECK(mentions(r.notes, "run uninstall again"));
    CHECK(g.has(kModDir + "mod.usda"));
    REQUIRE(g.has("native-loader/state.json"));
    const auto j = g.journal();
    REQUIRE(j.retired.size() == 1);
    CHECK(j.retired[0].path == kModDir + "mod.usda");
  }
  REQUIRE(SetFileAttributesW(locked.c_str(), FILE_ATTRIBUTE_NORMAL));
  CHECK(nl::deploy::uninstall(g.root).outcome == "removed");
  CHECK(!g.has(kModDir + "mod.usda"));
  CHECK(!g.has("native-loader/state.json"));
}

TEST_CASE("deploy: a package that fails its checks leaves no staged bytes, also when nothing else changes (NLCORE-02)") {
  Game g("deploy_failed_staging");
  // A development copy whose file has the listed size but not the listed SHA-256, and nothing else.
  const Pkg good = mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}});
  const sfs::path dev = g.dir / "dev" / "mods";
  write_file(dev / "native" / "manifest.json", manifest_of(good));
  write_file(dev / "native" / "root" / "rtx-remix" / "mods" / "test_mod" / "mod.usda", "#usda XX\n");
  g.allow({}, {dev.generic_string()});
  const auto r = apply_at(g.root);
  CHECK(r.outcome == "unchanged");
  CHECK(skipped_because(r, "does not match its SHA-256"));
  CHECK(!g.has("native-loader/staging"));
  CHECK(!g.has(kModDir + "mod.usda"));
}

TEST_CASE("deploy: a file in a package's way that changes during extraction is not kept under its old hash (NLCORE-03)") {
  Game g("deploy_original_changed");
  const sfs::path target = g.root / "rtx-remix" / "mods" / "test_mod" / "mod.usda";
  write_file(target, "someone else's");
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}}));
  g.allow({"garrysmod/addons/mods.gma"});
  // An editor saves the file while the package is extracted: after the plan hashed it, before its move.
  bool saved = false;
  nl::fs::Counting disk(nl::fs::win32(), [&](std::uint64_t, std::string_view what) {
    if (!saved && what == "create_file") {
      saved = true;
      write_file(target, "saved meanwhile");
    }
  });
  const auto r = apply_at(g.root, &disk);
  CHECK(saved);
  CHECK(r.outcome == "failed");
  CHECK(r.error.find("changed before its move") != std::string::npos);
  CHECK(r.error.find("undone") != std::string::npos);
  CHECK(g.read(kModDir + "mod.usda") == "saved meanwhile");  // where it was, as it is now
  CHECK(!g.has("native-loader/backup/originals"));
  // The next run plans with the file as it is then, and keeps that.
  REQUIRE(apply_at(g.root).outcome == "deployed");
  CHECK(g.read("native-loader/backup/originals/" + kModDir + "mod.usda") == "saved meanwhile");
  const auto j = g.journal();
  REQUIRE(j.originals.size() == 1);
  CHECK(j.originals[0].sha256 == nl::sha256::of("saved meanwhile"));
  REQUIRE(nl::deploy::uninstall(g.root).outcome == "removed");
  CHECK(g.read(kModDir + "mod.usda") == "saved meanwhile");
}

TEST_CASE("deploy: rollback refuses while a root file both generations share is missing or changed (NLCORE-04)") {
  Game g("deploy_rollback_shared");
  g.add("mods.gma", mods("1.0.0", {{kMod + "shared.dds", "S"}, {kMod + "mod.usda", "#usda v1\n"}}));
  g.allow({"garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).ok());
  g.add("mods.gma", mods("1.1.0", {{kMod + "shared.dds", "S"}, {kMod + "mod.usda", "#usda v2\n"}}));
  REQUIRE(apply_at(g.root).outcome == "deployed");
  const sfs::path shared = g.root / "rtx-remix" / "mods" / "test_mod" / "shared.dds";
  for (const char* damage : {"missing", "changed"}) {
    if (std::string(damage) == "missing") sfs::remove(shared);
    else write_file(shared, "T");
    const State before = snapshot(g.root);
    const auto refused = nl::deploy::rollback(g.root);
    CHECK(refused.outcome == "refused");
    CHECK(refused.error.find(kModDir + "shared.dds is missing or changed") != std::string::npos);
    CHECK(snapshot(g.root) == before);
    CHECK(!g.journal().hold.has_value());
  }
  // apply puts the package's copy back (keeping the changed one aside); then the rollback works.
  REQUIRE(apply_at(g.root).outcome == "deployed");
  CHECK(g.read(kModDir + "shared.dds") == "S");
  const auto back = nl::deploy::rollback(g.root);
  CHECK(back.outcome == "rolled-back");
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");
  CHECK(g.read(kModDir + "shared.dds") == "S");
}

TEST_CASE("deploy: declared sizes cannot wrap the free-space check (NLCORE-05)") {
  Game g("deploy_huge_sizes");
  // Two packages whose archives each declare a file of 2^63 - 1 bytes, and hold one byte of it.
  const auto huge = [&](const std::string& id, const std::string& mod) {
    const std::string path = "native/root/rtx-remix/mods/" + mod + "/huge.dds";
    const std::string manifest = "{\"schema\": 1, \"id\": \"" + id + "\", \"version\": \"1.0.0\", \"kinds\": [\"root-files\"], "
                                 "\"files\": {\"" + path + "\": {\"size\": 9223372036854775807, \"sha256\": \"" + std::string(64, 'a') +
                                 "\"}}, \"root_files\": [{\"path\": \"rtx-remix/mods/" + mod + "\"}]}";
    nl::test::FixtureArchive archive;
    archive.files.push_back({"native/manifest.json", manifest});
    archive.files.push_back({path, "x", std::nullopt, std::int64_t{9223372036854775807}});
    write_file(g.root / "garrysmod" / "addons" / (id + ".gma"), nl::test::build_gma(archive));
  };
  huge("huge-one", "huge_one");
  huge("huge-two", "huge_two");
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}}));
  g.allow({"garrysmod/addons/huge-one.gma", "garrysmod/addons/huge-two.gma", "garrysmod/addons/mods.gma"});
  const auto r = apply_at(g.root);
  CHECK(r.outcome == "deployed");
  CHECK(std::count_if(r.skipped.begin(), r.skipped.end(), [](const nl::deploy::Skipped& s) {
          return s.reason.find("more than this disk holds") != std::string::npos;
        }) == 2);
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");
  CHECK(!g.has("rtx-remix/mods/huge_one"));
  CHECK(!g.has("rtx-remix/mods/huge_two"));
  CHECK(!g.has("native-loader/staging"));
}

TEST_CASE("deploy: a runtime that exceeds capacity including the reserve survives a successful replan") {
  for (const std::uint64_t extra : {0ull, 1ull}) {
    Game g("runtime_capacity");
    ULARGE_INTEGER free{}, total{};
    REQUIRE(GetDiskFreeSpaceExW(g.root.c_str(), &free, &total, nullptr));
    const auto size = total.QuadPart + extra;
    const std::string path = "native/payload/runtime/d3d9.dll";
    const std::string manifest = "{\"schema\":1,\"id\":\"capacity-rt\",\"version\":\"1.0.0\",\"kinds\":[\"remix-runtime\"],"
        "\"remix\":{\"entry\":\"runtime/d3d9.dll\"},\"files\":{\"" + path + "\":{\"size\":" + std::to_string(size) +
        ",\"sha256\":\"" + std::string(64, 'a') + "\"}}}";
    nl::test::FixtureArchive archive;
    archive.files.push_back({"native/manifest.json", manifest});
    archive.files.push_back({path, "x", std::nullopt, static_cast<std::int64_t>(size)});
    write_file(g.root / "garrysmod/addons/runtime.gma", nl::test::build_gma(archive));
    g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda 1.0\n"}}));
    g.allow({"garrysmod/addons/runtime.gma", "garrysmod/addons/mods.gma"});
    const auto r = apply_at(g.root);
    CHECK(r.outcome == "deployed");
    REQUIRE(r.space_failure);
    CHECK(r.space_failure->runtime_too_large);
    CHECK(r.space_failure->capacity == total.QuadPart && r.space_failure->staging == size);
    CHECK(r.space_failure->reserve == (64ull << 20));
    CHECK(g.read(kModDir + "mod.usda") == "#usda 1.0\n");
  }
}

TEST_CASE("deploy: a full disk during staging carries the restart figures and the native error") {
  for (DWORD code : {ERROR_DISK_FULL, ERROR_HANDLE_DISK_FULL}) {
    Game game("deploy_write_full");
    const auto source = runtime("1.0.0", "MZ-test");
    game.add("runtime.gma", source);
    game.allow({"garrysmod/addons/runtime.gma"});
    nl::fs::Counting disk(nl::fs::win32(), [&](std::uint64_t, std::string_view operation) {
      if (operation == "write") throw nl::fs::Error("staging write failed", code);
    });
    const auto report = apply_at(game.root, &disk);
    REQUIRE(report.outcome == "failed" && report.space_failure);
    const auto& failure = *report.space_failure;
    CHECK(failure.installing_runtime && failure.windows_error == code);
    std::uint64_t bytes = 0;
    for (const auto& item : source.files) bytes += item.second.size();
    CHECK(failure.staging == bytes);
    CHECK(failure.available.has_value());
    CHECK(failure.reserve == (64ull << 20));
    CHECK(apply_at(game.root).outcome == "deployed");
  }
}

namespace {
// The real calls and hard links, on a volume with this much free space.
class TightDisk final : public FastDisk {
 public:
  explicit TightDisk(nl::fs::Space s) : free_space(s) {}
  std::optional<nl::fs::Space> space(const nl::fs::Path&) override { return free_space; }
  nl::fs::Space free_space;
};
}  // namespace


// A Workshop subscription in an isolated library. The carrier is an allowlisted local archive,
// while the enhancement is discovered solely through Steam's shared subscription record.
namespace {
struct EnhancementGame : Game {
  explicit EnhancementGame(const char* name) : Game(name) {
    root = dir / "steamapps/common/g";
    write_file(root / "bin/win64/gmod.exe", "");
    sfs::create_directories(root / "garrysmod/cfg");
    write_file(root / "native-loader/config.json",
               R"({"schema":1,"allow":{"local":["garrysmod/addons/carrier.gma"]},"workshop":{"account":"off"}})");
    record(true);
  }
  sfs::path archive() const { return dir / "steamapps/workshop/content/4000/738/enhancement.gma"; }
  void record(bool subscribed) const {
    write_file(dir / "steamapps/workshop/appworkshop_4000.acf",
               std::string(R"("AppWorkshop" { "WorkshopItemsInstalled" { "738" { "size" "1" } } "WorkshopItemDetails" { "738" { "subscribedby" ")") +
               (subscribed ? "12345678" : "0") + "\" } } }");
  }
  void carrier(bool direct, const std::string& version = {}) const {
    Pkg p = runtime(direct ? "1.1.1" : "1.1.0", direct ? "MZ-reader" : "MZ-older");
    if (!version.empty()) p.version = version;
    p.id = "gmod-rtx-remix";
    p.kinds = R"(["remix-runtime","root-files"])";
    if (direct) {
      p.extra.pop_back();
      p.extra += R"(,"env":{"RTX_NL_GMA_MOUNTS":"1"}})";
    }
    p.extra += R"(,"root_files":[{"path":"rtx-remix/mods/core"}])";
    p.files["native/root/rtx-remix/mods/core/base.dds"] = "core";
    add("carrier.gma", p);
  }
};
}  // namespace

TEST_CASE("deploy: enhancements mount data only, including on a full drive and an unchanged start") {
  EnhancementGame g("g53_data");
  g.carrier(true);
  const std::string packet = "garrysmod/addons/pack/data_static/mmdhl/files/" + std::string(64, 'a') + ".dat";
  const std::string big(1u << 20, 'X');
  auto enhancement = mods("1.0.0", {{kMod + "mod.usda", "stage"}, {kMod + "nested/a.dds", big},
                                     {kMod + "textures-1.usdz", "archive"}, {kMod + "stage.usdz", "other"},
                                     {"native/root/" + packet, "packet"},
                                     {"native/root/garrysmod/addons/pack/lua/test.lua", "script"}});
  enhancement.kinds = R"(["root-files","lua-addon"])";
  enhancement.extra = R"(,"root_files":[{"path":"rtx-remix/mods/test_mod"},{"path":"garrysmod/addons/pack"}])";
  write_gma(g.archive(), enhancement);
  const auto archive_hash = nl::fs::hash_file(g.archive()).sha256;
  const auto before = snapshot(g.root);
  const auto dry = apply_at(g.root, &g_fast, true);
  REQUIRE(dry.outcome == "planned" && dry.mounts);
  CHECK(dry.mounts->count() == 3);
  CHECK(!has_change(dry, "add", kModDir + "nested/a.dds"));
  CHECK(has_change(dry, "add", kModDir + "mod.usda"));
  CHECK(snapshot(g.root) == before);
  TightDisk tight({(64ull << 20) + 4096, 1ull << 40});
  {
    const auto first = apply_at(g.root, &tight);
    REQUIRE(first.outcome == "deployed" && first.mounts);
    CHECK(first.mounts->count() == 3 && first.mounts->bytes() == big.size() + 13);
    CHECK(first.mounts->archives() == 1 && first.mounts->textures().size() == 2);
    std::uint64_t size = 0;
    char stamp[65]{};
    char chunk[17]{};
    const auto& mounts = *first.mounts;
    CHECK(mounts.read_dds("RTX-REMIX/MODS/TEST_MOD/NESTED/A.DDS", 0, nullptr, 0, &size, stamp) == 1);
    CHECK(size == big.size() && std::string(stamp) == nl::sha256::of(big));
    CHECK(mounts.read_dds(kModDir + "nested/a.dds", big.size() - 17, chunk, 17, nullptr, nullptr) == 17);
    CHECK(std::string(chunk, 17) == std::string(17, 'X'));
    CHECK(!mounts.read_dds(kModDir + "nested/a.dds", big.size() - 16, chunk, 17, nullptr, nullptr));
    CHECK(!mounts.read_dds(kModDir + "nested/a.dds", UINT64_MAX, chunk, 1, nullptr, nullptr));
    CHECK(!mounts.read_dds(kModDir + "textures-1.usdz", 0, nullptr, 0, nullptr, nullptr));
    CHECK(!mounts.read_dds(kModDir + "nested/../nested/a.dds", 0, nullptr, 0, nullptr, nullptr));
    CHECK(!mounts.read_dds("rtx-remix/mods/core/base.dds", 0, nullptr, 0, nullptr, nullptr));
    CHECK(!mounts.read_dds("C:/other.dds", 0, nullptr, 0, nullptr, nullptr));
    const std::string packed_name(64, 'a');
    CHECK(mounts.read_packed(packed_name, 6, 0, nullptr, 0) == 1);
    CHECK(mounts.read_packed(packed_name, 6, 2, chunk, 4) == 4);
    CHECK(std::string(chunk, 4) == "cket");
    CHECK(!mounts.read_packed(packed_name, 6, 3, chunk, 4));
    CHECK(!mounts.read_packed(packed_name, 6, UINT64_MAX, chunk, 4));
    CHECK(!mounts.read_packed(packed_name, 4, 1, chunk, 2));
    CHECK(!mounts.read_packed(std::string(64, 'b'), 6, 0, nullptr, 0));
    CHECK(!mounts.read_packed(packed_name, 6, 0, nullptr, 2));
    CHECK(!mounts.read_packed(packed_name, 6, 0, chunk, 49153));
    CHECK(first.unpacked_bytes < 4096 && !first.space_failure);
    CHECK(mentions(first.notes, "directly from 1 Workshop"));
    CHECK(!g.has(kModDir + "nested/a.dds") && !g.has(kModDir + "textures-1.usdz") && !g.has(packet));
    CHECK(g.read(kModDir + "mod.usda") == "stage" && g.read(kModDir + "stage.usdz") == "other");
    CHECK(g.read("garrysmod/addons/pack/lua/test.lua") == "script");
    CHECK(g.read("rtx-remix/mods/core/base.dds") == "core");
    CHECK(nl::deploy::status(g.root, true).drift.empty());
    const auto again = apply_at(g.root, &tight);
    REQUIRE(again.outcome == "unchanged" && again.mounts);
    CHECK(again.mounts->count() == 3 && again.unpacked_bytes == 0 && again.operations == 0);
    CHECK(again.generation == first.generation && again.changes.empty());
    CHECK(again.mounts->cache_hits() == 1);
    // A Steam rename must not redirect a live stream onto the replacement archive.
    const auto renamed = g.archive().parent_path() / "previous.gma";
    sfs::rename(g.archive(), renamed);
    write_file(g.archive(), "Not the original bytes");
    CHECK(mounts.read_packed(packed_name, 6, 0, chunk, 6) == 6);
    CHECK(std::string(chunk, 6) == "packet");
    CHECK(mounts.read_dds(kModDir + "nested/a.dds", 0, chunk, 17, nullptr, nullptr) == 17);
    CHECK(std::string(chunk, 17) == std::string(17, 'X'));
    sfs::remove(g.archive());
    sfs::rename(renamed, g.archive());
  }
  g.record(false);
  const auto gone = apply_at(g.root);
  REQUIRE(gone.outcome == "deployed" && !gone.mounts);
  CHECK(!g.has(kModDir + "mod.usda") && !g.has("garrysmod/addons/pack/lua/test.lua"));
  CHECK(nl::fs::hash_file(g.archive()).sha256 == archive_hash);
}

TEST_CASE("deploy: enhancement migration frees the duplicate and rollback restores the older runtime's loose bytes") {
  EnhancementGame g("g53_roll");
  g.carrier(false);
  const std::string path = kModDir + "a.dds";
  const std::string data(65536, 'A');
  const auto pkg = mods("1.0.0", {{kMod + "mod.usda", "stage"}, {kMod + "a.dds", data}});
  write_gma(g.archive(), pkg);
  REQUIRE(apply_at(g.root).outcome == "deployed");
  CHECK(g.read(path) == data);
  g.carrier(true);
  {
    const auto up = apply_at(g.root);
    REQUIRE(up.outcome == "deployed" && up.mounts);
    CHECK(up.mounts->count() == 1 && !g.has(path));
    // A migration checks the existing loose bytes once. On a volume with file
    // identity the cleanup can use that same handle through the committed move.
    if (!nl::fs::StableFile(g.archive()).identity().empty()) {
      CHECK(up.verified_bytes >= data.size() && up.verified_bytes < 2 * data.size());
    }
    CHECK(!g.has("native-loader/backup/" + std::to_string(up.generation) + "/" + path));
    const auto journal = g.journal();
    REQUIRE(journal.previous && journal.current && journal.retired.empty());
    for (const auto* generation : {&*journal.current, &*journal.previous}) {
      CHECK(std::none_of(generation->files.begin(), generation->files.end(), [&](const auto& file) { return file.path == path; }));
    }
  }
  const auto dry = nl::deploy::rollback(g.root, with(&g_fast, true));
  REQUIRE(dry.outcome == "planned" && has_change(dry, "restore", path));
  CHECK(!g.has(path));
  TightDisk tight({(64ull << 20) + 16, 1ull << 40});
  const auto full = nl::deploy::rollback(g.root, with(&tight));
  REQUIRE(full.outcome == "failed" && full.space_failure);
  CHECK(full.space_failure->staging == data.size());
  CHECK(!g.has(path) && g.journal().current->number == 2);
  auto wrong = mods("2.0.0", {{kMod + "mod.usda", "different"}, {kMod + "a.dds", "new"}});
  write_gma(g.archive(), wrong);
  CHECK(nl::deploy::rollback(g.root, with(&g_fast)).outcome == "refused");
  CHECK(!g.has(path) && g.journal().current->number == 2);
  write_gma(g.archive(), pkg);
  // Its manifest still matches even after the tail of the archive is lost.
  sfs::resize_file(g.archive(), sfs::file_size(g.archive()) - 100);
  CHECK(!nl::deploy::rollback(g.root, with(&g_fast)).ok());
  CHECK(!g.has(path) && g.journal().current->number == 2);
  REQUIRE(nl::deploy::recover(g.root, with(&g_fast)).ok());
  write_gma(g.archive(), pkg);
  const auto restored = nl::deploy::rollback(g.root, with(&g_fast));
  REQUIRE(restored.outcome == "rolled-back");
  CHECK(restored.unpacked_bytes == data.size() && g.read(path) == data);
  CHECK(nl::deploy::status(g.root, true).drift.empty());
  CHECK(apply_at(g.root).outcome == "held");
  sfs::resize_file(g.archive(), sfs::file_size(g.archive()) - 100);
  CHECK(!nl::deploy::rollback(g.root, with(&g_fast)).ok());
  CHECK(g.read(path) == data);
  write_gma(g.archive(), pkg);
  const auto forward = nl::deploy::rollback(g.root, with(&g_fast));
  REQUIRE(forward.outcome == "rolled-back");
  CHECK(!g.has(path) && !g.has("native-loader/backup/" + std::to_string(forward.generation) + "/" + path));
  CHECK(g.journal().retired.empty());
  REQUIRE(nl::deploy::rollback(g.root, with(&g_fast)).outcome == "rolled-back");
  CHECK(g.read(path) == data);
}

TEST_CASE("deploy: enhancement migration protects original, adopted and edited files") {
  EnhancementGame g("g53_own");
  g.carrier(false);
  write_file(g.root / (kModDir + "original.dds"), "player");
  write_file(g.root / (kModDir + "adopted.dds"), "adopted");
  auto p = mods("1.0.0", {{kMod + "mod.usda", "stage"}, {kMod + "original.dds", "pack"},
                          {kMod + "adopted.dds", "adopted"}, {kMod + "edited.dds", "stock"},
                          {kMod + "unchanged.dds", "owned"}, {kMod + "create.dds", "create"}});
  p.extra = R"(,"root_files":[{"path":"rtx-remix/mods/test_mod/mod.usda"},{"path":"rtx-remix/mods/test_mod/original.dds"},{"path":"rtx-remix/mods/test_mod/adopted.dds"},{"path":"rtx-remix/mods/test_mod/edited.dds"},{"path":"rtx-remix/mods/test_mod/unchanged.dds"},{"path":"rtx-remix/mods/test_mod/create.dds","policy":"create-only"}])";
  write_gma(g.archive(), p);
  REQUIRE(apply_at(g.root).outcome == "deployed");
  write_file(g.root / (kModDir + "edited.dds"), "player edition");
  g.carrier(true);
  const auto up = apply_at(g.root);
  REQUIRE(up.outcome == "deployed" && up.mounts);
  CHECK(up.mounts->count() == 1 && !g.has(kModDir + "unchanged.dds"));
  CHECK(g.read(kModDir + "adopted.dds") == "adopted");
  CHECK(g.read(kModDir + "original.dds") == "pack");
  CHECK(g.read(kModDir + "create.dds") == "create");
  CHECK(g.read("native-loader/backup/edits/2/" + kModDir + "edited.dds") == "player edition");
  CHECK(g.read("native-loader/backup/originals/" + kModDir + "original.dds") == "player");
  const auto removed = nl::deploy::uninstall(g.root, with(&g_fast));
  REQUIRE(removed.outcome == "removed");
  CHECK(g.read(kModDir + "original.dds") == "player");
  CHECK(g.read(kModDir + "adopted.dds") == "adopted");
}

TEST_CASE("deploy: enhancement hash failure replans without leaking a stale mount") {
  EnhancementGame g("g53_sha");
  g.carrier(true);
  const auto p = mods("1.0.0", {{kMod + "a.dds", "test"}, {kMod + "mod.usda", "stage"}});
  nl::test::FixtureArchive archive;
  archive.files = {{"native/manifest.json", manifest_of(p)}, {kMod + "a.dds", "oops"}, {kMod + "mod.usda", "stage"}};
  write_file(g.archive(), nl::test::build_gma(archive));  // good CRC, bad manifest hash
  const auto bad = apply_at(g.root);
  REQUIRE(bad.outcome == "deployed" && bad.packages.size() == 1);
  CHECK(!bad.mounts && skipped_because(bad, "SHA-256"));
  CHECK(!g.has(kModDir + "mod.usda") && !g.has(kModDir + "a.dds"));
  write_gma(g.archive(), p);
  CHECK(apply_at(g.root).mounts != nullptr);
}

TEST_CASE("deploy: a refused link is charged to the same space check, with the same figures and refusal") {
  Game g("deploy_link_space");
  Files one = kPayload;
  one["runtime/big.dll"] = std::string(1u << 20, 'B');  // unchanged in the update: linked if it can be
  g.add("runtime.gma", runtime_payload("1.0.0", one));
  g.allow({"garrysmod/addons/runtime.gma"});
  REQUIRE(apply_at(g.root).ok());
  Files two = one;
  two["runtime/d3d9.dll"] = "MZ-two";
  g.add("runtime.gma", runtime_payload("1.1.0", two));
  // Room for what changed and the reserve, not for the unchanged megabyte as well.
  const nl::fs::Space tight{(64ull << 20) + (512u << 10), 1ull << 40};
  NoLinks refusing;
  refusing.error = ERROR_NOT_SUPPORTED;
  refusing.free_space = tight;
  const auto refused = apply_at(g.root, &refusing);
  CHECK(refusing.attempts >= 1);
  CHECK(refused.outcome == "failed");
  CHECK(refused.error.find("not enough free disk space: the new files need 1 MiB and 64 MiB should stay free, but only 64 MiB are free") !=
        std::string::npos);
  REQUIRE(refused.space_failure);
  CHECK(refused.space_failure->installing_runtime);
  CHECK(refused.space_failure->windows_error == 0);
  CHECK(refused.space_failure->staging >= (1u << 20));
  CHECK(refused.space_failure->available == tight.available);
  CHECK(refused.space_failure->reserve == (64ull << 20));
  CHECK(g.journal().current->number == 1);
  CHECK(g.read("native-loader/packages/test-runtime/1.0.0_1/runtime/d3d9.dll") == "MZ-one");

  TightDisk linking(tight);  // links work: only the changed file is unpacked, and it fits
  const auto linked = apply_at(g.root, &linking);
  CHECK(linked.outcome == "deployed");
  CHECK(!linked.space_failure);
}

TEST_CASE("deploy: a retired file that cannot be deleted does not stop later commands") {
  Game g("deploy_readonly");
  version_1(g);
  REQUIRE(apply_at(g.root).ok());
  version_2(g);
  REQUIRE(apply_at(g.root).ok());
  // A third version retires the first one; one of its files is read-only.
  const std::string locked = "native-loader/packages/test-runtime/1.0.0_1/runtime/d3d9.dll";
  REQUIRE(SetFileAttributesW(nl::fs::join(g.root, locked).c_str(), FILE_ATTRIBUTE_READONLY));
  g.add("mods.gma", mods("1.2.0", {{kMod + "mod.usda", "#usda v3\n"}}));
  const auto r = apply_at(g.root);
  CHECK(r.outcome == "deployed");
  CHECK(mentions(r.notes, "read-only"));
  CHECK(g.has(locked));
  CHECK(!g.has("native-loader/packages/test-runtime/1.0.0_1/config"));
  CHECK(g.journal().retired.size() == 1);
  nl::fs::Counting counting(nl::fs::win32());
  const auto again = apply_at(g.root, &counting);
  CHECK(again.outcome == "unchanged");
  CHECK(counting.operations() == 0);
  CHECK(mentions(again.notes, "read-only"));
  REQUIRE(SetFileAttributesW(nl::fs::join(g.root, locked).c_str(), FILE_ATTRIBUTE_NORMAL));
  CHECK(apply_at(g.root).outcome == "unchanged");
  CHECK(!g.has("native-loader/packages/test-runtime/1.0.0_1"));
  CHECK(g.journal().retired.empty());
}

TEST_CASE("deploy: a rollback's hold ends when the plan moves on, and a broken package does not lift it") {
  Game g("deploy_hold");
  version_1(g);
  REQUIRE(apply_at(g.root).ok());
  version_2(g);
  REQUIRE(apply_at(g.root).ok());
  REQUIRE(nl::deploy::rollback(g.root).ok());
  // Version 2's mods package cannot be deployed now (someone else's file is at one of its targets);
  // the plan still names version 2, so the rollback stays held instead of deploying the rest of it.
  write_file(g.root / "rtx-remix" / "mods" / "test_mod" / "textures" / "b.dds", "someone else's");
  CHECK(apply_at(g.root).outcome == "held");
  CHECK(g.read(kModDir + "mod.usda") == "#usda v1\n");
  sfs::remove_all(g.root / "rtx-remix" / "mods" / "test_mod" / "textures");
  // The plan names what is deployed: nothing to do, but the hold ends.
  version_1(g);
  const auto same = apply_at(g.root);
  CHECK(same.outcome == "unchanged");
  CHECK(mentions(same.notes, "hold"));
  CHECK(!g.journal().hold.has_value());
  // So version 2 is deployed when the plan names it again.
  version_2(g);
  CHECK(apply_at(g.root).outcome == "deployed");
  CHECK(g.read(kModDir + "mod.usda") == "#usda v2\n");
}

TEST_CASE("deploy: an upgrade that puts back a deleted file still leaves a rollback that works") {
  Game g("deploy_missing_upgrade");
  version_1(g);
  REQUIRE(apply_at(g.root).ok());
  sfs::remove(g.root / "rtx-remix" / "mods" / "test_mod" / "mod.usda");
  version_2(g);
  REQUIRE(apply_at(g.root).outcome == "deployed");
  CHECK(g.read(kModDir + "mod.usda") == "#usda v2\n");
  const auto back = nl::deploy::rollback(g.root);
  CHECK(back.outcome == "rolled-back");
  CHECK(g.read(kModDir + "a.dds") == "A");
  CHECK(!g.has(kModDir + "mod.usda"));  // it was gone before the upgrade, so the rollback does without it
}

TEST_CASE("deploy: recovery preserves ambiguous names and never takes someone else's file") {
  Game g("deploy_recovery_leftovers");
  using nl::journal::Step;
  const std::string sha_old = nl::sha256::of("old");
  const std::string sha_new = nl::sha256::of("MZ-new");
  const std::string sha_mod = nl::sha256::of("new mod");
  // An interrupted transaction 7: x.usda was moved aside and the new one placed, a payload file was
  // placed; then, before the next run, the user edited x.usda and put a note into the new folder.
  write_file(g.root / "rtx-remix" / "mods" / "m" / "x.usda", "edited by the user");
  write_file(g.root / "native-loader" / "backup" / "7" / "rtx-remix" / "mods" / "m" / "x.usda", "old");
  write_file(g.root / "native-loader" / "packages" / "p" / "1.0.0_7" / "runtime" / "d3d9.dll", "MZ-new");
  write_file(g.root / "native-loader" / "packages" / "p" / "1.0.0_7" / "notes.txt", "mine");
  sfs::create_directories(g.root / "native-loader" / "staging" / "7" / "0" / "payload" / "runtime");
  sfs::create_directories(g.root / "native-loader" / "staging" / "7" / "0" / "root" / "rtx-remix" / "mods" / "m");
  nl::journal::Journal j;
  j.loader = "0.1.0";
  j.next = 8;
  nl::journal::Generation cur;
  cur.number = 6;
  cur.packages.push_back({"m", "1.0.0", std::string(64, 'a'), "local", "m.gma", "", std::nullopt});
  cur.files.push_back({"rtx-remix/mods/m/x.usda", "m", sha_old, 3, 1, false});
  j.current = cur;
  j.dirs = {"rtx-remix", "rtx-remix/mods", "rtx-remix/mods/m"};
  nl::journal::Pending pending{7, "apply", {}};
  for (const char* dir : {"native-loader/backup", "native-loader/backup/7", "native-loader/backup/7/rtx-remix",
                          "native-loader/backup/7/rtx-remix/mods", "native-loader/backup/7/rtx-remix/mods/m",
                          "native-loader/packages", "native-loader/packages/p", "native-loader/packages/p/1.0.0_7",
                          "native-loader/packages/p/1.0.0_7/runtime"}) {
    pending.steps.push_back({Step::Op::make_dir, "", dir, ""});
  }
  pending.steps.push_back({Step::Op::move, "rtx-remix/mods/m/x.usda", "native-loader/backup/7/rtx-remix/mods/m/x.usda", sha_old});
  pending.steps.push_back({Step::Op::move, "native-loader/staging/7/0/payload/runtime/d3d9.dll",
                           "native-loader/packages/p/1.0.0_7/runtime/d3d9.dll", sha_new});
  pending.steps.push_back({Step::Op::move, "native-loader/staging/7/0/root/rtx-remix/mods/m/x.usda", "rtx-remix/mods/m/x.usda", sha_mod});
  j.pending = pending;
  nl::journal::save(nl::fs::win32(), g.root, j);

  const auto r = nl::deploy::recover(g.root);
  CHECK(r.outcome == "recovered");
  CHECK(g.read("rtx-remix/mods/m/x.usda") == "edited by the user");             // the user's edit stays
  CHECK(g.read("native-loader/backup/7/rtx-remix/mods/m/x.usda") == "old");  // both names existed
  CHECK(g.read("native-loader/packages/p/1.0.0_7/notes.txt") == "mine");       // the stranger's file stays
  CHECK(!g.has("native-loader/packages/p/1.0.0_7/runtime/d3d9.dll"));  // file move undone; directory ownership uncertain
  CHECK(!g.has("native-loader/staging"));
  const auto after = g.journal();
  CHECK(!after.pending && after.retired.empty());
  CHECK(std::find(after.dirs.begin(), after.dirs.end(), "native-loader/packages/p/1.0.0_7") == after.dirs.end());
  CHECK(mentions(r.notes, "Both names exist"));
  sfs::remove(g.root / "native-loader" / "packages" / "p" / "1.0.0_7" / "notes.txt");
  CHECK(nl::deploy::recover(g.root).ok());
  CHECK(g.has("native-loader/packages/p"));  // never claimed by the recovering loader
}

TEST_CASE("deploy: nothing is deleted through a junction that replaced a loader folder") {
  Game g("deploy_junction_later");
  version_1(g);
  REQUIRE(apply_at(g.root).ok());
  const sfs::path elsewhere = g.dir / "elsewhere";
  sfs::create_directories(elsewhere);
  sfs::copy(g.root / "rtx-remix" / "mods" / "test_mod", elsewhere, sfs::copy_options::recursive);
  sfs::remove_all(g.root / "rtx-remix" / "mods" / "test_mod");
  const std::string command = "cmd /c mklink /J \"" + (g.root / "rtx-remix" / "mods" / "test_mod").string() + "\" \"" +
                              elsewhere.string() + "\" >nul";
  if (std::system(command.c_str()) != 0) {
    std::printf("  (skipped: could not create a junction)\n");
    return;
  }
  const auto r = nl::deploy::uninstall(g.root);
  CHECK(r.outcome == "removed");
  CHECK(mentions(r.notes, "link"));
  CHECK(sfs::exists(elsewhere / "mod.usda"));
  CHECK(sfs::exists(elsewhere / "a.dds"));
  sfs::remove(g.root / "rtx-remix" / "mods" / "test_mod");  // the junction, not its target
}

TEST_CASE("deploy faults: an upgrade interrupted before any change ends in exactly the old or the new state") {
  Game g("deploy_kill_upgrade");
  version_1(g);
  REQUIRE(apply_at(g.root).ok());
  version_2(g);
  const sfs::path before = g.dir / "before";
  copy_tree(g.root, before);
  CHECK(interrupt_everywhere(g.dir / "kill", before, kApply, 2) > 20);
}

TEST_CASE("deploy faults: first deployments, rollbacks and uninstalls interrupted anywhere end in the old or the new state") {
  Game g("deploy_kill_other");
  version_1(g);
  const sfs::path fresh = g.dir / "fresh";
  copy_tree(g.root, fresh);
  CHECK(interrupt_everywhere(g.dir / "first", fresh, kApply, 0) > 10);
  REQUIRE(apply_at(g.root).ok());
  version_2(g);
  REQUIRE(apply_at(g.root).ok());
  const sfs::path upgraded = g.dir / "upgraded";
  copy_tree(g.root, upgraded);
  CHECK(interrupt_everywhere(g.dir / "rollback", upgraded, kRollback, 1) > 5);
  CHECK(interrupt_everywhere(g.dir / "uninstall", upgraded, kUninstall, 0) > 5);
}

TEST_CASE("deploy faults: a failure at any change leaves the old state (or, after the commit, the new one)") {
  Game g("deploy_fail");
  version_1(g);
  const sfs::path fresh = g.dir / "fresh";
  copy_tree(g.root, fresh);
  CHECK(fail_everywhere(g.dir / "first", fresh, kApply) > 10);
  REQUIRE(apply_at(g.root).ok());
  version_2(g);
  const sfs::path before = g.dir / "before";
  copy_tree(g.root, before);
  CHECK(fail_everywhere(g.dir / "upgrade", before, kApply) > 20);
  REQUIRE(apply_at(g.root).ok());
  const sfs::path upgraded = g.dir / "upgraded";
  copy_tree(g.root, upgraded);
  CHECK(fail_everywhere(g.dir / "rollback", upgraded, kRollback) > 5);
  CHECK(fail_everywhere(g.dir / "uninstall", upgraded, kUninstall) > 5);
}

TEST_CASE("deploy faults: an unsubscribe interrupted or failing at any change ends in the old or the new state") {
  Game g("deploy_faults_unsubscribe");
  const Workshop w(g);
  workshop_versions(g, w);
  unsubscribe(w, "123", {"124"});
  unsubscribe(w, "124", {});
  const sfs::path before = g.dir / "before";
  copy_tree(g.root, before);
  // Every copy of the game sees the same Workshop folder and record, with both items gone.
  const Command removal = [&w](const sfs::path& root, nl::fs::FileSystem* disk) { return w.apply(root, disk); };
  CHECK(interrupt_everywhere(g.dir / "kill", before, removal, 2) > 10);
  CHECK(fail_everywhere(g.dir / "fail", before, removal) > 10);
}

// A volume that keeps a rename only once a barrier made it durable, and until then may lose any of
// them, in any order: a power cut, which a process kill cannot show (the page cache survives one).
// Deliberately weaker than NTFS, whose metadata log loses only the newest operations. Each rename
// stays atomic: it is lost or kept whole. What is modelled: the transaction's deferred renames and
// its barriers. Not modelled: writes before the intent (staging, whose loss only means unpacking
// again; the files are flushed and the intent is a flushed write-through move), and the deletes of
// the clean-up after the commit, which the next run redoes.
class PowerCutDisk final : public FastDisk {
 public:
  struct Rename {
    nl::fs::Path from, to;
  };
  std::vector<Rename> unflushed;
  std::uint64_t barriers = 0;
  void rename(nl::fs::StableFile& file, const nl::fs::Path& to, nl::fs::Parents& parents) override {
    const nl::fs::Path from = file.path();
    FileSystem::rename(file, to, parents);
    if (parents.needs_flush()) unflushed.push_back({from, to});  // an immediate rename flushed before it returned
  }
  void flush(nl::fs::Parents& parents) override {
    FileSystem::flush(parents);
    if (!unflushed.empty()) ++barriers;
    unflushed.clear();
  }
};

struct PowerCut {};  // like Killed: nothing in the deployer catches it

// Runs `command` on `work` with the power cut just before change n. False if it finished first.
bool power_cut(const sfs::path& work, const Command& command, std::uint64_t n, std::vector<PowerCutDisk::Rename>& unflushed,
               std::uint64_t* barriers = nullptr) {
  PowerCutDisk volume;
  nl::fs::Counting disk(volume, [n](std::uint64_t change, std::string_view) {
    if (change == n) throw PowerCut{};
  });
  try {
    command(work, &disk);
  } catch (const PowerCut&) {
    unflushed = volume.unflushed;
    return true;
  }
  if (barriers) *barriers = volume.barriers;
  return false;
}

// The disk as the power comes back without the renames in `lost`: each one undone, newest first.
// Where a kept rename took the name it came from, the object has no name left: it is lost, as a
// file whose directory entry never reached the disk is.
void lose(const sfs::path& work, const std::vector<PowerCutDisk::Rename>& lost, const sfs::path& gone) {
  for (auto it = lost.rbegin(); it != lost.rend(); ++it) {
    if (!sfs::exists(it->to)) continue;
    sfs::path back = it->from;
    if (sfs::exists(back) || !sfs::exists(back.parent_path())) {
      sfs::create_directories(gone);
      back = gone / std::to_string(std::distance(lost.rbegin(), it));
    }
    REQUIRE(MoveFileExW(nl::fs::long_path(it->to).c_str(), nl::fs::long_path(back).c_str(), 0));
  }
  (void)work;
}

// Cuts the power before each change of `command` in turn and, at each cut, lets the disk lose all
// unflushed renames, each one alone, and all but each one. Recovery must then leave exactly the old
// or the new state, nothing pending, no staging. Returns how many cuts found renames to lose.
std::uint64_t cut_everywhere(const sfs::path& scratch, const sfs::path& before, const Command& command) {
  sfs::create_directories(scratch);
  const sfs::path done = scratch / "after";
  copy_tree(before, done);
  REQUIRE(command(done, nullptr).ok());
  const State old_state = snapshot(before);
  const State new_state = snapshot(done);
  std::uint64_t exposed = 0, cuts = 0, recoveries = 0;
  for (std::uint64_t n = 1;; ++n) {
    const sfs::path work = scratch / "work";
    copy_tree(before, work);
    std::vector<PowerCutDisk::Rename> pending;
    if (!power_cut(work, command, n, pending)) break;
    ++cuts;
    std::vector<std::vector<bool>> subsets;  // true: this rename never reached the disk
    if (!pending.empty()) {
      ++exposed;
      subsets.push_back(std::vector<bool>(pending.size(), true));
      for (std::size_t i = 0; i < pending.size() && pending.size() > 1; ++i) {
        std::vector<bool> only(pending.size(), false), all_but(pending.size(), true);
        only[i] = true;
        all_but[i] = false;
        subsets.push_back(only);
        subsets.push_back(all_but);
      }
    } else {
      subsets.push_back({});
    }
    for (std::size_t s = 0; s < subsets.size(); ++s) {
      // A copied tree gets new file IDs, which the directory claims check: cut this replica itself.
      if (s > 0) {
        copy_tree(before, work);
        REQUIRE(power_cut(work, command, n, pending));
      }
      std::vector<PowerCutDisk::Rename> lost;
      for (std::size_t i = 0; i < subsets[s].size(); ++i) {
        if (subsets[s][i]) lost.push_back(pending[i]);
      }
      sfs::remove_all(scratch / "gone");
      lose(work, lost, scratch / "gone");
      const auto report = kRecover(work, &g_fast);
      const State state = snapshot(work);
      const auto j = nl::journal::load(work);
      const bool ok = report.ok() && (state == old_state || state == new_state) && (!j || (!j->pending && j->retired.empty())) &&
                      !nl::fs::stat(work / "native-loader" / "staging").exists;
      if (!ok) {
        std::printf("  power cut before change %llu, %zu of %zu unflushed renames lost: %s\n", n, lost.size(), pending.size(),
                    report.error.c_str());
        for (const auto& r : lost) std::printf("    lost %s -> %s\n", nl::fs::utf8(r.from).c_str(), nl::fs::utf8(r.to).c_str());
      }
      CHECK(ok);
      ++recoveries;
    }
  }
  std::printf("  %s: %llu power cuts, %llu with unflushed renames, %llu recoveries checked\n",
              nl::fs::utf8(scratch.filename()).c_str(), cuts, exposed, recoveries);
  return exposed;
}

TEST_CASE("deploy faults: a power cut that loses any unflushed renames ends in exactly the old or the new state") {
  Game g("deploy_power_cut");
  version_1(g);
  const sfs::path fresh = g.dir / "fresh";
  copy_tree(g.root, fresh);
  CHECK(cut_everywhere(g.dir / "first", fresh, kApply) > 3);
  REQUIRE(apply_at(g.root).ok());
  version_2(g);  // replaces, adds and removes root files: some placements take a name another step frees
  const sfs::path before = g.dir / "before";
  copy_tree(g.root, before);
  CHECK(cut_everywhere(g.dir / "upgrade", before, kApply) > 3);
  REQUIRE(apply_at(g.root).ok());
  const sfs::path upgraded = g.dir / "upgraded";
  copy_tree(g.root, upgraded);
  CHECK(cut_everywhere(g.dir / "rollback", upgraded, kRollback) > 2);

  // A payload changed in part: unchanged files linked into the new folder, the rest unpacked.
  Game r("deploy_power_cut_links");
  r.add("runtime.gma", runtime_payload("1.0.0", kPayload));
  r.allow({"garrysmod/addons/runtime.gma"});
  REQUIRE(apply_at(r.root).ok());
  Files two = kPayload;
  two["runtime/d3d9.dll"] = "MZ-two";
  r.add("runtime.gma", runtime_payload("1.1.0", two));
  const sfs::path linked = r.dir / "linked";
  copy_tree(r.root, linked);
  CHECK(cut_everywhere(r.dir / "linked-cut", linked, kApply) > 3);
}

TEST_CASE("deploy: a transaction's renames wait for a barrier only where one step depends on another") {
  Game g("deploy_barriers");
  version_1(g);
  std::vector<PowerCutDisk::Rename> unused;
  std::uint64_t first = 0, upgrade = 0;
  REQUIRE(!power_cut(g.root, kApply, ~0ull, unused, &first));
  version_2(g);
  REQUIRE(!power_cut(g.root, kApply, ~0ull, unused, &upgrade));
  // Nested new folders each wait for their parent; a placement waits for the step that freed its
  // name. Neither needs a barrier per file: the counts stay far below the number of renames.
  CHECK(g.journal().current->number == 2);
  CHECK(first >= 2);
  CHECK(upgrade >= 2);
  CHECK(first < 12);
  CHECK(upgrade < 12);
}

TEST_CASE("deploy faults: legacy stock restoration interrupted or failing at any change ends in the old or the new state") {
  // Staged stock copies, depot moves and their undo, over a synthetic build (no game bytes).
  Game g("deploy_faults_legacy_stock");
  const auto depot = nl::test::legacy_fixture::depot();
  const sfs::path vanilla = g.dir / "vanilla";
  legacy_depot(g, depot, vanilla);
  version_1(g);
  const sfs::path before = g.dir / "before";
  copy_tree(g.root, before);
  // Every copy of the game reads the same vanilla root; its backup_patches and .bak copies travel with it.
  const Command command = [&](const sfs::path& root, nl::fs::FileSystem* disk) {
    return apply_legacy(root, depot.catalog, vanilla, disk);
  };
  CHECK(interrupt_everywhere(g.dir / "kill", before, command, 2) > 40);
  CHECK(fail_everywhere(g.dir / "fail", before, command) > 40);
}

TEST_CASE("deploy faults: updates that keep or link payload files end in the old or the new state, interrupted or failing anywhere") {
  Game g("deploy_faults_reuse");
  g.add("runtime.gma", runtime_payload("1.0.0", kPayload));
  g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}, {kMod + "a.dds", "A"}}));
  g.allow({"garrysmod/addons/runtime.gma", "garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");

  // A new version with the same payload (its folder kept) and new root files.
  g.add("runtime.gma", runtime_payload("1.0.1", kPayload));
  g.add("mods.gma", mods("1.0.1", {{kMod + "mod.usda", "#usda v2\n"}, {kMod + "textures/b.dds", "B"}}));
  const sfs::path kept = g.dir / "kept";
  copy_tree(g.root, kept);
  CHECK(interrupt_everywhere(g.dir / "kill-kept", kept, kApply, 2) > 10);
  CHECK(fail_everywhere(g.dir / "fail-kept", kept, kApply) > 10);

  // A new version whose payload changed in part: the rest linked into its new folder.
  Files two = kPayload;
  two["runtime/d3d9.dll"] = "MZ-two";
  two["runtime/new.dll"] = "NEW";
  g.add("runtime.gma", runtime_payload("1.1.0", two));
  const sfs::path linked = g.dir / "linked";
  copy_tree(g.root, linked);
  CHECK(interrupt_everywhere(g.dir / "kill-linked", linked, kApply, 2) > 20);
  CHECK(fail_everywhere(g.dir / "fail-linked", linked, kApply) > 20);
}

TEST_CASE("startup deployment: a late bad archive keeps all current packages without changing CLI behavior") {
  Game g("startup_bad_archive");
  g.add("runtime.gma", runtime("1.0.0", "one"));
  g.allow({"garrysmod/addons/runtime.gma"});
  const auto first = nl::startup::prepare(g.root, GetCurrentProcessId());
  REQUIRE(first.deployment.outcome == "deployed");
  REQUIRE(first.journal && first.journal->current);
  const auto generation = first.journal->current->number;
  const auto payload = first.journal->current->packages[0].payload;
  const auto journal_before = g.read("native-loader/state.json");

  const auto update = runtime("2.0.0", "two");
  nl::test::FixtureArchive archive;
  archive.files.push_back({"native/manifest.json", manifest_of(update)});
  for (const auto& [name, bytes] : update.files) {
    archive.files.push_back({name, name.ends_with("d3d9.dll") ? "BAD" : bytes});
  }
  write_file(g.root / "garrysmod/addons/runtime.gma", nl::test::build_gma(archive));
  g.add("mods.gma", mods("1.0.0", {{kMod + "new.txt", "new mod"}}));
  g.allow({"garrysmod/addons/runtime.gma", "garrysmod/addons/mods.gma"});
  const auto kept = nl::startup::prepare(g.root, GetCurrentProcessId());
  REQUIRE(kept.deployment.outcome == "kept");
  CHECK(kept.may_activate);
  CHECK(kept.deployment.generation == generation);
  CHECK(kept.deployment.changes.empty());
  CHECK(g.read(payload + "/runtime/d3d9.dll") == "one");
  CHECK(g.read("native-loader/state.json") == journal_before);
  CHECK(!g.has("rtx-remix/mods/test_mod/new.txt"));

  const auto cli_style = apply_at(g.root);
  REQUIRE(cli_style.outcome == "deployed");
  REQUIRE(g.journal().current && g.journal().current->packages.size() == 1);
  CHECK(g.journal().current->packages[0].id == "test-mods");
  CHECK(g.has("rtx-remix/mods/test_mod/new.txt"));
}

TEST_CASE("startup deployment: a subscription's content package needs no allowlist; native code does (ADR 0027)") {
  const auto dir = nl::test::scratch_dir("startup_subscribed");
  const sfs::path steamapps = dir / "lib" / "steamapps";
  const sfs::path root = steamapps / "common" / "game";  // where discovery finds the library's Workshop folder
  const sfs::path content = steamapps / "workshop" / "content" / "4000";
  const sfs::path config = root / "native-loader" / "config.json";
  write_file(root / "bin" / "win64" / "gmod.exe", "");
  sfs::create_directories(root / "garrysmod" / "cfg");
  write_file(config, R"({"schema": 1, "workshop": {"account": "off"}})");
  const std::string items = "\"700\" { \"size\" \"1\" } \"701\" { \"size\" \"1\" } ";
  const std::string subscribed = "\"700\" { \"subscribedby\" \"12345678\" } \"701\" { \"subscribedby\" \"12345678\" } ";
  write_file(steamapps / "workshop" / "appworkshop_4000.acf",
             "\"AppWorkshop\" { \"WorkshopItemsInstalled\" { " + items + "} \"WorkshopItemDetails\" { " + subscribed + "} }");
  write_gma(content / "700" / "mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}, {kMod + "a.dds", "A"}}));
  write_gma(content / "701" / "runtime.gma", runtime("1.0.0", "MZ-one"));
  const auto has = [&](const std::string& relative) { return nl::fs::stat(nl::fs::join(root, relative)).exists; };

  const auto first = nl::startup::prepare(root, GetCurrentProcessId());
  REQUIRE(first.deployment.outcome == "deployed");
  REQUIRE(first.deployment.packages.size() == 1);
  CHECK(first.deployment.packages[0].rfind("test-mods ", 0) == 0);
  CHECK(nl::fs::read_file(nl::fs::join(root, kModDir + "mod.usda"), 1 << 20) == "#usda v1\n");
  CHECK(skipped_because(first.deployment, "add Workshop item 701 to allow.workshop"));
  CHECK(!has("native-loader/packages/test-runtime"));

  // Allowlisted, the runtime deploys as well, and the content stays.
  write_file(config, R"({"schema": 1, "workshop": {"account": "off"}, "allow": {"workshop": ["701"]}})");
  const auto second = nl::startup::prepare(root, GetCurrentProcessId());
  REQUIRE(second.deployment.outcome == "deployed");
  CHECK(second.deployment.packages.size() == 2);
  CHECK(has("native-loader/packages/test-runtime/1.0.0_2/runtime/d3d9.dll"));
  CHECK(has(kModDir + "mod.usda"));

  // The off switch: packages from subscriptions are no longer planned, so the content goes.
  write_file(config, R"({"schema": 1, "workshop": {"account": "off"}, "allow": {"workshop": ["701"], "subscribed_content": false}})");
  const auto third = nl::startup::prepare(root, GetCurrentProcessId());
  REQUIRE(third.deployment.outcome == "deployed");
  CHECK(third.deployment.packages.size() == 1);
  CHECK(!has(kModDir + "mod.usda"));
  CHECK(has("native-loader/packages/test-runtime/1.0.0_2/runtime/d3d9.dll"));
  nl::test::remove_scratch(dir);
}

TEST_CASE("startup deployment: content comes only from subscriptions, not from items a server downloaded (ADR 0111)") {
  const auto dir = nl::test::scratch_dir("startup_downloaded");
  const sfs::path steamapps = dir / "lib" / "steamapps";
  const sfs::path root = steamapps / "common" / "game";
  const sfs::path content = steamapps / "workshop" / "content" / "4000";
  const sfs::path acf = steamapps / "workshop" / "appworkshop_4000.acf";
  write_file(root / "bin" / "win64" / "gmod.exe", "");
  sfs::create_directories(root / "garrysmod" / "cfg");
  write_file(root / "native-loader" / "config.json", R"({"schema": 1, "workshop": {"account": "off"}})");
  // Steam's record of items 800 and 801, each installed; `subscribed` lists those an account here
  // subscribed to. A download through steamworks.DownloadUGC leaves details without subscribedby.
  const auto record = [&](const std::vector<std::string>& subscribed) {
    std::string details;
    for (const char* id : {"800", "801"}) {
      const bool yes = std::find(subscribed.begin(), subscribed.end(), id) != subscribed.end();
      details += std::string("\"") + id + "\" { \"manifest\" \"1\" \"timetouched\" \"2\"" +
                 (yes ? " \"subscribedby\" \"12345678\"" : "") + " } ";
    }
    write_file(acf, "\"AppWorkshop\" { \"appid\" \"4000\" \"WorkshopItemsInstalled\" { \"800\" { \"size\" \"1\" } "
                    "\"801\" { \"size\" \"1\" } } \"WorkshopItemDetails\" { " + details + "} }");
  };
  write_gma(content / "800" / "mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}}));
  const Pkg second{"test-mods-2", "1.0.0", "[\"root-files\"]", ", \"root_files\": [{\"path\": \"rtx-remix/mods/test_mod_2\"}]",
                   {{"native/root/rtx-remix/mods/test_mod_2/mod.usda", "#usda two\n"}}};
  write_gma(content / "801" / "mods.gma", second);
  const auto has = [&](const std::string& relative) { return nl::fs::stat(nl::fs::join(root, relative)).exists; };
  const auto journal = [&] {
    const auto j = nl::journal::load(root);
    REQUIRE(j.has_value());
    return *j;
  };

  // Installed by a server's download, never subscribed: nothing is deployed, nothing is listed.
  record({});
  const auto downloaded = nl::startup::prepare(root, GetCurrentProcessId());
  CHECK(downloaded.deployment.outcome == "unchanged");
  CHECK(downloaded.deployment.packages.empty());
  CHECK(downloaded.deployment.skipped.empty());
  CHECK(!has(kModDir + "mod.usda"));
  CHECK(!has("rtx-remix"));

  // Subscribed: deployed.
  record({"800"});
  const auto subscribed = nl::startup::prepare(root, GetCurrentProcessId());
  REQUIRE(subscribed.deployment.outcome == "deployed");
  REQUIRE(subscribed.deployment.packages.size() == 1);
  CHECK(subscribed.deployment.packages[0].rfind("test-mods ", 0) == 0);
  CHECK(has(kModDir + "mod.usda"));
  CHECK(!has("rtx-remix/mods/test_mod_2"));

  // Steam's record and folder still hold it, but no account here subscribes any more (an older
  // loader's deployment of a downloaded item looks the same): removed like an unsubscribe, with no
  // rollback copy, and the reason says why.
  record({});
  const auto gone = nl::startup::prepare(root, GetCurrentProcessId());
  REQUIRE(gone.deployment.outcome == "deployed");
  CHECK(gone.deployment.packages.empty());
  CHECK(skipped_because(gone.deployment, "only because the game or a server downloaded it"));
  CHECK(mentions(gone.deployment.notes, "its Workshop item was unsubscribed"));
  CHECK(!has(kModDir + "mod.usda"));
  CHECK(!has("native-loader/backup"));
  CHECK(!journal().previous);
  CHECK(sfs::exists(content / "800" / "mods.gma"));  // Steam's files are never touched

  // Subscribed again, then Steam's record cannot be read: what is deployed stays, nothing new comes.
  record({"800"});
  REQUIRE(nl::startup::prepare(root, GetCurrentProcessId()).deployment.outcome == "deployed");
  REQUIRE(has(kModDir + "mod.usda"));
  const auto deployed_journal = nl::fs::read_file(nl::fs::join(root, "native-loader/state.json"), 1 << 20);
  for (const std::string unreadable : {std::string(), std::string("\"AppWorkshop\" { \"WorkshopItemDetails\" { broken")}) {
    if (unreadable.empty()) sfs::remove(acf);
    else write_file(acf, unreadable);
    const auto blind = nl::startup::prepare(root, GetCurrentProcessId());
    CHECK(blind.deployment.outcome == "unchanged");
    CHECK(blind.deployment.packages.size() == 1);
    CHECK(has(kModDir + "mod.usda"));
    CHECK(!has("rtx-remix/mods/test_mod_2"));  // 801 would be new: not without the record
    CHECK(nl::fs::read_file(nl::fs::join(root, "native-loader/state.json"), 1 << 20) == deployed_journal);
  }
  // Readable again with both subscribed: 801 comes too.
  record({"800", "801"});
  const auto both = nl::startup::prepare(root, GetCurrentProcessId());
  REQUIRE(both.deployment.outcome == "deployed");
  CHECK(both.deployment.packages.size() == 2);
  CHECK(has("rtx-remix/mods/test_mod_2/mod.usda"));
  nl::test::remove_scratch(dir);
}

// --- User withdrawals that must not wait (ADR 0313): a source unavailable, a pruned backup, a hold ---

namespace {

// A start's deployment (keep-last-good on) of the Workshop items, with these items disabled in GMod's
// addon list: a withdrawal by the user, as 0.16.0 already knows it.
nl::deploy::Report start_apply(const sfs::path& root, const Workshop& w, const std::set<std::string>& disabled,
                               nl::fs::FileSystem* disk = nullptr, bool dry_run = false) {
  const nl::config::Config config = nl::config::load(root);
  nl::discovery::Environment env;
  env.game_root = root;
  env.workshop_content = w.content;
  env.appworkshop_acf = w.acf;
  env.disabled_workshop = disabled;
  // As start-up does: the deployed items, then the account's list (when the config and the test's
  // Steam fixture allow one), with the previous generation's items.
  const auto journal = nl::journal::load(root);
  env.deployed_workshop = nl::startup::deployed_workshop_items(journal);
  nl::discovery::read_account(config, env, journal ? nl::startup::workshop_items(journal->previous) : std::set<std::string>{});
  auto options = with(disk, dry_run);
  options.keep_last_good = true;
  return nl::deploy::apply(root, nl::planner::consider(nl::discovery::discover(config, env)), config,
                           *nl::manifest::parse_version(nl::version()), options);
}

// One package's records of a generation (its package record and every file record), serialized.
std::string records_of(const nl::journal::Generation& g, const std::string& id) {
  nl::journal::Journal j;
  j.current = nl::journal::Generation{};
  for (const auto& p : g.packages) if (p.id == id) j.current->packages.push_back(p);
  for (const auto& f : g.files) if (f.package == id) j.current->files.push_back(f);
  return nl::journal::serialize(j);
}

// Every file of one package as it is on disk: path -> SHA-256 and last write time.
std::map<std::string, std::string> files_of(const sfs::path& root, const nl::journal::Generation& g, const std::string& id) {
  std::map<std::string, std::string> out;
  for (const auto& f : g.files) {
    if (f.package != id) continue;
    const auto s = nl::fs::stat(nl::fs::join(root, f.path));
    out[f.path] = s.exists ? nl::fs::hash_file(nl::fs::join(root, f.path)).sha256 + "@" + std::to_string(s.mtime) : "missing";
  }
  return out;
}

// Two Workshop items: 123, a runtime with a payload and a root file, and 124, root files only, one of
// them with the same bytes as 123's (no file is shared by accident). Deployed as generation 1.
void two_items(const Game& g, const Workshop& w) {
  write_file(g.root / "native-loader" / "config.json", R"({"schema": 1, "workshop": {"account": "off"}, "allow": {"workshop": ["123", "124"]}})");
  w.record({"123", "124"});
  Pkg rt = runtime("1.0.0", "MZ-one");
  rt.kinds = "[\"remix-runtime\", \"root-files\"]";
  rt.extra += ", \"root_files\": [{\"path\": \"rtx-remix/mods/rt_mod\"}]";
  rt.files["native/root/rtx-remix/mods/rt_mod/same.dds"] = "SAME";
  write_gma(w.content / "123" / "runtime.gma", rt);
  write_gma(w.content / "124" / "mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda v1\n"}, {kMod + "same.dds", "SAME"}}));
  REQUIRE(start_apply(g.root, w, {}).outcome == "deployed");
}

}  // namespace

TEST_CASE("deploy: a withdrawal while another package's source is unavailable carries that package forward (ADR 0313)") {
  Game g("deploy_carry_forward");
  const Workshop w(g);
  two_items(g, w);
  const auto before = g.journal();
  const auto carried_records = records_of(*before.current, "test-runtime");
  const auto carried_files = files_of(g.root, *before.current, "test-runtime");
  REQUIRE(carried_files.size() == 3);
  // 123's archive is being downloaded again (its folder is there, without the archive); 124 is disabled.
  sfs::remove(w.content / "123" / "runtime.gma");
  const auto r = start_apply(g.root, w, {"124"});
  if (!r.error.empty()) std::printf("  %s\n", r.error.c_str());
  REQUIRE(r.outcome == "deployed");
  CHECK(r.generation == 2);
  CHECK(mentions(r.notes, "carried forward"));
  const auto after = g.journal();
  // The carried package: its records byte for byte, its files untouched, no move, nothing staged.
  CHECK(records_of(*after.current, "test-runtime") == carried_records);
  CHECK(files_of(g.root, *after.current, "test-runtime") == carried_files);
  CHECK(g.read("rtx-remix/mods/rt_mod/same.dds") == "SAME");
  // The withdrawn package: gone from the game, its copy kept for a rollback in the previous generation.
  CHECK(!g.has(kModDir + "mod.usda"));
  CHECK(!g.has(kModDir + "same.dds"));
  CHECK(std::none_of(after.current->packages.begin(), after.current->packages.end(), [](const auto& p) { return p.id == "test-mods"; }));
  REQUIRE(after.previous);
  CHECK(records_of(*after.previous, "test-mods") == records_of(*before.current, "test-mods"));
  CHECK(nl::fs::read_file(nl::fs::join(g.root, after.previous_backup + "/" + kModDir + "same.dds"), 16) == "SAME");
  CHECK(!after.pending);
  // The next start, the archive back: nothing to do for 123; 124 stays withdrawn.
  write_gma(w.content / "123" / "runtime.gma", [] {
    Pkg rt = runtime("1.0.0", "MZ-one");
    rt.kinds = "[\"remix-runtime\", \"root-files\"]";
    rt.extra += ", \"root_files\": [{\"path\": \"rtx-remix/mods/rt_mod\"}]";
    rt.files["native/root/rtx-remix/mods/rt_mod/same.dds"] = "SAME";
    return rt;
  }());
  const auto again = start_apply(g.root, w, {"124"});
  CHECK(again.outcome == "unchanged");
  CHECK(files_of(g.root, *g.journal().current, "test-runtime") == carried_files);
}

TEST_CASE("deploy: a carried-forward package is never placed over: a conflicting plan keeps the generation (ADR 0313)") {
  Game g("deploy_carry_conflict");
  const Workshop w(g);
  two_items(g, w);
  sfs::remove(w.content / "123" / "runtime.gma");
  // A local package that would place a file where the carried package has one.
  write_file(g.root / "native-loader" / "config.json",
             R"({"schema": 1, "workshop": {"account": "off"}, "allow": {"workshop": ["123", "124"], "local": ["garrysmod/addons/other.gma"]}})");
  Pkg other{"other-mods", "1.0.0", "[\"root-files\"]", ", \"root_files\": [{\"path\": \"rtx-remix/mods/rt_mod\"}]",
            {{"native/root/rtx-remix/mods/rt_mod/same.dds", "OTHER"}}};
  g.add("other.gma", other);
  const auto before = snapshot(g.root);
  const auto r = start_apply(g.root, w, {"124"});
  CHECK(r.outcome == "kept");
  CHECK(mentions(r.notes, "the withdrawal waits for the next start"));
  CHECK(snapshot(g.root) == before);
}

TEST_CASE("deploy: the rollback copy of a package whose item was unsubscribed is pruned while the current set stays (ADR 0313)") {
  Game g("deploy_prune_previous");
  const Workshop w(g);
  two_items(g, w);
  REQUIRE(start_apply(g.root, w, {"124"}).outcome == "deployed");  // 124 withdrawn: its copy in previous
  const auto held = g.journal();
  REQUIRE(held.previous);
  REQUIRE(std::any_of(held.previous->packages.begin(), held.previous->packages.end(), [](const auto& p) { return p.id == "test-mods"; }));
  const std::string kept_copy = held.previous_backup + "/" + kModDir + "mod.usda";
  REQUIRE(g.has(kept_copy));
  unsubscribe(w, "124", {"123"});  // and no longer listed as disabled
  const auto r = start_apply(g.root, w, {});
  if (!r.error.empty()) std::printf("  %s\n", r.error.c_str());
  CHECK(r.outcome == "unchanged");
  CHECK(has_change(r, "delete", kept_copy));
  const auto after = g.journal();
  CHECK(after.current->number == held.current->number);
  CHECK(records_of(*after.current, "test-runtime") == records_of(*held.current, "test-runtime"));
  CHECK((!after.previous || std::none_of(after.previous->packages.begin(), after.previous->packages.end(),
                                         [](const auto& p) { return p.id == "test-mods"; })));
  CHECK(!g.has(kept_copy));
  CHECK(!after.pending && after.retired.empty());
  // The next start has nothing to do.
  CHECK(start_apply(g.root, w, {}).operations == 0);
}

namespace {

// 123's runtime with its root file, at a version (the same root file in every version).
Pkg item_123(const std::string& version, const std::string& dll) {
  Pkg rt = runtime(version, dll);
  rt.kinds = "[\"remix-runtime\", \"root-files\"]";
  rt.extra += ", \"root_files\": [{\"path\": \"rtx-remix/mods/rt_mod\"}]";
  rt.files["native/root/rtx-remix/mods/rt_mod/same.dds"] = "SAME";
  return rt;
}

// Generation N updates 123 to 1.1 while 124 is disabled; a rollback returns to 123 1.0 and 124, and
// holds the plan {123 1.1}. 124 stays disabled: the plan equals the hold.
void rolled_back_from_update(const Game& g, const Workshop& w) {
  two_items(g, w);
  write_gma(w.content / "123" / "runtime.gma", item_123("1.1.0", "MZ-two"));
  REQUIRE(start_apply(g.root, w, {"124"}).outcome == "deployed");
  REQUIRE(nl::deploy::rollback(g.root, with(nullptr)).outcome == "rolled-back");
  REQUIRE(g.has(kModDir + "mod.usda"));
  REQUIRE(g.journal().hold);
  REQUIRE(package_in(*g.journal().current, "test-runtime").version == "1.0.0");
}

}  // namespace

TEST_CASE("deploy: a withdrawal under a rollback hold removes only the withdrawn package; the hold stays (ADR 0313)") {
  Game g("deploy_hold_withdrawal");
  const Workshop w(g);
  rolled_back_from_update(g, w);
  const auto rolled = g.journal();
  const auto kept = records_of(*rolled.current, "test-runtime");
  const auto kept_files = files_of(g.root, *rolled.current, "test-runtime");
  const auto r = start_apply(g.root, w, {"124"});
  CHECK(r.outcome == "deployed");
  CHECK(r.carried);
  const auto after = g.journal();
  // The rollback stands: 123 1.0 exactly as it left it, 1.1 not deployed again, the hold unchanged.
  CHECK(records_of(*after.current, "test-runtime") == kept);
  CHECK(files_of(g.root, *after.current, "test-runtime") == kept_files);
  CHECK(nl::fs::read_file(nl::fs::join(g.root, kRuntimeDir + "1.0.0_1/runtime/d3d9.dll"), 16) == "MZ-one");
  CHECK(after.hold == rolled.hold);
  // Only 124 went, with its copy kept for a rollback.
  CHECK(!g.has(kModDir + "mod.usda"));
  CHECK(std::none_of(after.current->packages.begin(), after.current->packages.end(), [](const auto& p) { return p.id == "test-mods"; }));
  REQUIRE(after.previous);
  CHECK(records_of(*after.previous, "test-mods") == records_of(*rolled.current, "test-mods"));
  // The next start is held as before.
  CHECK(start_apply(g.root, w, {"124"}).outcome == "held");
}

TEST_CASE("deploy: dry runs of a withdrawal under a hold and of a pruned copy change nothing and say what would happen (ADR 0313)") {
  {
    Game g("deploy_hold_dry");
    const Workshop w(g);
    rolled_back_from_update(g, w);
    const auto bytes = g.read("native-loader/state.json");
    const auto disk = snapshot(g.root);
    const auto dry = start_apply(g.root, w, {"124"}, nullptr, true);
    CHECK(dry.outcome == "planned");
    CHECK(has_change(dry, "remove", kModDir + "mod.usda"));
    CHECK(!has_action(dry, "add"));
    CHECK(!has_action(dry, "payload"));
    CHECK(dry.operations == 0);
    CHECK(g.read("native-loader/state.json") == bytes);
    CHECK(snapshot(g.root) == disk);
  }
  {
    Game g("deploy_prune_dry");
    const Workshop w(g);
    two_items(g, w);
    REQUIRE(start_apply(g.root, w, {"124"}).outcome == "deployed");
    const std::string copy = g.journal().previous_backup + "/" + kModDir + "mod.usda";
    unsubscribe(w, "124", {"123"});
    const auto bytes = g.read("native-loader/state.json");
    const auto disk = snapshot(g.root);
    const auto dry = start_apply(g.root, w, {}, nullptr, true);
    CHECK(dry.outcome == "planned");
    CHECK(has_change(dry, "delete", copy));
    CHECK(dry.operations == 0);
    CHECK(g.read("native-loader/state.json") == bytes);
    CHECK(snapshot(g.root) == disk);
  }
}

namespace {

// The signed-in account of a test Steam folder (the hooks of NL_TEST_HOOKS builds), for one scope.
struct Account {
  Account(const sfs::path& steam, const std::string& id) : steam(steam), id(id) {
    SetEnvironmentVariableW(L"NL_TEST_STEAM_FOLDER", steam.wstring().c_str());
    SetEnvironmentVariableW(L"NL_TEST_STEAM_ACCOUNT", std::wstring(id.begin(), id.end()).c_str());
  }
  ~Account() {
    SetEnvironmentVariableW(L"NL_TEST_STEAM_FOLDER", nullptr);
    SetEnvironmentVariableW(L"NL_TEST_STEAM_ACCOUNT", nullptr);
  }
  Account(const Account&) = delete;
  Account& operator=(const Account&) = delete;
  // The account's list: each item and whether it is switched off.
  void list(const std::vector<std::pair<std::string, bool>>& items) const {
    std::string entries;
    for (std::size_t i = 0; i < items.size(); ++i)
      entries += std::to_string(i) + " { \"publishedfileid\" \"" + items[i].first + "\"" +
                 (items[i].second ? " \"disabled_locally\" \"1\"" : "") + " } ";
    write_file(steam / "userdata" / id / "ugc" / "4000_subscriptions.vdf",
               "\"subscribedfiles\" { \"appid\" \"4000\" " + entries + "}");
  }
  sfs::path steam;
  std::string id;
};

// Steam's shared record, every listed item subscribed by an account of this computer.
void subscribed_record(const sfs::path& acf, const std::vector<std::string>& ids) {
  std::string installed, details;
  for (const auto& id : ids) {
    installed += "\"" + id + "\" { \"size\" \"1\" } ";
    details += "\"" + id + "\" { \"subscribedby\" \"77\" } ";
  }
  write_file(acf, "\"AppWorkshop\" { \"WorkshopItemsInstalled\" { " + installed + "} \"WorkshopItemDetails\" { " + details + "} }");
}

// 123 allowlisted (runtime), 125 a subscribed content item, not allowlisted. Generation 1 holds both;
// generation 2 withdraws 125 (switched off for the account, or disabled in GMod with `disabled`),
// so its copy is in previous; then the player unsubscribes from 125.
void content_switched_off_then_unsubscribed(const Game& g, const Workshop& w, const std::string& mode, const Account* account) {
  write_file(g.root / "native-loader" / "config.json",
             R"({"schema": 1, "workshop": {"account": ")" + mode + R"("}, "allow": {"workshop": ["123"]}})");
  subscribed_record(w.acf, {"123", "125"});
  if (account) account->list({{"123", false}, {"125", false}});
  write_gma(w.content / "123" / "runtime.gma", item_123("1.0.0", "MZ-one"));
  const Pkg content{"test-content", "1.0.0", "[\"root-files\"]", ", \"root_files\": [{\"path\": \"rtx-remix/mods/test_content\"}]",
                    {{"native/root/rtx-remix/mods/test_content/mod.usda", "#usda content\n"}}};
  write_gma(w.content / "125" / "content.gma", content);
  REQUIRE(start_apply(g.root, w, {}).outcome == "deployed");
  REQUIRE(g.has("rtx-remix/mods/test_content/mod.usda"));
  if (account) account->list({{"123", false}, {"125", true}});
  const auto off = start_apply(g.root, w, account ? std::set<std::string>{} : std::set<std::string>{"125"});
  REQUIRE(off.outcome == "deployed");
  REQUIRE(!g.has("rtx-remix/mods/test_content/mod.usda"));
  REQUIRE(g.journal().previous);
  const auto held_journal = g.journal();  // one copy: begin and end of the same vector
  REQUIRE(std::any_of(held_journal.previous->packages.begin(), held_journal.previous->packages.end(),
                      [](const auto& p) { return p.id == "test-content"; }));
  sfs::remove_all(w.content / "125");
  subscribed_record(w.acf, {"123"});
  if (account) account->list({{"123", false}});
}

bool previous_has(const Game& g, const std::string& id) {
  const auto j = g.journal();
  return j.previous && std::any_of(j.previous->packages.begin(), j.previous->packages.end(), [&](const auto& p) { return p.id == id; });
}

}  // namespace

TEST_CASE("deploy: a switched-off content item later unsubscribed: its copy is pruned with a readable account list only (ADR 0313)") {
  {
    // "auto" with the account's list: the account switches 125 off (an account-list withdrawal), then
    // the player unsubscribes; the previous-only item enters discovery through the list (not listed),
    // its candidate is unsubscribed, and the copy goes.
    Game g("deploy_prune_content_account");
    const Workshop w(g);
    const Account account(g.dir / "steam", "1001");
    content_switched_off_then_unsubscribed(g, w, "auto", &account);
    const std::string copy = g.journal().previous_backup + "/rtx-remix/mods/test_content/mod.usda";
    REQUIRE(g.has(copy));
    const auto r = start_apply(g.root, w, {});
    CHECK(r.outcome == "unchanged");
    CHECK(has_change(r, "delete", copy));
    CHECK(!previous_has(g, "test-content"));
    CHECK(!g.has(copy));
  }
  for (const std::string mode : {"off", "auto"}) {
    // "off", and "auto" without a readable list (no signed-in account here): as loader 0.16.0, the
    // item is not a candidate, so its copy stays in previous until the next generation change.
    Game g(mode == "off" ? "deploy_prune_content_off" : "deploy_prune_content_unread");
    const Workshop w(g);
    content_switched_off_then_unsubscribed(g, w, mode, nullptr);
    const std::string copy = g.journal().previous_backup + "/rtx-remix/mods/test_content/mod.usda";
    const auto bytes = g.read("native-loader/state.json");
    const auto r = start_apply(g.root, w, {});
    CHECK(r.outcome == "unchanged");
    CHECK(r.operations == 0);
    CHECK(previous_has(g, "test-content"));
    CHECK(g.has(copy));
    CHECK(g.read("native-loader/state.json") == bytes);
  }
}

TEST_CASE("deploy: a carried package whose files are missing or edited is left alone; rollback refuses; its update plans normally (ADR 0313)") {
  Game g("deploy_carry_damaged");
  const Workshop w(g);
  two_items(g, w);
  sfs::remove(w.content / "123" / "runtime.gma");
  write_file(g.root / "rtx-remix/mods/rt_mod/same.dds", "EDITED");                // edited by the player
  sfs::remove(nl::fs::join(g.root, kRuntimeDir + "1.0.0_1/config/rtx.conf"));    // gone
  const auto before = g.journal();
  const auto r = start_apply(g.root, w, {"124"});
  CHECK(r.outcome == "deployed");
  CHECK(records_of(*g.journal().current, "test-runtime") == records_of(*before.current, "test-runtime"));
  CHECK(g.read("rtx-remix/mods/rt_mod/same.dds") == "EDITED");
  CHECK(!g.has(kRuntimeDir + "1.0.0_1/config/rtx.conf"));
  CHECK(!g.has(kModDir + "mod.usda"));
  // A rollback to the generation before refuses: the carried package is not as that generation placed it.
  const auto journal_bytes = g.read("native-loader/state.json");
  const auto back = nl::deploy::rollback(g.root, with(nullptr));
  CHECK(back.outcome == "refused");
  CHECK(g.read("native-loader/state.json") == journal_bytes);
  // Its source returns as an update: planned like any update, the edit kept aside, the files whole.
  write_gma(w.content / "123" / "runtime.gma", item_123("1.1.0", "MZ-two"));
  const auto update = start_apply(g.root, w, {"124"});
  CHECK(update.outcome == "deployed");
  CHECK(package_in(*g.journal().current, "test-runtime").version == "1.1.0");
  CHECK(g.read("rtx-remix/mods/rt_mod/same.dds") == "SAME");
  CHECK(nl::fs::stat(nl::fs::join(g.root, package_in(*g.journal().current, "test-runtime").payload + "/config/rtx.conf")).exists);
  CHECK(mentions(update.notes, "same.dds"));
}

TEST_CASE("deploy: an unsubscribed package goes without a copy while a downloading one is carried forward (ADR 0313)") {
  Game g("deploy_carry_unsubscribed");
  const Workshop w(g);
  two_items(g, w);
  const auto before = g.journal();
  sfs::remove(w.content / "123" / "runtime.gma");   // 123 downloading: its folder stays, Steam still records it
  unsubscribe(w, "124", {"123"});                   // 124 unsubscribed: no record, no folder
  const auto r = start_apply(g.root, w, {});
  CHECK(r.outcome == "deployed");
  CHECK(r.carried);
  CHECK(records_of(*g.journal().current, "test-runtime") == records_of(*before.current, "test-runtime"));
  CHECK(!g.has(kModDir + "mod.usda"));
  CHECK(!previous_has(g, "test-mods"));  // ADR 0025: no rollback copy of an unsubscribed package
  CHECK(!g.has("native-loader/backup"));
}

TEST_CASE("deploy: a carried runtime is not joined by another runtime: the generation is kept (ADR 0313)") {
  Game g("deploy_carry_two_runtimes");
  const Workshop w(g);
  two_items(g, w);
  sfs::remove(w.content / "123" / "runtime.gma");
  write_file(g.root / "native-loader" / "config.json",
             R"({"schema": 1, "workshop": {"account": "off"}, "allow": {"workshop": ["123", "124"], "local": ["garrysmod/addons/other.gma"]}})");
  Pkg other = runtime("2.0.0", "MZ-local");
  other.id = "other-runtime";
  g.add("other.gma", other);
  const auto disk = snapshot(g.root);
  const auto r = start_apply(g.root, w, {"124"});
  CHECK(r.outcome == "kept");
  CHECK(mentions(r.notes, "is a runtime"));
  CHECK(snapshot(g.root) == disk);
}

TEST_CASE("deploy: the carry decision is noted once, whatever the re-planning passes (ADR 0313)") {
  Game g("deploy_carry_notes");
  const Workshop w(g);
  two_items(g, w);
  sfs::remove(w.content / "123" / "runtime.gma");
  // A local package whose archive fails its manifest: re-planned as broken, a second planning pass.
  write_file(g.root / "native-loader" / "config.json",
             R"({"schema": 1, "workshop": {"account": "off"}, "allow": {"workshop": ["123", "124"], "local": ["garrysmod/addons/broken.gma"]}})");
  Pkg broken{"broken-mods", "1.0.0", "[\"root-files\"]", ", \"root_files\": [{\"path\": \"rtx-remix/mods/broken\"}]",
             {{"native/root/rtx-remix/mods/broken/a.dds", "A"}}};
  nl::test::FixtureArchive archive;
  archive.files.push_back({"native/manifest.json", manifest_of(broken)});
  archive.files.push_back({"native/root/rtx-remix/mods/broken/a.dds", "B"});  // not the manifest's bytes
  write_file(g.root / "garrysmod/addons/broken.gma", nl::test::build_gma(archive));
  const auto r = start_apply(g.root, w, {"124"});
  CHECK(r.outcome == "deployed");
  CHECK(skipped_because(r, "SHA-256"));
  CHECK(std::count_if(r.notes.begin(), r.notes.end(), [](const std::string& n) {
          return n.find("carried forward while a withdrawn package is removed") != std::string::npos;
        }) == 1);
}
TEST_CASE("startup deployment: a carried deployment that fails is undone and activation decides as when it was kept (ADR 0313)") {
  const auto dir = nl::test::scratch_dir("startup_carry_fails");
  const sfs::path steamapps = dir / "lib" / "steamapps";
  const sfs::path root = steamapps / "common" / "game";
  const sfs::path content = steamapps / "workshop" / "content" / "4000";
  write_file(root / "bin" / "win64" / "gmod.exe", "");
  sfs::create_directories(root / "garrysmod" / "cfg");
  const Account account(dir / "steam", "1002");
  // Two subscribed content items, no allowlist: 126 will download again, 125 will be switched off.
  write_file(root / "native-loader" / "config.json", R"({"schema": 1, "workshop": {"account": "auto"}})");
  subscribed_record(steamapps / "workshop" / "appworkshop_4000.acf", {"125", "126"});
  account.list({{"125", false}, {"126", false}});
  const auto content_item = [](const std::string& id, const std::string& mod) {
    return Pkg{id, "1.0.0", "[\"root-files\"]", ", \"root_files\": [{\"path\": \"rtx-remix/mods/" + mod + "\"}]",
               {{"native/root/rtx-remix/mods/" + mod + "/mod.usda", "#usda " + mod + "\n"}}};
  };
  write_gma(content / "125" / "content.gma", content_item("test-content", "test_content"));
  write_gma(content / "126" / "other.gma", content_item("test-other", "test_other"));
  REQUIRE(nl::startup::prepare(root, GetCurrentProcessId()).deployment.outcome == "deployed");
  REQUIRE(nl::fs::stat(root / "rtx-remix/mods/test_content/mod.usda").exists);
  // 126 downloads again (its folder without the archive), the account switches 125 off, and another
  // program holds 125's file so that it cannot be moved aside: the carried deployment fails, undone.
  sfs::remove(content / "126" / "other.gma");
  account.list({{"125", true}, {"126", false}});
  const HANDLE busy = CreateFileW(nl::fs::long_path(root / "rtx-remix/mods/test_content/mod.usda").c_str(), GENERIC_READ,
                                  FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
  REQUIRE(busy != INVALID_HANDLE_VALUE);
  const auto start = nl::startup::prepare(root, GetCurrentProcessId());
  CloseHandle(busy);
  CHECK(start.deployment.outcome == "failed");
  CHECK(start.deployment.carried);
  CHECK(start.journal && !start.journal->pending);
  // As the kept generation did before ADR 0313's change: the content item's withdrawal waits and
  // start-up may activate.
  CHECK(start.may_activate);
  CHECK(mentions(start.deployment.notes, "withdrawal deferred"));
  // The next start, nothing in the way: 125 goes, 126 is carried as it is.
  const auto next = nl::startup::prepare(root, GetCurrentProcessId());
  CHECK(next.deployment.outcome == "deployed");
  CHECK(!nl::fs::stat(root / "rtx-remix/mods/test_content/mod.usda").exists);
  CHECK(nl::fs::stat(root / "rtx-remix/mods/test_other/mod.usda").exists);
  std::error_code ignored;
  sfs::remove_all(dir, ignored);
}
TEST_CASE("deploy faults: user withdrawals that do not wait, interrupted, failing or cut off anywhere, end in the old or the new state") {
  // Case 1: carried forward.
  Game c("deploy_faults_carry");
  const Workshop wc(c);
  two_items(c, wc);
  sfs::remove(wc.content / "123" / "runtime.gma");
  const sfs::path carry = c.dir / "carry-before";
  copy_tree(c.root, carry);
  const Command carrying = [&wc](const sfs::path& root, nl::fs::FileSystem* disk) { return start_apply(root, wc, {"124"}, disk); };
  const auto carry_kills = interrupt_everywhere(c.dir / "kill", carry, carrying, 2);
  const auto carry_fails = fail_everywhere(c.dir / "fail", carry, carrying);
  CHECK(cut_everywhere(c.dir / "cut", carry, carrying) > 2);

  // Case 2: the pruned rollback copy.
  Game p("deploy_faults_prune");
  const Workshop wp(p);
  two_items(p, wp);
  REQUIRE(start_apply(p.root, wp, {"124"}).outcome == "deployed");
  unsubscribe(wp, "124", {"123"});
  const sfs::path prune = p.dir / "prune-before";
  copy_tree(p.root, prune);
  const Command pruning = [&wp](const sfs::path& root, nl::fs::FileSystem* disk) { return start_apply(root, wp, {}, disk); };
  const auto prune_kills = interrupt_everywhere(p.dir / "kill", prune, pruning, 2);
  const auto prune_fails = fail_everywhere(p.dir / "fail", prune, pruning);
  CHECK(cut_everywhere(p.dir / "cut", prune, pruning) == 0);  // no rename: nothing a power cut can lose

  // Case 3: a withdrawal under a rollback hold (the rolled-away-from generation had also updated 123):
  // only the withdrawn package goes, the rest is carried, the hold stays.
  Game h("deploy_faults_hold");
  const Workshop wh(h);
  rolled_back_from_update(h, wh);
  const sfs::path hold = h.dir / "hold-before";
  copy_tree(h.root, hold);
  const Command releasing = [&wh](const sfs::path& root, nl::fs::FileSystem* disk) { return start_apply(root, wh, {"124"}, disk); };
  const auto hold_kills = interrupt_everywhere(h.dir / "kill", hold, releasing, 2);
  const auto hold_fails = fail_everywhere(h.dir / "fail", hold, releasing);
  CHECK(cut_everywhere(h.dir / "cut", hold, releasing) > 2);
  std::printf("  interrupted / failed at every change: carried forward %llu / %llu, pruned copy %llu / %llu, withdrawal under a hold %llu / %llu\n",
              carry_kills, carry_fails, prune_kills, prune_fails, hold_kills, hold_fails);
  CHECK(carry_kills > 10);
  CHECK(carry_fails > 10);
  CHECK(prune_kills > 5);
  CHECK(prune_fails > 5);
  CHECK(hold_kills > 10);
  CHECK(hold_fails > 10);
}

// --- ADR 0392: an account switch and a re-check cost what changed, not what is installed -------------

namespace {

// Another root-files package, as a second Steam account's subscription would bring.
Pkg other_mods(const std::string& version, const Files& files) {
  return {"test-mods-b", version, "[\"root-files\"]", ", \"root_files\": [{\"path\": \"rtx-remix/mods/test_mod_b\"}]", files};
}
const std::string kModB = "native/root/rtx-remix/mods/test_mod_b/";
const std::string kModDirB = "rtx-remix/mods/test_mod_b/";

// A game with a runtime and two root-files packages, each account wanting one of them. `size` is the
// size of each package's big texture.
struct Accounts {
  Accounts(const Game& game, std::size_t size) : g(game), a(size, 'a'), b(size, 'b') {
    g.add("runtime.gma", runtime("1.0.0", "MZ" + std::string(size, 'r')));
    g.add("mods.gma", mods("1.0.0", {{kMod + "mod.usda", "#usda a\n"}, {kMod + "a.dds", a}}));
    g.add("modsb.gma", other_mods("1.0.0", {{kModB + "mod.usda", "#usda b\n"}, {kModB + "b.dds", b}}));
  }
  void first() const { g.allow({"garrysmod/addons/runtime.gma", "garrysmod/addons/mods.gma"}); }
  void second() const { g.allow({"garrysmod/addons/runtime.gma", "garrysmod/addons/modsb.gma"}); }

  const Game& g;
  std::string a, b;
};

void later_time(const sfs::path& file) {
  sfs::last_write_time(file, sfs::last_write_time(file) + std::chrono::seconds(10));
}

}  // namespace

TEST_CASE("deploy: an account switch moves packages aside and back without reading or unpacking them (ADR 0392)") {
  Game g("deploy_switch");
  const Accounts accounts(g, std::size_t{1} << 20);
  accounts.first();
  REQUIRE(apply_at(g.root).outcome == "deployed");

  accounts.second();
  const auto to_second = apply_at(g.root);
  CHECK(to_second.outcome == "deployed");
  CHECK(has_change(to_second, "remove", kModDir + "a.dds"));
  CHECK(to_second.verified_bytes == 0);  // a.dds moved aside unread; the unchanged runtime's payload is not read either
  CHECK(to_second.unpacked_bytes >= accounts.b.size());  // b is new to this install
  CHECK(g.read(kModDirB + "b.dds") == accounts.b);
  CHECK(!g.has(kModDir + "a.dds"));

  accounts.first();
  nl::fs::Counting counting(nl::fs::win32());
  const auto to_first = apply_at(g.root, &counting);
  CHECK(to_first.outcome == "deployed");
  CHECK(to_first.unpacked_bytes == 0);  // a's files came back from the rollback copy
  CHECK(to_first.verified_bytes == 0);
  CHECK(mentions(to_first.notes, "2 files (" + std::to_string(accounts.a.size() + 8) + " bytes) moved back from the rollback copy"));
  CHECK(has_change(to_first, "add", kModDir + "a.dds"));
  CHECK(g.read(kModDir + "a.dds") == accounts.a);
  CHECK(!g.has(kModDirB + "b.dds"));
  CHECK(!g.has("native-loader/staging"));

  accounts.second();
  const auto again = apply_at(g.root);
  CHECK(again.outcome == "deployed");
  CHECK(again.unpacked_bytes == 0);
  CHECK(g.read(kModDirB + "b.dds") == accounts.b);

  // Every record matches its file, nothing waits for deletion, and the next start has nothing to do.
  const auto j = g.journal();
  CHECK(j.retired.empty());
  CHECK(nl::deploy::status(g.root, true).drift.empty());
  const auto settled = apply_at(g.root);
  CHECK(settled.outcome == "unchanged");
  CHECK(settled.operations == 0);
  CHECK(settled.verified_bytes == 0);
}

TEST_CASE("deploy: a rollback copy that changed since it was moved aside is unpacked again (ADR 0392)") {
  Game g("deploy_switch_changed_copy");
  const Accounts accounts(g, 4096);
  accounts.first();
  REQUIRE(apply_at(g.root).outcome == "deployed");
  accounts.second();
  REQUIRE(apply_at(g.root).outcome == "deployed");
  // The rollback copy of a.dds no longer has the time recorded: it is not trusted, and comes from the package.
  const auto aside = sfs::path(nl::fs::join(g.root, "native-loader/backup/2/" + kModDir + "a.dds"));
  REQUIRE(sfs::exists(aside));
  write_file(aside, std::string(4096, 'x'));
  // GitHub's runner keeps a file's time through a same-size rewrite this soon after a deployment (its clock moves in
  // 15.6 ms steps), so the test moves the time on, as any later edit would.
  later_time(aside);
  accounts.first();
  const auto back = apply_at(g.root);
  CHECK(back.outcome == "deployed");
  CHECK(back.unpacked_bytes == accounts.a.size());  // a.dds unpacked; mod.usda still came from the copy
  CHECK(mentions(back.notes, "1 files (8 bytes) moved back from the rollback copy"));
  CHECK(g.read(kModDir + "a.dds") == accounts.a);
  CHECK(apply_at(g.root).outcome == "unchanged");
}

TEST_CASE("deploy: a file whose time changed is read once and its record takes the new time (ADR 0392)") {
  Game g("deploy_new_time");
  const Accounts accounts(g, std::size_t{1} << 20);
  accounts.first();
  REQUIRE(apply_at(g.root).outcome == "deployed");
  const auto file = sfs::path(nl::fs::join(g.root, kModDir + "a.dds"));
  later_time(file);  // the same bytes: a copy tool, a restore or a drive's own time keeping

  const auto first = apply_at(g.root);
  CHECK(first.outcome == "unchanged");
  CHECK(first.verified_bytes == accounts.a.size());  // read once
  CHECK(mentions(first.notes, "1 files have the bytes the loader placed but a new time"));
  const auto j = g.journal();
  const auto record = std::find_if(j.current->files.begin(), j.current->files.end(),
                                   [&](const nl::journal::File& f) { return f.path == kModDir + "a.dds"; });
  REQUIRE(record != j.current->files.end());
  CHECK(record->mtime == nl::fs::stat(file).mtime);

  nl::fs::Counting counting(nl::fs::win32());
  const auto second = apply_at(g.root, &counting);
  CHECK(second.outcome == "unchanged");
  CHECK(second.verified_bytes == 0);  // trusted by size and time again
  CHECK(counting.operations() == 0);
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("deploy: an update moves the files it replaces aside without reading them (ADR 0392)") {
  Game g("deploy_replace_unread");
  const std::string one(std::size_t{1} << 20, '1'), two(std::size_t{1} << 20, '2');
  g.add("runtime.gma", runtime("1.0.0", "MZ-one"));
  g.add("mods.gma", mods("1.0.0", {{kMod + "a.dds", one}}));
  g.allow({"garrysmod/addons/runtime.gma", "garrysmod/addons/mods.gma"});
  REQUIRE(apply_at(g.root).outcome == "deployed");
  g.add("mods.gma", mods("1.1.0", {{kMod + "a.dds", two}}));
  const auto update = apply_at(g.root);
  CHECK(update.outcome == "deployed");
  CHECK(has_change(update, "replace", kModDir + "a.dds"));
  CHECK(update.verified_bytes < 1024);
  CHECK(g.read(kModDir + "a.dds") == two);
  CHECK(nl::deploy::rollback(g.root).outcome == "rolled-back");
  CHECK(g.read(kModDir + "a.dds") == one);
}

TEST_CASE("deploy: a withdrawn file the player changed is still left in place (ADR 0392)") {
  Game g("deploy_withdraw_edited");
  const Accounts accounts(g, 4096);
  accounts.first();
  REQUIRE(apply_at(g.root).outcome == "deployed");
  // One edit changes the size, the other only the bytes and the time: both are read and kept by the player.
  write_file(nl::fs::join(g.root, kModDir + "mod.usda"), "#usda a, edited by the player\n");
  write_file(nl::fs::join(g.root, kModDir + "a.dds"), std::string(4096, 'e'));
  // GitHub's runner keeps a file's time through a same-size rewrite this soon after a deployment (its clock moves in
  // 15.6 ms steps), so the test moves the time on, as any later edit would.
  later_time(sfs::path(nl::fs::join(g.root, kModDir + "a.dds")));
  accounts.second();
  const auto withdrawn = apply_at(g.root);
  CHECK(withdrawn.outcome == "deployed");
  CHECK(g.read(kModDir + "mod.usda") == "#usda a, edited by the player\n");
  CHECK(g.read(kModDir + "a.dds") == std::string(4096, 'e'));
  CHECK(!has_change(withdrawn, "remove", kModDir + "a.dds"));
}

TEST_CASE("deploy faults: an account switch back, taken from the rollback copy, interrupted or failing anywhere (ADR 0392)") {
  Game g("deploy_kill_switch");
  const Accounts accounts(g, 64);
  accounts.first();
  REQUIRE(apply_at(g.root).outcome == "deployed");
  accounts.second();
  REQUIRE(apply_at(g.root).outcome == "deployed");
  accounts.first();
  const sfs::path before = g.dir / "before";
  copy_tree(g.root, before);
  {
    // The copies keep the files' times, so every run below takes a's files back from the rollback copy.
    const sfs::path probe = g.dir / "probe";
    copy_tree(before, probe);
    const auto r = apply_at(probe);
    REQUIRE(r.outcome == "deployed");
    REQUIRE(r.unpacked_bytes == 0);
  }
  CHECK(interrupt_everywhere(g.dir / "kill", before, kApply, 2) > 10);
  CHECK(fail_everywhere(g.dir / "fail", before, kApply) > 10);
}

TEST_CASE("deploy: a package whose archive moved keeps its deployment and its record follows the archive (ADR 0392)") {
  Game g("deploy_moved_archive");
  version_1(g);
  REQUIRE(apply_at(g.root).outcome == "deployed");
  sfs::rename(g.root / "garrysmod" / "addons" / "mods.gma", g.root / "garrysmod" / "addons" / "mods-renamed.gma");
  g.allow({"garrysmod/addons/runtime.gma", "garrysmod/addons/mods-renamed.gma"});
  const auto moved = apply_at(g.root);
  CHECK(moved.outcome == "unchanged");
  CHECK(moved.unpacked_bytes == 0);
  CHECK(mentions(moved.notes, "1 packages are deployed as they are from an archive in another place"));
  const auto j = g.journal();
  CHECK(sfs::path(package_in(*j.current, "test-mods").location).filename() == "mods-renamed.gma");
  nl::fs::Counting counting(nl::fs::win32());
  const auto again = apply_at(g.root, &counting);
  CHECK(again.outcome == "unchanged");
  CHECK(counting.operations() == 0);
}

TEST_CASE("deploy: enhancement source failure during conversion keeps the working copy intact") {
  EnhancementGame g("g53_bad");
  g.carrier(false);
  const auto pkg = mods("1.0.0", {{kMod + "mod.usda", "stage"}, {kMod + "a.dds", "good"}});
  write_gma(g.archive(), pkg);
  REQUIRE(apply_at(g.root).outcome == "deployed");
  g.carrier(true);
  nl::test::FixtureArchive damaged;
  damaged.files = {{"native/manifest.json", manifest_of(pkg)}, {kMod + "mod.usda", "stage"}, {kMod + "a.dds", "bad!"}};
  write_file(g.archive(), nl::test::build_gma(damaged));
  const auto kept = nl::startup::prepare(g.root, GetCurrentProcessId());
  CHECK(kept.deployment.outcome == "kept");
  CHECK(!kept.deployment.mounts);
  CHECK(g.read(kModDir + "a.dds") == "good");
  CHECK(g.journal().current->number == 1);
  CHECK(!g.has("native-loader/backup"));
}

TEST_CASE("deploy: enhancement conversion keeps different rollback bytes and a fallback carrier expands again") {
  EnhancementGame g("g53_chg");
  g.carrier(false);
  write_gma(g.archive(), mods("1.0.0", {{kMod + "a.dds", "yesterday"}}));
  REQUIRE(apply_at(g.root).outcome == "deployed");
  g.carrier(true);
  write_gma(g.archive(), mods("1.1.0", {{kMod + "a.dds", "today"}}));
  {
    const auto changed = apply_at(g.root);
    REQUIRE(changed.mounts && changed.outcome == "deployed");
    CHECK(!g.has(kModDir + "a.dds"));
    CHECK(g.read("native-loader/backup/2/" + kModDir + "a.dds") == "yesterday");
  }
  REQUIRE(nl::deploy::rollback(g.root, with(&g_fast)).outcome == "rolled-back");
  CHECK(g.read(kModDir + "a.dds") == "yesterday");
  g.carrier(false);
  const auto expanded = apply_at(g.root);
  CHECK(expanded.outcome == "deployed" && !expanded.mounts);
  CHECK(g.read(kModDir + "a.dds") == "today");
}

TEST_CASE("deploy: enhancement selection is rebuilt if a late staging failure removes the capable runtime") {
  EnhancementGame g("g53_plan");
  g.carrier(true);
  write_gma(g.archive(), mods("1.0.0", {{kMod + "a.dds", "trusted"}}));
  // Damage the carrier's last payload character, leaving its manifest readable. The first
  // pass can prepare a registry, but that registry must disappear along with this runtime.
  const auto file = g.root / "garrysmod/addons/carrier.gma";
  auto bytes = nl::fs::read_file(file, 1 << 20);
  const auto offset = bytes.find("MZ-reader");
  REQUIRE(offset != std::string::npos);
  bytes[offset] = 'Z';
  write_file(file, bytes);
  const auto result = apply_at(g.root, &g_fast);
  REQUIRE(result.outcome == "deployed" && result.packages.size() == 1);
  CHECK(!result.mounts && result.unpacked_bytes >= 7);
  CHECK(g.read(kModDir + "a.dds") == "trusted");
}

TEST_CASE("deploy faults: updates that keep or link files can retire a redundant enhancement atomically") {
  EnhancementGame g("g53_fault");
  g.carrier(false);
  write_gma(g.archive(), mods("1.0.0", {{kMod + "mod.usda", "stage"}, {kMod + "textures/a.dds", "good"}}));
  REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
  g.carrier(true);
  // The archive stays outside the tree copied at each interruption. Warm its independent
  // verification receipt once so the fault tests compare only the deployment transaction.
  {
    const auto config = nl::config::load(g.root);
    const auto env = nl::discovery::environment_in_library(g.root);
    const auto plan = nl::planner::make_plan(nl::planner::consider(nl::discovery::discover(config, env)),
                                              config, *nl::manifest::parse_version(nl::version()));
    const auto item = std::find_if(plan.decisions.begin(), plan.decisions.end(), [](const auto& d) {
      return d.active && d.item.candidate.label == "738";
    });
    REQUIRE(item != plan.decisions.end());
    nl::enhancements::Registry warm;
    warm.add(*item, {kModDir + "textures/a.dds"}, g.root, false);
  }
  Workshop fixture(g);
  fixture.content = g.archive().parent_path().parent_path();
  fixture.acf = g.dir / "steamapps/workshop/appworkshop_4000.acf";
  const Command convert = [&](const sfs::path& root, nl::fs::FileSystem* disk) {
    return start_apply(root, fixture, {}, disk);
  };
  CHECK(interrupt_everywhere(g.dir / "interrupted", g.root, convert, 1) > 5);
  CHECK(fail_everywhere(g.dir / "fail", g.root, convert) > 5);
  CHECK(cut_everywhere(g.dir / "cut", g.root, convert) > 1);
}

TEST_CASE("deploy: enhancement rollback of ordinary Workshop add-ons needs no previous archive") {
  for (const auto& kind : {std::string("lua"), std::string("explicit"), std::string("loose"), std::string("legacy"), std::string("wrapped")}) {
    EnhancementGame g("g53_phys");
    const bool listed = kind == "explicit" || kind == "wrapped";
    if (listed) {
      write_file(g.root / "native-loader/config.json",
                 R"({"schema":1,"allow":{"local":["garrysmod/addons/carrier.gma"],"workshop":["738"]},"workshop":{"account":"off"}})");
    }
    g.carrier(kind != "legacy");
    const std::string path = kind == "lua" ? "garrysmod/addons/pack/lua/autorun/test.lua" :
                             kModDir + (kind == "loose" ? "scene.usdz" : "a.dds");
    const auto version = [&](const std::string& number, const std::string& data) {
      auto p = mods(number, {{"native/root/" + path, data}});
      if (kind == "lua") {
        p.kinds = R"(["lua-addon"])";
        p.extra = R"(,"root_files":[{"path":"garrysmod/addons/pack"}])";
      }
      if (kind == "wrapped" && number == "1.0.0") {
        // A two-file GMAD (manifest_of(p), a.dds = "first"), Python lzma.FORMAT_ALONE
        // with the declared 64-bit unpacked size, then GMod's 8-byte footer.
        static constexpr char wrapped[] =
            "\x5d\x00\x00\x80\x00\xab\x01\x00\x00\x00\x00\x00\x00\x00\x23\x93\x44\x25\xc8\xa5\xba\xe3"
            "\xc0\x3b\x67\xf3\x71\x8e\x3e\x37\xb2\xdc\xec\x18\xce\x5e\x1a\xbf\x28\x98\x90\x3a\x30\xf9"
            "\x52\xd5\x5d\x0d\x51\x74\x74\xc6\x5a\x12\xb7\x24\x86\xbc\x03\xf0\xa5\x04\xce\xe0\x42\xab"
            "\xb3\x6c\xde\x58\x1b\x8d\x0c\x60\x58\x96\x30\xf0\x6a\x89\x11\xf7\xa9\xf2\x07\x96\xf8\x8d"
            "\xa2\x1f\xf5\x7e\x48\x60\xfd\xb7\x81\x27\x88\x5a\xc5\x7d\x28\x5d\xfe\xed\x95\x70\xa2\x7c"
            "\x3f\x83\xae\x44\x19\x1e\x0c\x9f\x7c\x8c\xa5\x10\xa3\xde\x8d\x21\xf9\x83\x68\x2c\xfb\x47"
            "\x2d\x2b\x93\x63\x33\x9c\x52\x16\x0f\xd1\xeb\x2a\xa6\x06\xda\x2b\x4e\x8b\x25\x55\xf4\x5b"
            "\x1c\xd9\x6f\xb5\x43\x89\x4b\x06\x30\x1a\x4b\x98\xec\x1b\xb6\x22\x2d\xd9\x28\xbd\x63\xc7"
            "\x3b\xa3\x06\xe2\x92\x31\x02\xf9\xcd\x40\xd3\x51\x23\xfe\x25\x2e\x9b\xde\x72\x6b\x5c\x71"
            "\x91\x96\xed\x6d\xc8\x3e\xc4\xa1\x80\x70\xe4\x3b\x64\x36\xb3\xfd\xa8\x9a\x63\xfe\x4d\x58"
            "\x20\x25\xd6\xbd\xab\xa2\x23\x30\x0c\x90\xfc\x62\xfd\x42\x15\x43\x12\x39\x94\x89\xbb\x22"
            "\x8a\xf5\xa8\xe2\x7a\x29\x46\xc4\x78\xf2\xc7\xb3\x18\x25\x93\x11\xd9\xe5\x80\x33\xb6\x21"
            "\x0d\xf5\x8a\x97\x4f\x6a\xd3\x1e\xe3\x8e\x7d\xad\x9c\x71\xee\x28\xef\xd7\xac\x03\x4b\x79"
            "\x21\x80\xb7\xdb\xcd\x03\xeb\xfe\xf8\x12\x19\xc8\xab\x01\x00\x00\xce\xca\xef\xbe";
        write_file(g.archive(), std::string(wrapped, sizeof(wrapped) - 1));
        CHECK(nl::package::load(nl::package::open_archive(g.archive())).manifest_sha256 == nl::sha256::of(manifest_of(p)));
      } else {
        write_gma(g.archive(), p);
      }
      const auto started = apply_at(g.root, &g_fast);
      REQUIRE(started.outcome == "deployed" && !started.mounts);
      CHECK(g.read(path) == data);
    };
    version("1.0.0", "first");
    version("1.1.0", "second");
    REQUIRE(nl::deploy::rollback(g.root, with(&g_fast)).outcome == "rolled-back");
    CHECK(g.read(path) == "first");
    CHECK(nl::deploy::status(g.root, true).drift.empty());
  }
}

TEST_CASE("deploy: enhancement storage conversion alone preserves the previous rollback generation") {
  EnhancementGame g("g53_prev");
  g.carrier(true);
  const auto allow_explicit = [&](bool enabled) {
    write_file(g.root / "native-loader/config.json",
               std::string(R"({"schema":1,"allow":{"local":["garrysmod/addons/carrier.gma"],"workshop":[)") +
               (enabled ? "\"738\"" : "") + R"(]},"workshop":{"account":"off"}})");
  };
  allow_explicit(true);
  write_gma(g.archive(), mods("1.0.0", {{kMod + "mod.usda", "old"}, {kMod + "a.dds", "old bytes"}}));
  REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
  write_gma(g.archive(), mods("1.1.0", {{kMod + "mod.usda", "new"}, {kMod + "a.dds", "new bytes"}}));
  REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
  const auto before = g.journal();
  REQUIRE(before.previous && before.previous->number == 1);
  allow_explicit(false);
  {
    const auto converted = apply_at(g.root, &g_fast);
    REQUIRE(converted.outcome == "deployed" && converted.mounts);
    CHECK(!g.has(kModDir + "a.dds"));
    const auto after = g.journal();
    REQUIRE(after.previous && after.previous->number == before.previous->number);
    CHECK(after.previous_backup == before.previous_backup);
    CHECK(g.read(after.previous_backup + "/" + kModDir + "a.dds") == "old bytes");
  }
  REQUIRE(nl::deploy::rollback(g.root, with(&g_fast)).outcome == "rolled-back");
  CHECK(g.read(kModDir + "a.dds") == "old bytes");
  CHECK(g.read(kModDir + "mod.usda") == "old");
}

TEST_CASE("deploy: enhancement data with a same-size, same-time edit follows normal edit preservation") {
  EnhancementGame g("g53_edit");
  g.carrier(false);
  const auto changed = kModDir + "changed.dds";
  const auto same = kModDir + "same.dds";
  write_gma(g.archive(), mods("1.0.0", {{kMod + "changed.dds", "old"}, {kMod + "same.dds", "old"}}));
  REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
  for (const auto& file : {changed, same}) {
    const auto path = g.root / file;
    const auto timestamp = sfs::last_write_time(path);
    write_file(path, "mod");
    sfs::last_write_time(path, timestamp);
  }
  g.carrier(true);
  write_gma(g.archive(), mods("1.1.0", {{kMod + "changed.dds", "new"}, {kMod + "same.dds", "old"}}));
  const auto up = apply_at(g.root, &g_fast);
  REQUIRE(up.outcome == "deployed" && !up.mounts);
  for (const auto& file : {changed, same}) {
    CHECK(has_change(up, "put-back", file));
    CHECK(g.read("native-loader/backup/edits/2/" + file) == "mod");
  }
  CHECK(g.read(changed) == "new" && g.read(same) == "old");
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("deploy: enhancement migration prunes an already missing shared name without losing the previous target") {
  EnhancementGame g("g53_miss");
  const auto config = g.root / "native-loader/config.json";
  const auto automatic = g.read("native-loader/config.json");
  write_file(config, R"({"schema":1,"allow":{"local":["garrysmod/addons/carrier.gma"],"workshop":["738"]},"workshop":{"account":"off"}})");
  g.carrier(true);
  write_gma(g.archive(), mods("1.0.0", {{kMod + "a.dds", "gone"}, {kMod + "b.dds", "also mounted"}}));
  REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
  g.carrier(true, "1.1.2");
  REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
  REQUIRE(g.journal().previous && g.journal().previous->number == 1);
  sfs::remove(g.root / (kModDir + "a.dds"));
  write_file(config, automatic);
  const auto converted = apply_at(g.root, &g_fast);
  REQUIRE(converted.outcome == "deployed" && converted.mounts && converted.mounts->count() == 2);
  const auto state = g.journal();
  REQUIRE(state.previous && state.previous->number == 1);
  CHECK(std::none_of(state.previous->files.begin(), state.previous->files.end(),
                     [](const auto& f) { return f.package == "test-mods"; }));
  CHECK(!g.has(kModDir + "a.dds") && !g.has(kModDir + "b.dds"));
  CHECK(nl::deploy::rollback(g.root, with(&g_fast)).outcome == "rolled-back");
}

TEST_CASE("deploy: enhancement rollback refuses a missing archive even after both records are lost") {
  for (bool legacy : {false, true}) {
    EnhancementGame g("g53_lost");
    const auto old = mods("1.0.0", {{kMod + "mod.usda", "old"}, {kMod + "a.dds", "archived"}});
    const auto base = "native-loader/enhancements/" + nl::sha256::of(manifest_of(old));
    g.carrier(!legacy);
    write_gma(g.archive(), old);
    REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
    g.carrier(true, "1.1.2");
    if (!legacy) write_gma(g.archive(), mods("1.1.0", {{kMod + "mod.usda", "new"}, {kMod + "a.dds", "updated"}}));
    const auto current = apply_at(g.root, &g_fast);
    REQUIRE(current.outcome == "deployed" && current.mounts);
    REQUIRE(sfs::remove(g.root / (base + ".manifest")));
    sfs::remove(g.root / (base + ".verified"));
    sfs::remove(g.archive());
    CHECK(nl::deploy::rollback(g.root, with(&g_fast)).outcome == "refused");
    CHECK(g.journal().current->number == current.generation);
    CHECK(g.read(kModDir + "mod.usda") == (legacy ? "old" : "new"));
    write_gma(g.archive(), old);
    REQUIRE(nl::deploy::rollback(g.root, with(&g_fast)).outcome == "rolled-back");
    CHECK(g.read(kModDir + "mod.usda") == "old");
    CHECK(g.has(kModDir + "a.dds") == legacy);
  }
}

TEST_CASE("deploy: enhancement interrupted metadata writes preserve foreign files and permit cache hits") {
  EnhancementGame g("g53_temp");
  g.carrier(true);
  const auto pkg = mods("1.0.0", {{kMod + "a.dds", "data"}});
  const auto base = "native-loader/enhancements/" + nl::sha256::of(manifest_of(pkg));
  write_file(g.root / (base + ".manifest.tmp"), "partial");
  write_file(g.root / (base + ".verified.tmp"), "unknown");
  write_gma(g.archive(), pkg);
  const auto installed = apply_at(g.root, &g_fast);
  REQUIRE(installed.outcome == "deployed" && installed.mounts);
  const auto warm = apply_at(g.root, &g_fast);
  REQUIRE(warm.outcome == "unchanged" && warm.mounts);
  if (nl::gma::FileSource(g.archive()).identity()) CHECK(warm.mounts->cache_hits() == 1);
  CHECK(g.read(base + ".manifest") == manifest_of(pkg));
  CHECK(g.read(base + ".manifest.tmp") == "partial");
  CHECK(g.read(base + ".verified.tmp") == "unknown");
}

TEST_CASE("deploy: enhancement metadata is retired only when unreferenced and intact") {
  for (const bool changed : {false, true}) {
    EnhancementGame g("g53_record");
    g.carrier(true);
    const auto one = mods("1.0.0", {{kMod + "a.dds", "a"}});
    const auto two = mods("1.1.0", {{kMod + "a.dds", "b"}});
    const auto three = mods("1.2.0", {{kMod + "a.dds", "c"}});
    const auto prefix = [](const Pkg& p) { return "native-loader/enhancements/" + nl::sha256::of(manifest_of(p)); };
    const auto before = prefix(one);
    const auto install = [&](const Pkg& p) {
      write_gma(g.archive(), p);
      REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
    };
    install(one);
    install(two);
    REQUIRE(g.read(before + ".manifest") == manifest_of(one));
    if (changed) {
      write_file(g.root / (before + ".manifest"), "edited");
      // Even an edit which still looks like a valid receipt must survive.
      auto stamp = g.has(before + ".verified") ? g.read(before + ".verified") : std::string(64, 'a');
      stamp[20] = stamp[20] == 'a' ? 'b' : 'a';
      write_file(g.root / (before + ".verified"), stamp);
    }
    install(three);
    CHECK(g.has(before + ".manifest") == changed);
    CHECK(g.has(before + ".verified") == changed);
    REQUIRE(g.has(prefix(two) + ".manifest"));
    REQUIRE(g.has(prefix(three) + ".manifest"));
    REQUIRE(nl::deploy::uninstall(g.root, with(&g_fast)).ok());
    for (const auto* pkg : {&two, &three}) {
      CHECK(!g.has(prefix(*pkg) + ".manifest"));
      CHECK(!g.has(prefix(*pkg) + ".verified"));
    }
    CHECK(g.has(before + ".manifest") == changed);
    CHECK(g.has(before + ".verified") == changed);
  }
}

TEST_CASE("deploy: enhancement rollback ignores a stale receipt after complete physical redeployment") {
  EnhancementGame g("g53_stale");
  g.carrier(true);
  const auto path = kModDir + "a.dds";
  write_gma(g.archive(), mods("1.0.0", {{kMod + "a.dds", "archived"}}));
  REQUIRE(apply_at(g.root, &g_fast).mounts != nullptr);
  write_file(g.root / "native-loader/config.json",
             R"({"schema":1,"allow":{"local":["garrysmod/addons/carrier.gma"],"workshop":["738"]},"workshop":{"account":"off"}})");
  REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
  REQUIRE(g.read(path) == "archived");
  write_gma(g.archive(), mods("1.1.0", {{kMod + "a.dds", "updated"}}));
  REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
  REQUIRE(g.read(path) == "updated");
  // The old archive no longer exists. Its remaining marker must not block physical rollback.
  REQUIRE(nl::deploy::rollback(g.root, with(&g_fast)).outcome == "rolled-back");
  CHECK(g.read(path) == "archived");
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("deploy: enhancement held after a rollback needs the subscription even if later allowlisted") {
  EnhancementGame g("g53_held");
  g.carrier(true);
  write_gma(g.archive(), mods("1.0.0", {{kMod + "a.dds", "texture"}}));
  REQUIRE(apply_at(g.root, &g_fast).mounts != nullptr);
  g.carrier(true, "1.1.2");
  REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
  REQUIRE(nl::deploy::rollback(g.root, with(&g_fast)).outcome == "rolled-back");
  write_file(g.root / "native-loader/config.json",
             R"({"schema":1,"allow":{"local":["garrysmod/addons/carrier.gma"],"workshop":["738"]},"workshop":{"account":"off"}})");
  const auto held = nl::startup::prepare(g.root, GetCurrentProcessId());
  REQUIRE(held.deployment.outcome == "held");
  REQUIRE(held.deployment.mounts && held.deployment.mounts->count() == 1);
  CHECK(!g.has(kModDir + "a.dds"));
  g.record(false);
  const auto unsubscribed = nl::startup::prepare(g.root, GetCurrentProcessId());
  CHECK(!unsubscribed.deployment.mounts);
}

TEST_CASE("deploy: enhancement rollback rechecks a reclassified item and keeps authorized materialized bytes") {
  EnhancementGame g("g53_auth");
  g.carrier(true);
  const auto path = kModDir + "a.dds";
  write_gma(g.archive(), mods("1.0.0", {{kMod + "a.dds", "texture"}}));
  REQUIRE(apply_at(g.root, &g_fast).mounts != nullptr);
  REQUIRE(!g.has(path));
  g.carrier(true, "1.1.2");
  write_file(g.root / "native-loader/config.json",
             R"({"schema":1,"allow":{"local":["garrysmod/addons/carrier.gma"],"workshop":["738"]},"workshop":{"account":"off"}})");
  REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
  REQUIRE(g.read(path) == "texture");
  const auto timestamp = sfs::last_write_time(g.root / path);
  g.record(false);
  CHECK(nl::deploy::rollback(g.root, with(&g_fast)).outcome == "refused");
  CHECK(g.journal().current->number == 2);
  g.record(true);
  TightDisk tight({0, 1ull << 40});
  const auto rolled = nl::deploy::rollback(g.root, with(&tight));
  REQUIRE(rolled.outcome == "rolled-back");
  CHECK(rolled.unpacked_bytes == 0 && !rolled.mounts);
  CHECK(g.read(path) == "texture" && sfs::last_write_time(g.root / path) == timestamp);
  CHECK(!has_change(rolled, "remove", path));
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("deploy: enhancement DDS reader mounts ordinary textures and leaves complex surfaces loose") {
  EnhancementGame g("g53_shapes");
  g.carrier(true);
  // The shape discriminator only needs the DDS header and its DX10 extension.
  std::string planar(148, '\0');
  planar.replace(0, 4, "DDS ");
  planar[4] = 124;
  planar[12] = planar[16] = 1;
  planar[76] = 32;
  planar[80] = 4;
  planar.replace(84, 4, "DX10");
  planar[128] = 28;
  planar[132] = 3;
  planar[140] = 1;
  auto cube = planar, volume = planar, array = planar, legacy_cube = planar;
  cube[136] = 4;
  volume[132] = 4;
  volume[24] = 2;
  array[140] = 3;
  legacy_cube.replace(84, 4, "DXT1");
  legacy_cube[113] = 2;
  write_gma(g.archive(), mods("1.0.0", {{kMod + "mod.usda", "stage"}, {kMod + "surface.DDS", planar},
                                       {kMod + "cube.dds", cube}, {kMod + "volume.dds", volume},
                                       {kMod + "array.dds", array}, {kMod + "legacy.dds", legacy_cube}}));
  for (int pass = 0; pass < 2; ++pass) {
    const auto report = apply_at(g.root, &g_fast);
    REQUIRE(report.outcome == (pass ? "unchanged" : "deployed") && report.mounts);
    CHECK(report.mounts->count() == 1 && report.mounts->bytes() == planar.size());
    CHECK(!g.has(kModDir + "surface.DDS"));
    CHECK(g.read(kModDir + "cube.dds") == cube);
    CHECK(g.read(kModDir + "volume.dds") == volume);
    CHECK(g.read(kModDir + "array.dds") == array);
    CHECK(g.read(kModDir + "legacy.dds") == legacy_cube);
    if (pass) CHECK(report.unpacked_bytes == 0 && report.operations == 0);
  }
}

TEST_CASE("deploy: enhancement migration keeps an older item's physical rollback with an identical manifest") {
  EnhancementGame g("g53_alias");
  const auto pkg = mods("1.0.0", {{kMod + "a.dds", "shared"}});
  const auto path = kModDir + "a.dds";
  g.carrier(false);
  write_gma(g.archive(), pkg);
  REQUIRE(apply_at(g.root, &g_fast).outcome == "deployed");
  // The user switches between two subscriptions publishing exactly the same package.
  const auto other = g.archive().parent_path().parent_path() / "739" / "enhancement.gma";
  write_gma(other, pkg);
  write_file(g.dir / "steamapps/workshop/appworkshop_4000.acf",
             R"("AppWorkshop" { "WorkshopItemsInstalled" { "739" { "size" "1" } } "WorkshopItemDetails" { "739" { "subscribedby" "12345678" } } })");
  g.carrier(true);
  const auto moved = apply_at(g.root, &g_fast);
  REQUIRE(moved.outcome == "deployed" && !moved.mounts);
  CHECK(g.read(path) == "shared");
  const auto again = apply_at(g.root, &g_fast);
  REQUIRE(again.outcome == "unchanged" && !again.mounts);
  CHECK(g.read(path) == "shared");
  // Once that rollback target ages out, the new item can supply its own data.
  g.carrier(true, "1.1.2");
  const auto converted = apply_at(g.root, &g_fast);
  REQUIRE(converted.outcome == "deployed" && converted.mounts);
  CHECK(!g.has(path));
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}

TEST_CASE("deploy: enhancement inventory beyond MAX_PATH survives an interrupted first deployment") {
  EnhancementGame g("g53_long");
  g.carrier(true);
  const auto pkg = mods("1.0.0", {{kMod + "a.dds", "shared"}});
  write_gma(g.archive(), pkg);
  // Keep the game folder itself ordinary. Only the loader's private names need long paths.
  const auto parent = sfs::absolute(g.root).parent_path();
  const auto deep = parent / std::string(parent.native().size() < 180 ? 180 - parent.native().size() : 5, 'g');
  sfs::rename(g.root, deep);
  g.root = deep;
  g.dir = nl::fs::long_path(g.dir);  // let std::filesystem clean up the deepest children too
  const auto inventory = "native-loader/enhancements/" + nl::sha256::of(manifest_of(pkg)) + ".manifest";
  REQUIRE((deep / inventory).native().size() > MAX_PATH);
  nl::fs::Counting disk(g_fast, [](std::uint64_t, std::string_view op) {
    if (op == "write") throw Killed{};
  });
  bool killed = false;
  try { apply_at(g.root, &disk); } catch (const Killed&) { killed = true; }
  REQUIRE(killed);
  CHECK(g.read(inventory) == manifest_of(pkg));
  const auto retry = apply_at(g.root, &g_fast);
  REQUIRE(retry.outcome == "deployed" && retry.mounts && retry.mounts->count() == 1);
  CHECK(!g.has(kModDir + "a.dds"));
  CHECK(nl::deploy::status(g.root, true).drift.empty());
}
