#include "nl/game_claim.h"
#include "nl_test.h"
#include <windows.h>
#include <cstring>
#include <fstream>
#include <memory>

TEST_CASE("game claim: a PID alone never identifies the install") {
  using namespace nl::game_claim;
  const auto root = nl::test::scratch_dir("claim-policy");
  const auto here = root / "game";
  const Identity live{23, 900};
  const Claim same{live, root / "Game" / ".", {}};
  const Claim other{live, root / "other", {}};
  const std::optional<FolderId> none;
  CHECK(decide(here, none, live, false, Image::unreadable, same) == Decision::same_root);
  if (here.root_name().wstring().size() == 2)
    CHECK(decide(here, none, live, false, Image::unreadable, Claim{live, L"\\\\?\\" + here.wstring(), {}}) == Decision::same_root);
  CHECK(decide(here, none, live, true, Image::here, same) == Decision::clear);
  CHECK(decide(here, none, {23, 901}, false, Image::unreadable, other) == Decision::unknown);
  CHECK(decide(here, none, {24, 900}, false, Image::unreadable, other) == Decision::unknown);
  CHECK(decide(here, none, live, false, Image::here, other) == Decision::same_root);
  CHECK(decide(here, none, live, false, Image::elsewhere, same) == Decision::same_root);
  // Released 0.16.0 and a vanilla process supply no claim.
  CHECK(decide(here, none, live, false, Image::here, {}) == Decision::same_root);
  CHECK(decide(here, none, live, false, Image::elsewhere, {}) == Decision::clear);
  CHECK(decide(here, none, live, false, Image::unreadable, {}) == Decision::unknown);
  CHECK(decide(here, none, {23, 0}, false, Image::unreadable, other) == Decision::unknown);
  std::filesystem::remove(root);
}

TEST_CASE("game claim: another spelling is another root only when both identities were read and differ") {
  using namespace nl::game_claim;
  const auto root = nl::test::scratch_dir("claim-identity");
  const auto here = root / "game";
  const Identity live{23, 900};
  FolderId mine{7, {}};
  mine.file[0] = 1;
  FolderId theirs = mine;
  theirs.file[0] = 2;
  const auto spelled = [&](std::optional<FolderId> id) { return Claim{live, L"J:\\link-to-game", id}; };
  // The same folder through a junction, a subst drive or a short name: the same identity.
  CHECK(decide(here, mine, live, false, Image::unreadable, spelled(mine)) == Decision::same_root);
  // Two identities read and different: another install.
  CHECK(decide(here, mine, live, false, Image::unreadable, spelled(theirs)) == Decision::clear);
  // Before this fix a different spelling alone cleared: now anything not comparable defers.
  CHECK(decide(here, mine, live, false, Image::unreadable, spelled({})) == Decision::unknown);
  CHECK(decide(here, std::nullopt, live, false, Image::unreadable, spelled(theirs)) == Decision::unknown);
  CHECK(decide(here, std::nullopt, live, false, Image::unreadable, spelled({})) == Decision::unknown);
  // A claim for another incarnation of the PID is no evidence at all.
  CHECK(decide(here, mine, {23, 901}, false, Image::unreadable, spelled(theirs)) == Decision::unknown);
  std::filesystem::remove(root);
}

TEST_CASE("game claim: folder identities are read through a handle and never from a network path") {
  using namespace nl::game_claim;
  const auto root = nl::test::scratch_dir("claim-folders");
  std::filesystem::create_directories(root / "a" / "inner");
  std::filesystem::create_directories(root / "b");
  std::ofstream(root / "file.txt") << "x";
  const auto a = folder_identity(root / "a");
  REQUIRE(a.has_value());
  CHECK(folder_identity(root / "a" / "inner" / "..") == a);
  CHECK(folder_identity(std::filesystem::path(L"\\\\?\\" + std::filesystem::absolute(root / "a").wstring())) == a);
  const auto b = folder_identity(root / "b");
  REQUIRE(b.has_value());
  CHECK(*a != *b);
  CHECK(!folder_identity(root / "file.txt"));
  CHECK(!folder_identity(root / "missing"));
  CHECK(!folder_identity(L"\\\\localhost\\c$"));
  CHECK(!folder_identity(L"\\\\?\\UNC\\localhost\\c$"));
  std::filesystem::remove_all(root);
}

