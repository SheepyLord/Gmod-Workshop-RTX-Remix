#include "reshade_settings.h"

#include "game_root.h"
#include "nl/config.h"
#include "nl/fs.h"
#include "nl/reshade.h"

#include <windows.h>

#include <exception>
#include <string_view>

namespace nl::engine_guard::reshade_settings {
namespace {
// A path as Windows names it to a person: no extended prefix (\\?\ or \\?\UNC\), backslashes, no trailing separator
// except a drive root's.
std::wstring plain(const std::filesystem::path& path) {
  std::wstring text = path.lexically_normal().make_preferred().wstring();
  if (text.rfind(L"\\\\?\\UNC\\", 0) == 0 || text.rfind(L"\\\\?\\unc\\", 0) == 0) {
    text = L"\\\\" + text.substr(8);
  } else if (text.rfind(L"\\\\?\\", 0) == 0) {
    text = text.substr(4);
  }
  while (text.size() > 3 && text.back() == L'\\') text.pop_back();
  return text;
}

bool same_folder(const std::filesystem::path& a, const std::filesystem::path& b) {
  const std::wstring left = plain(a), right = plain(b);
  return !left.empty() && CompareStringOrdinal(left.c_str(), static_cast<int>(left.size()), right.c_str(),
                                               static_cast<int>(right.size()), TRUE) == CSTR_EQUAL;
}

Result outcome(bool prepared, std::string reason) { return Result{prepared, std::move(reason)}; }
}  // namespace

Result prepare(const Inputs& in) {
  try {
    if (in.root.empty()) return outcome(false, kNoGameRoot);
    if (!in.remix) return outcome(false, "not needed: not a Remix start");
    // Released loaders read bin\win64, the folder of the x86-64 branch's bin\win64\gmod.exe.
    if (!same_folder(in.executable.parent_path(), in.root))
      return outcome(false, "not needed: the game runs from bin\\win64, where the loader looks for ReShade");
    const config::Config config = config::load(in.root);
    if (config.reshade != config::Reshade::automatic)
      return outcome(false, "not needed: remix.reshade is not \"auto\" in native-loader\\config.json");
    const fs::Stat own = fs::stat(fs::join(in.root, std::string(nl::reshade::kFolder) + "/" + std::string(nl::reshade::kIni)));
    if (own.exists) return outcome(false, "not needed: RTX sessions have ReShade settings (native-loader\\reshade\\ReShade.ini)");
    if (nl::reshade::game_ini(fs::join(in.root, nl::reshade::kGameFolder)).exists)
      return outcome(false, "not needed: the loader takes the settings from bin\\win64\\ReShade.ini");
    const nl::reshade::GameIni beside = nl::reshade::game_ini(in.root);
    if (!beside.exists) return outcome(false, "not needed: no ReShade.ini beside gmod_win64.exe");
    if (beside.base_path)
      return outcome(false, "off: ReShade.ini beside gmod_win64.exe sets [INSTALL] BasePath, which ReShade prefers to "
                            "native-loader\\reshade (ADR 0028)");
    // ReShade reads the migrated paths as written: the folder as a person names it, without an extended prefix.
    const std::filesystem::path game(plain(std::filesystem::absolute(in.root)));
    const nl::reshade::Prepared done = nl::reshade::prepare(in.root, nl::reshade::Plan::Settings::migrate, game);
    if (done.settings != "migrated") return outcome(false, "not needed: RTX sessions' ReShade settings were " + done.settings);
    std::string reason = "prepared: RTX sessions' ReShade settings (native-loader\\reshade) taken from ReShade.ini beside "
                         "gmod_win64.exe";
    if (!done.presets.empty()) reason += " with " + std::to_string(done.presets.size()) + " preset(s)";
    return outcome(true, reason + "; ReShade is on in RTX sessions from the next start");
  } catch (const std::exception& error) {
    return outcome(false, std::string("failed: ") + error.what());
  } catch (...) {
    return outcome(false, "failed: unknown error");
  }
}

const Result& run_once() {
  static const Result result = []() -> Result {
    Inputs in;
    const std::wstring& garrysmod = garrysmod_folder();
    if (!garrysmod.empty()) in.root = std::filesystem::path(garrysmod).parent_path();
    std::wstring executable(32768, L'\0');
    const DWORD length = GetModuleFileNameW(nullptr, executable.data(), static_cast<DWORD>(executable.size()));
    if (length && length < executable.size()) {
      executable.resize(length);
      in.executable = executable;
    }
    const HMODULE d3d9 = GetModuleHandleW(L"d3d9.dll");
    in.remix = d3d9 && GetProcAddress(d3d9, "remixapi_InitializeLibrary");
    return prepare(in);
  }();
  return result;
}

}  // namespace nl::engine_guard::reshade_settings
