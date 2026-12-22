#include "accelerator_grant.h"
#include "nl/memory.h"
#include "nl_test.h"
#include <windows.h>
#include <fstream>

TEST_CASE("accelerator: only a verified, deliberately RTX-off start can grant the folder") {
  using namespace nl::proxy::accelerator;
  CHECK(allowed(Start::off_by_choice, true, true, true));
  CHECK(!allowed(Start::active, true, true, true));
  CHECK(!allowed(Start::failed_or_unavailable, true, true, true));
  CHECK(!allowed(Start::off_by_choice, false, true, true));
  CHECK(!allowed(Start::off_by_choice, true, false, true));
  CHECK(!allowed(Start::off_by_choice, true, true, false));
}

TEST_CASE("accelerator: exclusive file ownership, two modules, no native dependencies, locked verified bytes") {
  namespace fs = std::filesystem;
  using namespace nl;
  const auto root = test::scratch_dir("accelerator-files");
  config::Config cfg;
  cfg.from_file = cfg.accelerator_without_rtx = true;
  cfg.dev_folders = {"package"};
  status::Activation activation;
  activation.plan.runtime_id = "gmod-rtx-remix";
  activation.plan.runtime_off_by_choice = true;
  journal::Generation generation;
  generation.packages.reserve(2);
  auto& owner = generation.packages.emplace_back();
  owner.id = activation.plan.runtime_id;
  owner.remix.emplace();
  owner.requires_remix = true;
  owner.payload = "native-loader/packages/1";
  owner.source = "dev_folder";
  owner.location = "package";
  const std::string addon = "garrysmod/addons/nlloadaccel/lua/autorun/!!!!!nlloadaccel.lua";
  const std::string client = "garrysmod/lua/bin/gmcl_nlfsaccel_win64.dll";
  const std::string server = "garrysmod/lua/bin/gmsv_nlfsaccel_win64.dll";
  for (const auto& file : {addon, client, server}) {
    const auto path = root / file;
    fs::create_directories(path.parent_path());
    if (file == addon) std::ofstream(path, std::ios::binary) << "bytes";
    else fs::copy_file(NL_PRESENTATION_FIXTURE_PATH, path);
    const auto hash = nl::fs::hash_file(path);
    generation.files.push_back({file, owner.id, hash.sha256, hash.size});
  }
  std::vector<std::string> notes;
  const auto request = [&] { return proxy::accelerator::prepare(root, cfg, generation, activation,
                                                                 memory::process_token(), notes); };
  auto granted = request();
  REQUIRE(granted);
  const auto marker = nl::fs::join(root, status::kDirectory) / granted->marker;
  CHECK(std::filesystem::is_regular_file(marker));
  CHECK(!std::ofstream(root / client, std::ios::app));
  const auto binary = LoadLibraryW((root / client).c_str());
  CHECK(binary != nullptr);  // read sharing permits Windows to map a verified DLL
  if (binary) FreeLibrary(binary);
  granted.reset();
  CHECK(!std::filesystem::exists(marker));
  generation.packages.push_back(owner);
  CHECK(!request());
  generation.packages.pop_back();
  owner.module_dependencies.push_back({client, {"garrysmod/lua/bin/extra.dll"}});
  CHECK(!request());
  owner.module_dependencies.clear();
  generation.files[0].package = "another-owner";
  CHECK(!request());
  generation.files[0].package = owner.id;
  generation.files.push_back(generation.files[0]);
  CHECK(!request());
  generation.files.pop_back();
  generation.files.pop_back();
  CHECK(!request());  // both DLLs are required even if the current Lua realm will use only one
  nl::test::remove_scratch(root);
}

TEST_CASE("accelerator: a start removes grant markers nobody holds and keeps a held one") {
  namespace fs = std::filesystem;
  using namespace nl::proxy::accelerator;
  CHECK(marker_name("accelerator-4242-133000000000000000.txt"));
  for (const char* other : {"accelerator-.txt", "accelerator-42.txt", "accelerator-a-1.txt", "accelerator-1-2-3.txt",
                            "accelerator--1.txt", "accelerator-1-.txt", "rtx-session.txt", "accelerator-1-2.txt.bak"})
    CHECK(!marker_name(other));
  const auto root = nl::test::scratch_dir("accelerator-stale");
  const auto data = root / "garrysmod/data/native-loader";
  fs::create_directories(data);
  for (const char* name : {"accelerator-11-22.txt", "accelerator-33-44.txt", "status.json", "accelerator-notes.txt"})
    std::ofstream(data / name) << "x";
  // Held as a live grant holds it: no delete sharing, deleted on close.
  const HANDLE held = CreateFileW((data / "accelerator-55-66.txt").c_str(), DELETE, FILE_SHARE_READ, nullptr, CREATE_NEW,
                                  FILE_FLAG_DELETE_ON_CLOSE, nullptr);
  REQUIRE(held != INVALID_HANDLE_VALUE);
  clear_stale_markers(root);
  CHECK(!fs::exists(data / "accelerator-11-22.txt"));
  CHECK(!fs::exists(data / "accelerator-33-44.txt"));
  CHECK(fs::exists(data / "accelerator-55-66.txt"));
  CHECK(fs::exists(data / "status.json"));
  CHECK(fs::exists(data / "accelerator-notes.txt"));
  CloseHandle(held);
  CHECK(!fs::exists(data / "accelerator-55-66.txt"));
  clear_stale_markers(root / "missing");  // nothing there: nothing happens
  nl::test::remove_scratch(root);
}
