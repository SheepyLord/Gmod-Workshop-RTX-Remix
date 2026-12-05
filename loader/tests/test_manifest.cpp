#include "nl/manifest.h"
#include "nl_test.h"

#include <string>
#include <vector>

using nl::manifest::Error;

namespace {

const std::string kSha(64, 'a');

// A complete, valid manifest using every schema-1 feature; tests change one piece at a time.
std::string base() {
  return R"({
  "schema": 1,
  "id": "rtx-remix-runtime",
  "name": "RTX Remix runtime for GMod x64",
  "version": "1.6.1+gmod.20261025",
  "kinds": ["remix-runtime", "root-files", "lua-binary-module"],
  "requires_loader": ">=0.0.1",
  "files": {
    "native/payload/runtime/d3d9.dll": {"size": 10, "sha256": ")" + kSha + R"("},
    "native/payload/config/rtx.conf": {"size": 5, "sha256": ")" + kSha + R"("},
    "native/payload/config/dxvk.conf": {"size": 5, "sha256": ")" + kSha + R"("},
    "native/root/rtx-remix/mods/base_mod/mod.usda": {"size": 3, "sha256": ")" + kSha + R"("},
    "native/root/garrysmod/lua/bin/gmcl_test_win64.dll": {"size": 4, "sha256": ")" + kSha + R"("}
  },
  "remix": {
    "entry": "runtime/d3d9.dll",
    "rtx_conf_layers": ["config/rtx.conf"],
    "dxvk_conf_layers": ["config/dxvk.conf"],
    "env": {"DXVK_LOG_LEVEL": "info"},
    "launch_args": ["-dxlevel", "90", "-nod3d9ex", "+mat_disable_d3d9ex", "1"],
    "prefer_system_vulkan_loader": true
  },
  "root_files": [
    {"path": "rtx-remix/mods/base_mod", "policy": "replace-owned"},
    {"path": "garrysmod/lua/bin/gmcl_test_win64.dll"}
  ]
})";
}

// base() with one exact, unique substring replaced.
std::string with(const std::string& from, const std::string& to) {
  std::string text = base();
  const std::size_t at = text.find(from);
  if (at == std::string::npos || text.find(from, at + 1) != std::string::npos) {
    throw std::logic_error("test bug: \"" + from + "\" must occur exactly once");
  }
  return text.replace(at, from.size(), to);
}

std::vector<nl::manifest::ContentEntry> base_entries() {
  return {{"native/manifest.json", 900},
          {"native/payload/runtime/d3d9.dll", 10},
          {"native/payload/config/rtx.conf", 5},
          {"native/payload/config/dxvk.conf", 5},
          {"native/root/rtx-remix/mods/base_mod/mod.usda", 3},
          {"native/root/garrysmod/lua/bin/gmcl_test_win64.dll", 4},
          {"lua/autorun/rtx_status.lua", 100}};
}

}  // namespace

TEST_CASE("manifest: a large content package's manifest parses up to 4 MiB") {
  // ADR 0339: a map's loose textures. 15,000 files take about 2.6 MB, past the 1 MiB of earlier loaders.
  const std::string last = "\"native/root/garrysmod/lua/bin/gmcl_test_win64.dll\": {\"size\": 4, \"sha256\": \"" + kSha + "\"}";
  auto many = [&](int count) {
    std::string files = last;
    for (int i = 0; i < count; ++i) {
      files += ",\n    \"native/root/rtx-remix/mods/base_mod/textures/" + std::to_string(i) +
               "_a_loose_texture_of_the_map.a.rtex.dds\": {\"size\": 1048576, \"sha256\": \"" + kSha + "\"}";
    }
    return with(last, files);
  };
  const std::string large = many(15000);
  CHECK(large.size() > (std::size_t{1} << 20));
  CHECK(large.size() < nl::manifest::kMaxBytes);
  const auto m = nl::manifest::parse(large);
  CHECK(m.files.size() == 15005);
  const std::string over = many(26000);
  CHECK(over.size() > nl::manifest::kMaxBytes);
  CHECK_THROWS_AS(nl::manifest::parse(over), Error);
}

