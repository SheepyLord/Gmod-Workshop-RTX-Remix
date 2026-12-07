#include "catalog.h"
#include "nl/fs.h"
#include "nl/json.h"
#include "nl/memory.h"
#include "nl/status.h"
#include "nl/paths.h"
#include "nl/sha256.h"
#include "nl_test.h"

#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <stdexcept>
#include <string>
#include <utility>

namespace {
namespace fs = std::filesystem;
using nl::client::kModule;
using nl::client::kPackage;
constexpr std::string_view kClient = "garrysmod/addons/nativeloader/lua/autorun/client/owned.lua";

void write(const fs::path& path, std::string_view bytes) {
  fs::create_directories(path.parent_path());
  std::ofstream stream(path, std::ios::binary | std::ios::trunc);
  stream.write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
  if (!stream) throw std::runtime_error("cannot write catalog fixture");
}

struct Fixture {
  fs::path folder;
  fs::path root;
  nl::config::Config config;
  nl::journal::Generation generation;

  explicit Fixture(std::string_view name) : folder(nl::test::scratch_dir(name)), root(folder / "game") {
    fs::create_directories(root);
    config.from_file = true;
    config.local = {"native-package.gma"};
    nl::journal::Package package;
    package.id = kPackage;
    package.version = "1.2.3+fixture";
    package.manifest_sha256 = std::string(64, 'a');
    package.source = "local";
    package.location = "native-package.gma";
    package.payload = "native-loader/packages/gmod-rtx-remix/fixture_1";
    package.requires_remix = true;
    nl::manifest::Remix remix;
    remix.entry = "runtime/d3d9.dll";
    package.remix = remix;
    generation.number = 1;
    generation.packages.push_back(package);
    add(std::string(kModule), "verified native bootstrap");
    add(std::string(kClient), "OWNED_CLIENT = true\n");
  }
  ~Fixture() {
    try { nl::fs::remove_tree(nl::fs::win32(), folder); } catch (...) { }
  }
  void add(std::string path, std::string_view bytes, std::string owner = std::string(kPackage)) {
    write(nl::fs::join(root, path), bytes);
    nl::journal::File file;
    file.path = std::move(path);
    file.package = std::move(owner);
    file.sha256 = nl::sha256::of(bytes);
    file.size = bytes.size();
    generation.files.push_back(std::move(file));
  }
  nl::client::Catalog prepare() const { return nl::client::prepare(root, config, generation); }
  nl::journal::Package& package() { return generation.packages.front(); }
  // ADR 0336: another package of the committed generation.
  void other(std::string id, std::string source, std::string location, bool requires_remix = true) {
    nl::journal::Package package;
    package.id = std::move(id);
    package.version = "1.0.0";
    package.manifest_sha256 = std::string(64, 'c');
    package.source = std::move(source);
    package.location = std::move(location);
    package.requires_remix = requires_remix;
    generation.packages.push_back(std::move(package));
  }
  std::string workshop(std::string_view item, std::string_view file = "package.gma") const {
    return nl::fs::utf8(folder / "workshop/content/4000" / std::string(item) / std::string(file));
  }
};

bool junction(const fs::path& path, const fs::path& target) {
  const std::string command = "cmd /c mklink /J \"" + path.string() + "\" \"" + target.string() + "\" >nul";
  return std::system(command.c_str()) == 0;
}

std::vector<nl::manifest::PatchSet> renderer_recipes() {
  // The shipped seven rendering fixes, grouped as tools/package_fixes.py emits them.
  // These are independent fixture specs, not the policy's accepted digest strings.
  return {
    {"engine.dll", {
      {"mod_loadlighting_hdr", "ff90????????85c0742b", 0, "b80200000090"},
      {"mod_loadworldlights_hdr", "ff90????????85c00f84fa000000", 0, "b80200000090"}}},
    {"shaderapidx9.dll", {
      {"zero_size_buffer_returns_4", "4833cce8????03004881c448", 0, "85c0750466b80400"},
      {"shader_constants_return_0", "4883ec084c", 0, "31c0c3"},
      {"skip_invalid_vertex_format_error", "4885db75??498b4500", 3, "eb"}}},
    {"materialsystem.dll", {
      {"zero_size_buffer_guard", "f77c24683bc10f4fc1488b8c24300100004833cce8????04004881c448010000", 0,
       "448b4424684585c0740341f7f839c80f4fc14881c448010000c3"}}},
    {"datacache.dll", {
      {"dx80_vtx_to_dx90_vtx", "647838302e767478", 0, "647839302e767478"}}}
  };
}
}

