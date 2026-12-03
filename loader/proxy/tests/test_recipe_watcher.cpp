#include "modules.h"
#include "nl/fs.h"
#include "nl/json.h"
#include "nl_test.h"
#include <windows.h>
#include <atomic>
#include <cstdlib>
#include <new>

namespace m = nl::proxy::modules;
std::atomic<unsigned> callback_allocations{};
void* operator new(std::size_t size) {
  if (m::inside_notification_for_test()) ++callback_allocations;
  if (void* p = std::malloc(size ? size : 1)) return p;
  throw std::bad_alloc();
}
void operator delete(void* p) noexcept { std::free(p); }
void operator delete(void* p, std::size_t) noexcept { std::free(p); }
void* operator new[](std::size_t n) { return ::operator new(n); }
void operator delete[](void* p) noexcept { ::operator delete(p); }
void operator delete[](void* p, std::size_t) noexcept { ::operator delete(p); }

TEST_CASE("watcher: blocked report I/O cannot block pre-attach, allocate in notification or overwrite newer results") {
  auto root = nl::test::scratch_dir("watcher_io");
  auto dir = root / "garrysmod/data/native-loader";
  std::filesystem::create_directories(dir);
  auto image = root / "bin/win64/engine.dll";
  std::filesystem::create_directories(image.parent_path());
  std::filesystem::copy_file(NL_ENGINE_FIXTURE_PATH, image);
  HANDLE ready = CreateEventW(nullptr, TRUE, FALSE, nullptr), resume = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  struct Cleanup {
    HANDLE ready, resume;
    ~Cleanup() { SetEvent(resume); m::uninstall(); CloseHandle(ready); CloseHandle(resume); }
  } cleanup{ready,resume};
  m::Setup setup;
  setup.root = root;
  setup.session_json_base = "  \"process_id\":1,\n";
  setup.patch_sets.push_back({{"engine.dll", {{"marker","4e4c4d3550415443483a4245464f5245",10,"414654455221"}}},true,{}});
  m::writer_barrier_for_test(ready,resume);
  std::string error;
  REQUIRE(m::install(std::move(setup), error));
  REQUIRE(WaitForSingleObject(ready, 5000) == WAIT_OBJECT_0);
  nl::render_recipes::Verified verified;
  verified.receipt = {9,"fixture"};
  verified.file = nl::render_recipes::parse(R"({"schema":1,"sequence":9,"sets":[{"module":"engine.dll","label":"fixture","patches":[{"name":"signed_marker","find":"4e4c4d3550415443483a4245464f5245","offset":10,"replace":"414654455221"}]}]})");
  CHECK(m::prepare_signed(verified) == 1);
  auto load = [&] {
    HMODULE dll = LoadLibraryW(image.c_str());
    REQUIRE(dll);
    const auto seen = reinterpret_cast<const char*(*)()>(GetProcAddress(dll, "nl_m5_at_attach"));
    REQUIRE(seen && std::string_view(seen()) == "NLM5PATCH:AFTER!");
    return dll;
  };
  // Commit while already mapped. The published selection must remember the miss across reloads.
  auto early = load();
  m::publish_signed();
  FreeLibrary(early);
  for (int i = 0; i < 3; ++i) FreeLibrary(load());
  CHECK(callback_allocations == 0);
  SetEvent(resume);
  bool latest = false;
  for (int i = 0; i < 500 && !latest; ++i) {
    try {
      auto report = nl::json::parse(nl::fs::read_file(dir / "session.json", 65536));
      const auto& rows = report.find("patches")->as_array();
      latest = rows.size() == 2 && rows[1].find("observations")->as_int() == 4 &&
               rows[1].find("missed_before_activation")->as_bool() && rows[1].find("result")->as_string() == "applied";
    } catch (...) {}
    if (!latest) Sleep(10);
  }
  REQUIRE(latest);
  std::filesystem::create_directories(root / "native-loader/logs");
  const auto log = root / "native-loader/logs/loader.log";
  { auto created = nl::fs::win32().create_file(log); created->close(); }
  std::filesystem::remove(dir / "session.json");
  std::filesystem::create_directory(dir / "session.json");
  m::write_session_json();
  bool explained = false;
  for (int i = 0; i < 500 && !explained; ++i) {
    explained = nl::fs::read_file(log,4096).find("session.report_error=") != std::string::npos;
    if (!explained) Sleep(10);
  }
  REQUIRE(explained);
  std::filesystem::remove(dir / "session.json");
  m::write_session_json();
  bool recovered = false;
  for (int i = 0; i < 500 && !recovered; ++i) {
    try { recovered = nl::fs::read_file(dir / "session.json",65536).find("earlier session report write failed") != std::string::npos; }
    catch (...) {}
    if (!recovered) Sleep(10);
  }
  CHECK(recovered);
  // The worker has released both test handles before it can publish this snapshot.
  m::uninstall();
  std::filesystem::remove_all(root);
}