TEST_CASE("manifest: a complete schema-1 manifest parses") {
  const auto m = nl::manifest::parse(base());
  CHECK(m.id == "rtx-remix-runtime");
  CHECK(m.name == "RTX Remix runtime for GMod x64");
  CHECK(m.version.major == 1 && m.version.minor == 6 && m.version.patch == 1);
  CHECK(m.version.build == "gmod.20261025");
  CHECK(m.has(nl::manifest::Kind::remix_runtime));
  CHECK(m.has(nl::manifest::Kind::lua_binary_module));
  REQUIRE(m.requires_loader.has_value());
  CHECK(m.requires_loader->patch == 1);
  REQUIRE(m.files.size() == 5);
  CHECK(m.files[0].first == "native/payload/runtime/d3d9.dll");
  CHECK(m.files[0].second.size == 10);
  REQUIRE(m.remix.has_value());
  CHECK(m.remix->entry == "runtime/d3d9.dll");
  CHECK(m.remix->launch_args.size() == 5);
  CHECK(m.remix->env.size() == 1);
  CHECK(m.remix->prefer_system_vulkan_loader);
  REQUIRE(m.root_files.size() == 2);
  CHECK(m.root_files[0].area == nl::paths::RootArea::rtx_remix_mods);
  CHECK(m.root_files[1].area == nl::paths::RootArea::lua_bin);
  CHECK(m.root_files[1].policy == nl::manifest::Policy::replace_owned);
}

TEST_CASE("manifest: name defaults to the id; optional sections may be absent") {
  const std::string minimal = R"({"schema": 1, "id": "mods", "version": "0.1.0", "kinds": ["root-files"],
    "files": {"native/root/rtx-remix/mods/m/mod.usda": {"size": 1, "sha256": ")" + kSha + R"("}},
    "root_files": [{"path": "rtx-remix/mods/m"}]})";
  const auto m = nl::manifest::parse(minimal);
  CHECK(m.name == "mods");
  CHECK(!m.remix.has_value());
  CHECK(!m.requires_loader.has_value());
}