TEST_CASE("client catalog: exact local RTX owner produces canonical immutable source") {
  Fixture f("client_catalog_local");
  const auto catalog = f.prepare();
  REQUIRE(catalog.scripts.size() == 1);
  const auto found = catalog.scripts.find("nativeloader/autorun/client/owned.lua");
  REQUIRE(found != catalog.scripts.end());
  CHECK(found->second.addon == "nativeloader");
  CHECK(found->second.path == "autorun/client/owned.lua");
  CHECK(found->second.text == "OWNED_CLIENT = true\n");
  CHECK(catalog.identity == std::string(64, 'a'));
  CHECK(catalog.runtime == "native-loader/packages/gmod-rtx-remix/fixture_1/runtime/d3d9.dll");
  write(nl::fs::join(f.root, kClient), "REPLACED_CLIENT=true\n");
  CHECK(found->second.text == "OWNED_CLIENT = true\n");
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
}

TEST_CASE("client catalog: local and dev-folder allowlists do not authorize one another") {
  Fixture f("client_catalog_source_lists");
  const auto absolute = nl::fs::utf8(f.root / "native-package.gma");
  f.config.local = {absolute};
  CHECK(f.prepare().scripts.size() == 1);
  f.package().source = "dev_folder";
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.config.dev_folders = {absolute};
  CHECK(f.prepare().scripts.size() == 1);
  f.config.local.clear();
  f.package().source = "local";
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.package().source = "dev_folder";
  f.config.dev_folders = {"other-package"};
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
}

TEST_CASE("client catalog: only the configured RTX Workshop item is authorized") {
  Fixture f("client_catalog_workshop");
  f.package().source = "workshop";
  f.package().location = nl::fs::utf8(f.folder / "workshop/content/4000/3829070317/package.gma");
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.config.workshop = {"3829070317"};
  CHECK(f.prepare().scripts.size() == 1);
  f.package().location = nl::fs::utf8(f.folder / "workshop/content/4000/1111111111/package.gma");
  f.config.workshop.push_back("1111111111");
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.package().location = nl::fs::utf8(f.folder / "workshop/content/9999/3829070317/package.gma");
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.package().location = nl::fs::utf8(f.folder / "unrelated/4000/3829070317/package.gma");
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.package().location = "workshop/content/4000/3829070317/package.gma";
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
}

TEST_CASE("client catalog: community ownership and non-addon code are not imported") {
  Fixture f("client_catalog_community");
  // Missing foreign files are deliberately not opened, including one with the same virtual path.
  nl::journal::File foreign;
  foreign.path = "garrysmod/addons/community/lua/autorun/client/owned.lua";
  foreign.package = "community-package";
  foreign.sha256 = std::string(64, 'b');
  foreign.size = 100;
  f.generation.files.push_back(foreign);
  foreign.path = "garrysmod/addons/nativeloader/lua/autorun/client/unrelated.lua";
  f.generation.files.push_back(foreign);
  f.add("garrysmod/data/community/autorun.lua", "DATA_CODE=true\n");
  f.add("rtx-remix/mods/community/script.lua", "MOD_CODE=true\n");
  f.add("garrysmod/addons/nativeloader/materials/not_lua.lua", "ASSET_CODE=true\n");
  const auto catalog = f.prepare();
  CHECK(catalog.scripts.size() == 1);
  CHECK(catalog.scripts.find("community/autorun/client/owned.lua") == catalog.scripts.end());
  CHECK(catalog.scripts.find("nativeloader/autorun/client/unrelated.lua") == catalog.scripts.end());
}