namespace {
using namespace nl::game_claim;
struct Close { void operator()(void* h) const { CloseHandle(h); } };
using Handle = std::unique_ptr<void, Close>;
// A claim this thread owns, in a page-file section or in a section backed by `file`.
struct Fake {
  Handle section, mutex;
  Fake(Identity id, const std::wstring& root, std::optional<FolderId> folder, HANDLE file = INVALID_HANDLE_VALUE) {
    const auto encoded = encode(id, root, folder);
    section.reset(CreateFileMappingW(file, nullptr, PAGE_READWRITE, 0, static_cast<DWORD>(kLocatorBytes), locator(id).c_str()));
    REQUIRE(section);
    void* view = MapViewOfFile(section.get(), FILE_MAP_WRITE, 0, 0, kLocatorBytes);
    REQUIRE(view);
    std::memcpy(view, encoded.bytes.data(), encoded.bytes.size());
    UnmapViewOfFile(view);
    mutex.reset(CreateMutexW(nullptr, TRUE, encoded.mutex.c_str()));
    REQUIRE(mutex);
  }
};
std::uint64_t born() {
  FILETIME start{}, exit{}, kernel{}, user{};
  GetProcessTimes(GetCurrentProcess(), &start, &exit, &kernel, &user);
  return (std::uint64_t(start.dwHighDateTime) << 32) | start.dwLowDateTime;
}
}

TEST_CASE("game claim: a sealed page-file claim carries its folder identity; a file-backed locator is never read") {
  const auto root = nl::test::scratch_dir("claim-locators");
  const auto game = std::filesystem::absolute(root / "game");
  std::filesystem::create_directories(game);
  const auto folder = folder_identity(game);
  REQUIRE(folder.has_value());
  // Identities no real process has: this process's PID with birth times after its own.
  const Identity paged{GetCurrentProcessId(), born() + 11}, filed{GetCurrentProcessId(), born() + 12};
  {
    Fake claim(paged, game.wstring(), folder);
    const auto read_back = read(paged);
    REQUIRE(read_back.has_value());
    CHECK(read_back->root == game);
    CHECK(read_back->folder == folder);
  }
  CHECK(!read(paged));  // the publisher gone, the claim gone
  {
    Fake claim(paged, game.wstring(), std::nullopt);
    const auto read_back = read(paged);
    REQUIRE(read_back.has_value());
    CHECK(!read_back->folder);
    // Bytes changed after publication no longer match the mutex's seal.
    Handle section(OpenFileMappingW(FILE_MAP_WRITE, FALSE, locator(paged).c_str()));
    REQUIRE(section);
    auto* view = static_cast<unsigned char*>(MapViewOfFile(section.get(), FILE_MAP_WRITE, 0, 0, kLocatorBytes));
    REQUIRE(view);
    view[4] = 1;  // claims an identity (of zeros) it was not sealed with
    UnmapViewOfFile(view);
    CHECK(!read(paged));
  }
  {
    // M-5: a locator backed by a file (on a slow share it would stall every reader) is refused before it is read.
    const auto backing = root / "backing.bin";
    Handle file(CreateFileW(backing.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                            FILE_ATTRIBUTE_NORMAL, nullptr));
    REQUIRE(file.get() != INVALID_HANDLE_VALUE);
    Fake claim(filed, game.wstring(), folder, file.get());
    CHECK(!read(filed));
  }
  std::filesystem::remove_all(root);
}
