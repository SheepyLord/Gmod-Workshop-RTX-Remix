#include "update.h"
#include "bootstrap.h"
#include "observer.h"
#include "nl/config.h"
#include "nl/signatures.h"
#include "nl/update_depots.h"
#include "nl/update_http.h"
#include <atomic>
#include <cstdio>
#include <cwctype>

namespace nl::proxy::updater {
namespace {
namespace u = nl::update;
using Path = fs::Path;
constexpr auto game_lock = "native-loader/updates/game.lock";
constexpr auto state_lock = "native-loader/updates/state.lock";
constexpr auto worker_lock = "native-loader/updates/helper.lock";
std::atomic<bool> enabled{}, showing{};
std::atomic<ULONGLONG> last{};
u::Lease* lifetime = nullptr;  // shared by game starts and consent, released by Windows on process exit
u::Lease* counting = nullptr;  // only one process can judge a trial at a time
std::string trial_id;
void need(bool ok, const char* why) {
  if (!ok) throw std::runtime_error(why);
}
std::string utc() {
  SYSTEMTIME t{};
  GetSystemTime(&t);
  char s[32]{};
  std::snprintf(s, sizeof(s), "%04u-%02u-%02uT%02u:%02u:%02uZ", t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute,
                t.wSecond);
  return s;
}
bool off(const Path& root) {
  wchar_t env[4]{};
  return command_line_has_token(GetCommandLineW(), L"-nonativeloader") ||
         (GetEnvironmentVariableW(L"NATIVE_LOADER_DISABLE", env, 4) == 1 && env[0] == L'1') ||
         fs::stat(root / L"native-loader/disable").exists || !config::load(root).enabled;
}
Path module() {
  HMODULE self{};
  need(GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          reinterpret_cast<LPCWSTR>(&module), &self) != FALSE,
       "The bootstrap module could not be identified.");
  std::wstring path(kPathCapacity, L'\0');
  const auto n = GetModuleFileNameW(self, path.data(), kPathCapacity);
  need(n && n < kPathCapacity, "The bootstrap location is unavailable.");
  path.resize(n);
  return path;
}
bool game_lease(const Path& root) {
  if (lifetime) return true;
  auto file = std::make_unique<u::Lease>(root, game_lock, true, true);
  if (!*file) return false;
  lifetime = file.release();
  return true;
}
struct Handle {
  HANDLE h{};
  ~Handle() {
    if (h && h != INVALID_HANDLE_VALUE) CloseHandle(h);
  }
};
std::string helper_path(const std::string& hash) {
  need(u::valid_hash(hash), "The helper digest is invalid.");
  return std::string(u::base) + "helper-" + hash + ".dll";
}
std::string copy_self(const Path& root, u::WindowsStore& store) {
  const auto slot = g_bootstrap.proxy == Proxy::winmm ? 0u : 1u;
  const auto rel = u::installed(slot);
  need(path_equal(module().wstring(), fs::join(root, rel).wstring()), "The running bootstrap is outside this game.");
  u::Lease pin(root, rel, true);
  need(static_cast<bool>(pin), "The installed bootstrap is busy.");
  const auto hash = store.digest(rel, u::dll_cap), dest = helper_path(hash);
  const auto existing = store.digest(dest, u::dll_cap);
  need(existing.empty() || existing == hash, "The saved updater helper has changed.");
  if (existing.empty()) store.place(rel, dest, "", hash, u::dll_cap);
  return hash;
}
void launch(const Path& root, u::WindowsStore& store, const std::string& hash) {
  // An existing helper owns this install until it exits. Two simultaneous launches still serialize in run_helper.
  {
    u::Lease worker(root, worker_lock, false, true);
    if (!worker) return;
  }
  const auto rel = helper_path(hash);
  u::Lease pin(root, rel, true);
  need(pin && store.digest(rel, u::dll_cap) == hash, "The verified updater helper could not be pinned.");
  Handle inherited;
  need(DuplicateHandle(GetCurrentProcess(), pin.handle(), GetCurrentProcess(), &inherited.h, 0, TRUE,
                       DUPLICATE_SAME_ACCESS) != FALSE,
       "The updater helper could not keep its file locked.");
  SIZE_T size = 0;
  InitializeProcThreadAttributeList(nullptr, 1, 0, &size);
  std::vector<unsigned char> buffer(size);
  auto* attrs = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(buffer.data());
  need(InitializeProcThreadAttributeList(attrs, 1, 0, &size) != FALSE, "The updater process could not be prepared.");
  struct Cleanup {
    LPPROC_THREAD_ATTRIBUTE_LIST attrs;
    ~Cleanup() { DeleteProcThreadAttributeList(attrs); }
  } cleanup{attrs};
  need(UpdateProcThreadAttribute(attrs, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, &inherited.h, sizeof(HANDLE), nullptr,
                                 nullptr) != FALSE,
       "The helper's inherited file lock could not be restricted.");
  wchar_t sys[MAX_PATH]{};
  const auto n = GetSystemDirectoryW(sys, MAX_PATH);
  need(n && n < MAX_PATH, "System32 could not be located.");
  const auto exe = Path(sys) / L"rundll32.exe";
  auto cmd = L"\"" + exe.wstring() + L"\" \"" + fs::join(root, rel).wstring() + L"\",NativeLoaderUpdate";
  STARTUPINFOEXW info{};
  info.StartupInfo.cb = sizeof(info);
  info.lpAttributeList = attrs;
  info.StartupInfo.dwFlags = STARTF_USESHOWWINDOW;
  info.StartupInfo.wShowWindow = SW_HIDE;
  PROCESS_INFORMATION process{};
  need(CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, TRUE, EXTENDED_STARTUPINFO_PRESENT | CREATE_NO_WINDOW,
                      nullptr, sys, &info.StartupInfo, &process) != FALSE,
       "Windows could not start the updater helper.");
  CloseHandle(process.hThread);
  CloseHandle(process.hProcess);
}
Review fetch(const Path& root) {
  Review result;
  auto net = source(root);
  auto bytes = u::download(*net, std::string(u::record_url), u::record_cap);
  if (!bytes) {
    result.message = "No update information is available yet.";
    return result;
  }
  auto sig = u::download(*net, std::string(u::record_url) + ".sig", signatures::kMaxSidecar);
  need(sig.has_value(), "The project release signature is missing.");
  result.record = u::authenticate(*bytes, *sig);
  result.bytes = std::move(*bytes);
  result.signature = std::move(*sig);
  return result;
}
void fresh(const u::Record& r) {
  const auto now = utc();
  need(r.issued <= now && now < r.expires, "The signed update record is outside its validity period.");
}
void remember(u::WindowsStore& disk, u::History& h, const Review& signed_record) {
  const auto& r = *signed_record.record;
  u::check_sequence(r, h);
  if (h.sequence == r.sequence) return;
  const auto dir = std::string(u::base) + "records/" + r.digest + "/";
  disk.write(dir + "loader-update.json", signed_record.bytes);
  disk.write(dir + "loader-update.json.sig", signed_record.signature);
  u::accept(h, r);
  u::save(disk, h);
}
void images(const Path& root, const std::string& dir, const u::Journal& j, bool original) {
  for (std::size_t i = 0; i < 2; ++i) {
    if (original && j.old.hashes[i].empty()) continue;
    const auto rel = dir + std::string(u::names[i]) + ".dll";
    need(image_version(root, rel, i, original ? j.old.hashes[i] : j.consent.hashes[i]) ==
             (original ? j.old.version : j.consent.version),
         "A DLL's product version differs from the record.");
  }
}
Path helper_root() {
  need(observer::host(), "The update helper requires System32 rundll32.");
  const auto path = module(), dir = path.parent_path(), root = dir.parent_path().parent_path();
  const auto name = fs::utf8(path.filename());
  need(name.starts_with("helper-") && name.ends_with(".dll") && name.size() == 75,
       "The helper is outside its saved copy.");
  const auto hash = name.substr(7, 64), rel = helper_path(hash);
  need(path_equal(path.wstring(), fs::join(root, rel).wstring()) &&
           u::WindowsStore(root).digest(rel, u::dll_cap) == hash,
       "The updater helper differs from its saved identity.");
  return root;
}
bool released(const Path& root) {
  for (std::size_t i = 0; i < 2; ++i) {
    const auto rel = u::installed(i);
    if (!fs::stat(fs::join(root, rel)).exists) continue;
    u::Lease file(root, rel, false);
    if (!file) return false;
  }
  return true;
}
void recover(const Path& root, u::WindowsStore& disk, u::Journal& j, u::History& history) {
  u::Lease inventory(root.parent_path().parent_path(), "appmanifest_4000.acf", true);
  need(static_cast<bool>(inventory), "Steam is changing the app inventory. Recovery was deferred.");
  check_ownership(root);
  const auto staged = u::stage(j.consent);
  const auto raw = disk.read(staged + "loader-update.json", u::record_cap),
             sig = disk.read(staged + "loader-update.json.sig", signatures::kMaxSidecar);
  need(raw && sig, "The signed record for this backup is missing.");
  const auto signed_record = u::authenticate(*raw, *sig);
  need(signed_record.digest == j.consent.digest && signed_record.hashes() == j.consent.hashes &&
           signed_record.sequence == j.consent.sequence && signed_record.version == j.consent.version,
       "The rollback journal differs from the signed record.");
  const auto receipt = disk.read(u::backup(j) + "bootstrap-install.json", u::record_cap);
  need(u::installed_version(j.old.hashes, receipt ? std::optional(u::parse_receipt(*receipt)) : std::nullopt,
                            signed_record) == j.old.version,
       "The backup does not match its original loader identity.");
  images(root, u::backup(j), j, true);
  for (const auto& hash : j.old.hashes)
    need(!history.revoked.contains(hash), "A previous DLL has been revoked. Restore a verified release manually.");
  u::undo(disk, j, history);
  log(root, "The previous loader and its receipt were restored.");
}
void verify_staging(const Path& root, u::WindowsStore& disk, const u::Journal& j, const u::History& h,
                    const std::string& dir) {
  const auto raw = disk.read(dir + "loader-update.json", u::record_cap),
             sig = disk.read(dir + "loader-update.json.sig", signatures::kMaxSidecar);
  need(raw && sig, "The saved signed record is missing.");
  const auto local = u::authenticate(*raw, *sig);
  const auto receipt = disk.read(u::receipt_path, u::record_cap);
  const auto installed = u::installed_version(
      u::installed_pair(disk), receipt ? std::optional(u::parse_receipt(*receipt)) : std::nullopt, local);
  need(installed == j.old.version && local.digest == j.consent.digest && local.hashes() == j.consent.hashes &&
           local.version == j.consent.version && local.sequence == j.consent.sequence &&
           j.consent.time >= local.issued && j.consent.time < local.expires,
       "The consent and the signed release no longer agree.");
  // Consent stays tied to its original signed record. If a later review already accepted a newer policy,
  // authenticate that exact high-water record too, including a withdrawal, even after an offline restart.
  fresh(local);
  auto authority = local;
  if (h.sequence > local.sequence) {
    const auto cached = std::string(u::base) + "records/" + h.digest + "/";
    const auto data = disk.read(cached + "loader-update.json", u::record_cap),
               proof = disk.read(cached + "loader-update.json.sig", signatures::kMaxSidecar);
    need(data && proof, "The newer accepted record is missing.");
    authority = u::authenticate(*data, *proof);
    if (u::online(authority, h, j.consent, utc()) == u::Decision::cancel)
      throw std::runtime_error("A newer accepted record withdrew this update.");
  }
  const auto reason = u::offer(authority, h, utc(), installed);
  if (!reason.empty()) throw std::runtime_error(reason);
  for (std::size_t i = 0; i < 2; ++i) {
    const auto rel = dir + std::string(u::names[i]) + ".dll";
    const auto data = disk.read(rel, u::dll_cap);
    need(data.has_value(), "A staged bootstrap file is missing.");
    u::check_bytes(local.files[i], *data);
  }
  images(root, dir, j, false);
  images(root, "bin/win64/", j, true);
}
void process(const Path& root, u::WindowsStore& disk, u::Journal& j, bool repair) {
  auto h = u::load_history(disk);
  need(!off(root), "A loader off switch is set. The update was deferred.");
  check_ownership(root);
  if (j.phase == u::Phase::swapping || j.phase == u::Phase::restoring ||
      (j.phase == u::Phase::trial && (j.attempts >= 2 || u::installed_pair(disk) != j.consent.hashes)) ||
      (j.phase == u::Phase::committed && u::installed_pair(disk) != j.consent.hashes) ||
      (repair && (j.phase == u::Phase::trial || j.phase == u::Phase::committed))) {
    recover(root, disk, j, h);
    return;
  }
  if (repair || j.phase != u::Phase::pending) return;
  const auto cancel = [&](std::string_view why) {
    j.phase = u::Phase::cancelled;
    u::save(disk, j);
    log(root, why);
  };
  const auto dir = u::stage(j.consent);
  try {
    verify_staging(root, disk, j, h, dir);
  } catch (const fs::Error&) {
    throw;
  }  // a temporarily inaccessible file can be checked on another exit
  catch (const std::exception& e) {
    cancel(e.what());
    return;
  }
  // No background retry loop for an offline or missing record: a later enabled start arranges one more exit.
  const auto latest = fetch(root);
  if (!latest.record) {
    log(root, "No update information is available yet. Installation was deferred.");
    return;
  }
  fresh(*latest.record);
  const auto action = u::online(latest.record, h, j.consent, utc());
  remember(disk, h, latest);
  if (action == u::Decision::cancel) {
    cancel("The project withdrew or changed this update. Its consent was cancelled.");
    return;
  }
  if (action != u::Decision::proceed) return;
  need(!off(root), "A loader off switch was set during the online check.");
  u::Lease inventory(root.parent_path().parent_path(), "appmanifest_4000.acf", true);
  need(static_cast<bool>(inventory), "Steam is changing the app inventory. Installation was deferred.");
  check_ownership(root);
  const auto old_receipt = disk.read(u::receipt_path, u::record_cap);
  need((old_receipt ? sha256::of(*old_receipt) : "") == j.old_receipt, "The installer receipt changed after consent.");
  auto installed_at = j.consent;
  installed_at.time = utc();
  const auto next_receipt = u::make_receipt(installed_at, old_receipt ? u::parse_receipt(*old_receipt).original : "");
  disk.write(dir + "bootstrap-install.json", next_receipt);
  j.new_receipt = sha256::of(next_receipt);
  u::save(disk, j);
  perform_swap(root, disk, j);
  log(root, "The new loader is installed and awaiting its startup trial.");
}
void run_helper(bool repair) noexcept {
  Path root;
  try {
    root = helper_root();
    u::WindowsStore disk(root);
    u::Lease worker(root, worker_lock, false, true);
    if (!worker) return;
    const auto end = GetTickCount64() + 12ULL * 60 * 60 * 1000;
    while (GetTickCount64() < end) {
      {
        u::Lease game(root, game_lock, false, true);
        if (game && released(root)) {
          u::Lease deploy(root, "native-loader/lock", false, true);
          u::Lease state(root, state_lock, false, true);
          if (deploy && state) {
            auto j = u::load_journal(disk);
            if (!j) return;
            try {
              process(root, disk, *j, repair);
              return;
            } catch (const std::exception& e) {
              // If the first replacement already happened, return to the waiting loop for an offline undo.
              // A recovery itself that encounters an unknown file must stop and keep it for inspection.
              const auto interrupted = u::load_journal(disk);
              if (j->phase != u::Phase::swapping || !interrupted || interrupted->phase != u::Phase::swapping) throw;
              log(root, e.what());
              if (released(root)) {
                auto h = u::load_history(disk);
                recover(root, disk, *j, h);
                return;
              }
            }
          }
        }
      }
      Sleep(500);
    }
    log(root, "The game, its observer or a deployment is still using the loader. Installation was deferred.");
  } catch (const std::exception& e) {
    if (!root.empty()) log(root, e.what());
  } catch (...) {
    if (!root.empty()) log(root, "The updater stopped after an unexpected failure.");
  }
}
}  // namespace
void log(const Path& root, std::string_view message) noexcept {
  try {
    std::string text = "loader.update=" + std::string(message.substr(0, 1024)) + "\r\n";
    if (observer::host()) {
      try {
        u::WindowsStore(root).write("native-loader/updates/last-result.txt", message.substr(0, 1024));
      } catch (...) {
      }
    }
    for (const char* rel : {"native-loader/updates/update.log", "native-loader/logs/loader.log"}) {
      fs::refuse_links(root, rel);
      Handle f{CreateFileW(fs::long_path(fs::join(root, rel)).c_str(), FILE_APPEND_DATA,
                           FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS, FILE_FLAG_OPEN_REPARSE_POINT,
                           nullptr)};
      BY_HANDLE_FILE_INFORMATION info{};
      if (f.h == INVALID_HANDLE_VALUE || !GetFileInformationByHandle(f.h, &info) || info.nNumberOfLinks != 1 ||
          (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) || info.nFileSizeHigh ||
          info.nFileSizeLow >= 1024 * 1024)
        continue;
      DWORD n{};
      WriteFile(f.h, text.data(), static_cast<DWORD>(text.size()), &n, nullptr);
    }
  } catch (...) {
  }
}
Review review() {
  const Path root(g_bootstrap.root);
  need(enabled && u::available() && !off(root), "Loader updating is unavailable for this start.");
  auto result = fetch(root);
  if (!result.record) {
    log(root, result.message);
    return result;
  }
  const auto& r = *result.record;
  fresh(r);
  u::WindowsStore disk(root);
  u::Lease state(root, state_lock, false, true);
  need(static_cast<bool>(state), "Another update is using this game folder.");
  auto h = u::load_history(disk);
  remember(disk, h, result);
  const auto receipt = disk.read(u::receipt_path, u::record_cap);
  result.installed = u::installed_version(u::installed_pair(disk),
                                          receipt ? std::optional(u::parse_receipt(*receipt)) : std::nullopt, r);
  result.message = u::offer(r, h, utc(), result.installed);
  if (auto j = u::load_journal(disk); j && (j->phase == u::Phase::pending || j->phase == u::Phase::swapping ||
                                            j->phase == u::Phase::trial || j->phase == u::Phase::restoring))
    result.message = "An update is already waiting for an exit or startup trial.";
  if (!result.message.empty()) log(root, result.message);
  return result;
}
void install(const Review& reviewed) {
  const Path root(g_bootstrap.root);
  need(enabled && reviewed.record && reviewed.message.empty() && !off(root), "This loader update cannot be installed.");
  u::WindowsStore disk(root);
  u::Lease state(root, state_lock, false, true);
  need(state && game_lease(root), "Another update is using this game folder.");
  const auto& r = *reviewed.record;
  fresh(r);
  u::check_sequence(r, u::load_history(disk));
  auto net = source(root);
  for (std::size_t i = 0; i < 2; ++i) {
    auto bytes = u::download(*net, u::asset_url(r, r.files[i]), r.files[i].size);
    need(bytes.has_value(), "The release asset is missing.");
    u::stage_file(disk, r, i, *bytes);
    const auto rel = std::string(u::base) + "stage/" + r.digest + "/" + std::string(u::names[i]) + ".dll";
    need(image_version(root, rel, i, r.files[i].hash) == r.version,
         "A staged DLL's file version differs from the signed release.");
  }
  need(!off(root), "A loader off switch was set during the download.");
  const auto hash = copy_self(root, disk);
  auto j = u::prepare_consent(disk, r, reviewed.bytes, reviewed.signature, utc(), hash);
  try {
    launch(root, disk, j.helper);
  } catch (...) {
    j.phase = u::Phase::cancelled;
    u::save(disk, j);
    throw;
  }
  log(root, "The player approved the two verified DLLs for installation after exit.");
}
void open_page(const Review& reviewed) {
  need(reviewed.record.has_value(), "No verified release page is available.");
  const auto& r = *reviewed.record;
  need(u::valid_version(r.version) && r.url == std::string(u::releases) + "/tag/v" + r.version,
       "The project release URL is invalid.");
  HMODULE shell = LoadLibraryExW(L"shell32.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  using Open = HINSTANCE(WINAPI*)(HWND, LPCWSTR, LPCWSTR, LPCWSTR, LPCWSTR, INT);
  auto open = shell ? reinterpret_cast<Open>(GetProcAddress(shell, "ShellExecuteW")) : nullptr;
  const std::wstring url(r.url.begin(), r.url.end());
  const auto result =
      open ? reinterpret_cast<INT_PTR>(open(nullptr, L"open", url.c_str(), nullptr, nullptr, SW_SHOWNORMAL)) : 0;
  if (shell) FreeLibrary(shell);
  need(result > 32, "Windows could not open the project release page.");
}
bool before_start() noexcept {
  try {
    const Path root(g_bootstrap.root);
    u::WindowsStore disk(root);
    // With no journal this is a single local existence check, including in builds without a signing key.
    fs::refuse_links(root, u::journal_path);
    if (!fs::stat(fs::join(root, u::journal_path)).exists) return true;
    if (!game_lease(root)) {
      log(root, "The updater owns the bootstrap files. This start is vanilla.");
      return false;
    }
    u::Lease state(root, state_lock, false, true);
    need(static_cast<bool>(state), "An update is changing the journal. This start is vanilla.");
    auto j = u::load_journal(disk);
    need(j.has_value(), "The update journal disappeared. This start is vanilla.");
    const auto actual = u::installed_pair(disk);
    const auto action = u::start(*j, actual, off(root));
    if (action == u::Start::normal) return true;
    if (j->phase == u::Phase::trial && action != u::Start::plain) {
      auto attempt = std::make_unique<u::Lease>(root, "native-loader/updates/trial.lock", false, true);
      if (!*attempt) {
        log(root, "Another game is judging this loader trial. This start is vanilla.");
        return false;
      }
      counting = attempt.release();
    }
    if (action == u::Start::count) {
      images(root, "bin/win64/", *j, false);
      ++j->attempts;
      u::save(disk, *j);
      trial_id = j->consent.digest;
      trial_checkpoint(root);
      return true;
    }
    if (!off(root) &&
        (j->phase == u::Phase::pending || j->phase == u::Phase::trial || j->phase == u::Phase::committed ||
         j->phase == u::Phase::swapping || j->phase == u::Phase::restoring)) {
      launch(root, disk, copy_self(root, disk));
    }
    if (action == u::Start::retry_after_exit) return true;
    log(root, "The update journal requires recovery. This start is vanilla.");
  } catch (const std::exception& e) {
    log(g_bootstrap.root, e.what());
  } catch (...) {
    log(g_bootstrap.root, "The loader could not check its update journal. This start is vanilla.");
  }
  return false;
}
void acknowledge() noexcept {
  try {
    const Path root(g_bootstrap.root);
    if (!trial_id.empty()) {
      u::WindowsStore disk(root);
      u::Lease state(root, state_lock, false, true);
      need(static_cast<bool>(state), "The startup trial could not be acknowledged.");
      auto j = u::load_journal(disk);
      if (j && j->phase == u::Phase::trial && j->consent.digest == trial_id && !off(root)) {
        j->phase = u::Phase::committed;
        u::save(disk, *j);
        log(root, "The loader completed its startup trial.");
      }
    }
    if (u::available())
      SetEnvironmentVariableW(L"NATIVE_LOADER_UPDATE_PROXY",
                              g_bootstrap.proxy == Proxy::winmm ? L"winmm.dll" : L"wsock32.dll");
    delete counting;
    counting = nullptr;
    enabled = true;
  } catch (const std::exception& e) {
    log(g_bootstrap.root, e.what());
  } catch (...) {
    log(g_bootstrap.root, "The startup trial could not be acknowledged.");
  }
}
void request() noexcept {
  try {
    if (!enabled || !u::available() || showing.exchange(true)) return;
    const auto now = GetTickCount64();
    const auto previous = last.load();
    if (previous && now - previous < 30000) {
      showing = false;
      return;
    }
    last = now;
    Handle thread{CreateThread(
        nullptr, 0,
        [](void*) -> DWORD {
          try {
            window();
          } catch (const std::exception& e) {
            log(g_bootstrap.root, e.what());
          } catch (...) {
            log(g_bootstrap.root, "The loader update window could not be opened.");
          }
          showing = false;
          return 0;
        },
        nullptr, 0, nullptr)};
    if (!thread.h) {
      showing = false;
      log(g_bootstrap.root, "Windows could not start the update window.");
    }
  } catch (...) {
    showing = false;
  }
}
}  // namespace nl::proxy::updater
extern "C" __declspec(dllexport) void WINAPI NativeLoaderReviewUpdate() { nl::proxy::updater::request(); }
extern "C" __declspec(dllexport) void CALLBACK NativeLoaderUpdateW(HWND, HINSTANCE, LPWSTR args, int) {
  if (!args || !*args) nl::proxy::updater::run_helper(false);
}
extern "C" __declspec(dllexport) void CALLBACK NativeLoaderRepairW(HWND, HINSTANCE, LPWSTR args, int) {
  if (!args || !*args) nl::proxy::updater::run_helper(true);
}