TEST_CASE("manifest: every schema-1 rule is enforced") {
  const std::string sha_line = R"("native/payload/config/rtx.conf": {"size": 5, "sha256": ")" + kSha + R"("})";
  const std::vector<std::string> bad = {
      "[]",
      "{\"schema\": 1",
      with(R"("schema": 1)", R"("schema": 2)"),
      with(R"("schema": 1)", R"("schema": "1")"),
      with(R"("schema": 1,)", R"("schema": 1, "extra": true,)"),
      with(R"("id": "rtx-remix-runtime")", R"("id": "Bad_ID")"),
      with(R"("id": "rtx-remix-runtime")", R"("id": "-x")"),
      with(R"("id": "rtx-remix-runtime")", R"("id": ")" + std::string(65, 'a') + "\""),
      with(R"("name": "RTX Remix runtime for GMod x64")", R"("name": "")"),
      with(R"("version": "1.6.1+gmod.20261025")", R"("version": "1.6")"),
      with(R"("version": "1.6.1+gmod.20261025")", R"("version": "v1.6.1")"),
      with(R"("kinds": ["remix-runtime", "root-files", "lua-binary-module"])", R"("kinds": [])"),
      with(R"("kinds": ["remix-runtime", "root-files", "lua-binary-module"])", R"("kinds": ["remix-runtime", "root-files", "lua-binary-module", "patch-set"])"),
      with(R"("kinds": ["remix-runtime", "root-files", "lua-binary-module"])", R"("kinds": ["remix-runtime", "root-files", "lua-binary-module", "root-files"])"),
      with(R"("kinds": ["remix-runtime", "root-files", "lua-binary-module"])", R"("kinds": ["remix-runtime", "root-files", "lua-binary-module", "magic"])"),
      with(R"("requires_loader": ">=0.0.1")", R"("requires_loader": "0.0.1")"),
      with(R"("requires_loader": ">=0.0.1")", R"("requires_loader": ">=1")"),
      with(sha_line, R"("native/payload/config/../rtx.conf": {"size": 5, "sha256": ")" + kSha + R"("})"),
      with(sha_line, R"("lua/autorun/x.lua": {"size": 5, "sha256": ")" + kSha + R"("})"),
      with(sha_line, R"("native/manifest.json": {"size": 5, "sha256": ")" + kSha + R"("})"),
      with(sha_line, R"("native/payload/config/rtx.conf": {"size": 5, "sha256": ")" + std::string(64, 'A') + R"("})"),
      with(sha_line, R"("native/payload/config/rtx.conf": {"size": 5, "sha256": "abc"})"),
      with(sha_line, R"("native/payload/config/rtx.conf": {"size": -5, "sha256": ")" + kSha + R"("})"),
      with(sha_line, R"("native/payload/config/rtx.conf": {"size": 5.5, "sha256": ")" + kSha + R"("})"),
      with(sha_line, R"("native/payload/config/rtx.conf": {"size": 5, "sha256": ")" + kSha + R"(", "mode": 1})"),
      with(sha_line, sha_line + R"(, "NATIVE/PAYLOAD/CONFIG/RTX.CONF": {"size": 5, "sha256": ")" + kSha + R"("})"),
      with(sha_line, R"("native/payload/con:fig/rtx.conf": {"size": 5, "sha256": ")" + kSha + R"("})"),
      with(sha_line, sha_line + ", \"native/payload/config/r\xC3\xA9sum\xC3\xA9.dat\": {\"size\": 5, \"sha256\": \"" + kSha + "\"}"),
      with(R"("entry": "runtime/d3d9.dll")", R"("entry": "runtime/dxvk.dll")"),
      with(R"("entry": "runtime/d3d9.dll")", R"("entry": "other/d3d9.dll")"),
      with(R"("rtx_conf_layers": ["config/rtx.conf"])", R"("rtx_conf_layers": ["config/rtx.ini"])"),
      with(R"("rtx_conf_layers": ["config/rtx.conf"])", R"("rtx_conf_layers": ["config/missing.conf"])"),
      with(R"("env": {"DXVK_LOG_LEVEL": "info"})", R"("env": {"PATH": "C:\\evil"})"),
      with(R"("env": {"DXVK_LOG_LEVEL": "info"})", R"("env": {"DXVK_LOG_LEVEL": "a\nb"})"),
      with(R"("env": {"DXVK_LOG_LEVEL": "info"})", R"("env": {"DXVK_": "x"})"),
      with(R"("launch_args": ["-dxlevel", "90", "-nod3d9ex", "+mat_disable_d3d9ex", "1"])", R"("launch_args": ["+exec", "evil"])"),
      with(R"("launch_args": ["-dxlevel", "90", "-nod3d9ex", "+mat_disable_d3d9ex", "1"])", R"("launch_args": ["-dxlevel"])"),
      with(R"("launch_args": ["-dxlevel", "90", "-nod3d9ex", "+mat_disable_d3d9ex", "1"])", R"("launch_args": ["-dxlevel", "9x"])"),
      with(R"("prefer_system_vulkan_loader": true)", R"("prefer_system_vulkan_loader": "yes")"),
      with(R"("prefer_system_vulkan_loader": true)", R"("prefer_system_vulkan_loader": true, "extra": 1)"),
      with(R"(["remix-runtime", "root-files", "lua-binary-module"])", R"(["root-files", "lua-binary-module"])"),
      with(R"({"path": "rtx-remix/mods/base_mod", "policy": "replace-owned"})", R"({"path": "bin/win64/d3d9.dll"})"),
      with(R"({"path": "rtx-remix/mods/base_mod", "policy": "replace-owned"})", R"({"path": "rtx-remix/mods/base_mod", "policy": "overwrite"})"),
      with(R"({"path": "rtx-remix/mods/base_mod", "policy": "replace-owned"})", R"({"path": "rtx-remix/mods/base_mod"}, {"path": "rtx-remix/mods/base_mod/mod.usda"})"),
      with(R"({"path": "rtx-remix/mods/base_mod", "policy": "replace-owned"})", R"({"path": "rtx-remix/mods/other_mod"})"),
      with(R"({"path": "garrysmod/lua/bin/gmcl_test_win64.dll"})", R"({"path": "garrysmod/cfg/rtx.cfg"})"),
      with(R"("kinds": ["remix-runtime", "root-files", "lua-binary-module"])", R"("kinds": ["remix-runtime", "root-files"])"),
  };
  for (std::size_t i = 0; i < bad.size(); ++i) {
    bool rejected = false;
    try {
      nl::manifest::parse(bad[i]);
    } catch (const Error&) {
      rejected = true;
    }
    if (!rejected) nl::test::fail(("bad manifest #" + std::to_string(i) + " was accepted").c_str(), __FILE__, __LINE__);
  }
}

TEST_CASE("manifest: garrysmod/cfg is not a package area") {
  // It holds Steam depot files; a missing one would otherwise be created by a package (R1-007).
  const std::string text = R"({"schema": 1, "id": "cfg", "version": "1.0.0", "kinds": ["root-files"],
    "files": {"native/root/garrysmod/cfg/config_default.cfg": {"size": 1, "sha256": ")" + kSha + R"("}},
    "root_files": [{"path": "garrysmod/cfg/config_default.cfg", "policy": "create-only"}]})";
  CHECK_THROWS_AS(nl::manifest::parse(text), Error);
}

