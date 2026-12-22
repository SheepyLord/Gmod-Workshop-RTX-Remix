// Wine and Proton (GitHub issue 33, ADR 0379). Every case passes on Windows and under Wine: on Windows
// they show that the loader takes no Wine branch, so its behaviour there is unchanged; under Wine they
// show the branch that lets a deployment list the folders it holds open for a rename.
#include "nl/fs.h"
#include "nl/wine.h"
#include "nl_test.h"

#include <windows.h>

#include <algorithm>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>
#include <tuple>
#include <vector>

namespace {

namespace sfs = std::filesystem;

void write(const sfs::path& file, const std::string& bytes) {
  sfs::create_directories(file.parent_path());
  std::ofstream(file, std::ios::binary).write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
}

using Entry = std::tuple<std::wstring, bool, bool>;
std::vector<Entry> sorted(const std::vector<nl::fs::Item>& items) {
  std::vector<Entry> out;
  for (const auto& item : items) out.emplace_back(item.name, item.directory, item.link);
  std::sort(out.begin(), out.end());
  return out;
}
std::vector<nl::fs::Item> by_handle(const sfs::path& dir) {
  std::vector<nl::fs::Item> items;
  CHECK(nl::fs::visit_by_handle(dir, [&](const nl::fs::Item& item) { items.push_back(item); return true; }));
  return items;
}

const char* wine_export() {
  using Text = const char*(__cdecl*)();
  const auto function = reinterpret_cast<Text>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "wine_get_version"));
  return function ? function() : nullptr;
}

// The message and code a listing failure carries, or empty when the listing succeeded.
std::pair<std::string, unsigned long> list_error(const sfs::path& dir) {
  try {
    nl::fs::list(dir);
  } catch (const nl::fs::Error& e) {
    return {e.what(), e.code()};
  }
  return {};
}

}  // namespace

TEST_CASE("wine: the loader sees Wine only where ntdll exports wine_get_version; on Windows it sees none") {
  const char* exported = wine_export();
  if (!exported) {  // Windows: every Wine branch is skipped
    CHECK(!nl::wine::active());
    CHECK(nl::wine::version().empty());
    CHECK(nl::wine::build_id().empty());
  } else {  // the same binary under Wine or Proton
    CHECK(nl::wine::active());
    CHECK(nl::wine::version() == exported);
  }
}

TEST_CASE("wine: a folder held open for a rename is listed; Windows lists it with FindFirstFileW as before (issue 33)") {
  const auto root = nl::test::scratch_dir("wine_claimed_listing");
  const auto slot = root / "dir-claims" / "0";
  sfs::create_directories(slot);
  {
    // The deployer's hold on a reserved folder (deploy.cpp place_step): DELETE, sharing reading and deletion.
    nl::fs::StableFile claim(slot, nl::fs::StableFile::Access::directory);
    const auto before = nl::fs::handle_listings();
    CHECK(nl::fs::empty_directory(slot));
    CHECK(nl::fs::list(slot).empty());
    // Windows' FindFirstFileW shares deletion, so it lists the held folder itself; only Wine needs the handle.
    CHECK(nl::fs::handle_listings() == before + (nl::wine::active() ? 2u : 0u));
  }
  write(slot / "a.txt", "a");
  sfs::create_directories(slot / "sub");
  {
    nl::fs::StableFile claim(slot, nl::fs::StableFile::Access::directory);
    const auto before = nl::fs::handle_listings();
    CHECK(!nl::fs::empty_directory(slot));
    const auto items = sorted(nl::fs::list(slot));
    REQUIRE(items.size() == 2);
    CHECK(items[0] == Entry(L"a.txt", false, false));
    CHECK(items[1] == Entry(L"sub", true, false));
    CHECK(nl::fs::handle_listings() == before + (nl::wine::active() ? 2u : 0u));
  }
  nl::test::remove_scratch(root);
}

TEST_CASE("wine: the handle reader lists what FindFirstFileW lists: names, folders, links, many entries, early stop") {
  const auto root = nl::test::scratch_dir("wine_handle_reader");
  const auto dir = root / "folder";
  sfs::create_directories(dir);
  CHECK(sorted(by_handle(dir)).empty());
  write(dir / "plain.txt", "p");
  write(dir / L"übung 文件.txt", "u");  // a name outside ASCII
  sfs::create_directories(dir / "child" / "grandchild");
  // A junction, where the system can make one (Windows; Wine 10 has no junctions): a link, not followed.
  const auto target = root / "elsewhere";
  sfs::create_directories(target);
  const std::string command = "cmd /c mklink /J \"" + (dir / "junction").string() + "\" \"" + target.string() + "\" >nul 2>nul";
  const bool junction = std::system(command.c_str()) == 0 &&
      (GetFileAttributesW((dir / "junction").c_str()) & FILE_ATTRIBUTE_REPARSE_POINT) != 0 &&
      GetFileAttributesW((dir / "junction").c_str()) != INVALID_FILE_ATTRIBUTES;
  for (int i = 0; i < 3000; ++i) write(dir / "many" / ("entry-with-a-longer-name-" + std::to_string(i) + ".bin"), "");
  CHECK(sorted(by_handle(dir)) == sorted(nl::fs::list(dir)));
  CHECK(sorted(by_handle(dir / "many")) == sorted(nl::fs::list(dir / "many")));
  CHECK(by_handle(dir / "many").size() == 3000);
  if (junction) {
    const auto items = sorted(by_handle(dir));
    CHECK(std::find(items.begin(), items.end(), Entry(L"junction", true, true)) != items.end());
  }
  int seen = 0;
  CHECK(!nl::fs::visit_by_handle(dir / "many", [&](const nl::fs::Item&) { return ++seen < 5; }));
  CHECK(seen == 5);
  nl::test::remove_scratch(root);
}

TEST_CASE("wine: a folder nobody may share fails with the same message and code with and without Wine") {
  const auto root = nl::test::scratch_dir("wine_exclusive_listing");
  const auto dir = root / "locked";
  write(dir / "a.txt", "a");
  const HANDLE exclusive = CreateFileW(dir.c_str(), FILE_LIST_DIRECTORY, 0, nullptr, OPEN_EXISTING,
                                       FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  REQUIRE(exclusive != INVALID_HANDLE_VALUE);
  const auto before = nl::fs::handle_listings();
  const auto [message, code] = list_error(dir);
  CHECK(code == ERROR_SHARING_VIOLATION);
  CHECK(message == "cannot list " + nl::fs::utf8(dir) + " (Windows error 32)");
  // Windows fails at FindFirstFileW, as before; Wine tries its own handle first and fails the same way.
  CHECK(nl::fs::handle_listings() == before + (nl::wine::active() ? 1u : 0u));
  const auto [direct, direct_code] = [&]() -> std::pair<std::string, unsigned long> {
    try {
      nl::fs::visit_by_handle(dir, [](const nl::fs::Item&) { return true; });
    } catch (const nl::fs::Error& e) {
      return {e.what(), e.code()};
    }
    return {};
  }();
  CHECK(direct == message);
  CHECK(direct_code == code);
  CloseHandle(exclusive);
  CHECK(nl::fs::list(dir).size() == 1);
  nl::test::remove_scratch(root);
}
