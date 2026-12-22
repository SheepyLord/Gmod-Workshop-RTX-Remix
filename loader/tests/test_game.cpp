#include "nl/game.h"
#include "nl_test.h"
#include <filesystem>
#include <fstream>

namespace fs = std::filesystem;
using namespace nl::game;

TEST_CASE("game image paths distinguish both layouts and the root gmod") {
  const auto drive = fs::current_path().root_path();
  const auto game = drive / L"FixtureGame";
  for (const auto& root : {game, drive}) {
    const auto entry = (root / L"BiN" / L"WIN64" / L"GmOd.ExE").generic_wstring();
    const auto main = (root / L"GmOd_WiN64.ExE").wstring();
    const auto root_gmod = (root / L"GMod.exe").generic_wstring();
    CHECK(layout_of_image(root, entry) == Layout::bin_win64);
    CHECK(layout_of_image(root, main) == Layout::game_root);
    CHECK(layout_of_image(root, root_gmod) == Layout::none);
    CHECK(is_root_gmod(root, root_gmod));
    CHECK(!is_root_gmod(root, entry));
    CHECK(!is_root_gmod(root, main));
  }
  const auto sibling = drive / L"FixtureGame2";
  for (const auto& other : {sibling / L"gmod_win64.exe", sibling / L"gmod.exe", game / L"sub/gmod.exe",
                            game / L"sub/gmod_win64.exe", game / L"bin/win64/hlmv.exe"}) {
    CHECK(layout_of_image(game, other.wstring()) == Layout::none);
    CHECK(!is_root_gmod(game, other.wstring()));
  }
  CHECK(is_game_process_name(L"GMOD.Exe"));
  CHECK(is_game_process_name(L"gmOd_Win64.EXE"));
  for (const auto* name : {L"", L"gmod2.exe", L"gmod.exe.bak", L"sub/gmod.exe", L"garrysmod64.exe"})
    CHECK(!is_game_process_name(name));
}

TEST_CASE("installed game layout uses a regular 64-bit executable and prefers bin/win64") {
  const auto dir = nl::test::scratch_dir("installed_game_layout");
  const auto root = dir / L"game";
  const auto main = root / L"GmOd_Win64.EXE";
  const auto entry = root / L"BiN/Win64/GMOD.exe";
  fs::create_directories(entry.parent_path());
  fs::create_directories(dir / L"game2");
  std::ofstream(dir / L"game2/gmod_win64.exe").put('x');
  fs::create_directories(root / L"sub");
  std::ofstream(root / L"sub/gmod.exe").put('x');
  fs::create_directories(main);  // a directory with the expected name is not an executable
  std::ofstream(root / L"gmod.exe").put('x');
  CHECK(installed_layout(root) == Layout::none);
  fs::remove(main);
  std::ofstream(main).put('x');
  CHECK(installed_layout(root) == Layout::game_root);
  std::ofstream(entry).put('x');
  CHECK(installed_layout(root) == Layout::bin_win64);
  fs::remove(main);
  CHECK(installed_layout(root) == Layout::bin_win64);
  fs::remove(entry);
  CHECK(installed_layout(root) == Layout::none);
  nl::test::remove_scratch(dir);
}