TEST_CASE("client catalog: generic developer source bridges stay excluded") {
  Fixture f("client_catalog_automation");
  f.add("garrysmod/addons/rtx_agent/lua/autorun/client/rtx_agent.lua", "ARBITRARY_SOURCE=true\n");
  f.add("garrysmod/addons/rtx_debug/lua/autorun/client/rtx_debug.lua", "RTX_DEBUG_TRANSPORT=true\n");
  f.add("garrysmod/addons/mmd_hotloader/lua/mmdhl/debug.lua", "ARBITRARY_SOURCE=true\n");
  const auto catalog = f.prepare();
  CHECK(catalog.scripts.size() == 1);
  CHECK(catalog.scripts.find("rtx_agent/autorun/client/rtx_agent.lua") == catalog.scripts.end());
  CHECK(catalog.scripts.find("rtx_debug/autorun/client/rtx_debug.lua") == catalog.scripts.end());
  CHECK(catalog.scripts.find("mmd_hotloader/mmdhl/debug.lua") == catalog.scripts.end());
}

TEST_CASE("client catalog: the Model Hotloader and the motion importer stay out of a remote realm (ADR 0365)") {
  Fixture f("client_catalog_hotloader");
  f.add("garrysmod/addons/mmd_hotloader/lua/autorun/client/mmdhl_init.lua", "MMDHL = {}\n");
  f.add("garrysmod/addons/mmd_hotloader/lua/mmdhl/library.lua", "LIBRARY = true\n");
  f.add("garrysmod/addons/mmd_vmd_npc/lua/autorun/client/mmd_vmd_npc.lua", "MMDVMDNPC = {}\n");
  // Another package's script in one of those folders does not run there either; its own folder's does.
  f.other("hotloader-folder", "workshop", f.workshop("1007"));
  f.add("garrysmod/addons/mmd_hotloader/lua/autorun/other.lua", "OTHER = true\n", "hotloader-folder");
  f.add("garrysmod/addons/hotloader_folder/lua/autorun/own.lua", "OWN = true\n", "hotloader-folder");
  const auto catalog = f.prepare();
  CHECK(catalog.scripts.size() == 2);
  CHECK(catalog.scripts.count("nativeloader/autorun/client/owned.lua") == 1);
  CHECK(catalog.scripts.count("hotloader_folder/autorun/own.lua") == 1);
  CHECK(catalog.scripts.count("mmd_hotloader/autorun/client/mmdhl_init.lua") == 0);
  CHECK(catalog.scripts.count("mmd_hotloader/mmdhl/library.lua") == 0);
  CHECK(catalog.scripts.count("mmd_hotloader/autorun/other.lua") == 0);
  CHECK(catalog.scripts.count("mmd_vmd_npc/autorun/client/mmd_vmd_npc.lua") == 0);
  CHECK(catalog.skipped.empty());
}

TEST_CASE("client catalog: disabled missing and unsupported owners fail closed") {
  Fixture f("client_catalog_owner_gate");
  f.config.from_file = false;
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.config.from_file = true; f.config.enabled = false;
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.config.enabled = true; f.config.remix_enabled = false;
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.config.remix_enabled = true; f.package().source = "unrecognized";
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.package().source = "local"; f.package().requires_remix = false;
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.package().requires_remix = true; f.package().remix.reset();
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.package().remix = nl::manifest::Remix{};
  f.package().id = "another-allowed-native-package";
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
}

TEST_CASE("client catalog: duplicate owner and absent owned module are refused") {
  Fixture f("client_catalog_module_owner");
  const auto owner = f.package();
  f.generation.packages.push_back(owner);
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.generation.packages.pop_back();
  CHECK(nl::client::native_bootstrap_present(f.generation));
  f.generation.files.front().package = "other-native-owner";
  CHECK(!nl::client::native_bootstrap_present(f.generation));
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
}

TEST_CASE("client catalog: changed module bytes cannot authorize scripts") {
  Fixture f("client_catalog_module_hash");
  const auto module = nl::fs::join(f.root, kModule);
  write(module, "untrusted native module!");
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  fs::remove(module);
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
}

TEST_CASE("client catalog: missing changed sized and NUL-containing scripts are refused") {
  Fixture f("client_catalog_script_hash");
  const auto path = nl::fs::join(f.root, kClient);
  write(path, "OWNED_CLIENT = fake\n");
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  write(path, "OWNED_CLIENT = true\n");
  f.generation.files.back().size += 1;
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.generation.files.back().size -= 1;
  fs::remove(path);
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  const std::string nul("BAD\0CODE", 8);
  write(path, nul);
  f.generation.files.back().size = nul.size();
  f.generation.files.back().sha256 = nl::sha256::of(nul);
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
}

