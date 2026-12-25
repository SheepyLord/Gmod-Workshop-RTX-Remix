#include "modules.h"
#include "nl/fs.h"
#include "nl/json.h"
#include "nl_test.h"
#include <windows.h>
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cwchar>
#include <cwctype>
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
  nl::test::remove_scratch(root);
}

TEST_CASE("watcher: a signed target under another spelling is recognised, one it cannot match gets its own row") {
  const auto scratch = nl::test::scratch_dir("watcher_spelling");
  const auto root = scratch / "Game Folder With A Long Name";
  const auto dir = root / "garrysmod/data/native-loader";
  std::filesystem::create_directories(dir);
  const auto image = (root / "bin/win64/engine.dll").make_preferred();
  std::filesystem::create_directories(image.parent_path());
  std::filesystem::copy_file(NL_ENGINE_FIXTURE_PATH, image);
  const auto alias = scratch / "alias";
  struct Cleanup {
    std::filesystem::path alias, scratch;
    ~Cleanup() { m::uninstall(); RemoveDirectoryW(alias.c_str()); std::error_code e; std::filesystem::remove_all(scratch, e); }
  } cleanup{alias, scratch};
  m::Setup setup;
  setup.root = root;
  setup.session_json_base = "  \"process_id\":1,\n";
  std::string error;
  REQUIRE(m::install(std::move(setup), error));
  nl::render_recipes::Verified verified;
  verified.receipt = {9,"fixture"};
  verified.file = nl::render_recipes::parse(R"({"schema":1,"sequence":9,"sets":[{"module":"engine.dll","label":"fixture","patches":[{"name":"signed_marker","find":"4e4c4d3550415443483a4245464f5245","offset":10,"replace":"414654455221"}]}]})");
  REQUIRE(m::prepare_signed(verified) == 1);
  m::publish_signed();
  const auto allocations = callback_allocations.load();
  auto at_attach = [](const std::wstring& path) {
    HMODULE dll = LoadLibraryW(path.c_str());
    if (!dll) std::fwprintf(stderr, L"cannot load %ls (Windows error %lu)\n", path.c_str(), GetLastError());
    REQUIRE(dll);
    const auto seen = reinterpret_cast<const char*(*)()>(GetProcAddress(dll, "nl_m5_at_attach"));
    REQUIRE(seen);
    std::string text = seen();
    FreeLibrary(dll);
    return text;
  };
  std::wstring upper = image.wstring();
  for (auto& c : upper) c = static_cast<wchar_t>(towupper(c));
  CHECK(at_attach(upper) == "NLM5PATCH:AFTER!");
  CHECK(at_attach(L"\\\\?\\" + image.wstring()) == "NLM5PATCH:AFTER!");
  long loads = 2;
  // An 8.3 spelling, where the volume makes short names.
  std::wstring brief(32768, L'\0');
  brief.resize(GetShortPathNameW(image.c_str(), brief.data(), static_cast<DWORD>(brief.size())));
  if (!brief.empty() && _wcsicmp(brief.c_str(), image.c_str()) != 0) {
    CHECK(at_attach(brief) == "NLM5PATCH:AFTER!");
    ++loads;
  }
  // Through a junction to the game folder: no prepared spelling matches, and a notification cannot ask the
  // file system. Not patched, and reported as not recognised instead of leaving no row.
  const auto command = "cmd /c mklink /J \"" + alias.string() + "\" \"" + root.string() + "\" >nul";
  REQUIRE(std::system(command.c_str()) == 0);
  CHECK(at_attach((alias / "bin/win64/engine.dll").make_preferred().wstring()) == "NLM5PATCH:BEFORE");
  ++loads;
  CHECK(callback_allocations == allocations);
  // The flush returns once a snapshot taken after it is on disk: read once, no polling.
  REQUIRE(m::flush_session_json(5000));
  const auto report = nl::json::parse(nl::fs::read_file(dir / "session.json", 65536));
  const auto& rows = report.find("patches")->as_array();
  REQUIRE(rows.size() == 1);
  CHECK(rows[0].find("result")->as_string() == "not-recognised");
  CHECK(rows[0].find("observations")->as_int() == loads);
  CHECK(rows[0].find("reason")->as_string().find("not patched") != std::string::npos);
}

