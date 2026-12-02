#include "activation.h"
#include "nl_test.h"

using namespace nl::proxy;
namespace {
constexpr auto exe = L"H:\\Games\\GMod\\bin\\win64\\gmod.exe";
constexpr auto dll = L"H:\\Games\\GMod\\bin\\win64\\winmm.dll";
}

TEST_CASE("activation accepts only the x64 GMod host beside this DLL") {
  CHECK(should_activate(exe, dll, L"gmod.exe", L"", false).active());
  CHECK(should_activate(L"h:/games/gmod/BIN/WIN64/GMOD.EXE", dll, L"", L"", false).active());
  CHECK(!should_activate(L"H:\\Games\\GMod\\bin\\gmod.exe", dll, L"", L"", false).active());
  CHECK(!should_activate(L"H:\\Games\\GMod\\bin\\win64\\hlmv.exe", dll, L"", L"", false).active());
  CHECK(!should_activate(exe, L"H:\\Elsewhere\\winmm.dll", L"", L"", false).active());
  CHECK(!should_activate(exe, L"H:\\Games\\GMod\\bin\\win64\\foreign.dll", L"", L"", false).active());
  CHECK(!should_activate(L"bin\\win64\\gmod.exe", L"bin\\win64\\winmm.dll", L"", L"", false).active());
}

// ADR 0308. The bootstrap is two files in <root>\bin\win64. winmm.dll takes the entry route in the x86-64
// branch's game, which loads it with the executable. wsock32.dll takes the launcher route wherever the game
// starts through this folder's launcher.dll, whatever the executable is called and wherever in the game folder it is.
namespace {
constexpr auto main_exe = L"H:\\Games\\GMod\\gmod_win64.exe";
constexpr auto wsock = L"H:\\Games\\GMod\\bin\\win64\\wsock32.dll";
Activation launcher_route(std::wstring_view executable, std::wstring_view module = wsock, bool claimed = false, bool older = false) {
  Process process{executable, module, L"", L"", false};
  process.claimed = claimed;
  process.older_loader_beside = older;
  return should_activate(process, Proxy::wsock32);
}
}  // namespace

TEST_CASE("the entry route is winmm.dll beside a game executable in bin/win64") {
  CHECK(should_activate(exe, dll, L"", L"", false, Proxy::winmm).route == Route::entry_point);
  // A game update may rename the executable there; the tools of that folder import WINMM.dll too and stay untouched.
  CHECK(should_activate(L"H:\\Games\\GMod\\bin\\win64\\gmod_win64.exe", dll, L"", L"", false, Proxy::winmm).route == Route::entry_point);
  for (const auto* tool : {L"hlmv.exe", L"hammer.exe", L"vbsp.exe", L"gmpublish.exe", L"srcds_win64.exe", L"gmod.exe.bak"}) {
    CHECK(!should_activate(std::wstring(L"H:\\Games\\GMod\\bin\\win64\\") + tool, dll, L"", L"", false, Proxy::winmm).active());
  }
  // The main branches' executable takes winmm.dll from System32: a winmm.dll in bin\win64 is never its import.
  CHECK(!should_activate(main_exe, dll, L"", L"", false, Proxy::winmm).active());
  CHECK(should_activate(L"C:\\bin\\win64\\gmod.exe", L"C:\\bin\\win64\\winmm.dll", L"", L"", false, Proxy::winmm).active());
  CHECK(should_activate(exe, dll, L"", L"", false, Proxy::winmm).host_matches);
  CHECK(should_activate(main_exe, dll, L"", L"", false, Proxy::winmm).route == Route::none);
}