TEST_CASE("manifest: data root files are create-only and inside a named folder") {
  const auto data = [](const std::string& declared, const std::string& file, const std::string& policy) {
    return R"({"schema": 1, "id": "seed", "version": "1.0.0", "kinds": ["root-files"],
      "files": {"native/root/)" + file + R"(": {"size": 1, "sha256": ")" + kSha + R"("}},
      "root_files": [{"path": ")" + declared + R"(", "policy": ")" + policy + R"("}]})";
  };
  CHECK(nl::manifest::parse(data("garrysmod/data/rtx_agent", "garrysmod/data/rtx_agent/seed.txt", "create-only")).root_files[0].area ==
        nl::paths::RootArea::data);
  CHECK_THROWS_AS(nl::manifest::parse(data("garrysmod/data/rtx_agent", "garrysmod/data/rtx_agent/seed.txt", "replace-owned")), Error);
  // A file directly in garrysmod/data (R1-022), declared as its own root or not.
  CHECK_THROWS_AS(nl::manifest::parse(data("garrysmod/data/direct.txt", "garrysmod/data/direct.txt", "create-only")), Error);
}

TEST_CASE("manifest: no file directly in garrysmod/addons or rtx-remix/mods") {
  const std::string addon = R"({"schema": 1, "id": "addon", "version": "1.0.0", "kinds": ["lua-addon"],
    "files": {"native/root/garrysmod/addons/direct.gma": {"size": 1, "sha256": ")" + kSha + R"("}},
    "root_files": [{"path": "garrysmod/addons/direct.gma", "policy": "replace-owned"}]})";
  CHECK_THROWS_AS(nl::manifest::parse(addon), Error);
  const std::string mod = R"({"schema": 1, "id": "mod", "version": "1.0.0", "kinds": ["root-files"],
    "files": {"native/root/rtx-remix/mods/mod.usda": {"size": 1, "sha256": ")" + kSha + R"("}},
    "root_files": [{"path": "rtx-remix/mods/mod.usda", "policy": "replace-owned"}]})";
  CHECK_THROWS_AS(nl::manifest::parse(mod), Error);
}

TEST_CASE("manifest: semantic version parsing and precedence") {
  using nl::manifest::compare;
  using nl::manifest::parse_version;
  // The precedence example from semver.org, item 11.
  const char* ordered[] = {"1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta", "1.0.0-beta.2",
                           "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0", "2.0.0", "2.1.0", "2.1.1"};
  for (std::size_t i = 0; i + 1 < std::size(ordered); ++i) {
    const auto a = parse_version(ordered[i]);
    const auto b = parse_version(ordered[i + 1]);
    REQUIRE(a && b);
    if (!(compare(*a, *b) < 0 && compare(*b, *a) > 0)) nl::test::fail(ordered[i], __FILE__, __LINE__);
  }
  CHECK(compare(*parse_version("1.0.0+a"), *parse_version("1.0.0+b")) == 0);
  for (const char* bad : {"01.0.0", "1.0", "1.0.0-", "1.0.0+", "1.0.0-01", "v1.0.0", "1.0.0-a..b", "1.0.0 ", ""}) {
    if (parse_version(bad)) nl::test::fail(bad, __FILE__, __LINE__);
  }
}

TEST_CASE("manifest: contents must match the listed files") {
  const auto m = nl::manifest::parse(base());
  nl::manifest::check_contents(m, base_entries());  // ordinary GMod content (lua/) is ignored

  auto upper = base_entries();
  for (auto& e : upper) {
    for (char& c : e.path) c = static_cast<char>(c >= 'a' && c <= 'z' ? c - 32 : c);
  }
  nl::manifest::check_contents(m, upper);  // paths compare without case

  auto missing = base_entries();
  missing.erase(missing.begin() + 1);
  CHECK_THROWS_AS(nl::manifest::check_contents(m, missing), Error);

  auto resized = base_entries();
  resized[2].size = 6;
  CHECK_THROWS_AS(nl::manifest::check_contents(m, resized), Error);

  auto extra = base_entries();
  extra.push_back({"native/payload/runtime/extra.dll", 1});
  CHECK_THROWS_AS(nl::manifest::check_contents(m, extra), Error);
}