TEST_CASE("client catalog: oversized text is refused before snapshot allocation") {
  Fixture f("client_catalog_script_limit");
  const std::string large((std::size_t{2} << 20) + 1, 'x');
  f.add("garrysmod/addons/nativeloader/lua/oversized.lua", large);
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
}

TEST_CASE("client catalog: aliases that collide after Windows folding are refused") {
  Fixture f("client_catalog_case_collision");
  f.add("garrysmod/addons/NativeLoader/lua/autorun/client/OWNED.lua", "OWNED_CLIENT = true\n");
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
}

TEST_CASE("client catalog: directory junctions cannot redirect source reads") {
  Fixture f("client_catalog_junction");
  const auto lua = f.root / "garrysmod/addons/nativeloader/lua";
  const auto target = f.folder / "link-target";
  fs::rename(lua, target);
  if (!junction(lua, target)) {
    std::printf("  (skipped: cannot create catalog junction fixture)\n");
    return;
  }
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  CHECK(nl::fs::read_file(target / "autorun/client/owned.lua", 100) == "OWNED_CLIENT = true\n");
  fs::remove(lua); // removes the junction only, never its target
}

TEST_CASE("client catalog: existing package path and protected-folder rules are unchanged") {
  CHECK(!nl::paths::is_safe("garrysmod/addons/nativeloader/lua/../community.lua"));
  CHECK(!nl::paths::is_safe("garrysmod/addons/nativeloader/lua/owned.lua:stream"));
  CHECK(nl::paths::root_area("garrysmod/data/native-loader/forged-state.json") == nl::paths::RootArea::none);
  CHECK(nl::paths::root_area("garrysmod/lua/autorun/local.lua") == nl::paths::RootArea::none);
  CHECK(nl::paths::root_area("user.conf") == nl::paths::RootArea::none);
  Fixture f("client_catalog_journal_paths");
  nl::journal::Journal journal;
  journal.loader = "0.9.0";
  journal.current = f.generation;
  journal.current->files.back().path = "garrysmod/addons/nativeloader/lua/../community.lua";
  CHECK_THROWS_AS(nl::journal::parse(nl::journal::serialize(journal)), std::runtime_error);
}

TEST_CASE("client catalog: malformed raw-generation paths cannot escape the owned Lua folder") {
  Fixture f("client_catalog_raw_paths");
  const std::string source = "NOT_IN_LUA_FOLDER=true\n";
  write(f.root / "garrysmod/addons/nativeloader/unrelated.lua", source);
  nl::journal::File file;
  file.path = "garrysmod/addons/nativeloader/lua/../unrelated.lua";
  file.package = kPackage;
  file.sha256 = nl::sha256::of(source);
  file.size = source.size();
  f.generation.files.push_back(file);
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
  f.generation.files.back().path = "garrysmod/addons/nativeloader/lua/owned.lua:stream";
  CHECK_THROWS_AS(f.prepare(), std::runtime_error);
}

TEST_CASE("client catalog: a subscribed Workshop RTX package's Lua joins the RTX package's (ADR 0336)") {
  Fixture f("client_catalog_other_rtx");
  f.other("gm-construct-rtx", "workshop", f.workshop("3837739056", "gm-construct-rtx.gma"));
  f.add("garrysmod/addons/gm_construct_rtx/lua/autorun/gm_construct_rtx.lua", "CFRTX = {}\n", "gm-construct-rtx");
  // Over the RTX package's 2 MiB a file, as the remaster's sky data read through file.Read is.
  const std::string sky((std::size_t{2} << 20) + 4096, 'x');
  f.add("garrysmod/addons/gm_construct_rtx/lua/gm_construct_rtx/skybox.lua", sky, "gm-construct-rtx");
  f.add("garrysmod/addons/gm_construct_rtx/materials/rtx/x.vmt", "\"x\" {}\n", "gm-construct-rtx");
  const auto catalog = f.prepare();
  CHECK(catalog.scripts.size() == 3);
  const auto own = catalog.scripts.find("nativeloader/autorun/client/owned.lua");
  REQUIRE(own != catalog.scripts.end());
  CHECK(own->second.package == kPackage);
  const auto autorun = catalog.scripts.find("gm_construct_rtx/autorun/gm_construct_rtx.lua");
  REQUIRE(autorun != catalog.scripts.end());
  CHECK(autorun->second.package == "gm-construct-rtx");
  CHECK(autorun->second.addon == "gm_construct_rtx");
  CHECK(autorun->second.path == "autorun/gm_construct_rtx.lua");
  CHECK(catalog.scripts.at("gm_construct_rtx/gm_construct_rtx/skybox.lua").text.size() == sky.size());
  REQUIRE(catalog.packages.size() == 1);
  CHECK(catalog.packages.front() == "gm-construct-rtx");
  CHECK(catalog.skipped.empty());
  // The RTX package's own limit is unchanged.
  CHECK(nl::client::allowed_content_source(f.root, f.config, f.generation.packages.back()));
  CHECK(!nl::client::allowed_content_source(f.root, f.config, f.package()));
}