TEST_CASE("the launcher route is wsock32.dll in bin/win64 of the game the executable belongs to") {
  CHECK(launcher_route(main_exe).route == Route::launcher_main);
  CHECK(launcher_route(main_exe).active());
  // Windows names the module after the import that asked for it: launcher.dll imports "WSOCK32.dll".
  CHECK(launcher_route(L"h:/games/gmod/GMOD_WIN64.EXE", L"H:\\Games\\GMod\\bin\\win64\\WSOCK32.dll").active());
  // The executable's name is the game's to choose: the next update may call it something else.
  CHECK(launcher_route(L"H:\\Games\\GMod\\gmod.exe").active());
  CHECK(launcher_route(L"H:\\Games\\GMod\\garrysmod64.exe").active());
  // The x86-64 branch starts through the same launcher.dll, with its executable beside this DLL.
  CHECK(launcher_route(exe).active());
  CHECK(launcher_route(L"H:\\Games\\GMod\\bin\\win64\\gmod_win64.exe").active());
  // A program outside the game folder, or deeper in it, is not this game.
  CHECK(!launcher_route(L"H:\\Games\\Other\\gmod_win64.exe").active());
  CHECK(!launcher_route(L"H:\\Games\\gmod_win64.exe").active());
  CHECK(!launcher_route(L"H:\\Games\\GMod\\bin\\gmod.exe").active());
  CHECK(!launcher_route(L"H:\\Games\\GMod\\garrysmod\\gmod_win64.exe").active());
  CHECK(!launcher_route(L"gmod_win64.exe").active());
  // The file under another name or in another folder is nobody's loader.
  CHECK(!launcher_route(main_exe, L"H:\\Games\\GMod\\bin\\win64\\winmm.dll").active());
  CHECK(!launcher_route(main_exe, L"H:\\Games\\GMod\\wsock32.dll").active());
  CHECK(!launcher_route(main_exe, L"H:\\Games\\GMod\\bin\\wsock32.dll").active());
  CHECK(!launcher_route(main_exe, L"H:\\Games\\Other\\bin\\win64\\wsock32.dll").active());
  CHECK(!launcher_route(main_exe, L"bin\\win64\\wsock32.dll").active());
  // A game at a drive's root, and on a share.
  CHECK(launcher_route(L"C:\\gmod_win64.exe", L"C:\\bin\\win64\\wsock32.dll").active());
  CHECK(launcher_route(L"C:\\bin\\win64\\gmod.exe", L"C:\\bin\\win64\\wsock32.dll").active());
  CHECK(launcher_route(L"\\\\server\\share\\GMod\\gmod_win64.exe", L"\\\\server\\share\\GMod\\bin\\win64\\wsock32.dll").active());
}

TEST_CASE("one start for each process: the launcher route yields to the entry route") {
  // winmm.dll took the x86-64 branch's game at its entry point and claimed the process.
  CHECK(!launcher_route(exe, wsock, true).active());
  CHECK(launcher_route(exe, wsock, true).route == Route::none);
  CHECK(!launcher_route(main_exe, wsock, true).active());
  // A loader up to 0.16.0 makes no claim; it starts in bin\win64\gmod.exe, so there the newer wsock32.dll stays out.
  CHECK(!launcher_route(exe, wsock, false, true).active());
  // Such a winmm.dll does nothing for an executable it does not know, and is never loaded by one in the game folder.
  CHECK(launcher_route(L"H:\\Games\\GMod\\bin\\win64\\gmod_win64.exe", wsock, false, true).active());
  CHECK(launcher_route(main_exe, wsock, false, true).active());
  // Without a loader's winmm.dll (none, or another mod's), wsock32.dll starts the x86-64 branch's game too.
  CHECK(launcher_route(exe, wsock, false, false).active());
  // The entry route yields the same way, should a layout ever bring wsock32.dll's hook in first.
  Process taken{exe, dll, L"", L"", false};
  taken.claimed = true;
  CHECK(should_activate(taken, Proxy::winmm).route == Route::none);
  CHECK(!should_activate(taken, Proxy::winmm).active());
}

TEST_CASE("the off switches and Chromium's roles hold on the launcher route") {
  const auto with = [](std::wstring_view line, std::wstring_view environment, bool file) {
    return should_activate(Process{main_exe, wsock, line, environment, file}, Proxy::wsock32);
  };
  CHECK(with(L"gmod_win64.exe", L"", false).active());
  CHECK(!with(L"gmod_win64.exe -nonativeloader", L"", false).active());
  CHECK(!with(L"gmod_win64.exe", L"1", false).active());
  CHECK(!with(L"gmod_win64.exe", L"", true).active());
  CHECK(!with(L"gmod_win64.exe --type=renderer", L"", false).active());
  CHECK(with(L"gmod_win64.exe -nonativeloader", L"", false).host_matches);  // the host is right; the switch says no
}

