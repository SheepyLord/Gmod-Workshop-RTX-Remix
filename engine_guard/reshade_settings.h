#pragma once
// ADR 0424 (GitHub issue 42): on the default, prerelease and dev branches the game is <root>\gmod_win64.exe, and
// ReShade's setup puts its ReShade.ini beside it, where released loaders never look: they read bin\win64, the x86-64
// branch's game folder (ADR 0028), so RTX sessions started without the package's ReShade. In the menu realm of an RTX
// start, once a process, this makes RTX sessions' ReShade settings (native-loader\reshade) from that ReShade.ini with
// the loader's own code (nl::reshade::prepare), so every released loader turns the package's ReShade on from the next
// start with the player's settings, as it does for a ReShade in bin\win64. Main thread; never throws.
#include <filesystem>
#include <string>

namespace nl::engine_guard::reshade_settings {

struct Inputs {
  std::filesystem::path root;        // the game root, from the deployed module's place (game_root.h)
  std::filesystem::path executable;  // this process's executable
  bool remix = false;                // the Remix runtime is the game's d3d9.dll
};

struct Result {
  bool prepared = false;  // native-loader\reshade\ReShade.ini was made now
  std::string reason;     // "prepared: ...", "not needed: ...", "off: ..." or "failed: ..."
};

// Makes the settings when every condition holds: a Remix start, the game at <root>\gmod_win64.exe, remix.reshade
// "auto" in native-loader\config.json, no native-loader\reshade\ReShade.ini and no bin\win64\ReShade.ini yet, and a
// ReShade.ini beside the executable that does not set [INSTALL] BasePath.
Result prepare(const Inputs& in);

// The menu realm's call, for this process: the first call decides, later calls return its result.
const Result& run_once();

}  // namespace nl::engine_guard::reshade_settings