TEST_CASE("watcher: the requested ReShade DLL, a late unload and rollback during a pending report") {
  const auto root = nl::test::scratch_dir("watcher_reshade");
  const auto report = root / "garrysmod/data/native-loader/session.json";
  const auto dll = (root / "native-loader/packages/test/reshade/ReShade64.dll").make_preferred();
  const auto other = (root / "bin/win64/ReShade64.dll").make_preferred();
  std::filesystem::create_directories(report.parent_path());
  for (const auto& file : {dll, other}) {
    std::filesystem::create_directories(file.parent_path());
    std::filesystem::copy_file(NL_ENGINE_FIXTURE_PATH, file);
  }
  struct Cleanup {
    HMODULE module = nullptr;
    HANDLE ready = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    HANDLE resume = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    void load(const std::filesystem::path& image) {
      REQUIRE(!module);
      module = LoadLibraryW(image.c_str());
      REQUIRE(module);
    }
    void unload() {
      REQUIRE(FreeLibrary(module));
      module = nullptr;
    }
    ~Cleanup() {
      SetEvent(resume);
      m::uninstall();
      if (module) FreeLibrary(module);
      CloseHandle(ready);
      CloseHandle(resume);
    }
  } fixture;
  REQUIRE(fixture.ready && fixture.resume);
  const auto check = [](const std::string& text, bool seen, bool mapped) {
    const auto json = nl::json::parse(text);
    const auto* layer = json.find("reshade");
    REQUIRE(layer && layer->find("layer_dll_seen") && layer->find("layer_dll_mapped"));
    CHECK(layer->find("layer_dll_seen")->as_bool() == seen);
    CHECK(layer->find("layer_dll_mapped")->as_bool() == mapped);
  };
  m::Setup setup;
  setup.root = root;
  setup.reshade_library = dll;
  std::string error;
  const auto allocations = callback_allocations.load();
  // Neither an existing DLL nor a later notification for a namesake may count.
  fixture.load(other);
  REQUIRE(m::install(setup, error));
  check(m::results_json(), false, false);
  fixture.unload();
  fixture.load(other);
  fixture.unload();
  check(m::results_json(), false, false);

  fixture.load(dll);
  REQUIRE(m::flush_session_json(5000));
  check(nl::fs::read_file(report, 65536), true, true);
  fixture.unload();
  check(m::results_json(), true, false);
  fixture.load(L"\\\\?\\" + dll.wstring());
  check(m::results_json(), true, true);
  m::uninstall();

  // A DLL already mapped at install must also count. An unload must wake the writer on its own.
  REQUIRE(m::install(setup, error));
  REQUIRE(m::flush_session_json(5000));
  m::writer_barrier_for_test(fixture.ready, fixture.resume);
  fixture.unload();
  REQUIRE(WaitForSingleObject(fixture.ready, 5000) == WAIT_OBJECT_0);
  // Take the byte baseline only while disk_writer is held. Earlier wakes for the same mapped
  // state can legitimately refresh the timestamp between a flush and arming the barrier.
  const auto last = nl::fs::read_file(report, 65536);
  check(last, true, true);
  check(m::results_json(), true, false);
  m::uninstall();
  fixture.load(dll);
  check(m::results_json(), true, false);
  fixture.unload();
  CHECK(!m::flush_session_json(0));
  CHECK(callback_allocations == allocations);
  SetEvent(fixture.resume);

  // A successful flush in a different root means the retired writer has released disk_writer.
  m::Setup replacement;
  replacement.root = root / "other";
  std::filesystem::create_directories(replacement.root / "garrysmod/data/native-loader");
  REQUIRE(m::install(std::move(replacement), error));
  REQUIRE(m::flush_session_json(5000));
  CHECK(nl::json::parse(m::results_json()).find("reshade") == nullptr);
  CHECK(nl::fs::read_file(report, 65536) == last);
  m::uninstall();
  nl::test::remove_scratch(root);
}
