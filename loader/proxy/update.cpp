#include "update.h"
#include "update_package.h"
#include "bootstrap.h"
#include "observer.h"
#include "nl/config.h"
#include "nl/signatures.h"
#include "nl/update_http.h"
#include <algorithm>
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
// How long a start waits for a lock the helper holds. The helper holds the game lock only for the swap itself
// (backups are made before, the online check before that): checking the five files again and renaming them takes
// tens of milliseconds, a few hundred on a slow disk with symbols. Two seconds covers that with room; a start that
// still finds the lock held reads the journal and goes on normally unless the pair on disk is the mixed one.
constexpr ULONGLONG lock_wait_ms = 2000;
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
#ifdef NL_UPDATE_CONSENT_ONLY
// ADR 0394: the RTX client module compiles this file's review, consent and withdrawal (loader/client/update_consent.cpp)
// and runs them in the game for the loader that started it. "The running bootstrap" is then that loader's DLL, which the
// module found by its place in the game before any of this runs.
HMODULE consent_bootstrap{};
Path module() {
  need(consent_bootstrap != nullptr, "The bootstrap module could not be identified.");
  std::wstring path(kPathCapacity, L'\0');
  const auto n = GetModuleFileNameW(consent_bootstrap, path.data(), kPathCapacity);
  need(n && n < kPathCapacity, "The bootstrap location is unavailable.");
  path.resize(n);
  return path;
}
#else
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
#endif
using Held = std::unique_ptr<u::Lease>;
// Tries a lock for up to `ms`; null if it stays taken.
Held hold(const Path& root, std::string_view rel, bool shared, ULONGLONG ms) {
  for (const auto end = GetTickCount64() + ms;;) {
    auto lease = std::make_unique<u::Lease>(root, rel, shared, true);
    if (*lease) return lease;
    if (GetTickCount64() >= end) return nullptr;
    Sleep(25);
  }
}
bool game_lease(const Path& root, ULONGLONG ms = 0) {
  if (lifetime) return true;
  auto file = hold(root, game_lock, true, ms);
  if (!file) return false;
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
#ifndef NL_UPDATE_CONSENT_ONLY
// The helper of the loader that gave consent does every later step, the rollback of a failed trial included:
// never the copy of a loader whose start-up just failed.
void launch_saved(const Path& root, u::WindowsStore& disk, const u::Journal& j) {
  if (disk.digest(helper_path(j.helper), u::dll_cap) == j.helper) {
    launch(root, disk, j.helper);
    return;
  }
  // Only a pending consent may save the running copy again: the running loader is then the consenting one.
  if (j.phase == u::Phase::pending) {
    need(copy_self(root, disk) == j.helper, "The running loader is not the one that approved this update.");
    launch(root, disk, j.helper);
    return;
  }
  throw std::runtime_error("The saved helper of the previous loader is missing. Follow the manual repair steps.");
}
#endif
Review fetch(u::Transport& net, std::string_view from) {
  Review result;
  result.source = std::string(from);
  auto bytes = u::download(net, std::string(u::record_url), u::record_cap);
  if (!bytes) {
    result.message = u::no_information;
    return result;
  }
  auto sig = u::download(net, std::string(u::record_url) + ".sig", signatures::kMaxSidecar);
  need(sig.has_value(), "The project release signature is missing.");
  result.record = u::authenticate(*bytes, *sig);
  result.bytes = std::move(*bytes);
  result.signature = std::move(*sig);
  return result;
}
bool current(const u::Record& r) {
  const auto now = utc();
  return r.issued <= now && now < r.expires;
}
// The source a consent's files came from: the RTX package's payload, or GitHub (the test build's local source).
std::unique_ptr<u::Transport> transport(const Path& root, std::string_view from) {
  return from == u::package_source ? package_source(root) : source(root);
}
// Whether one source's record may be installed over what is installed (message empty), and from which version.
void evaluate(u::WindowsStore& disk, const u::History& h, Review& result) {
  const auto receipt = disk.read(u::receipt_path, u::record_cap);
  try {
    result.installed = u::installed_version(u::installed_pair(disk),
                                            receipt ? std::optional(u::parse_receipt(*receipt)) : std::nullopt,
                                            *result.record);
    result.message = u::offer(*result.record, h, utc(), result.installed);
  } catch (const std::exception& e) {
    result.message = e.what();
  }
  result.again = result.message == u::rolled_back_before;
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
#ifndef NL_UPDATE_CONSENT_ONLY
void images(const Path& root, const std::string& dir, const u::Journal& j, bool original) {
  for (std::size_t i = 0; i < 2; ++i) {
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
#endif
// M5: what an update leaves behind once it is over, except the one backup (and the helper that can restore it)
// that a committed update keeps until the next one. Best effort: whatever is busy stays for the next time.
void cleanup(u::WindowsStore& disk, const u::Journal& j) noexcept {
  const auto drop = [&](const std::string& rel, std::size_t cap) {
    try {
      u::remove_checked(disk, rel, cap);
    } catch (...) {
    }
  };
  try {
    const auto keep_record = u::load_history(disk).digest;
    const std::string base(u::base);
    if (j.phase == u::Phase::committed) {
      // The repair command authenticates the backup against this update's signed record: keep it with the backup.
      const auto from = u::stage(j.consent), to = base + "records/" + j.consent.digest + "/";
      for (const char* name : {"loader-update.json", "loader-update.json.sig"})
        if (const auto bytes = disk.read(from + name, u::record_cap); bytes && !disk.read(to + name, u::record_cap))
          disk.write(to + name, *bytes);
    }
    for (const auto& name : disk.list(base + "stage/"))
      if (name.ends_with('/')) {
        const auto dir = base + "stage/" + name;
        for (const auto& file : disk.list(dir))
          if (!file.ends_with('/')) drop(dir + file, u::dll_cap);
        disk.remove_folder(dir);
      }
    for (const auto& name : disk.list(base + "records/"))
      if (name.ends_with('/') && name != keep_record + "/" &&
          (j.phase != u::Phase::committed || name != j.consent.digest + "/")) {
        const auto dir = base + "records/" + name;
        for (const auto& file : disk.list(dir))
          if (!file.ends_with('/')) drop(dir + file, u::record_cap);
        disk.remove_folder(dir);
      }
    const bool keep_helper = j.phase == u::Phase::committed;
    for (const auto& name : disk.list(base))
      if (name.starts_with("helper-") && name.ends_with(".dll") && (!keep_helper || name != "helper-" + j.helper + ".dll"))
        drop(base + name, u::dll_cap);  // the running helper's own file is mapped and stays
    for (const auto& name : disk.list(base + "work/"))
      if (name.ends_with(".tmp")) drop(base + "work/" + name, u::dll_cap);
    if (j.phase != u::Phase::committed) {
      // Nothing was installed (cancelled) or the old files are back (rolled back): their copies are not needed.
      const auto dir = u::backup(j);
      for (std::size_t i = 0; i < 2; ++i) {
        const auto rel = dir + std::string(u::names[i]) + ".dll";
        if (disk.digest(rel, u::dll_cap) == j.old.hashes[i]) drop(rel, u::dll_cap);
        const auto pdb = dir + std::string(u::names[i]) + ".pdb";
        if (!j.symbols[i].empty() && disk.digest(pdb, u::symbol_cap) == j.symbols[i]) drop(pdb, u::symbol_cap);
      }
      if (!j.old_receipt.empty() && disk.digest(dir + "bootstrap-install.json", u::record_cap) == j.old_receipt)
        drop(dir + "bootstrap-install.json", u::record_cap);
      disk.remove_folder(dir);
    }
  } catch (...) {
  }
}
// A journal that reached its end (or whose files are no longer this update's) is set aside: no start reads it.
void finish(u::WindowsStore& disk, const u::Journal& j) {
  u::retire(disk, j);
  cleanup(disk, j);
}
void cancel(const Path& root, u::WindowsStore& disk, u::Journal& j, std::string_view why) {
  j.phase = u::Phase::cancelled;
  u::save(disk, j);
  finish(disk, j);
  log(root, why);
}
#ifndef NL_UPDATE_CONSENT_ONLY
void recover(const Path& root, u::WindowsStore& disk, u::Journal& j, u::History& history) {
  auto staged = u::stage(j.consent);
  if (!disk.read(staged + "loader-update.json", u::record_cap))
    staged = std::string(u::base) + "records/" + j.consent.digest + "/";  // kept there after a commit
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
}
// The local checks of a pending consent, all from disk. Throws a sentence for the player.
void verify_staging(const Path& root, u::WindowsStore& disk, const u::Journal& j, const u::History& h) {
  const auto dir = u::stage(j.consent);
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
  need(current(local),
       "The approved release's information expired before it could be installed. Review the update again.");
  // Consent stays tied to its original signed record. If a later review already accepted a newer policy,
  // authenticate that exact high-water record too, including a withdrawal, even after an offline restart.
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
  const auto reason = u::offer(authority, h, utc(), installed, true);  // a deliberate choice was made at consent
  if (!reason.empty()) throw std::runtime_error(reason);
  for (std::size_t i = 0; i < 2; ++i) {
    const auto data = disk.read(dir + std::string(u::names[i]) + ".dll", u::dll_cap);
    need(data.has_value(), "A staged bootstrap file is missing.");
    u::check_bytes(local.files[i], *data);
  }
  images(root, dir, j, false);
  images(root, "bin/win64/", j, true);
}
enum class Step { done, again };
// Records one more helper run without installing; max_tries ends the consent with the reason.
Step retry_later(const Path& root, u::WindowsStore& disk, std::string_view why) {
  auto state = hold(root, state_lock, false, lock_wait_ms);
  if (!state) return Step::done;
  auto j = u::load_journal(disk);
  if (!j || j->phase != u::Phase::pending) return Step::done;
  u::back_to_pending(disk, *j);
  if (j->phase == u::Phase::cancelled) {
    finish(disk, *j);
    log(root, std::string(why) + " The approval was cancelled after repeated attempts. Review the update again.");
  } else {
    log(root, std::string(why) + " Installation was deferred to the next exit.");
  }
  return Step::done;
}
// Everything slow (the local verification, the online check, the backups) happens before the game lock is
// taken; under it, only the files are checked again and swapped, and the lock is let go the moment "trial" is
// written. A game started meanwhile waits lock_wait_ms for it (before_start).
Step install_step(const Path& root, u::WindowsStore& disk, u::Journal j) {
  const auto h = u::load_history(disk);
  try {
    verify_staging(root, disk, j, h);
  } catch (const fs::Error& e) {
    return retry_later(root, disk, e.what());  // a file that is busy now may be free at the next exit
  } catch (const std::exception& e) {
    auto state = hold(root, state_lock, false, lock_wait_ms);
    if (state) cancel(root, disk, j, e.what());
    return Step::done;
  }
  Review latest;
  const bool delivered_update = j.source == u::package_source;
  try {
    // The final check asks the source the files came from: a delivered update never reaches for the network.
    before_final_check(root);
    const auto net = transport(root, j.source);
    if (!net) return retry_later(root, disk, u::no_information);  // no RTX package deployed now: perhaps for a while
    latest = fetch(*net, j.source);
  } catch (const std::exception& e) {
    return retry_later(root, disk, std::string("The release record could not be checked: ") + e.what());
  }
  if (!latest.record && delivered_update) {
    // The deployed RTX package no longer carries an update: it was withdrawn. End the approval now.
    auto state = hold(root, state_lock, false, lock_wait_ms);
    if (state) cancel(root, disk, j, "The RTX package no longer delivers this update. Its approval was cancelled.");
    return Step::done;
  }
  if (!latest.record || !current(*latest.record)) return retry_later(root, disk, u::no_information);
  {
    auto state = hold(root, state_lock, false, lock_wait_ms);
    if (!state) return Step::again;
    auto now = u::load_history(disk);
    const auto action = u::online(latest.record, now, j.consent, utc());
    if (action == u::Decision::cancel) {
      cancel(root, disk, j,
             delivered_update && latest.record->sequence < j.consent.sequence
                 ? "The RTX package now carries an older update record (it was rolled back). Its approval was cancelled."
                 : "The project withdrew or changed this update. Its approval was cancelled.");
      return Step::done;
    }
    if (action == u::Decision::proceed) remember(disk, now, latest);
    if (action != u::Decision::proceed) state.reset();
    if (action != u::Decision::proceed) return retry_later(root, disk, u::no_information);
  }
  need(!off(root), "A loader off switch was set during the online check.");
  u::back_up(disk, j);
  // The swap: the game, deployment and state locks, the files checked again, then the renames.
  auto game = hold(root, game_lock, false, 0);
  if (!game) return Step::again;  // a game is starting or running: wait for it
  auto deploy = hold(root, "native-loader/lock", false, 0), state = hold(root, state_lock, false, lock_wait_ms);
  if (!deploy || !state || !released(root)) return Step::again;
  auto live = u::load_journal(disk);
  if (!live || live->phase != u::Phase::pending || live->consent.digest != j.consent.digest) return Step::again;
  j = *live;
  need(!off(root), "A loader off switch was set before the swap.");
  const auto old_receipt = disk.read(u::receipt_path, u::record_cap);
  need((old_receipt ? sha256::of(*old_receipt) : "") == j.old_receipt, "The installer receipt changed after consent.");
  need(u::installed_pair(disk) == j.old.hashes, "An installed DLL changed after consent.");
  const auto dir = u::stage(j.consent);
  auto installed_at = j.consent;
  installed_at.time = utc();
  const auto next_receipt = u::make_receipt(installed_at, old_receipt ? u::parse_receipt(*old_receipt).original : "");
  disk.write(dir + "bootstrap-install.json", next_receipt);
  j.new_receipt = sha256::of(next_receipt);
  u::save(disk, j);
  const auto began = GetTickCount64();
  try {
    perform_swap(root, disk, j);
  } catch (const u::Deferred& e) {
    game.reset();
    log(root, std::string(e.what()) + " The update waits for the game to close.");
    return j.phase == u::Phase::cancelled ? (finish(disk, j), Step::done) : Step::again;
  }
  game.reset();  // the trial is written: a start may go on now
  deploy.reset();
  state.reset();
  log(root, "The new loader is installed and awaiting its startup trial (the swap held the game lock for " +
                std::to_string(GetTickCount64() - began) + " ms).");
  return Step::done;
}
Step recover_step(const Path& root, u::WindowsStore& disk, bool repair) {
  auto game = hold(root, game_lock, false, 0);
  if (!game) return Step::again;
  auto deploy = hold(root, "native-loader/lock", false, 0), state = hold(root, state_lock, false, lock_wait_ms);
  if (!deploy || !state || !released(root)) return Step::again;
  auto j = u::load_journal(disk);
  if (!j) {
    log(root, "There is no loader update to undo. Nothing was changed.");
    return Step::done;
  }
  auto h = u::load_history(disk);
  recover(root, disk, *j, h);
  game.reset();
  if (j->phase == u::Phase::rolled_back) {
    finish(disk, *j);
    log(root, "The previous loader and its receipt were restored.");
    return Step::done;
  }
  if (j->phase == u::Phase::cancelled) {
    finish(disk, *j);
    log(root, "The interrupted installation was undone and, after repeated attempts, its approval cancelled.");
    return Step::done;
  }
  if (repair) {
    cancel(root, disk, *j, "The interrupted installation was undone and its approval withdrawn.");
    return Step::done;
  }
  log(root, "The interrupted installation was undone. The approved update will be installed again.");
  return Step::again;
}
Step repair_step(const Path& root, u::WindowsStore& disk) {
  auto j = u::load_journal(disk);
  if (!j) {
    // A committed update is retired at once; its journal is kept as last-journal.json for this command.
    auto kept = u::load_retired(disk);
    if (kept && kept->phase == u::Phase::committed && u::installed_pair(disk) == kept->consent.hashes) {
      auto state = hold(root, state_lock, false, lock_wait_ms);
      need(static_cast<bool>(state), "Another game is changing the update state. Try the repair again.");
      u::save(disk, *kept);
      j = kept;
    }
  }
  if (!j) {
    log(root, "There is no installed loader update to undo. Nothing was changed.");
    return Step::done;
  }
  switch (j->phase) {
    case u::Phase::pending: {
      auto state = hold(root, state_lock, false, lock_wait_ms);
      need(static_cast<bool>(state), "Another game is changing the update state. Try the repair again.");
      cancel(root, disk, *j, "The approved update was withdrawn. Nothing had been installed.");
      return Step::done;
    }
    case u::Phase::rolled_back:
    case u::Phase::cancelled:
      finish(disk, *j);
      log(root, "The update was already undone. Nothing was changed.");
      return Step::done;
    default:
      return recover_step(root, disk, true);
  }
}
Step update_step(const Path& root, u::WindowsStore& disk) {
  auto j = u::load_journal(disk);
  if (!j) return Step::done;
  if (off(root)) {
    log(root, "A loader off switch is set. The approved update waits.");
    return Step::done;
  }
  switch (u::start(*j, u::installed_pair(disk), false)) {
    case u::Start::retire: {
      auto state = hold(root, state_lock, false, lock_wait_ms);
      if (!state) return Step::again;
      finish(disk, *j);
      log(root, "The loader files are no longer this update's. Its journal was set aside.");
      return Step::done;
    }
    case u::Start::retry_after_exit:
      return install_step(root, disk, *j);
    case u::Start::recover_after_exit:
    case u::Start::plain:
    case u::Start::rollback:
      return recover_step(root, disk, false);
    default:
      return Step::done;  // a trial is judged by the new loader's own start
  }
}
void run_helper(bool repair) noexcept {
  Path root;
  try {
    root = helper_root();
    u::WindowsStore disk(root);
    u::Lease worker(root, worker_lock, false, true);
    if (!worker) {
      if (repair)
        log(root, "Another update helper is still running. Close the game, wait a minute and run the repair again.");
      return;
    }
    // Names the copy that runs: the saved helper of the loader that approved the update (I2).
    log(root, "The update helper " + fs::utf8(module().filename()).substr(7, 64) + " is running.");
    const auto end = GetTickCount64() + 12ULL * 60 * 60 * 1000;
    std::string told;
    while (GetTickCount64() < end) {
      try {
        if (released(root) && (repair ? repair_step(root, disk) : update_step(root, disk)) == Step::done) {
          log(root, "The update helper has finished.");
          return;
        }
      } catch (const fs::Error& e) {
        const std::string problem = e.what();  // a file busy or out of reach for a moment: try again on the next round
        if (problem != told) log(root, problem);  // once, not twice a second for twelve hours
        told = problem;
      }
      Sleep(500);
    }
    log(root, "The game, its observer or a deployment is still using the loader. Installation was deferred.");
    log(root, "The update helper has finished.");
  } catch (const std::exception& e) {
    if (!root.empty()) {
      log(root, e.what());
      log(root, "The update helper has finished.");
    }
  } catch (...) {
    if (!root.empty()) {
      log(root, "The updater stopped after an unexpected failure.");
      log(root, "The update helper has finished.");
    }
  }
}
#endif
}  // namespace
void log(const Path& root, std::string_view message) noexcept {
  try {
    std::string text = "loader.update=" + std::string(message.substr(0, 1024)) + "\r\n";
#ifndef NL_UPDATE_CONSENT_ONLY  // the RTX client module runs in the game, never as the helper's host
    if (observer::host() && !message.starts_with("The update helper ")) {
      try {
        u::WindowsStore(root).write("native-loader/updates/last-result.txt", message.substr(0, 1024));
      } catch (...) {
      }
    }
#endif
    for (const char* rel : {"native-loader/updates/update.log", "native-loader/logs/loader.log"}) {
      fs::refuse_links(root, rel);
      const auto path = fs::long_path(fs::join(root, rel));
      const auto open = [&] {
        return CreateFileW(path.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                           nullptr, OPEN_ALWAYS, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
      };
      Handle f{open()};
      BY_HANDLE_FILE_INFORMATION info{};
      const auto ordinary = [&] {
        return f.h != INVALID_HANDLE_VALUE && GetFileInformationByHandle(f.h, &info) && info.nNumberOfLinks == 1 &&
               !(info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT));
      };
      if (!ordinary()) continue;
      const bool full = info.nFileSizeHigh || info.nFileSizeLow >= 1024 * 1024;
      if (full && std::string_view(rel).ends_with("update.log")) {
        // The update log keeps its newest outcomes: the full one becomes update.log.1 (I1, ADR 0323).
        CloseHandle(f.h);
        f.h = INVALID_HANDLE_VALUE;
        MoveFileExW(path.c_str(), (path + L".1").c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
        f.h = open();
        if (!ordinary() || info.nFileSizeHigh || info.nFileSizeLow >= 1024 * 1024) continue;
      } else if (full) {
        continue;  // loader.log is rotated by each start
      }
      DWORD n{};
      WriteFile(f.h, text.data(), static_cast<DWORD>(text.size()), &n, nullptr);
    }
  } catch (...) {
  }
}
Review review(bool online) {
  const Path root(g_bootstrap.root);
  need(enabled && u::available() && !off(root), "Loader updating is unavailable for this start.");
  // ADR 0323: the package's record first (no network); GitHub's only on the player's explicit check.
  std::vector<Review> found;
  std::string failure;
  const auto look = [&](std::unique_ptr<u::Transport> net, std::string_view from) {
    if (!net) return;
    try {
      auto result = fetch(*net, from);  // no lock is held over the network
      if (result.record && current(*result.record)) found.push_back(std::move(result));
    } catch (const std::exception& e) {
      failure += (failure.empty() ? "" : " ") + std::string(e.what());  // every refusal, not only the last
      log(root, std::string(from == u::package_source ? "The update delivered with the RTX package was not accepted: "
                                                       : "The GitHub release record was not accepted: ") + e.what());
    }
  };
  look(package_source(root), u::package_source);
  if (online) look(source(root), u::github_source);
  if (found.empty()) {
    // An expired or missing record is no information, never an error; a refused one says why.
    need(failure.empty(), failure.c_str());
    Review none;
    none.message = u::no_information;
    log(root, none.message);
    return none;
  }
  u::WindowsStore disk(root);
  auto state = hold(root, state_lock, false, lock_wait_ms);
  need(static_cast<bool>(state), "Another game is changing the update state. Try again in a moment.");
  auto h = u::load_history(disk);
  // Accept newer policy in sequence order (a withdrawal from either source is remembered), then judge each offer.
  std::sort(found.begin(), found.end(), [](const auto& a, const auto& b) { return a.record->sequence < b.record->sequence; });
  for (const auto& item : found) {
    try {
      remember(disk, h, item);
    } catch (const std::exception&) {
    }  // older or reusing a sequence: evaluate() names it
  }
  for (auto& item : found) evaluate(disk, h, item);
  std::vector<const Review*> usable;
  for (const auto& item : found)
    if (item.message.empty()) usable.push_back(&item);
  // Nobody offers: the governing record (the newest accepted, from either source) says why, such as a newer
  // withdrawal or revocation from GitHub over the package's "older than one already accepted" (M6).
  auto result = found.back();
  if (!usable.empty()) {
    result = *usable.front();
    for (const auto* item : usable)
      if (item->source != result.source) {
        // Both offer: the newer release wins, the package on a tie.
        const auto& package = item->source == u::package_source ? *item : result;
        const auto& github = item->source == u::package_source ? result : *item;
        result = u::github_preferred(*package.record, *github.record) ? github : package;
      }
  }
  if (auto j = u::load_journal(disk)) {
    if (j->phase == u::Phase::pending) {
      result.pending = true;
      result.source = j->source;  // the waiting approval's source, not this review's
      result.message = "An approved update is waiting for the game to close.";
    } else if (j->phase == u::Phase::swapping || j->phase == u::Phase::trial || j->phase == u::Phase::restoring) {
      result.message = "An update is already being installed or tested.";
    }
    if (result.pending || !result.message.empty()) result.again = false;
  }
  if (!result.message.empty()) log(root, result.message);
  return result;
}
#ifndef NL_UPDATE_CONSENT_ONLY
std::optional<status::LoaderOffer> package_offer(const Path& root, const journal::Generation& generation,
                                                 const config::Config& config) noexcept {
  try {
    if (!u::available() || !delivered(root, generation, config)) return {};  // the one existence check of a start
    // The steady state (I1): the delivered record names this loader's release or an older one, and no update is in
    // flight. Its version is read without verifying anything: skipping can only remove an offer. Nothing is
    // verified, hashed or logged; anything else (a withdrawal, a revocation, an unreadable record) is judged in full.
    if (plainly_not_newer(root, generation, config) == true && !fs::stat(fs::join(root, u::journal_path)).exists)
      return {};
    trace(root, "full check of the delivered record");
    const auto refused = [&](std::string_view why) {
      log(root, std::string("The loader update delivered with the RTX package is not offered: ") + std::string(why));
    };
    if (off(root)) return {};
    auto net = package_source(root, generation, config);
    if (!net) return {};
    auto result = fetch(*net, u::package_source);
    if (!result.record) {
      refused("its record or signature is missing.");
      return {};
    }
    if (!current(*result.record)) {
      refused("its record is outside its validity period.");
      return {};
    }
    u::WindowsStore disk(root);
    if (u::load_journal(disk)) return {};  // an update is in flight: the review window says so
    const auto h = u::load_history(disk);
    evaluate(disk, h, result);
    if (result.message.empty()) return status::LoaderOffer{result.record->version, std::string(u::package_source)};
    // Only a real refusal is a line: an older record than one accepted. Up to date, switched off, revoked or rolled
    // back here are answers, not problems.
    if (result.record->sequence < h.sequence ||
        (result.record->sequence == h.sequence && result.record->digest != h.digest))
      refused(result.message);
  } catch (const std::exception& e) {
    log(root, std::string("The loader update delivered with the RTX package was not accepted: ") + e.what());
  } catch (...) {
  }
  return {};
}
#endif
void install(const Review& reviewed, bool deliberate) {
  const Path root(g_bootstrap.root);
  need(enabled && reviewed.record && !reviewed.pending &&
           (reviewed.message.empty() || (deliberate && reviewed.again)) && !off(root),
       "This loader update cannot be installed.");
  u::WindowsStore disk(root);
  const auto& r = *reviewed.record;
  need(current(r), "The release information expired. Review the update again.");
  u::check_sequence(r, u::load_history(disk));
  const auto net = transport(root, reviewed.source);  // downloads hold no lock: other starts and reviews go on
  need(static_cast<bool>(net), "The source of this update is no longer available. Review the update again.");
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
  auto state = hold(root, state_lock, false, lock_wait_ms);
  need(state && game_lease(root, lock_wait_ms), "Another game is changing the update state. Try again in a moment.");
  auto j = u::prepare_consent(disk, r, reviewed.bytes, reviewed.signature, utc(), hash, deliberate, reviewed.source);
  try {
    launch(root, disk, j.helper);
  } catch (...) {
    cancel(root, disk, j, "Windows could not start the updater helper. The approval was cancelled.");
    throw;
  }
#ifdef NL_UPDATE_CONSENT_ONLY
  log(root, "Automatic loader updates approved the two verified DLLs for installation after exit (ADR 0394).");
#else
  log(root, "The player approved the two verified DLLs for installation after exit.");
#endif
}
void withdraw() {
  const Path root(g_bootstrap.root);
  u::WindowsStore disk(root);
  auto state = hold(root, state_lock, false, lock_wait_ms);
  need(static_cast<bool>(state), "Another game is changing the update state. Try again in a moment.");
  auto j = u::load_journal(disk);
  need(j && j->phase == u::Phase::pending, "No approved update is waiting. Nothing was changed.");
  cancel(root, disk, *j, "The player withdrew the approved update. Nothing was replaced.");
}
#ifdef NL_UPDATE_CONSENT_ONLY
// ADR 0394: the context the RTX client module gives the review, consent and withdrawal above: the game's root, which of
// the two DLLs runs the loader and its module, and that this start of the loader may update (its own checks passed).
void consent_context(const Path& root, Proxy proxy, HMODULE bootstrap) {
  const auto text = root.wstring();
  need(!text.empty() && text.size() < kPathCapacity && bootstrap != nullptr, "The game is not ready for an update.");
  std::fill(std::begin(g_bootstrap.root), std::end(g_bootstrap.root), L'\0');
  std::copy(text.begin(), text.end(), g_bootstrap.root);
  g_bootstrap.proxy = proxy;
  consent_bootstrap = bootstrap;
  enabled = true;
}
}  // namespace nl::proxy::updater
#else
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
// The update machinery never costs a normal start. With no journal this is one existence check. With one, the
// only starts that do no loader work are a swap or restore provably under way (the journal says so and the pair
// on disk is the mixed one) and a trial that failed twice. Every error in here is a line in the log and a start
// that goes on as if the feature did not exist.
bool before_start() noexcept {
  const Path root(g_bootstrap.root);
  try {
    if (!fs::stat(fs::join(root, u::journal_path)).exists) return true;
  } catch (...) {
    return true;
  }
  try {
    u::WindowsStore disk(root);
    // The helper takes the game lock only for the swap and lets go the moment the trial is written. Reading the
    // journal without the state lock is safe: its writes are atomic renames that wait out a reader.
    const bool leased = game_lease(root, lock_wait_ms);
    auto state = hold(root, state_lock, false, leased ? lock_wait_ms : 0);  // at most one wait in all
    const auto j = u::load_journal(disk);
    if (!j) return true;
    const auto action = u::start(*j, u::installed_pair(disk), off(root));
    const auto saved_helper = [&] {
      if (off(root)) return;
      try {
        launch_saved(root, disk, *j);
      } catch (const std::exception& e) {
        log(root, e.what());
      }
    };
    switch (action) {
      case u::Start::normal:
        return true;
      case u::Start::retire:
        if (state) {
          finish(disk, *j);
          log(root, "The loader files are no longer this update's, or the update is over. Its journal was set aside.");
        }
        return true;
      case u::Start::retry_after_exit:
      case u::Start::recover_after_exit:
        saved_helper();
        return true;
      case u::Start::plain:
        saved_helper();
        log(root, "A loader swap is under way. This start is vanilla; the swap finishes after the game closes.");
        return false;
      case u::Start::rollback:
        saved_helper();
        log(root, "The new loader failed its startup trial twice. This start is vanilla; the previous loader is "
                  "restored after the game closes.");
        return false;
      case u::Start::count: {
        if (!leased || !state) {
          log(root, "The startup trial could not be counted in this start. It goes on normally.");
          return true;
        }
        auto attempt = std::make_unique<u::Lease>(root, "native-loader/updates/trial.lock", false, true);
        if (!*attempt) {
          log(root, "Another game is judging this loader trial. This start goes on normally.");
          return true;
        }
        counting = attempt.release();
        auto counted = *j;
        ++counted.attempts;
        u::save(disk, counted);  // counted first: a check that fails below is a failed attempt (M7)
        try {
          images(root, "bin/win64/", counted, false);
          trial_image_check(root);
        } catch (const std::exception& e) {
          log(root, std::string(e.what()) + " The startup trial counts this start as failed.");
          return true;
        }
        trial_id = counted.consent.digest;
        trial_checkpoint(root);
        return true;
      }
    }
  } catch (const std::exception& e) {
    log(root, std::string(e.what()) + " This start goes on normally.");
  } catch (...) {
    log(root, "The loader could not check its update journal. This start goes on normally.");
  }
  return true;
}
void acknowledge() noexcept {
  const Path root(g_bootstrap.root);
  try {
    if (!trial_id.empty()) {
      u::WindowsStore disk(root);
      auto state = hold(root, state_lock, false, lock_wait_ms);
      need(static_cast<bool>(state), "The startup trial could not be acknowledged.");
      auto j = u::load_journal(disk);
      if (j && j->phase == u::Phase::trial && j->consent.digest == trial_id && !off(root)) {
        j->phase = u::Phase::committed;
        u::save(disk, *j);
        finish(disk, *j);
        log(root, "The loader completed its startup trial.");
      }
    }
  } catch (const std::exception& e) {
    log(root, e.what());
  } catch (...) {
    log(root, "The startup trial could not be acknowledged.");
  }
  try {
    if (u::available())
      SetEnvironmentVariableW(L"NATIVE_LOADER_UPDATE_PROXY",
                              g_bootstrap.proxy == Proxy::winmm ? L"winmm.dll" : L"wsock32.dll");
    delete counting;
    counting = nullptr;
    enabled = true;
  } catch (...) {
  }
}
std::atomic<bool> online_request{};
void request(bool online) noexcept {
  try {
    if (!enabled || !u::available() || showing.exchange(true)) return;
    const auto now = GetTickCount64();
    const auto previous = last.load();
    if (previous && now - previous < 30000) {
      showing = false;
      return;
    }
    last = now;
    online_request = online;
    Handle thread{CreateThread(
        nullptr, 0,
        [](void*) -> DWORD {
          try {
            window(online_request);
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
// Review update: the offer the RTX package delivered (no network). Check for a loader update: the player's explicit
// request, which also asks GitHub's release (ADR 0323).
extern "C" __declspec(dllexport) void WINAPI NativeLoaderReviewUpdate() { nl::proxy::updater::request(false); }
extern "C" __declspec(dllexport) void WINAPI NativeLoaderCheckForUpdate() { nl::proxy::updater::request(true); }
extern "C" __declspec(dllexport) void CALLBACK NativeLoaderUpdateW(HWND, HINSTANCE, LPWSTR args, int) {
  if (!args || !*args) nl::proxy::updater::run_helper(false);
}
// The player's explicit repair command: it works whatever the off switches say and always leaves a sentence
// in native-loader\updates\last-result.txt.
extern "C" __declspec(dllexport) void CALLBACK NativeLoaderRepairW(HWND, HINSTANCE, LPWSTR args, int) {
  if (!args || !*args) nl::proxy::updater::run_helper(true);
}
#endif  // NL_UPDATE_CONSENT_ONLY
