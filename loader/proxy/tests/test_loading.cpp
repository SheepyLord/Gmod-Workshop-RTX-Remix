// The loading window (ADR 0128): when it shows, what it says in each catalog language, and its lifecycle.
#include "exit_report.h"
#include "loading.h"
#include "nl_test.h"
#include "wer_snapshots.h"
#include <windows.h>
#include <werapi.h>
#include <array>
#include <future>
#include <string>

namespace l = nl::proxy::loading;
namespace {
constexpr std::uint64_t kMiB = std::uint64_t{1} << 20;
constexpr std::uint64_t kGiB = std::uint64_t{1} << 30;

// This process's loading window, if one is open (never another process's).
HWND loading_window() {
  HWND found = nullptr;
  while ((found = FindWindowExW(nullptr, found, l::kClassName, nullptr)) != nullptr) {
    DWORD process = 0;
    GetWindowThreadProcessId(found, &process);
    if (process == GetCurrentProcessId()) return found;
  }
  return nullptr;
}

HWND wait_for_window(DWORD milliseconds) {
  const ULONGLONG until = GetTickCount64() + milliseconds;
  while (GetTickCount64() < until) {
    if (HWND window = loading_window(); window && IsWindowVisible(window) && l::shown())
      return window;
    Sleep(20);
  }
  return nullptr;
}

// Waits for the window thread while this thread pumps its own messages, as the game's thread does.
bool wait_pumping(DWORD milliseconds) {
  const ULONGLONG until = GetTickCount64() + milliseconds;
  while (GetTickCount64() < until) {
    if (l::wait(10)) return true;
    MSG message{};
    while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
      TranslateMessage(&message);
      DispatchMessageW(&message);
    }
  }
  return l::wait(0);
}

// CPU time this process used, in milliseconds.
std::uint64_t process_cpu_ms() {
  FILETIME created{}, exited{}, kernel{}, user{};
  GetProcessTimes(GetCurrentProcess(), &created, &exited, &kernel, &user);
  const auto ticks = [](const FILETIME& f) { return (std::uint64_t{f.dwHighDateTime} << 32) | f.dwLowDateTime; };
  return (ticks(kernel) + ticks(user)) / 10000;
}

// A visible window of this process, standing in for the game's.
HWND game_window() {
  WNDCLASSEXW cls{};
  cls.cbSize = sizeof(cls);
  cls.lpfnWndProc = DefWindowProcW;
  cls.hInstance = GetModuleHandleW(nullptr);
  cls.lpszClassName = L"NativeLoaderTestGameWindow";
  RegisterClassExW(&cls);
  HWND window = CreateWindowExW(0, cls.lpszClassName, L"game", WS_OVERLAPPEDWINDOW, 0, 0, 200, 120, nullptr, nullptr,
                                cls.hInstance, nullptr);
  // A test runner can start this process hidden, and Windows then applies that to its first ordinary
  // window's first ShowWindow; SetWindowPos is not subject to it.
  if (window) SetWindowPos(window, HWND_TOP, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
  return window;
}
}  // namespace

TEST_CASE("loading window: the environment chooses never, always or automatic") {
  for (const char* off : {"0", "off", "OFF", "false", "no"}) CHECK(l::mode(off) == l::Mode::off);
  CHECK(l::mode("always") == l::Mode::always);
  CHECK(l::mode("Always") == l::Mode::always);
  for (const char* automatic : {"", "1", "on", "yes", "sometimes"}) CHECK(l::mode(automatic) == l::Mode::automatic);
}

TEST_CASE("loading window: shows for a large unpack or a slow start, never for an ordinary start") {
  CHECK(!l::should_show(l::Mode::off, 600000, 4 * kGiB));
  CHECK(l::should_show(l::Mode::always, 0, 0));
  // Ordinary starts take well under a second with nothing to unpack (R22: 34-590 ms in the PoC).
  CHECK(!l::should_show(l::Mode::automatic, 600, 0));
  CHECK(!l::should_show(l::Mode::automatic, 2999, 0));
  CHECK(l::should_show(l::Mode::automatic, 3000, 0));
  CHECK(!l::should_show(l::Mode::automatic, 399, 2 * kGiB));
  CHECK(l::should_show(l::Mode::automatic, 400, 2 * kGiB));
  CHECK(l::should_show(l::Mode::automatic, 400, 64 * kMiB));
  CHECK(!l::should_show(l::Mode::automatic, 1000, 64 * kMiB - 1));
}