namespace {

// A content package with a binary module whose runtime DLL must load first (ADR 0024).
std::string dependent(const std::string& dependencies) {
  return R"({"schema": 1, "id": "hotloader", "version": "2.3.1", "kinds": ["lua-binary-module", "lua-addon"],
    "files": {
      "native/root/garrysmod/lua/bin/gmcl_mmdhl_win64.dll": {"size": 4, "sha256": ")" + kSha + R"("},
      "native/root/garrysmod/lua/bin/gmsv_mmdhl_win64.dll": {"size": 4, "sha256": ")" + kSha + R"("},
      "native/root/garrysmod/lua/bin/mmdhl_runtime_win64.dll": {"size": 4, "sha256": ")" + kSha + R"("},
      "native/root/garrysmod/lua/bin/mmdhl_worker.exe": {"size": 4, "sha256": ")" + kSha + R"("},
      "native/root/garrysmod/addons/mmd_hotloader/lua/autorun/mmdhl.lua": {"size": 4, "sha256": ")" + kSha + R"("}
    },
    "root_files": [
      {"path": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll"}, {"path": "garrysmod/lua/bin/gmsv_mmdhl_win64.dll"},
      {"path": "garrysmod/lua/bin/mmdhl_runtime_win64.dll"}, {"path": "garrysmod/lua/bin/mmdhl_worker.exe"},
      {"path": "garrysmod/addons/mmd_hotloader"}
    ])" + dependencies + "}";
}

}  // namespace

TEST_CASE("manifest: module_dependencies name lua/bin DLLs the package deploys (ADR 0024)") {
  const auto m = nl::manifest::parse(dependent(R"(, "module_dependencies": [
      {"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": ["garrysmod/lua/bin/mmdhl_runtime_win64.dll"]},
      {"module": "garrysmod/lua/bin/GMSV_mmdhl_win64.dll", "load_first": ["garrysmod/lua/bin/mmdhl_runtime_win64.dll"]}])"));
  REQUIRE(m.module_dependencies.size() == 2);
  CHECK(m.module_dependencies[0].module == "garrysmod/lua/bin/gmcl_mmdhl_win64.dll");
  REQUIRE(m.module_dependencies[0].load_first.size() == 1);
  CHECK(m.module_dependencies[0].load_first[0] == "garrysmod/lua/bin/mmdhl_runtime_win64.dll");
  CHECK(m.module_dependencies[1].module == "garrysmod/lua/bin/GMSV_mmdhl_win64.dll");  // as written; compared without case
  CHECK(nl::manifest::parse(dependent("")).module_dependencies.empty());

  const std::string runtime = R"("garrysmod/lua/bin/mmdhl_runtime_win64.dll")";
  const std::vector<std::string> bad = {
      R"(, "module_dependencies": [])",
      R"(, "module_dependencies": {})",
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll"}])",
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": []}])",
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": [)" + runtime + R"(], "x": 1}])",
      // not a .dll, not deployed, outside lua/bin, unsafe
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/mmdhl_worker.exe", "load_first": [)" + runtime + R"(]}])",
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": ["garrysmod/lua/bin/mmdhl_worker.exe"]}])",
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/gmcl_other_win64.dll", "load_first": [)" + runtime + R"(]}])",
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": ["garrysmod/lua/bin/nowhere.dll"]}])",
      R"(, "module_dependencies": [{"module": "garrysmod/addons/mmd_hotloader/x.dll", "load_first": [)" + runtime + R"(]}])",
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin", "load_first": [)" + runtime + R"(]}])",
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/../bin/gmcl_mmdhl_win64.dll", "load_first": [)" + runtime + R"(]}])",
      // itself, twice, too many
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": ["garrysmod/lua/bin/GMCL_mmdhl_win64.dll"]}])",
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": [)" + runtime + R"(, "garrysmod/lua/bin/MMDHL_runtime_win64.dll"]}])",
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": [)" + runtime + R"(]},
                                   {"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": [)" + runtime + R"(]}])",
      R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": [)" +
          runtime + "," + runtime + "," + runtime + "," + runtime + "," + runtime + "," + runtime + "," + runtime + "," + runtime + "," + runtime + R"(]}])",
  };
  for (const auto& text : bad) CHECK_THROWS_AS(nl::manifest::parse(dependent(text)), Error);
  // The paths are lua/bin root files, so the kind is needed.
  std::string without_kind = dependent(R"(, "module_dependencies": [{"module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": [)" + runtime + "]}]");
  without_kind.replace(without_kind.find(R"("lua-binary-module", )"), std::string(R"("lua-binary-module", )").size(), "");
  CHECK_THROWS_AS(nl::manifest::parse(without_kind), Error);
}
