#include "nl/fs.h"
#include "nl/sha256.h"
#include "nl_test.h"

#include <windows.h>

#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <string>
#include <vector>

namespace {

namespace sfs = std::filesystem;

void write(const sfs::path& file, const std::string& bytes) {
  sfs::create_directories(file.parent_path());
  std::ofstream(file, std::ios::binary).write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
}

// Directory junctions need no special rights; mklink is the simplest way to make one.
bool make_junction(const sfs::path& link, const sfs::path& target) {
  const std::string command = "cmd /c mklink /J \"" + link.string() + "\" \"" + target.string() + "\" >nul";
  return std::system(command.c_str()) == 0;
}

// An answer of stat() (or of Listings::stat()), or the error it threw, as text. Listings must answer
// as stat() does: every field for a file; for a folder every field but its time, which NTFS updates in
// the parent folder's index later than in the folder's own record (fs.h).
std::string answer(const std::function<nl::fs::Stat()>& get) {
  try {
    const nl::fs::Stat s = get();
    if (!s.exists) return "missing";
    std::string text = std::string(s.directory ? "folder" : "file") + (s.link ? " link" : "") + (s.readonly ? " read-only" : "");
    if (!s.directory) text += " " + std::to_string(s.size) + " bytes, time " + std::to_string(s.mtime);
    return text;
  } catch (const nl::fs::Error& e) {
    return std::string("error: ") + e.what();
  }
}

bool agrees(nl::fs::Listings& listings, const std::filesystem::path& root, const std::string& relative, const char* when) {
  const std::string want = answer([&] { return nl::fs::stat(nl::fs::join(root, relative)); });
  const std::string got = answer([&] { return listings.stat(relative); });
  if (want != got) std::printf("  %s \"%s\": stat() says %s, the listings %s\n", when, relative.c_str(), want.c_str(), got.c_str());
  return want == got;
}

std::string refusal(const std::function<void()>& check) {
  try {
    check();
  } catch (const nl::fs::Error& e) {
    return e.what();
  }
  return "";
}

}  // namespace

TEST_CASE("fs: stat, hashes and atomic writes (a stale temporary file is replaced)") {
  const auto dir = nl::test::scratch_dir("fs_basics");
  auto& disk = nl::fs::win32();
  const auto file = dir / "state.json";
  CHECK(!nl::fs::stat(file).exists);
  CHECK(!nl::fs::stat(dir / "missing" / "deeper.txt").exists);
  nl::fs::write_atomic(disk, file, "one");
  CHECK(nl::fs::read_file(file, 100) == "one");
  write(dir / "state.json.tmp", "stale");
  nl::fs::write_atomic(disk, file, "two!");
  CHECK(nl::fs::read_file(file, 100) == "two!");
  CHECK(!nl::fs::stat(dir / "state.json.tmp").exists);
  const auto s = nl::fs::stat(file);
  CHECK(s.exists && !s.directory && !s.link && s.size == 4 && s.mtime != 0);
  CHECK(nl::fs::stat(dir).directory);
  const auto h = nl::fs::hash_file(file);
  CHECK(h.size == 4 && h.sha256 == nl::sha256::of("two!"));
  CHECK_THROWS_AS(nl::fs::read_file(file, 3), nl::fs::Error);
  CHECK_THROWS_AS(nl::fs::hash_file(dir), nl::fs::Error);
  CHECK(nl::fs::list(dir).size() == 1);
  CHECK(!nl::fs::empty_directory(dir));
  sfs::create_directories(dir / "empty");
  CHECK(nl::fs::empty_directory(dir / "empty"));
  nl::test::remove_scratch(dir);
}

TEST_CASE("fs: paths longer than MAX_PATH work") {
  const auto dir = nl::test::scratch_dir("fs_long");
  auto& disk = nl::fs::win32();
  std::string relative;
  for (int i = 0; i < 12; ++i) {
    relative += (relative.empty() ? "" : "/") + std::string(30, static_cast<char>('a' + i));
    disk.create_directory(nl::fs::join(dir, relative));
  }
  const auto file = nl::fs::join(dir, relative + "/payload.bin");
  CHECK(file.native().size() > 400);
  {
    const auto writer = disk.create_file(file);
    writer->write("x", 1);
    writer->close();
  }
  CHECK(nl::fs::stat(file).size == 1);
  CHECK(nl::fs::hash_file(file).sha256 == nl::sha256::of("x"));
  disk.move(file, nl::fs::join(dir, relative + "/moved.bin"), false);
  CHECK(nl::fs::read_file(nl::fs::join(dir, relative + "/moved.bin"), 10) == "x");
  nl::fs::remove_tree(disk, nl::fs::join(dir, std::string(30, 'a')));
  CHECK(!nl::fs::stat(nl::fs::join(dir, std::string(30, 'a'))).exists);
  nl::test::remove_scratch(dir);
}