TEST_CASE("client catalog: local, development and non-RTX packages' Lua stays out (ADR 0336)") {
  Fixture f("client_catalog_other_sources");
  f.config.local.push_back("pack-local.gma");
  f.config.dev_folders.push_back("pack-dev");
  f.other("pack-local", "local", "pack-local.gma");
  f.other("pack-dev", "dev_folder", "pack-dev");
  f.other("pack-plain", "workshop", f.workshop("1111111111"), false);
  f.other("pack-elsewhere", "workshop", nl::fs::utf8(f.folder / "elsewhere/content/4000/2222222222/package.gma"));
  f.other("pack-relative", "workshop", "workshop/content/4000/3333333333/package.gma");
  f.other("pack-letters", "workshop", f.workshop("44a4"));
  for (const std::string id : {"pack-local", "pack-dev", "pack-plain", "pack-elsewhere", "pack-relative", "pack-letters"})
    f.add("garrysmod/addons/" + id + "/lua/autorun/client/" + id + ".lua", "RUN_ME = true\n", id);
  const auto catalog = f.prepare();
  CHECK(catalog.scripts.size() == 1);
  CHECK(catalog.packages.empty());
  CHECK(catalog.skipped.size() == 6);
  for (const auto& reason : catalog.skipped)
    CHECK(reason.find("not an RTX package from a subscribed Workshop item") != std::string::npos);
}

TEST_CASE("client catalog: a package that fails a check is left out whole and the RTX payload stays (ADR 0336)") {
  Fixture f("client_catalog_other_refusals");
  f.other("changed", "workshop", f.workshop("1001"));
  f.add("garrysmod/addons/changed/lua/autorun/a.lua", "GOOD = true\n", "changed");
  f.add("garrysmod/addons/changed/lua/autorun/b.lua", "ORIGINAL = true\n", "changed");
  write(nl::fs::join(f.root, "garrysmod/addons/changed/lua/autorun/b.lua"), "SWAPPED = true\n");
  // The RTX package's add-on folders, its menu scripts' among them, are its own.
  f.other("companion-folder", "workshop", f.workshop("1002"));
  f.add("garrysmod/addons/nativeloader/lua/nativeloader/menu/extra.lua", "MENU = true\n", "companion-folder");
  f.other("unsafe", "workshop", f.workshop("1003"));
  f.add("garrysmod/addons/unsafe/lua/autorun/ok.lua", "OK = true\n", "unsafe");
  nl::journal::File escape;
  escape.path = "garrysmod/addons/unsafe/lua/../escape.lua";
  escape.package = "unsafe";
  escape.sha256 = std::string(64, 'd');
  escape.size = 1;
  f.generation.files.push_back(escape);
  f.other("oversized", "workshop", f.workshop("1004"));
  f.add("garrysmod/addons/oversized/lua/big.lua", std::string((std::size_t{8} << 20) + 1, 'x'), "oversized");
  f.other("good", "workshop", f.workshop("1005"));
  f.add("garrysmod/addons/good/lua/autorun/good.lua", "GOOD = true\n", "good");
  const auto catalog = f.prepare();
  CHECK(catalog.scripts.count("nativeloader/autorun/client/owned.lua") == 1);
  CHECK(catalog.scripts.count("good/autorun/good.lua") == 1);
  CHECK(catalog.scripts.count("changed/autorun/a.lua") == 0);
  CHECK(catalog.scripts.count("nativeloader/nativeloader/menu/extra.lua") == 0);
  CHECK(catalog.scripts.count("unsafe/autorun/ok.lua") == 0);
  CHECK(catalog.scripts.count("oversized/big.lua") == 0);
  REQUIRE(catalog.packages.size() == 1);
  CHECK(catalog.packages.front() == "good");
  CHECK(catalog.skipped.size() == 4);
}