TEST_CASE("the game root is where the bootstrap file is") {
  CHECK(module_root(dll, Proxy::winmm) == L"H:\\Games\\GMod");
  CHECK(module_root(wsock, Proxy::wsock32) == L"H:\\Games\\GMod");
  CHECK(module_root(L"C:\\bin\\win64\\wsock32.dll", Proxy::wsock32) == L"C:\\");
  CHECK(module_root(L"\\\\server\\share\\GMod\\bin\\win64\\winmm.dll", Proxy::winmm) == L"\\\\server\\share\\GMod");
  CHECK(module_root(L"\\\\server\\share\\bin\\win64\\wsock32.dll", Proxy::wsock32) == L"\\\\server\\share");
  CHECK(module_root(L"C:/游戏/GMod/bin/win64/wsock32.dll", Proxy::wsock32) == L"C:/游戏/GMod");
  CHECK(module_root(L"H:\\Games\\GMod\\BIN\\WIN64\\WSOCK32.DLL", Proxy::wsock32) == L"H:\\Games\\GMod");
  CHECK(module_root(dll, Proxy::wsock32).empty());                       // each file under its own name only
  CHECK(module_root(wsock, Proxy::winmm).empty());
  CHECK(module_root(L"H:\\Games\\GMod\\bin\\wsock32.dll", Proxy::wsock32).empty());
  CHECK(module_root(L"H:\\Games\\GMod\\wsock32.dll", Proxy::wsock32).empty());
  CHECK(module_root(L"H:\\Games\\GMod\\bin\\win64\\wsock32.dll.bak", Proxy::wsock32).empty());
  CHECK(module_root(L"bin\\win64\\wsock32.dll", Proxy::wsock32).empty());
  CHECK(module_root(L"C:relative\\bin\\win64\\wsock32.dll", Proxy::wsock32).empty());
  CHECK(module_root(L"\\\\server\\bin\\win64\\wsock32.dll", Proxy::wsock32).empty());
  CHECK(module_root(L"", Proxy::winmm).empty());
}

TEST_CASE("Chromium helpers using the GMod executable remain inert") {
  CHECK(!should_activate(exe, dll, L"gmod.exe --type=renderer", L"", false).active());
  CHECK(!should_activate(exe, dll, L"gmod.exe --type=gpu-process", L"", false).active());
  CHECK(!should_activate(exe, dll, L"gmod.exe --type=utility --utility-sub-type=network.mojom.NetworkService", L"", false).active());
  CHECK(!should_activate(exe, dll, L"gmod.exe --type renderer", L"", false).active());
  CHECK(!should_activate(exe, dll, L"gmod.exe \"--type=renderer\"", L"", false).active());
  CHECK(should_activate(exe, dll, L"gmod.exe --typewriter=renderer", L"", false).active());
  CHECK(should_activate(exe, dll, L"gmod.exe +say \"text --type=renderer\"", L"", false).active());
}

TEST_CASE("command line switches are complete case insensitive tokens") {
  CHECK(command_line_has_token(L"\"H:\\Games with spaces\\gmod.exe\"\t-NoNativeLoader +map gm_construct", L"-nonativeloader"));
  CHECK(command_line_has_token(L"gmod.exe \"-nonativeloader\"", L"-nonativeloader"));
  CHECK(command_line_has_token(L"gmod.exe -no\"native\"loader", L"-nonativeloader"));
  CHECK(command_line_has_token(L"gmod.exe \"-nonativeloader", L"-nonativeloader"));
  CHECK(!command_line_has_token(L"gmod.exe -nonativeloader=1", L"-nonativeloader"));
  CHECK(!command_line_has_token(L"gmod.exe +say \"hello -nonativeloader\"", L"-nonativeloader"));
  CHECK(!command_line_has_token(L"gmod.exe --nonativeloader", L"-nonativeloader"));
  CHECK(!command_line_has_token(L"gmod.exe prefix-nonativeloader", L"-nonativeloader"));
  CHECK(!command_line_has_token(L"gmod.exe \"\"", L"-nonativeloader"));
  CHECK(!command_line_has_token(L"", L"-nonativeloader"));
}

TEST_CASE("token parser handles escaped quotes and backslashes") {
  CHECK(command_line_has_token(LR"(gmod.exe "a\"b")", L"a\"b"));
  CHECK(command_line_has_token(LR"(gmod.exe "a\\" b)", L"a\\"));
  CHECK(command_line_has_token(LR"(gmod.exe "a""b")", L"a\"b"));
  CHECK(command_line_has_token(LR"(gmod.exe C:\folder\file)", L"C:\\folder\\file"));
  CHECK(!command_line_has_token(LR"(gmod.exe \"-nonativeloader\")", L"-nonativeloader"));
  CHECK(command_line_has_token(LR"(gmod.exe "x\" -nonativeloader" -nonativeloader)", L"-nonativeloader"));
}

TEST_CASE("each off switch wins independently and all results are retained") {
  CHECK(!should_activate(exe, dll, L"gmod.exe -nonativeloader", L"", false).active());
  CHECK(!should_activate(exe, dll, L"gmod.exe", L"1", false).active());
  CHECK(!should_activate(exe, dll, L"gmod.exe", L"", true).active());
  CHECK(should_activate(exe, dll, L"gmod.exe", L"true", false).active());
  CHECK(should_activate(exe, dll, L"gmod.exe", L"10", false).active());
  const auto all = should_activate(exe, dll, L"-nonativeloader", L"1", true);
  CHECK(all.host_matches && all.command_line_disabled && all.environment_disabled && all.file_disabled);
  CHECK(!all.active());
  CHECK(!should_activate(L"hlmv.exe", dll, L"-nonativeloader", L"1", true).active());
}
