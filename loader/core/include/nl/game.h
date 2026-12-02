#pragma once
// Where Garry's Mod keeps its 64-bit game, and which of the loader's two files can start in it (ADR 0308).
//
//   The x86-64 branch:                      <root>/bin/win64/gmod.exe, started by the small launcher
//                                           <root>/gmod.exe. It imports WINMM.dll, so the loader's
//                                           bin/win64/winmm.dll loads with it; it then loads
//                                           bin/win64/launcher.dll, whose WSOCK32.dll import is the loader's
//                                           bin/win64/wsock32.dll. Either file starts the loader there.
//   The main, prerelease and dev branches:  <root>/gmod_win64.exe. It takes winmm.dll from System32, so only
//                                           bin/win64/wsock32.dll, through launcher.dll, starts the loader.
//                                           <root>/gmod.exe is the 32-bit game there.
//
// Chromium's helper processes are processes of the same executable in both.
//
// The bootstrap itself does not go by these names (a game update may change them: it goes by where its own
// file is, loader/proxy/activation.h). The names serve code outside a running game, and the package's modules,
// which the Workshop keeps up to date.

#include <filesystem>
#include <string_view>

namespace nl::game {

enum class Layout { none, bin_win64, game_root };
inline constexpr Layout kLayouts[] = {Layout::bin_win64, Layout::game_root};

// The game's executable, relative to the game root; empty for Layout::none.
std::string_view executable(Layout layout) noexcept;

// The loader's files, relative to the game root. Either starts the loader on the x86-64 branch; only
// wsock32.dll does on the others.
inline constexpr std::string_view kWinmm = "bin/win64/winmm.dll";
inline constexpr std::string_view kWsock32 = "bin/win64/wsock32.dll";
inline constexpr std::string_view kBootstraps[] = {kWinmm, kWsock32};

// The layout whose executable `image` (a full path, as QueryFullProcessImageNameW or GetModuleFileNameW gives
// it) is in the game folder `root`; Layout::none for any other program.
Layout layout_of_image(const std::filesystem::path& root, std::wstring_view image);

// True if a process of this name may be a Garry's Mod game or one of its helpers: gmod.exe or gmod_win64.exe.
bool is_game_process_name(std::wstring_view name) noexcept;

// True if `image` is <root>/gmod.exe, the 32-bit executable in the game folder. On the main branches it is the
// 32-bit game, which mounts the same add-ons as the 64-bit one; on the x86-64 branch it is the small launcher
// that starts bin/win64/gmod.exe (a game's own parent there, not another game).
bool is_root_gmod(const std::filesystem::path& root, std::wstring_view image);

// The layout of the game installed in `root`, by which executable is there: the x86-64 branch's when both
// are (no branch ships both), Layout::none when neither is.
Layout installed_layout(const std::filesystem::path& root);

}  // namespace nl::game