TEST_CASE("client catalog: packages without add-on Lua are neither loaded nor reported (ADR 0336)") {
  Fixture f("client_catalog_other_content");
  f.other("models", "workshop", f.workshop("1006"));
  f.add("garrysmod/addons/models/models/a.mdl", "MDL", "models");
  f.add("rtx-remix/mods/models/mod.usda", "#usda 1.0\n", "models");
  f.other("plain-materials", "local", "plain.gma", false);
  f.add("garrysmod/addons/plain/materials/a.vmt", "\"a\" {}\n", "plain-materials");
  const auto catalog = f.prepare();
  CHECK(catalog.scripts.size() == 1);
  CHECK(catalog.packages.empty());
  CHECK(catalog.skipped.empty());
}

TEST_CASE("secure render patches: exact shipped recipes require the exact RTX owner") {
  for (const auto& set : renderer_recipes()) {
    CHECK(nl::client::secure_render_patch_set(kPackage, set));
    CHECK(!nl::client::secure_render_patch_set("community-package", set));
    CHECK(!nl::client::secure_render_patch_set("Gmod-RTX-Remix", set));
    CHECK(!nl::client::secure_render_patch_set("", set));
  }
}

TEST_CASE("secure render patches: changed fields extra recipes subsets and order are refused") {
  for (const auto& set : renderer_recipes()) {
    auto changed = set;
    changed.module = "client.dll";
    CHECK(!nl::client::secure_render_patch_set(kPackage, changed));
    changed = set; changed.module[0] = static_cast<char>(changed.module[0] - 'a' + 'A');
    CHECK(!nl::client::secure_render_patch_set(kPackage, changed));
    for (std::size_t index = 0; index < set.patches.size(); ++index) {
      changed = set; changed.patches[index].name += "_modified";
      CHECK(!nl::client::secure_render_patch_set(kPackage, changed));
      changed = set; changed.patches[index].find[0] = changed.patches[index].find[0] == '0' ? '1' : '0';
      CHECK(!nl::client::secure_render_patch_set(kPackage, changed));
      changed = set; changed.patches[index].replace[0] = changed.patches[index].replace[0] == '0' ? '1' : '0';
      CHECK(!nl::client::secure_render_patch_set(kPackage, changed));
      changed = set; ++changed.patches[index].offset;
      CHECK(!nl::client::secure_render_patch_set(kPackage, changed));
    }
    changed = set; changed.patches.push_back(set.patches.front());
    CHECK(!nl::client::secure_render_patch_set(kPackage, changed));
    const unsigned combinations = 1u << static_cast<unsigned>(set.patches.size());
    for (unsigned subset = 0; subset + 1 < combinations; ++subset) {
      changed = set; changed.patches.clear();
      for (unsigned index = 0; index < set.patches.size(); ++index) {
        if (subset & (1u << index)) changed.patches.push_back(set.patches[index]);
      }
      CHECK(!nl::client::secure_render_patch_set(kPackage, changed));
    }
    if (set.patches.size() > 1) {
      changed = set; std::swap(changed.patches.front(), changed.patches.back());
      CHECK(!nl::client::secure_render_patch_set(kPackage, changed));
    }
  }
}

namespace {
nl::activate::Plan render_plan(std::string_view owner) {
  nl::activate::Plan plan;
  plan.activate = true;
  plan.runtime_id = std::string(kPackage);
  plan.patch_sets_need_insecure = true;
  plan.allow_secure_rtx_render_patches = false;
  for (const auto& set : renderer_recipes()) plan.patch_sets.push_back({std::string(owner), set});
  return plan;
}
}

