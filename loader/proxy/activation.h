#pragma once
#include <string_view>

namespace nl::proxy {

// All functions here are allocation-free, noexcept and independent of Win32.
bool path_equal(std::wstring_view left, std::wstring_view right) noexcept;
// True if the file `file` is directly in `folder` (either may spell a drive's root with its separator).
bool in_folder(std::wstring_view file, std::wstring_view folder) noexcept;

// The bootstrap is built twice, each a proxy of the system DLL it is named after, and both files sit in
// <root>\bin\win64 (ADR 0308). Which one Windows loads into the game, and when, depends on the branch:
//
//   winmm.dll    The x86-64 branch's game, <root>\bin\win64\gmod.exe, imports WINMM.dll, so a winmm.dll beside
//                it loads with it, before the executable's entry point. That is the entry route.
//   wsock32.dll  The main, prerelease and dev branches' game, <root>\gmod_win64.exe, takes winmm.dll from
//                System32. It loads <root>\bin\win64\launcher.dll, which imports WSOCK32.dll by name, and calls
//                that DLL's export LauncherMain. That is the launcher route. The x86-64 branch's game loads the
//                same launcher.dll, so the route is open there too.
enum class Proxy { winmm, wsock32 };
constexpr std::wstring_view file_name(Proxy proxy) noexcept { return proxy == Proxy::winmm ? L"winmm.dll" : L"wsock32.dll"; }

// Where start-up runs. The entry route hooks the executable's entry point; the launcher route hooks
// launcher.dll's LauncherMain, the first thing the executable calls in it.
enum class Route { none, entry_point, launcher_main };

// The game root a bootstrap file belongs to: `module` must be <root>\bin\win64\<the proxy's file>, an absolute
// drive or UNC path. Empty otherwise. The root comes from where the file is, never from the executable's name:
// a game update may rename the executable or move it (ADR 0308).
std::wstring_view module_root(std::wstring_view module, Proxy proxy) noexcept;

// Assignment matching is for Chromium's --type=value role; off switches stay exact tokens.
bool command_line_has_token(std::wstring_view line, std::wstring_view token, bool allow_assignment = false) noexcept;

struct Activation {
  bool host_matches{};
  bool command_line_disabled{};
  bool environment_disabled{};
  bool file_disabled{};
  bool chromium_subprocess{};
  Route route{Route::none};  // the route the host takes; none when the host does not match
  bool active() const noexcept {
    return host_matches && !command_line_disabled && !environment_disabled && !file_disabled && !chromium_subprocess;
  }
};

// What the bootstrap knows about its process when it is loaded.
struct Process {
  std::wstring_view exe;      // the executable's full path
  std::wstring_view module;   // this DLL's full path
  std::wstring_view command_line;
  std::wstring_view environment;  // the value of NATIVE_LOADER_DISABLE
  bool disable_file_exists{};     // <root>\native-loader\disable
  // Another bootstrap of this process has taken the start already (its claim): both routes yield to it.
  bool claimed{};
  // The launcher route only: a winmm.dll of a loader up to 0.16.0, which makes no claim, is loaded from this
  // DLL's folder. Such a loader starts in <root>\bin\win64\gmod.exe and nowhere else.
  bool older_loader_beside{};
};

// Whether this proxy starts the loader in this process, and by which route.
//
//   The entry route (winmm.dll): the executable sits beside this DLL, where a static import puts a winmm.dll,
//   and has a name Garry's Mod gives its game there, gmod.exe or gmod_win64.exe. Only the name tells the game
//   from the tools in that folder (hlmv.exe, hammer.exe, vbsp.exe ...), which import WINMM.dll as well and must
//   stay untouched: nothing of the game has run yet when the choice is made.
//
//   The launcher route (wsock32.dll): the executable is in the game root or beside this DLL, whatever its
//   name: what marks the game is that it calls LauncherMain of this folder's launcher.dll, which no tool does.
//   Not when the entry route has the process already.
Activation should_activate(const Process& process, Proxy proxy) noexcept;

// The entry route's rule alone, for callers that have no Process: the x86-64 branch's game with winmm.dll.
Activation should_activate(std::wstring_view exe, std::wstring_view module,
                           std::wstring_view command_line, std::wstring_view environment,
                           bool disable_file_exists, Proxy proxy = Proxy::winmm) noexcept;
}  // namespace nl::proxy