TEST_CASE("fs: an erased name is gone at once while another program has the file open; a loaded DLL stays") {
  const auto dir = nl::test::scratch_dir("fs_erase_open");
  const auto erase = [&](const sfs::path& path, nl::fs::StableFile::Access access) {
    nl::fs::Parents pins(dir);
    nl::fs::StableFile entry(path, access);
    nl::fs::win32().erase(entry, pins);
  };
  const auto folder = dir / "payload", file = folder / "rtx.conf";
  write(file, "payload");
  // As a virus scanner or the search indexer has a new file open: to read, sharing everything.
  const HANDLE scanner = CreateFileW(file.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                     nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  REQUIRE(scanner != INVALID_HANDLE_VALUE);
  erase(file, nl::fs::StableFile::Access::mutate);
  CHECK(!nl::fs::stat(file).exists);
  CHECK(nl::fs::empty_directory(folder));
  erase(folder, nl::fs::StableFile::Access::directory);
  CHECK(!nl::fs::stat(folder).exists);
  CloseHandle(scanner);
  // Payload files have several names (ADR 0312): a DLL that a game has loaded keeps each of them.
  wchar_t system[MAX_PATH]{};
  REQUIRE(GetSystemDirectoryW(system, MAX_PATH));
  const auto dll = dir / "loaded.dll", second = dir / "second.dll";
  sfs::copy_file(sfs::path(system) / "version.dll", dll);
  REQUIRE(CreateHardLinkW(second.c_str(), dll.c_str(), nullptr));
  const HMODULE loaded = LoadLibraryExW(dll.c_str(), nullptr, DONT_RESOLVE_DLL_REFERENCES);
  REQUIRE(loaded);
  for (const auto& name : {dll, second}) {
    CHECK_THROWS_AS(erase(name, nl::fs::StableFile::Access::mutate), nl::fs::Error);
    CHECK(nl::fs::stat(name).exists);
  }
  FreeLibrary(loaded);
  erase(second, nl::fs::StableFile::Access::mutate);
  CHECK(!nl::fs::stat(second).exists && nl::fs::stat(dll).exists);
  nl::test::remove_scratch(dir);
}

TEST_CASE("fs: Counting counts every change, and its hook can make one fail") {
  const auto dir = nl::test::scratch_dir("fs_counting");
  std::uint64_t fail_at = 0;
  nl::fs::Counting disk(nl::fs::win32(), [&](std::uint64_t change, std::string_view) {
    if (change == fail_at) throw nl::fs::Error("injected", 0);
  });
  nl::fs::write_atomic(disk, dir / "a.json", "{}");  // create, write, close, move
  CHECK(disk.operations() == 4);
  fail_at = 6;  // the write of the next one
  CHECK_THROWS_AS(nl::fs::write_atomic(disk, dir / "a.json", "{\"x\": 1}"), nl::fs::Error);
  CHECK(nl::fs::read_file(dir / "a.json", 100) == "{}");  // the target was never touched
  fail_at = 0;
  nl::fs::write_atomic(disk, dir / "a.json", "{\"y\": 2}");  // removes the stale temporary file first
  CHECK(nl::fs::read_file(dir / "a.json", 100) == "{\"y\": 2}");
  CHECK(disk.operations() == 11);
  nl::test::remove_scratch(dir);
}

TEST_CASE("fs: links are refused, and remove_tree removes a junction without following it") {
  const auto dir = nl::test::scratch_dir("fs_links");
  write(dir / "elsewhere" / "keep.txt", "keep");
  sfs::create_directories(dir / "root" / "rtx-remix");
  if (!make_junction(dir / "root" / "rtx-remix" / "mods", dir / "elsewhere")) {
    std::printf("  (skipped: could not create a junction)\n");
    nl::test::remove_scratch(dir);
    return;
  }
  CHECK_THROWS_AS(nl::fs::refuse_links(dir / "root", "rtx-remix/mods/x/mod.usda"), nl::fs::Error);
  nl::fs::refuse_links(dir / "root", "rtx-remix/other/mod.usda");  // missing components are fine
  CHECK(nl::fs::stat(dir / "root" / "rtx-remix" / "mods").link);
  CHECK_THROWS_AS(nl::fs::hash_file(dir / "root" / "rtx-remix" / "mods"), nl::fs::Error);
  nl::fs::remove_tree(nl::fs::win32(), dir / "root");
  CHECK(!nl::fs::stat(dir / "root").exists);
  CHECK(nl::fs::read_file(dir / "elsewhere" / "keep.txt", 100) == "keep");
  nl::test::remove_scratch(dir);
}

TEST_CASE("fs: Listings answer as stat() does, from one listing per folder (ADR 0312)") {
  const auto dir = nl::test::scratch_dir("fs_listings");
  const auto root = dir / "root";
  write(root / "a" / "file.bin", std::string(1000, 'x'));
  write(root / "a" / "empty.bin", "");
  write(root / "a" / "ro.bin", "r");
  CHECK(SetFileAttributesW(nl::fs::long_path(root / "a" / "ro.bin").c_str(), FILE_ATTRIBUTE_READONLY));
  write(root / "a" / "sub" / "deep.txt", "deep");
  sfs::create_directories(root / "a" / "emptydir");
  write(root / "a" / "Mixed.TXT", "m");
  write(root / "a" / "a-rather-long-file-name.txt", "long");  // a short (8.3) name too, where the volume makes them
  write(root / "u" / "plain.txt", "p");
  write(root / "u" / sfs::path(u8"ünï.txt"), "u");  // a name that is not ASCII
  write(root / "v" / sfs::path(u8"é.txt"), "e");         // nothing but such a name
  write(root / "c", "a file where a folder could be");
  write(dir / "elsewhere" / "inside.txt", "i");
  if (!make_junction(root / "a" / "junction", dir / "elsewhere")) std::printf("  (junction checks skipped: none could be made)\n");

  // Every kind of answer: files, folders, a junction and what is behind it, missing names, other cases,
  // short names, names beside ones that are not ASCII, a file where a folder is expected, and paths
  // that are not plain (asked of Windows as they are).
  const std::vector<std::string> paths = {
      "a", "a/file.bin", "a/empty.bin", "a/ro.bin", "a/sub", "a/sub/deep.txt", "a/emptydir", "a/Mixed.TXT", "a/mixed.txt",
      "a/MIXED.TXT", "a/missing.txt", "a/sub/missing/deeper.txt", "a/a-rather-long-file-name.txt", "a/A-RATH~1.TXT",
      "a/junction", "a/junction/inside.txt", "a/junction/missing.txt", "u", "u/plain.txt", "u/missing.txt", "v/missing.txt",
      "c", "c/x", "missing", "missing/x/y", "", "a/./file.bin", "a/../a/file.bin", "a\\file.bin", "a/file.bin/", "a//file.bin",
      "a/file.bin.", "a/file.bin "};
  nl::fs::Listings listings(root);
  for (const std::string& p : paths) CHECK(agrees(listings, root, p, "path"));
  CHECK(listings.counts().listings >= 4);  // root, a, a/sub, u, v, ...
  CHECK(listings.counts().answers > 10);

  // Which questions a listing answers and which go to Windows.
  nl::fs::Listings fresh(root);
  const auto answered = [&](const std::string& p) {
    const auto before = fresh.counts();
    static_cast<void>(fresh.stat(p));
    return fresh.counts().answers == before.answers + 1 && fresh.counts().asked == before.asked;
  };
  CHECK(answered("a/file.bin"));
  CHECK(!answered("a/missing.txt"));  // Windows may have assigned a short alias without a tilde
  CHECK(answered("a/sub"));
  CHECK(!answered("a/mixed.txt"));    // there in another case: the folder may be case-sensitive
  CHECK(!answered("a/A-RATH~1.TXT"));  // possibly a short name
  CHECK(!answered("u/missing.txt"));   // beside a name that is not ASCII
  CHECK(!answered("c/x"));             // c is a file: nothing to list
  CHECK(!answered("a\\file.bin"));     // not a plain relative path

  // refuse_links throws exactly when, and with the words, fs::refuse_links does.
  for (const std::string p : {"a/sub/deep.txt", "a/junction/inside.txt", "a/junction", "missing/x", "c/x", "a/file.bin", "a\\x"}) {
    const std::string want = refusal([&] { nl::fs::refuse_links(root, p); });
    const std::string got = refusal([&] { listings.refuse_links(p); });
    if (want != got) std::printf("  refuse_links differs for \"%s\": \"%s\" / \"%s\"\n", p.c_str(), want.c_str(), got.c_str());
    CHECK(want == got);
  }
  if (nl::fs::stat(root / "a" / "junction").exists) CHECK_THROWS_AS(listings.refuse_links("a/junction/inside.txt"), nl::fs::Error);

  CHECK(listings.empty_directory("a/emptydir"));
  CHECK(!listings.empty_directory("a/sub"));
  CHECK(!listings.empty_directory("v"));  // only a name that is not ASCII, still not empty
  CHECK_THROWS_AS(listings.empty_directory("missing"), nl::fs::Error);  // as list() of a missing folder

  // A snapshot: what changes after a listing shows once the listings are forgotten.
  const auto before = listings.stat("a/file.bin");
  write(root / "a" / "file.bin", std::string(2000, 'y'));
  write(root / "a" / "new.txt", "new");
  CHECK(listings.stat("a/file.bin").size == before.size);
  CHECK(listings.stat("a/new.txt").exists);  // a name absent from the snapshot is queried directly
  listings.forget();
  CHECK(listings.stat("a/file.bin").size == 2000);
  CHECK(listings.stat("a/new.txt").exists);
  CHECK(agrees(listings, root, "a/file.bin", "after forget()"));

  CHECK(SetFileAttributesW(nl::fs::long_path(root / "a" / "ro.bin").c_str(), FILE_ATTRIBUTE_NORMAL));
  nl::fs::remove_tree(nl::fs::win32(), root);
  nl::test::remove_scratch(dir);
}

TEST_CASE("fs: a deployment-shaped tree gets the same verdicts from listings as from stat(), changed or not") {
  // Size changed, time changed, content changed in place, deleted, replaced by a folder, by a junction,
  // and a folder replaced by a file: every path agrees, before and after the changes.
  const auto dir = nl::test::scratch_dir("fs_listings_tree");
  const auto root = dir / "root";
  std::vector<std::string> files;
  for (int mod = 0; mod < 3; ++mod) {
    for (int i = 0; i < 40; ++i) {
      const std::string relative = "rtx-remix/mods/mod" + std::to_string(mod) + "/textures/t" + std::to_string(i) + ".dds";
      write(nl::fs::join(root, relative), "texture " + std::to_string(i));
      files.push_back(relative);
    }
  }
  write(dir / "elsewhere" / "t0.dds", "elsewhere");
  const auto check_all = [&](const char* when) {
    nl::fs::Listings listings(root);
    for (const std::string& f : files) {
      for (std::string p = f;; p = p.substr(0, p.rfind('/'))) {
        CHECK(agrees(listings, root, p, when));
        if (p.find('/') == std::string::npos) break;
      }
    }
  };
  check_all("as written");
  write(nl::fs::join(root, files[1]), "a longer texture than before");      // size
  const HANDLE h = CreateFileW(nl::fs::long_path(nl::fs::join(root, files[2])).c_str(), FILE_WRITE_ATTRIBUTES, 0, nullptr,
                               OPEN_EXISTING, 0, nullptr);
  REQUIRE(h != INVALID_HANDLE_VALUE);
  FILETIME older{0x12345678, 0x01D00000};
  CHECK(SetFileTime(h, nullptr, nullptr, &older));                          // time only
  CloseHandle(h);
  write(nl::fs::join(root, files[3]), "texture X");                         // content, same size
  sfs::remove(nl::fs::join(root, files[4]));                                // deleted
  sfs::remove(nl::fs::join(root, files[5]));
  sfs::create_directories(nl::fs::join(root, files[5]));                    // a folder now
  sfs::remove_all(nl::fs::join(root, "rtx-remix/mods/mod1/textures"));
  write(nl::fs::join(root, "rtx-remix/mods/mod1/textures"), "a file now");  // a folder replaced by a file
  if (!make_junction(nl::fs::join(root, "rtx-remix/mods/mod2/textures2"), dir / "elsewhere")) std::printf("  (no junction)\n");
  sfs::remove_all(nl::fs::join(root, "rtx-remix/mods/mod2/textures"));
  if (!make_junction(nl::fs::join(root, "rtx-remix/mods/mod2/textures"), dir / "elsewhere")) std::printf("  (no junction)\n");
  check_all("after the changes");
  nl::fs::remove_tree(nl::fs::win32(), root);
  nl::test::remove_scratch(dir);
}

TEST_CASE("fs: cleanup refuses a file or junction in place of the tree itself") {
  const auto dir = nl::test::scratch_dir("fs_tree_replaced");
  const auto root = dir / "staging";
  write(root, "user file");
  CHECK_THROWS_AS(nl::fs::remove_tree(nl::fs::win32(), root), nl::fs::Error);
  CHECK(nl::fs::read_file(root, 16) == "user file");
  sfs::remove(root);
  write(dir / "elsewhere/keep.txt", "outside");
  REQUIRE(make_junction(root, dir / "elsewhere"));
  CHECK_THROWS_AS(nl::fs::remove_tree(nl::fs::win32(), root), nl::fs::Error);
  CHECK(nl::fs::read_file(dir / "elsewhere/keep.txt", 16) == "outside");
  sfs::remove(root);
  nl::test::remove_scratch(dir);
}

TEST_CASE("review: crowded and aggregate directory listings fall back, private inventory stops on an extra") {
  const auto dir = nl::test::scratch_dir("review_listing_budget");
  const std::string folder = "aaaaaaaaaa";
  for (int i = 0; i < 1024; ++i) write(dir / folder / ("f" + std::to_string(i)), "x");
  nl::fs::Listings combined(dir);
  // Different spellings on ordinary NTFS exercise the total-entry budget with one small physical fixture.
  for (unsigned n = 0; n < 40; ++n) {
    auto spelling = folder;
    for (unsigned bit = 0; bit < 6; ++bit) if (n & (1u << bit)) spelling[bit] = 'A';
    if (!nl::fs::stat(dir / spelling).exists) continue;
    REQUIRE(combined.stat(spelling + "/f0").exists);
  }
  if (!combined.counts().asked) {  // a case-sensitive scratch volume has only one such spelling
    for (unsigned n = 0; n <= 2048; ++n) (void)combined.stat("missing" + std::to_string(n) + "/f0");
  }
  CHECK(combined.counts().asked > 0);
  CHECK(!combined.fallback_note().empty());
  write(dir / folder / "extra", "extra");
  nl::fs::Listings crowded(dir);
  CHECK(crowded.stat(folder + "/f0").exists && crowded.counts().asked == 1);
  CHECK(!crowded.fallback_note().empty());
  CHECK(!crowded.exactly(folder, {}));
  CHECK(crowded.counts().inventory_entries == 1);
  nl::test::remove_scratch(dir);
}

TEST_CASE("review: two physical directory entries with the same schema spelling disqualify an inventory") {
  const auto root = nl::test::scratch_dir("review_directory_case");
  const auto dir = root / "case";
  sfs::create_directory(dir);
  const HANDLE handle = CreateFileW(dir.c_str(), FILE_WRITE_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                    nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  REQUIRE(handle != INVALID_HANDLE_VALUE);
  FILE_CASE_SENSITIVE_INFO info{FILE_CS_FLAG_CASE_SENSITIVE_DIR};
  const BOOL set = SetFileInformationByHandle(handle, FileCaseSensitiveInfo, &info, sizeof(info));
  CloseHandle(handle);
  if (set) {
    REQUIRE(sfs::create_directory(dir / "runtime"));
    REQUIRE(sfs::create_directory(dir / "Runtime"));
    nl::fs::Listings listings(root);
    CHECK(!listings.exactly("case", {{"runtime", true}}));
  } else {
    std::printf("  (case-sensitive directory flag unavailable on this host)\n");
  }
  nl::test::remove_scratch(root);
}

TEST_CASE("review: verified extraction transfers a write-only handle through rename without a second read") {
  const auto dir = nl::test::scratch_dir("review_sealed_writer");
  sfs::create_directories(dir / "stage");
  auto& disk = nl::fs::win32();
  const auto from = dir / "stage/new.bin", to = dir / "placed.bin";
  auto writer = disk.create_staged_file(from);
  writer->write("verified", 8);
  auto file = writer->seal();
  REQUIRE(file);
  const auto stamp = file->info();
  CHECK_THROWS_AS(file->hash(), nl::fs::Error);  // no data-read access on this handle
  {
    nl::fs::Parents pins(dir, true);
    pins.pin(from);
    pins.pin(to);
    // A synchronizer cannot rename a pinned parent. An occupied target is never replaced.
    CHECK(!MoveFileExW((dir / "stage").c_str(), (dir / "elsewhere").c_str(), 0));
    write(to, "player");
    CHECK_THROWS_AS(disk.rename(*file, to, pins), nl::fs::Error);
    CHECK(nl::fs::read_file(to, 8) == "player");
    sfs::remove(to);
    disk.rename(*file, to, pins);
    CHECK(pins.needs_flush() || pins.reopen_error());
    disk.flush(pins);
    CHECK(!pins.needs_flush());
  }
  file.reset();
  CHECK(nl::fs::read_file(to, 8) == "verified");
  CHECK(nl::fs::stat(to).mtime == stamp.mtime);
  nl::test::remove_scratch(dir);
}

namespace {
// The real calls, on a volume that says it has no metadata log (FAT32, exFAT, a share).
class Unjournaled final : public nl::fs::FileSystem {
 public:
  void create_directory(const nl::fs::Path& dir) override { nl::fs::win32().create_directory(dir); }
  void remove_directory(const nl::fs::Path& dir) override { nl::fs::win32().remove_directory(dir); }
  void remove_file(const nl::fs::Path& file) override { nl::fs::win32().remove_file(file); }
  void move(const nl::fs::Path& from, const nl::fs::Path& to, bool replace) override { nl::fs::win32().move(from, to, replace); }
  std::unique_ptr<nl::fs::Writer> create_file(const nl::fs::Path& file) override { return nl::fs::win32().create_file(file); }
  void link(const nl::fs::Path& existing, const nl::fs::Path& link) override { nl::fs::win32().link(existing, link); }
  bool journaled_volume(void*) override { return false; }
};
}  // namespace

TEST_CASE("fs: a transaction's renames are flushed at its barrier, each directory once (ADR 0312)") {
  const auto dir = nl::test::scratch_dir("fs_barrier");
  sfs::create_directories(dir / "stage");
  sfs::create_directories(dir / "placed");
  for (const char* name : {"a", "b", "c", "d"}) write(dir / "stage" / name, name);
  Unjournaled unjournaled;
  for (nl::fs::FileSystem* disk : {&nl::fs::win32(), static_cast<nl::fs::FileSystem*>(&unjournaled)}) {
    {
      // Deferred: two renames between the same two folders leave both folders to one barrier.
      nl::fs::Parents pins(dir, true);
      for (const char* name : {"a", "b"}) {
        pins.pin(dir / "stage" / name);
        pins.pin(dir / "placed" / name);
        nl::fs::StableFile file(dir / "stage" / name, nl::fs::StableFile::Access::mutate);
        disk->rename(file, dir / "placed" / name, pins);
        CHECK(file.path() == dir / "placed" / name);
      }
      CHECK(pins.needs_flush());
      CHECK(pins.flushed() == (pins.reopen_error() ? 4u : 0u));
      disk->flush(pins);
      CHECK(!pins.needs_flush());
      CHECK(pins.flushed() == (pins.reopen_error() ? 4u : 2u));
      disk->flush(pins);  // nothing changed since: no flush
      CHECK(pins.flushed() == (pins.reopen_error() ? 4u : 2u));
    }
    {
      // Not deferred (clean-up, undo): both folders are flushed before the rename returns.
      nl::fs::Parents pins(dir);
      pins.pin(dir / "stage" / "c");
      pins.pin(dir / "placed" / "c");
      nl::fs::StableFile file(dir / "stage" / "c", nl::fs::StableFile::Access::mutate);
      disk->rename(file, dir / "placed" / "c", pins);
      CHECK(!pins.needs_flush());
      CHECK(pins.flushed() == 2);
    }
    for (const char* name : {"a", "b", "c"}) {
      CHECK(nl::fs::read_file(dir / "placed" / name, 1) == name);
      sfs::rename(dir / "placed" / name, dir / "stage" / name);
    }
  }
  // The scratch folder is on NTFS (the build's out folder): a journaled volume. A share or another
  // file system would take the write-through path above.
  const HANDLE h = CreateFileW(dir.c_str(), FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                               OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  REQUIRE(h != INVALID_HANDLE_VALUE);
  wchar_t name[MAX_PATH + 1] = {};
  const bool ntfs = GetVolumeInformationByHandleW(h, nullptr, 0, nullptr, nullptr, nullptr, name, MAX_PATH + 1) &&
                    std::wstring(name) == L"NTFS";
  CHECK(nl::fs::win32().journaled_volume(h) == ntfs);
  CHECK(!unjournaled.journaled_volume(h));
  CloseHandle(h);
  nl::test::remove_scratch(dir);
}