TEST_CASE("loading window: percent reaches 100 only at the end and never overflows") {
  CHECK(l::percent(0, 0) == 0);
  CHECK(l::percent(5, 0) == 0);
  CHECK(l::percent(0, 100) == 0);
  CHECK(l::percent(50, 100) == 50);
  CHECK(l::percent(999, 1000) == 99);
  CHECK(l::percent(1000, 1000) == 100);
  CHECK(l::percent(2000, 1000) == 100);
  CHECK(l::percent(std::uint64_t{1} << 62, std::uint64_t{1} << 63) == 50);
  CHECK(l::percent(~std::uint64_t{0} - 1, ~std::uint64_t{0}) == 99);
}

TEST_CASE("loading window: every catalog language has every label, with the placeholders intact") {
  for (const char* language : {"en", "zh-CN", "zh-TW", "ja", "ko", "fr", "ru"}) {
    const auto text = l::catalog(language);
    for (const auto* value : {&text.title, &text.heading, &text.body, &text.checking, &text.unpacking, &text.placing,
                              &text.starting, &text.megabytes, &text.gigabytes, &text.decimal})
      CHECK(!value->empty());
    CHECK(text.unpacking.find("{done}") != std::string::npos);
    CHECK(text.unpacking.find("{total}") != std::string::npos);
    CHECK(text.unpacking.find("{percent}") != std::string::npos);
  }
  CHECK(l::catalog("de").heading == l::catalog("en").heading);
  CHECK(l::catalog("zh-CN").heading != l::catalog("en").heading);
}

TEST_CASE("loading window: sizes in binary units, rounded down, with the language's units and decimal mark") {
  const auto en = l::catalog("en");
  CHECK(l::size_text(en, 0) == "0 MB");
  CHECK(l::size_text(en, 850 * kMiB + 1000) == "850 MB");
  CHECK(l::size_text(en, kGiB - 1) == "1023 MB");
  CHECK(l::size_text(en, kGiB) == "1.0 GB");
  CHECK(l::size_text(en, kGiB + kGiB / 4) == "1.2 GB");
  CHECK(l::size_text(en, 2 * kGiB + kGiB / 10 * 9 + 5) == "2.9 GB");
  CHECK(l::size_text(l::catalog("fr"), kGiB + kGiB / 4) == "1,2 Go");
  CHECK(l::size_text(l::catalog("ru"), 300 * kMiB) == "300 \xD0\x9C\xD0\x91");  // "300 МБ"
}

TEST_CASE("loading window: the status line follows the deployer's phase") {
  using P = nl::deploy::Progress;
  const auto en = l::catalog("en");
  CHECK(l::status_text(en, P::idle, 0, 0) == en.checking);
  CHECK(l::status_text(en, P::checking, 0, 0) == en.checking);
  CHECK(l::status_text(en, P::verifying, 0, 0) == en.checking);
  CHECK(l::status_text(en, P::verifying, 64 * kGiB, 128 * kGiB) == en.checking + "  64.0 GB / 128.0 GB (50%)");
  CHECK(l::status_text(en, P::unpacking, 0, 0) == en.checking);  // nothing known to unpack yet
  CHECK(l::status_text(en, P::unpacking, 512 * kMiB, 2 * kGiB) == "Unpacking files: 512 MB of 2.0 GB (25%)");
  CHECK(l::status_text(en, P::unpacking, 3 * kGiB, 2 * kGiB) == "Unpacking files: 2.0 GB of 2.0 GB (100%)");
  CHECK(l::status_text(en, P::placing, 2 * kGiB, 2 * kGiB) == en.placing);
  CHECK(l::status_text(en, P::starting, 2 * kGiB, 2 * kGiB) == en.starting);
  const auto zh = l::catalog("zh-CN");
  const auto line = l::status_text(zh, P::unpacking, kGiB, 2 * kGiB);
  CHECK(line.find("1.0 GB") != std::string::npos);
  CHECK(line.find("50%") != std::string::npos);
}

TEST_CASE("loading window: Steam's language for the game comes between gmod_language and Windows") {
  namespace r = nl::proxy::exit_report;
  const char* manifest =
      "\"AppState\"\n{\n\t\"appid\"\t\t\"4000\"\n\t\"UserConfig\"\n\t{\n\t\t\"language\"\t\t\"schinese\"\n\t}\n"
      "\t\"MountedConfig\"\n\t{\n\t\t\"language\"\t\t\"english\"\n\t}\n}\n";
  CHECK(r::app_language(manifest) == "schinese");
  CHECK(r::app_language("\"AppState\"\n{\n\t\"appid\"\t\"4000\"\n}\n").empty());
  CHECK(r::app_language("{ unbalanced").empty());
  CHECK(r::app_language("").empty());
  // observer::language passes Steam's language in Windows' place when it has one.
  CHECK(r::language({}, {}, r::app_language(manifest)) == "zh-CN");
  CHECK(r::language("gmod_language \"ko\"\n", {}, r::app_language(manifest)) == "ko");
  CHECK(r::language({}, "ja", r::app_language(manifest)) == "ja");
}

