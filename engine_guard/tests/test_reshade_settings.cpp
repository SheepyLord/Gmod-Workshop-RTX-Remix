// ADR 0424 (GitHub issue 42): RTX sessions' ReShade settings from the ReShade beside <root>\gmod_win64.exe.
#include "game_root.h"
#include "nl/fs.h"
#include "nl/reshade.h"
#include "nl_test.h"
#include "reshade_settings.h"

#include <cwctype>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <string>

namespace sfs = std::filesystem;
namespace rs = nl::engine_guard::reshade_settings;

namespace {
void write(const sfs::path& path, const std::string& text) {
  sfs::create_directories(path.parent_path());
  std::ofstream(path, std::ios::binary) << text;
}

std::string read(const sfs::path& path) {
  std::ifstream in(path, std::ios::binary);
  return std::string(std::istreambuf_iterator<char>(in), {});
}

bool starts(const std::string& text, const std::string& prefix) { return text.rfind(prefix, 0) == 0; }

const std::string kIni = "[GENERAL]\r\nEffectSearchPaths=.\\reshade-shaders\\Shaders\\**\r\nPresetPath=.\\ReShadePreset.ini\r\n";

// A default-branch game root with ReShade set up by its setup for gmod_win64.exe.
sfs::path game(const char* name) {
  const auto root = sfs::absolute(nl::test::scratch_dir(name)).lexically_normal();
  write(root / "ReShade.ini", kIni);
  write(root / "ReShadePreset.ini", "Techniques=NLCheck@NLCheck.fx\r\n");
  write(root / "d3d9.dll", "the Direct3D 9 ReShade");
  sfs::create_directories(root / "native-loader");
  sfs::create_directories(root / "bin" / "win64");
  return root;
}

rs::Inputs inputs(const sfs::path& root) { return rs::Inputs{root, root / "gmod_win64.exe", true}; }
}  // namespace

TEST_CASE("reshade settings: made from the ReShade beside gmod_win64.exe, once") {
  const auto root = game("guard_reshade_made");
  const auto first = rs::prepare(inputs(root));
  CHECK(first.prepared);
  CHECK(starts(first.reason, "prepared: "));
  const auto folder = root / "native-loader" / "reshade";
  const std::string made = read(folder / "ReShade.ini");
  CHECK(made.find("EffectSearchPaths=" + nl::fs::utf8(root.lexically_normal().make_preferred()) +
                  "\\reshade-shaders\\Shaders\\**") != std::string::npos);
  CHECK(read(folder / "ReShadePreset.ini") == "Techniques=NLCheck@NLCheck.fx\r\n");
  CHECK(read(root / "ReShade.ini") == kIni);  // the game's own ReShade is as it was
  CHECK(read(root / "d3d9.dll") == "the Direct3D 9 ReShade");
  // What the loader of the next start reads: RTX sessions' own settings, which it keeps and enables.
  CHECK(nl::reshade::probe(root, {}).own_ini);
  // Later starts change nothing.
  const auto again = rs::prepare(inputs(root));
  CHECK(!again.prepared);
  CHECK(starts(again.reason, "not needed: RTX sessions have ReShade settings"));
  nl::test::remove_scratch(root);
}

TEST_CASE("reshade settings: only where released loaders do not look, in a Remix start with remix.reshade auto") {
  const auto root = game("guard_reshade_conditions");
  const auto own = root / "native-loader" / "reshade" / "ReShade.ini";

  // The x86-64 branch's game is bin\win64\gmod.exe: the loader reads bin\win64.
  auto beta = inputs(root);
  beta.executable = root / "bin" / "win64" / "gmod.exe";
  CHECK(starts(rs::prepare(beta).reason, "not needed: the game runs from bin\\win64"));

  auto vanilla = inputs(root);
  vanilla.remix = false;
  CHECK(starts(rs::prepare(vanilla).reason, "not needed: not a Remix start"));

  for (const char* value : {"on", "off"}) {
    write(root / "native-loader" / "config.json", std::string(R"({"schema": 1, "remix": {"reshade": ")") + value + R"("}})");
    CHECK(starts(rs::prepare(inputs(root)).reason, "not needed: remix.reshade is not \"auto\""));
  }
  write(root / "native-loader" / "config.json", R"({"schema": 1, "remix": {"reshade": "auto"}})");

  write(root / "bin" / "win64" / "ReShade.ini", kIni);
  CHECK(starts(rs::prepare(inputs(root)).reason, "not needed: the loader takes the settings from bin\\win64"));
  sfs::remove(root / "bin" / "win64" / "ReShade.ini");

  write(root / "ReShade.ini", kIni + "\r\n[INSTALL]\r\nBasePath=.\\reshade\r\n");
  CHECK(starts(rs::prepare(inputs(root)).reason, "off: ReShade.ini beside gmod_win64.exe sets [INSTALL] BasePath"));
  sfs::remove(root / "ReShade.ini");
  CHECK(starts(rs::prepare(inputs(root)).reason, "not needed: no ReShade.ini beside gmod_win64.exe"));
  CHECK(!sfs::exists(own));  // none of these made settings

  write(root / "native-loader" / "config.json", "{ not json");
  write(root / "ReShade.ini", kIni);
  CHECK(starts(rs::prepare(inputs(root)).reason, "failed: "));
  CHECK(!sfs::exists(own));

  CHECK(rs::prepare(rs::Inputs{}).reason == nl::engine_guard::kNoGameRoot);
  nl::test::remove_scratch(root);
}

TEST_CASE("reshade settings: an extended path prefix and another spelling of the folder") {
  const auto root = game("guard_reshade_extended");
  rs::Inputs in;
  in.root = sfs::path(L"\\\\?\\" + root.wstring());
  std::wstring upper = root.wstring();
  for (auto& c : upper) c = static_cast<wchar_t>(towupper(c));
  in.executable = sfs::path(upper) / "GMOD_WIN64.EXE";
  in.remix = true;
  const auto done = rs::prepare(in);
  CHECK(done.prepared);
  // ReShade reads the paths as written: no extended prefix in them.
  const std::string made = read(root / "native-loader" / "reshade" / "ReShade.ini");
  CHECK(made.find("\\\\?\\") == std::string::npos);
  CHECK(made.find("EffectSearchPaths=" + nl::fs::utf8(root.lexically_normal().make_preferred())) != std::string::npos);
  nl::test::remove_scratch(root);
}