TEST_CASE("render recipes: the opt-out without -insecure refuses activation (ADR 0056)") {
  const auto plan = render_plan(kPackage);
  const auto reason = nl::client::render_recipes_refusal(plan, L"gmod.exe -windowed");
  CHECK(!reason.empty());
  CHECK(reason.find("patch_sets.allow_rtx_render_patches") != std::string::npos);
  CHECK(reason.find("-insecure") != std::string::npos);
}

TEST_CASE("render recipes: any path that applies the recipes keeps activation") {
  auto plan = render_plan(kPackage);
  CHECK(nl::client::render_recipes_refusal(plan, L"gmod.exe -INSECURE").empty());
  CHECK(nl::client::render_recipes_refusal(plan, L"\"C:\\Program Files\\gmod.exe\" -insecure -windowed").empty());
  plan.launch_args = {"-insecure"};  // a package that asks for it
  CHECK(nl::client::render_recipes_refusal(plan, L"gmod.exe").empty());
  plan = render_plan(kPackage);
  plan.allow_secure_rtx_render_patches = true;  // the default exception
  CHECK(nl::client::render_recipes_refusal(plan, L"gmod.exe").empty());
  plan = render_plan(kPackage);
  plan.patch_sets_need_insecure = false;  // the general gate is open
  CHECK(nl::client::render_recipes_refusal(plan, L"gmod.exe").empty());
  plan = render_plan(kPackage);
  plan.activate = false;  // nothing to refuse
  CHECK(nl::client::render_recipes_refusal(plan, L"gmod.exe").empty());
}

TEST_CASE("render recipes: other patch sets, owners or a bare -insecure value never refuse") {
  CHECK(nl::client::render_recipes_refusal(render_plan("community-package"), L"gmod.exe").empty());
  auto plan = render_plan(kPackage);
  plan.patch_sets.clear();
  CHECK(nl::client::render_recipes_refusal(plan, L"gmod.exe").empty());
  plan = render_plan(kPackage);
  plan.patch_sets.front().set.patches.front().replace = "90";
  plan.patch_sets.resize(1);  // a changed recipe never inherits the exception, so its skip is not this refusal
  CHECK(nl::client::render_recipes_refusal(plan, L"gmod.exe").empty());
  // A quoted value that merely contains the text is not the option.
  CHECK(!nl::client::render_recipes_refusal(render_plan(kPackage), L"gmod.exe +hostname \"-insecure server\"").empty());
}

TEST_CASE("client catalog: signed render recipes come only from this active owner's loader report") {
  Fixture f("client_recipe_receipt");
  const auto path = nl::fs::join(f.root, nl::status::kPath);
  CHECK(!nl::client::signed_render_session(f.root));
  const auto token = nl::memory::process_token();
  const auto report = [&](std::string_view session, std::string_view caps, std::string_view owner, std::string_view outcome,
                          std::string_view receipt) {
    write(path, "{\"session_token\":" + nl::json::quote(session) + ",\"activation\":{\"outcome\":" + nl::json::quote(outcome) +
                ",\"runtime\":{\"id\":" + nl::json::quote(owner) + "}},\"session\":{\"render_recipes\":" + std::string(receipt) +
                "}" + (caps.empty() ? "" : ",\"capabilities\":" + std::string(caps)) + "}");
    return nl::client::signed_render_session(f.root);
  };
  constexpr auto caps = "[\"signed-render-recipes\"]";
  constexpr auto receipt = "{\"sequence\":1,\"key\":\"fixture\"}";
  CHECK(report(token, caps, kPackage, "active", receipt));
  CHECK(!report("old", caps, kPackage, "active", receipt));
  CHECK(!report(token, "", kPackage, "active", receipt));
  CHECK(!report(token, "[]", kPackage, "active", receipt));
  CHECK(!report(token, caps, "other", "active", receipt));
  CHECK(!report(token, caps, kPackage, "failed", receipt));
  CHECK(!report(token, caps, kPackage, "active", "null"));
  CHECK(!report(token, caps, kPackage, "active", "{\"sequence\":0,\"key\":\"x\"}"));
  write(path, "not JSON");
  CHECK(!nl::client::signed_render_session(f.root));
  CHECK(f.prepare().scripts.size() == 1);  // optional diagnostics never authorize or disable script loading
}