TEST_CASE("loading window: a handle alone or a visible but unpublished window is not ready") {
  REQUIRE(l::reset_for_tests());
  WNDCLASSW cls{};
  cls.lpfnWndProc = DefWindowProcW;
  cls.hInstance = GetModuleHandleW(nullptr);
  cls.lpszClassName = l::kClassName;
  REQUIRE(RegisterClassW(&cls));
  HWND h = CreateWindowW(l::kClassName, L"fixture", WS_POPUP, 0, 0, 10, 10, nullptr, nullptr, cls.hInstance, nullptr);
  REQUIRE(h);
  CHECK(wait_for_window(50) == nullptr);
  SetWindowPos(h, nullptr, 0, 0, 0, 0, SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
  CHECK(IsWindowVisible(h));
  CHECK(wait_for_window(50) == nullptr);
  DestroyWindow(h);
  UnregisterClassW(l::kClassName, cls.hInstance);
}

TEST_CASE("loading window: opens, then closes when the game's window appears") {
  REQUIRE(l::reset_for_tests());
  nl::deploy::Progress progress;
  progress.phase.store(nl::deploy::Progress::unpacking);
  progress.total.store(2 * kGiB);
  progress.done.store(kGiB);
  l::start("en", &progress, l::Mode::always, 20000);
  HWND window = wait_for_window(5000);
  REQUIRE(window != nullptr);
  CHECK(IsWindowVisible(window));
  CHECK((GetWindowLongPtrW(window, GWL_EXSTYLE) & WS_EX_NOACTIVATE) != 0);
  CHECK(GetForegroundWindow() != window);
  wchar_t title[128]{};
  GetWindowTextW(window, title, 128);
  // Not "Garry's Mod": tools find the game's window by that title (R22 QA).
  CHECK(std::wstring(title) == L"RTX Remix");
  CHECK(l::ended() == l::Ended::running);
  CHECK(l::note().find("loading window shown") == 0);
  // An open window sleeps between redraws: a second of it costs a few milliseconds, not a core
  // (R22: redrawing on every pass kept paint input pending and the loop spinning).
  const auto cpu = process_cpu_ms();
  Sleep(1000);
  CHECK(process_cpu_ms() - cpu < 250);
  progress.phase.store(nl::deploy::Progress::starting);
  l::finish();
  Sleep(300);
  CHECK(loading_window() != nullptr);  // start-up is over, but the game has no window yet
  HWND game = game_window();
  REQUIRE(game != nullptr);
  REQUIRE(IsWindowVisible(game));
  CHECK(wait_pumping(5000));
  CHECK(l::ended() == l::Ended::game_window);
  CHECK(loading_window() == nullptr);
  DestroyWindow(game);
  CHECK(l::reset_for_tests());
}

TEST_CASE("loading window: an open window gives up after the wait when the game shows none") {
  REQUIRE(l::reset_for_tests());
  nl::deploy::Progress progress;
  l::start("zh-CN", &progress, l::Mode::always, 600);
  REQUIRE(wait_for_window(5000) != nullptr);
  l::finish();
  CHECK(l::wait(5000));
  CHECK(l::ended() == l::Ended::timed_out);
  CHECK(loading_window() == nullptr);
  CHECK(l::reset_for_tests());
}

TEST_CASE("loading window: a quick start with nothing to unpack never opens it") {
  REQUIRE(l::reset_for_tests());
  nl::deploy::Progress progress;
  progress.phase.store(nl::deploy::Progress::checking);
  progress.total.store(10 * kMiB);
  l::start("en", &progress, l::Mode::automatic);
  Sleep(600);  // past the grace period, but far below the threshold and the slow-start time
  CHECK(loading_window() == nullptr);
  l::finish();
  CHECK(l::wait(5000));
  CHECK(l::ended() == l::Ended::not_shown);
  CHECK(l::note().find("not needed") != std::string::npos);
  CHECK(l::reset_for_tests());
  l::start("en", &progress, l::Mode::off);
  CHECK(l::note().find("off") != std::string::npos);
  CHECK(l::reset_for_tests());
}

TEST_CASE("disk notice: only an enabled first RTX install has a native remedy, with byte-exact figures") {
  nl::config::Config config;
  config.from_file = true;
  nl::deploy::Report report;
  report.outcome = "failed";
  report.space_failure = nl::deploy::SpaceFailure{true, 0, 91, 101, 64 * kMiB};
  std::optional<nl::journal::Journal> journal;
  const auto notice = [&](bool on = true) { return l::disk_notice(on, config, report, journal, "V:", "en"); };
  REQUIRE(notice());
  CHECK(notice()->body.find("V:") != std::string::npos);
  CHECK(notice()->body.find("91 bytes") != std::string::npos);
  CHECK(notice()->body.find("101 bytes") != std::string::npos);
  CHECK(notice()->body.find("64 MiB") != std::string::npos);
  CHECK(notice()->body.find("67108854 more bytes") != std::string::npos);
  CHECK(!notice(false));
  config.enabled = false; CHECK(!notice()); config.enabled = true;
  config.from_file = false; CHECK(!notice()); config.from_file = true;
  config.remix_enabled = false; CHECK(!notice()); config.remix_enabled = true;
  report.space_failure->installing_runtime = false; CHECK(!notice());
  report.space_failure->installing_runtime = true;
  journal.emplace().current.emplace().packages.emplace_back();
  CHECK(notice());  // a content-only generation has no companion card
  journal->current->packages.front().remix.emplace();
  journal->current->packages.front().payload = "payload";
  CHECK(!notice());  // update has the companion's card
  journal->pending.emplace();
  report.space_failure->installing_runtime = false;
  report.space_failure->windows_error = ERROR_DISK_FULL;
  REQUIRE(notice());
  CHECK(notice()->heading == "An interrupted RTX update could not be finished");
  report.space_failure->installing_runtime = true;
  report.space_failure->windows_error = 0;

  journal.reset();
  for (auto code : {ERROR_DISK_FULL, ERROR_HANDLE_DISK_FULL}) {
    report.space_failure->windows_error = code;
    report.space_failure->available.reset();
    REQUIRE(notice());
    CHECK(notice()->body.find("91 bytes") != std::string::npos);
    CHECK(notice()->body.find("bytes are available") == std::string::npos);
    CHECK(notice()->body.find("more bytes") == std::string::npos);
  }
  report.outcome = "refused";
  report.space_failure->staging.reset();  // the staging volume refused the lock before the byte count
  REQUIRE(notice());
  CHECK(notice()->body.find("Staging requires") == std::string::npos);
  CHECK(notice()->body.find("64 MiB") != std::string::npos);
  report.space_failure->capacity = 1;  // even before measuring staging, this quota cannot supply the reserve
  CHECK(notice()->body.find("This drive is too small for RTX") != std::string::npos);
  report.space_failure->windows_error = ERROR_ACCESS_DENIED; CHECK(!notice());
  report.outcome = "deployed";  // an independent package committed after the runtime was skipped
  report.space_failure = nl::deploy::SpaceFailure{true, 0, 100, 90, 64 * kMiB, 100, true};
  REQUIRE(notice());
  CHECK(notice()->body.find("This drive is too small for RTX") != std::string::npos);
  CHECK(notice()->body.find("100 bytes in total") != std::string::npos);
  CHECK(notice()->body.find("more bytes") == std::string::npos);
  report.space_failure.reset(); CHECK(!notice());
}

TEST_CASE("disk notice: the localized button continues and the unattended window closes itself") {
  nl::config::Config config;
  config.from_file = true;
  nl::deploy::Report report;
  report.outcome = "failed";
  report.space_failure = nl::deploy::SpaceFailure{true, 0, 100, 5, 64 * kMiB};
  for (const char* language : {"en", "zh-CN", "zh-TW", "ja", "ko", "fr", "ru"}) {
    const auto text = l::disk_notice(true, config, report, {}, "V:", language);
    REQUIRE(text);
    CHECK(!text->heading.empty() && !text->button.empty() && text->body.find('{') == std::string::npos);
  }
  const auto text = *l::disk_notice(true, config, report, {}, "V:", "fr");
  auto run = std::async(std::launch::async, [&] { return l::show_disk_notice(text, 7000); });
  const auto window = [] {
    HWND h = nullptr;
    while ((h = FindWindowExW(nullptr, h, l::kDiskClass, nullptr))) {
      DWORD pid{}; GetWindowThreadProcessId(h, &pid);
      if (pid == GetCurrentProcessId() && IsWindowVisible(h)) return h;
    }
    return static_cast<HWND>(nullptr);
  };
  HWND h{};
  for (unsigned i = 0; !h && i < 250; ++i) { h = window(); if (!h) Sleep(20); }
  REQUIRE(h);
  HWND button = GetDlgItem(h, IDOK);
  REQUIRE(button);
  wchar_t caption[64]{};
  GetWindowTextW(button, caption, 64);
  CHECK(std::wstring(caption) == L"Continuer sans RTX");
  CHECK(FindWindowExW(h, button, L"BUTTON", nullptr) == nullptr);
  PostMessageW(button, BM_CLICK, 0, 0);
  CHECK(run.get() == l::DiskResult::continued);
  CHECK(l::show_disk_notice(text, 400) == l::DiskResult::timed_out);
  for (unsigned i = 0; window() && i < 100; ++i) Sleep(20);
  CHECK(!window());
}

namespace {
DWORD read_flags;
HRESULT read_result;
std::vector<DWORD> writes;
unsigned refusals;
std::optional<DWORD> concurrent_flags;
bool unreadable_retry;
HRESULT WINAPI get_flags(HANDLE h, DWORD* flags) {
  CHECK(h == GetCurrentProcess());
  *flags = !writes.empty() && concurrent_flags ? *concurrent_flags : read_flags;
  return !writes.empty() && unreadable_retry ? E_FAIL : read_result;
}
HRESULT WINAPI set_flags(DWORD flags) {
  writes.push_back(flags);
  return writes.size() <= refusals ? E_ACCESSDENIED : S_OK;
}
}
TEST_CASE("WER snapshots: absent or unreadable flags skip, unrelated flags survive both attempts") {
  namespace w = nl::proxy::wer;
  constexpr DWORD foreign = WER_FAULT_REPORTING_ALWAYS_SHOW_UI;
  constexpr DWORD crash = WER_FAULT_REPORTING_DISABLE_SNAPSHOT_CRASH;
  constexpr DWORD hang = WER_FAULT_REPORTING_DISABLE_SNAPSHOT_HANG;
  CHECK(!w::snapshot_flags({}));
  const auto flags = w::snapshot_flags(foreign);
  REQUIRE(flags);
  CHECK(flags->both == (foreign | hang | crash));
  CHECK(flags->crash_only == (foreign | crash));
  writes.clear(); read_flags = foreign; read_result = E_FAIL; refusals = 0;
  CHECK(std::string(w::apply({nullptr, set_flags})).find("unavailable") != std::string::npos);
  CHECK(std::string(w::apply({get_flags, nullptr})).find("unavailable") != std::string::npos);
  CHECK(std::string(w::apply({get_flags, set_flags})).find("unreadable") != std::string::npos);
  CHECK(writes.empty());
  // A process that never set a flag: Windows answers "not found", an empty word. This is every game before the
  // loader runs, and the switch must then be the first write (it skipped it before: found in the first game
  // session of the round, where every start said "process flags unreadable").
  read_flags = 0xDEAD; read_result = HRESULT_FROM_WIN32(ERROR_NOT_FOUND);
  CHECK(std::string(w::apply({get_flags, set_flags})).find("switched off") != std::string::npos);
  REQUIRE(writes.size() == 1);
  CHECK(writes.front() == (hang | crash));
  writes.clear(); refusals = 1;  // the hang flag refused, the word still not there: the crash flag alone
  CHECK(std::string(w::apply({get_flags, set_flags})).find("crash snapshots switched off") != std::string::npos);
  REQUIRE(writes.size() == 2);
  CHECK(writes.back() == crash);
  writes.clear(); refusals = 0; read_flags = foreign;
  read_result = S_OK;
  for (refusals = 0; refusals <= 2; ++refusals) {
    writes.clear();
    const auto note = std::string(w::apply({get_flags, set_flags}));
    REQUIRE(writes.size() == (refusals ? 2u : 1u));
    CHECK(writes.front() == flags->both);
    if (refusals) CHECK(writes.back() == flags->crash_only);
    CHECK(note.find(refusals == 2 ? "unchanged" : "switched off") != std::string::npos);
  }
  read_flags = flags->both; writes.clear();
  CHECK(std::string(w::apply({get_flags, set_flags})).find("already off") != std::string::npos);
  CHECK(writes.empty());
  refusals = 1;
  read_flags = foreign;
  concurrent_flags = foreign | WER_FAULT_REPORTING_FLAG_NOHEAP;
  w::apply({get_flags, set_flags});
  REQUIRE(writes.size() == 2);
  CHECK(writes.back() == (*concurrent_flags | crash));
  writes.clear(); unreadable_retry = true;
  CHECK(std::string(w::apply({get_flags, set_flags})).find("unreadable") != std::string::npos);
  CHECK(writes.size() == 1);
}
