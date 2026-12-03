// The engine guard's reports and screenshots belong to the game containing the deployed module (ADR 0309).
#include "game_root.h"
#include "load_overlay.h"
#include "nl_test.h"
#include "watchdog.h"

namespace g = nl::engine_guard;

TEST_CASE("game root: both executable layouts load the two guard modules under garrysmod/lua/bin") {
  const std::wstring drive = L"Q:";
  const auto beta = drive + L"\\fixture\\beta";
  const auto classic = drive + L"\\fixture\\classic";
  for (const auto& root : {beta, classic}) {
    for (const auto* module : {L"gmcl_nlengineguard_win64.dll", L"gmsv_nlengineguard_win64.dll"}) {
      CHECK(g::root_from_module_path(root + L"\\garrysmod\\lua\\bin\\" + module) == root);
    }
  }
  CHECK(g::root_from_module_path(beta + L"\\bin\\win64\\gmod.exe").empty());
  CHECK(g::root_from_module_path(classic + L"\\gmod_win64.exe").empty());
}

TEST_CASE("game root: drive roots, shares and mixed case and separators") {
  const std::wstring drive = L"Q:";
  const std::wstring module = L"\\GaRrYsMoD/lUa\\BIN/guard.DlL";
  CHECK(g::root_from_module_path(drive + module) == drive + L"\\");
  const auto mixed = drive + L"/fixture\\\u6e2c\u8a66";
  CHECK(g::root_from_module_path(mixed + module) == mixed);
  const std::wstring share = L"\\\\host/share";
  CHECK(g::root_from_module_path(share + module) == share);
  const auto nested = share + L"\\fixture";
  CHECK(g::root_from_module_path(nested + module) == nested);
  const auto extended_drive = L"\\\\?\\" + drive;
  CHECK(g::root_from_module_path(extended_drive + module) == extended_drive + L"\\");
  const std::wstring extended_share = L"\\\\?\\UNC\\host\\share";
  CHECK(g::root_from_module_path(extended_share + module) == extended_share);
}

TEST_CASE("game root: an unexpected module location or a truncated path cannot anchor a write") {
  const std::wstring drive = L"Q:";
  const std::wstring module = L"\\garrysmod\\lua\\bin\\guard.dll";
  for (const auto* other : {L"\\garrysmod\\bin\\win64\\guard.dll", L"\\garrysmod\\lua\\guard.dll",
                            L"\\other\\lua\\bin\\guard.dll", L"\\garrysmod\\lua\\bin\\sub\\guard.dll",
                            L"\\garrysmod\\lua\\bin\\", L"\\garrysmod\\lua\\bin\\guard.dll.bak",
                            L"\\garrysmod\\lua\\bin\\guard.dll:stream.dll"}) {
    CHECK(g::root_from_module_path(drive + other).empty());
  }
  CHECK(g::root_from_module_path(module).empty());
  CHECK(g::root_from_module_path(drive + L"relative" + module).empty());
  CHECK(g::root_from_module_path(L"\\\\host" + module).empty());
  CHECK(g::root_from_module_path(L"\\\\.\\device" + module).empty());
  CHECK(g::root_from_module_path(drive + L"\\fixture\\.." + module).empty());
  CHECK(g::root_from_module_path(drive + L"\\fixture\\.. " + module).empty());
  auto root = L"\\\\?\\" + drive;
  const std::wstring folder = L"\\" + std::wstring(100, L'x');
  for (int i = 0; i < 4; ++i) root += folder;  // a complete long path is still usable
  CHECK(g::root_from_module_path(root + module) == root);
  while (root.size() < 32768) root += folder;
  CHECK(g::root_from_module_path(root + module).empty());
}

TEST_CASE("game root: a test host outside lua/bin has no watchdog report or overlay history") {
  CHECK(g::garrysmod_folder().empty());
  CHECK(std::string_view(g::watchdog::start("client")) == g::kNoGameRoot);
  CHECK(!g::overlay::history().has_value());
  CHECK(!g::overlay::save_history("fixture"));
}
