#include "bootstrap.h"
#include "accelerator_grant.h"
#include "nl/game_claim.h"
#include "nl/processor_set.h"
#include "loading.h"
#include "modules.h"
#include "presentation.h"
#include "runtime.h"
#include "telemetry.h"
#include "observer.h"
#include "wer_snapshots.h"
#include "update.h"
#include "update_package.h"
#include "diagnostics.h"
#include "early.h"
#include "../client/catalog.h"
#include "nl/activate.h"
#include "nl/fs.h"
#include "nl/memory.h"
#include "nl/session.h"
#include "nl/startup.h"
#include "nl/status.h"
#include "nl/version.h"
#include "nl/wine.h"
#include <chrono>
#include <cstdio>
#include <cwchar>
#include <filesystem>
#include <future>
#include <sstream>
#include <stdexcept>
#include <string>
#include <system_error>

namespace nl::proxy {
namespace {
// What start-up is doing, for the loading window (ADR 0128). Static: the window's thread may read it
// after start-up returns, until the game's own window appears.
deploy::Progress g_loading_progress;

std::string utf8(std::wstring_view value) {
  if (value.empty()) return {};
  const int size = WideCharToMultiByte(CP_UTF8, 0, value.data(), static_cast<int>(value.size()), nullptr, 0, nullptr, nullptr);
  if (!size) throw std::runtime_error("UTF-8 conversion failed");
  std::string result(static_cast<std::size_t>(size), '\0');
  if (!WideCharToMultiByte(CP_UTF8, 0, value.data(), static_cast<int>(value.size()), result.data(), size, nullptr, nullptr))
    throw std::runtime_error("UTF-8 conversion failed");
  return result;
}

std::string utc_now() {
  SYSTEMTIME utc{};
  GetSystemTime(&utc);
  char timestamp[40]{};
  std::snprintf(timestamp, sizeof(timestamp), "%04u-%02u-%02uT%02u:%02u:%02u.%03uZ",
                utc.wYear, utc.wMonth, utc.wDay, utc.wHour, utc.wMinute, utc.wSecond, utc.wMilliseconds);
  return timestamp;
}

// True if no folder between the game root and loader.log, nor the file, is a link or junction
// (R1-001): every append checks this, as write_log does through fs::refuse_links. No allocation, so
// the emergency log can use it; the buffer is static because one thread logs: the start-up thread, or the
// thread that writes a refusal in a process where no start-up runs from this DLL.
bool log_path_ordinary() noexcept {
  static wchar_t prefix[kPathCapacity];
  const wchar_t* path = g_bootstrap.log_path;
  const std::size_t length = wcsnlen(path, kPathCapacity);
  const std::size_t root = wcsnlen(g_bootstrap.root, kPathCapacity);
  if (!length || length >= kPathCapacity || root >= length) return false;
  for (std::size_t end = root + 1; end <= length; ++end) {
    if (end < length && path[end] != L'\\' && path[end] != L'/') continue;
    wmemcpy(prefix, path, end);
    prefix[end] = L'\0';
    const DWORD attributes = GetFileAttributesW(prefix);
    if (attributes == INVALID_FILE_ATTRIBUTES) return end == length;  // only the log itself may be missing
    if (attributes & FILE_ATTRIBUTE_REPARSE_POINT) return false;
  }
  return true;
}

HANDLE write_log(const status::Report& report) {
  LARGE_INTEGER begin{}, frequency{};
  QueryPerformanceCounter(&begin);
  QueryPerformanceFrequency(&frequency);
  FILETIME filetime{};
  GetSystemTimeAsFileTime(&filetime);
  const auto startup_time = (static_cast<unsigned long long>(filetime.dwHighDateTime) << 32) | filetime.dwLowDateTime;
  // Sample these before the logging/filesystem work.
  const bool engine = GetModuleHandleW(L"engine.dll") != nullptr;
  const bool shaderapi = GetModuleHandleW(L"shaderapidx9.dll") != nullptr;
  const bool d3d9 = GetModuleHandleW(L"d3d9.dll") != nullptr;
  fs::refuse_links(std::filesystem::path(g_bootstrap.root), "native-loader/logs/loader.log");
  const std::filesystem::path log_path(g_bootstrap.log_path);
  std::filesystem::create_directories(log_path.parent_path());
  for (int index = 5; index >= 1; --index) {
    const auto destination = std::filesystem::path(log_path.wstring() + L"." + std::to_wstring(index));
    const auto source = index == 1 ? log_path : std::filesystem::path(log_path.wstring() + L"." + std::to_wstring(index - 1));
    if (index == 5) std::filesystem::remove(destination);
    if (std::filesystem::exists(source)) std::filesystem::rename(source, destination);
  }
  wchar_t working_directory[kPathCapacity]{};
  const DWORD cwd_length = GetCurrentDirectoryW(kPathCapacity, working_directory);
  // The file whose route started this session (ADR 0308): winmm.dll at the executable's entry point, wsock32.dll at
  // launcher.dll's LauncherMain. "entry_point_restored" is the patched entry of either phase. From loader 1.0.5 the
  // code runs from winmm.dll on both routes (ADR 0324): the system DLL's lines are this DLL's (system_winmm), and the
  // forwarding wsock32.dll's own exports have lines of their own.
  const std::string proxy = utf8(g_bootstrap.route_file ? g_bootstrap.route_file : g_bootstrap.system_name);
  const std::string code = utf8(g_bootstrap.system_name);
  const std::string system = "system_" + code.substr(0, code.find('.'));
  std::ostringstream log;
  log << "native_loader_version=" NL_VERSION_STRING "\nutc=" << report.utc
      << "\nprocess_id=" << GetCurrentProcessId()
      << "\nphase=" << g_bootstrap.phase << "\nentry_point_restored=1\nstartup_filetime=" << startup_time
      << "\nproxy=" << proxy
      << "\nexe_path=" << utf8(g_bootstrap.exe) << "\ngame_root=" << utf8(g_bootstrap.root)
      << "\nworking_directory=" << (cwd_length && cwd_length < kPathCapacity ? utf8(working_directory) : "<unavailable>")
      << "\ncommand_line=" << utf8(GetCommandLineW())
      << "\nhost_matches=" << g_bootstrap.activation.host_matches
      << "\noff_switch.command_line=" << g_bootstrap.activation.command_line_disabled
      << "\noff_switch.environment=" << g_bootstrap.activation.environment_disabled
      << "\noff_switch.disable_file=" << g_bootstrap.activation.file_disabled
      << '\n' << system << '=' << utf8(g_bootstrap.system_dll)
      << '\n' << system << ".load_error=" << g_bootstrap.system_load_error
      << "\nexports.resolved=" << g_bootstrap.resolved_exports << "\nexports.total=" << g_bootstrap.export_count
      << "\nmodule.engine.dll=" << engine << "\nmodule.shaderapidx9.dll=" << shaderapi << "\nmodule.d3d9.dll=" << d3d9 << '\n';
  for (std::size_t i = 0; i < g_bootstrap.export_count; ++i) {
    const auto& spec = g_bootstrap.exports[i];
    if (g_bootstrap.missing_exports[i]) log << "missing_export=" << (spec.name ? spec.name : "<ordinal-only>")
                                          << " @" << spec.ordinal << " (zero-return stub)\n";
  }
  if (g_bootstrap.forwarder_total) {
    log << "forwarder.system_wsock32.load_error=" << g_bootstrap.forwarder_load_error
        << "\nforwarder.exports.resolved=" << g_bootstrap.forwarder_resolved
        << "\nforwarder.exports.total=" << g_bootstrap.forwarder_total << '\n';
  }
  // Under Wine or Proton only (ADR 0379): which Wine runs the game. Windows' ntdll has no such export, so a
  // Windows start writes neither line.
  if (const auto wine = nl::wine::version(); !wine.empty()) {
    log << "wine.version=" << wine << '\n';
    if (const auto build = nl::wine::build_id(); !build.empty()) log << "wine.build=" << build << '\n';
  }
  LARGE_INTEGER end{};
  QueryPerformanceCounter(&end);
  log << "bootstrap.log_ready=1\nelapsed_ms=" << (frequency.QuadPart ? (end.QuadPart - begin.QuadPart) * 1000.0 / frequency.QuadPart : 0.0) << '\n';
  const auto text = log.str();
  const HANDLE file = CreateFileW(log_path.c_str(), GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) throw std::system_error(static_cast<int>(GetLastError()), std::system_category(), "open loader.log");
  DWORD written{};
  const bool success = WriteFile(file, text.data(), static_cast<DWORD>(text.size()), &written, nullptr) && written == text.size();
  const DWORD error = success ? ERROR_SUCCESS : GetLastError();
  if (!success) {
    CloseHandle(file);
    throw std::system_error(static_cast<int>(error), std::system_category(), "write loader.log");
  }
  return file;
}

struct StartupContext {
  bool update_start_finished = false;
  std::chrono::steady_clock::time_point began = std::chrono::steady_clock::now();
  std::filesystem::path root{g_bootstrap.root};
  status::Report report;
  startup::Prepared prepared;
  std::vector<std::pair<std::filesystem::path, std::filesystem::path>> read_redirects;
  std::filesystem::path early_guard_source;
  RuntimeActivation runtime;
  std::future<evidence::Result> evidence_worker;
  std::future<void> evidence_log_ready;
  StartupContext() {
    report.loader_version = NL_VERSION_STRING;
    report.utc = utc_now();
    report.process_id = GetCurrentProcessId();
    report.session_token = memory::process_token();
    report.deployment.action = "apply";
    report.deployment.outcome = "skipped";
  }
};

void finish_report(StartupContext& context) {
  try {
    context.report.session.notes.push_back(loading::note());
  } catch (const std::exception&) {
  }
  if (context.evidence_worker.valid()) {
    auto evidence = context.evidence_worker.get();
    context.report.previous_session = std::move(evidence.previous);
    for (auto& note : evidence.notes) context.report.session.notes.push_back(std::move(note));
    context.report.session.notes.push_back("previous session evidence collected in " + std::to_string(evidence.elapsed_ms) + " ms (worker)");
  }
  if (context.prepared.config.from_file && context.prepared.config.enabled) {
    const auto note = telemetry::start(context.root, context.prepared.config.memory_telemetry);
    if (!note.empty()) context.report.session.notes.emplace_back(note);
  }
  context.report.startup_ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - context.began).count();
  context.report.session.render_recipes_allowed = context.prepared.config.allow_secure_rtx_render_patches;
  status::write(context.root, context.report);
  modules::write_session_json();
  const auto text = status::log_fields(context.report);
  if (!log_path_ordinary()) throw std::runtime_error("loader.log is reached through a link; not appended");
  const HANDLE file = CreateFileW(g_bootstrap.log_path, FILE_APPEND_DATA, FILE_SHARE_READ, nullptr,
                                  OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) throw std::system_error(static_cast<int>(GetLastError()), std::system_category(), "append loader.log");
  DWORD written{};
  const bool ok = WriteFile(file, text.data(), static_cast<DWORD>(text.size()), &written, nullptr) && written == text.size();
  const DWORD error = ok ? ERROR_SUCCESS : GetLastError();
  CloseHandle(file);
  if (!ok) throw std::system_error(static_cast<int>(error), std::system_category(), "append loader.log");
}

void restore_session_cvars(StartupContext& context) noexcept {
  auto& report = context.report.session;
  try {
    // Only with a journal that could be read: an invalid one leaves the process a pure pass-through,
    // and the record waits for a start that can read it (R1-004).
    if (!context.prepared.journal) return;
    // The deployed session variables tell a value the user changed since the RTX session from one
    // the session set, for records written before they held the session values themselves.
    session::Values deployed;
    if (context.prepared.journal->current) {
      for (const auto& package : context.prepared.journal->current->packages) {
        deployed.insert(deployed.end(), package.session.cvars.begin(), package.session.cvars.end());
      }
    }
    const auto exec = session_cvars(context.root, false, deployed, report);
    if (exec.empty()) return;
    auto swap = cmdline::append_arguments(exec);
    if (!swap.ok) {
      report.notes.push_back("restore not run: the command-line swap was refused: " + swap.detail);
      report.restore_exec.clear();
      return;
    }
    swap.commit();
    mark_restore_issued(context.root);
  } catch (const std::exception& error) {
    report.notes.push_back(std::string("restore not run: ") + error.what());
    report.restore_exec.clear();
  }
}

// Without a runtime, the add-on folders of packages marked requires_remix are left out of GMod's
// searches of garrysmod\addons, so their Lua does not run (ADR 0013). Nothing on disk changes. What
// binary modules need loaded before them applies here too (ADR 0024): the package's modules are on
// disk in every session, and another add-on (a Workshop copy) may load them.
void hide_rtx_addons(StartupContext& context) noexcept {
  auto& report = context.report.session;
  try {
    const journal::Generation empty;
    const auto& generation = context.prepared.journal && context.prepared.journal->current
                                 ? *context.prepared.journal->current : empty;
    if (!context.prepared.journal && !context.prepared.rtx_account_notice) return;
    auto names = session::hidden_addons(generation);
    const auto dependencies = session::module_dependencies(context.prepared.workshop_withheld ? empty : generation);
    if (names.empty() && dependencies.empty() && context.read_redirects.empty()) return;
    modules::Setup setup;
    setup.root = std::filesystem::absolute(context.root);
    setup.read_redirects = context.read_redirects;
    setup.hidden_addons = names;
    std::unique_ptr<accelerator::Grant> grant;
    if (context.prepared.may_activate && !context.prepared.journal->pending) {
      grant = accelerator::prepare(context.root, context.prepared.config, *context.prepared.journal->current,
                                   context.report.activation, context.report.session_token, report.notes);
      if (grant) setup.accelerator_marker = grant->marker;
    }
    std::vector<std::string> modules;
    for (const auto& item : dependencies) {
      std::vector<std::filesystem::path> files;
      for (const auto& file : session::deployed_files(*context.prepared.journal->current, context.root, item.load_first, report.notes)) {
        files.push_back(std::filesystem::absolute(fs::join(context.root, file)).lexically_normal());
      }
      setup.dependencies.emplace_back(std::filesystem::absolute(fs::join(context.root, item.module)).lexically_normal(), std::move(files));
      modules.push_back(item.module);
    }
    setup.session_json_base = "  \"process_id\": " + std::to_string(GetCurrentProcessId()) + ",\n";
    std::string error;
    if (!modules::install(std::move(setup), error)) {
      report.notes.push_back("add-on folders not hidden, module dependencies not loaded: " + error);
      return;
    }
    if (grant) {
      grant.release();  // the verified files and delete-on-close marker belong to this process until exit
      std::erase(names, accelerator::folder);
      report.notes.emplace_back("accelerator without RTX: verified nlloadaccel and both modules for this process");
    }
    report.hidden_addons = std::move(names);
    report.module_dependencies = std::move(modules);
    report.hooks = "installed";
  } catch (const std::exception& error) {
    report.notes.push_back(std::string("add-on folders not hidden, module dependencies not loaded: ") + error.what());
  }
}

// The RTX session marker (status::kSessionMarker): held from here until the process ends, when Windows
// closes the handle and deletes the file. The companion's render guard installs only while it exists
// (R19, proxy F-02): status.json alone says "active" long after the RTX start that wrote it, also in a
// later start through an off switch, which never runs this code. Without the marker the guard stays
// out of this session; the note says why.
void hold_session_marker(StartupContext& context) noexcept {
  try {
    static void* held = nullptr;  // never closed: the process's end deletes the marker
    if (held) return;
    held = status::hold_session_marker(context.root, context.report.session_token);
    context.report.session.notes.push_back(std::string("RTX session marker held until the game exits: ") +
                                           std::string(status::kSessionMarker));
  } catch (const std::exception& error) {
    context.report.session.notes.push_back(std::string("RTX session marker not created (") + error.what() +
                                           "); the companion's render guard does not install in this session");
  }
}

void failed_startup(StartupContext& context, const char* message, DWORD error) noexcept {
  // A committed runtime is loaded and initialised: unloading it now would be riskier than keeping
  // it, so a failure after the commit (only reporting is left by then) is logged, nothing undone.
  const bool committed = context.runtime.committed();
  const bool restored = committed || rollback_guarded(context.runtime);
  emergency_log(message, error);
  try {
    if (!committed) {
      auto& activation = context.report.activation;
      activation.outcome = "failed";
      activation.reason = message;
      activation.windows_error = error;
      activation.rolled_back = context.runtime.touched();
      activation.environment_set.clear();
      activation.arguments_added.clear();
      activation.vulkan_path.clear();
      activation.reshade.rolled_back();
      activation.elapsed_ms = context.runtime.elapsed_ms();
    }
    context.report.errors.emplace_back(message);
    if (!restored) context.report.errors.emplace_back("activation rollback failed");
    finish_report(context);
  } catch (...) {
    emergency_log(committed ? "startup report could not be written; the runtime stays active"
                            : "startup failure report could not be written; continuing vanilla", error);
  }
}

void startup_cxx(StartupContext& context) noexcept {
  try {
    try {
      game_claim::publish(context.root);
    } catch (const std::exception& error) {
      context.report.session.notes.emplace_back(std::string("live game claim unavailable: ") + error.what());
    }
    // The log is for diagnosis only: a log that cannot be written (open in a viewer, read-only
    // folder) must not keep the runtime from starting.
    struct InitialLog {
      HANDLE file = INVALID_HANDLE_VALUE;
      void close() { if (file != INVALID_HANDLE_VALUE) { CloseHandle(file); file = INVALID_HANDLE_VALUE; } }
      ~InitialLog() { close(); }
    } header;
    try {
      header.file = write_log(context.report);
    } catch (const std::exception& error) {
      emergency_log("loader.log could not be written; continuing", 0);
      context.report.errors.emplace_back(std::string("loader.log: ") + error.what());
    }
    // The loading window (ADR 0128): until the game opens its own window, say what start-up is doing.
    // It shows only for a real wait (a large unpack, or more than a few seconds); never fails start-up.
    auto mode = loading::Mode::automatic;
    std::string language = "en";
    context.prepared = startup::prepare(context.root, context.report.process_id, &g_loading_progress, [&] {
      const char* outcome = wer::disable_snapshots();
      if (header.file != INVALID_HANDLE_VALUE) {
        char line[256]{};
        const int n = std::snprintf(line, sizeof(line), "wer.early=%s\n", outcome);
        DWORD written{};
        if (n > 0 && static_cast<std::size_t>(n) < sizeof(line)) WriteFile(header.file, line, n, &written, nullptr);
        header.close();
      }
      context.report.session.notes.emplace_back(outcome);
      try {
        wchar_t choice[32]{};
        const DWORD length = GetEnvironmentVariableW(L"NATIVE_LOADER_LOADING_WINDOW", choice, 32);
        mode = loading::mode(length && length < 32 ? utf8(std::wstring_view(choice, length)) : std::string());
        if (mode == loading::Mode::off) return;
        language = observer::game_language(context.root);
        g_loading_progress.phase.store(deploy::Progress::checking, std::memory_order_relaxed);
        loading::start(language, &g_loading_progress, mode);
      } catch (const std::exception& error) {
        context.report.session.notes.push_back(std::string("loading window unavailable: ") + error.what());
      }
    });
    header.close();
    g_loading_progress.phase.store(deploy::Progress::starting, std::memory_order_relaxed);
    if (context.prepared.deployment.space_failure) {
      try {
        wchar_t volume[kPathCapacity]{};
        const auto drive = GetVolumePathNameW(context.root.c_str(), volume, kPathCapacity)
            ? utf8(volume) : fs::utf8(context.root);
        if (auto notice = loading::disk_notice(g_bootstrap.activation.active() && mode != loading::Mode::off,
              context.prepared.config, context.prepared.deployment, context.prepared.journal, drive, language)) {
          const auto result = loading::show_disk_notice(std::move(*notice));
          context.report.session.notes.emplace_back(result == loading::DiskResult::continued ? "disk space window: continued without RTX" :
              result == loading::DiskResult::timed_out ? "disk space window: timed out; continuing without RTX" :
              "disk space window unavailable; continuing without RTX");
        }
      } catch (const std::exception& error) {
        context.report.session.notes.push_back(std::string("disk space window unavailable: ") + error.what());
      }
    }
    context.report.deployment = context.prepared.deployment;
    context.report.account_subscriptions = context.prepared.account_subscriptions;
    context.report.packages = context.prepared.sources;
    context.report.deployment_ms = context.prepared.elapsed_ms;
    if (context.prepared.journal && context.prepared.journal->current)
      context.report.deployment.generation = context.prepared.journal->current->number;
    if (context.prepared.config.from_file && context.prepared.config.enabled) {
      // Start outside loader lock. Full log copying overlaps planning/presentation; dump copying
      // overlaps runtime activation. The report joins the worker before the engine entry point.
      try {
        auto ready = std::make_shared<std::promise<void>>();
        auto signal = ready->get_future();
        const auto root = context.root;
        const auto start = evidence::now_filetime();
        const auto process = context.report.process_id;
        // At normal priority: the start waits for it below and again before the engine's entry point, and while other
        // programs use every processor Windows gives a lower thread one only every few seconds.
        context.evidence_worker = std::async(std::launch::async, [root, start, process, ready] {
          return evidence::collect(root, start, process, [ready] { ready->set_value(); });
        });
        context.evidence_log_ready = std::move(signal);
        // Bind the external observer to the recorded session before loading any runtime code.
        // It remains alive if this process cannot allocate, fail-fasts or overflows its stack.
        context.evidence_log_ready.wait();
        context.report.session.notes.push_back(observer::start(start));
      } catch (const std::exception& error) {
        context.report.session.notes.push_back(std::string("previous session evidence worker unavailable: ") + error.what());
      }
      context.report.session.notes.push_back(observer::disable_window_ghosting());
      try {
        const auto setting = context.prepared.config.processor_set;
        const auto api = setting == config::ProcessorSet::one_cache ? processor_set::Api::system() : processor_set::Api{};
        context.report.session.notes.push_back(processor_set::configure(setting, api));
      } catch (const std::exception& error) {
        context.report.session.notes.emplace_back(std::string("processor set: Windows scheduling (") + error.what() + ")");
      }
    }
    if (!context.prepared.workshop_withheld && context.prepared.config.from_file && context.prepared.config.enabled && context.prepared.journal &&
        context.prepared.journal->current && !context.prepared.journal->pending) {
      try {
        auto display = presentation::prepare(context.root, *context.prepared.journal->current);
        for (auto& redirect : display.redirects) context.read_redirects.emplace_back(std::move(redirect.source), std::move(redirect.replacement));
        for (auto& note : display.notes) context.report.session.notes.push_back(std::move(note));
      } catch (const std::exception& error) {
        context.report.session.notes.push_back(std::string("native package presentation unavailable: ") + error.what());
      }
    }
    // ADR 0323: an update the RTX package delivered; one existence check unless the package carries one. A start
    // that withholds its Workshop packages (ADR 0313) offers nothing of theirs, and its review does not read them.
    const bool withheld = context.prepared.workshop_withheld || updater::test_withheld();
    updater::set_package_withheld(withheld);
    if (!withheld && context.prepared.journal && context.prepared.journal->current && !context.prepared.journal->pending) {
      context.report.loader_update =
          updater::package_offer(context.root, *context.prepared.journal->current, context.prepared.config);
      diagnostics::set_loader_offer(context.report.loader_update);
    }
    if (context.prepared.may_activate) {
      const journal::Generation none;
      const auto& generation = context.prepared.journal && context.prepared.journal->current ? *context.prepared.journal->current : none;
      context.report.activation.plan = activate::plan(generation, context.prepared.config, activate::environment_value, GetCommandLineW(),
                                                      activate::primary_display, activate::graphics_adapters,
                                                      gpu_diagnostics::probe(context.root), activate::physical_memory);
      if (context.report.activation.plan.activate) {
        // The configuration ADR 0052 found crashing: vanilla with the reason instead (ADR 0056).
        if (auto refusal = client::render_recipes_refusal(context.report.activation.plan, GetCommandLineW()); !refusal.empty()) {
          auto& activation = context.report.activation;
          activation.plan.activate = false;
          activation.plan.reason = std::move(refusal);
          activation.outcome = "failed";
          context.report.session.notes.push_back("RTX skipped; continuing vanilla");
        }
      }
      if (context.report.activation.plan.activate) {
        // A guard that cannot be prepared early never costs RTX (ADR 0056): the companion's guard
        // then installs from its autorun, later, and the note says why.
        try {
          if (auto early = guard::prepare(context.root, context.prepared.config, generation,
                                           context.report.activation.plan.runtime_id)) {
            context.early_guard_source = early->source;
            if (!early->kept.empty())
              context.report.session.notes.push_back("the changed render guard cache was kept at " + early->kept + " and written again");
            context.read_redirects.emplace_back(std::move(early->source), std::move(early->replacement));
            context.report.session.notes.push_back("verified client render guard prepared before addon autorun");
          }
        } catch (const std::exception& error) {
          context.report.session.notes.push_back(std::string("early render guard unavailable (") + error.what() +
                                                 "); the companion guard installs at autorun time instead");
        }
        // ReShade (ADR 0028) is decided for RTX sessions only; a problem reading for it costs ReShade.
        auto& shade = context.report.activation.reshade;
        try {
          const auto folder = in_folder(g_bootstrap.exe, g_bootstrap.root) ? reshade::GameFolder::root : reshade::GameFolder::win64;
          shade.plan = reshade::plan(generation, context.prepared.config, reshade::probe(context.root, generation, folder));
        } catch (const std::exception& error) {
          shade.plan.reason = std::string("ReShade not checked: ") + error.what();
        }
        shade.reason = shade.plan.reason;
      }
      // A runtime can truncate remix-dxvk.log from its DLL initializer, before creating a device.
      if (context.evidence_log_ready.valid()) context.evidence_log_ready.get();
      context.runtime.apply(context.root, generation, context.report.activation, context.report.session,
                            context.prepared.config, context.read_redirects, context.prepared.deployment.mounts);
      if (context.report.activation.outcome != "active" && !context.early_guard_source.empty()) {
        // Display redirects remain useful in vanilla fallback; executable guard source is RTX-only.
        std::erase_if(context.read_redirects, [&](const auto& redirect) {
          return redirect.first == context.early_guard_source;
        });
      }
    } else {
      context.report.activation.reason = context.prepared.reason;
    }
    // Commit before reporting: the runtime's own start-up code has run, and a report that cannot be
    // written is no reason to unload it (see failed_startup).
    if (context.report.activation.outcome == "active") {
      context.runtime.commit(context.report.activation);
      hold_session_marker(context);
    } else {
      status::clear_session_marker(context.root);
    }
    // Accelerator grants a power cut left (ADR 0318); this start's own grant is made after this.
    accelerator::clear_stale_markers(context.root);
    // Without RTX, put back console variables an earlier RTX session changed (M5, ADR 0010), and keep
    // RTX-only add-ons out of the session (ADR 0013).
    if (context.report.activation.outcome != "active" && context.prepared.config.from_file && context.prepared.config.enabled) {
      if (!context.prepared.workshop_withheld || context.prepared.deployment.blocked_by == deploy::Report::BlockedBy::none)
        restore_session_cvars(context);
      // Runtime rollback removed its menu redirect. Vanilla gets a fresh view with no effective
      // tier, including deployment/recipe refusals and failures after layer preparation.
      if ((!context.prepared.journal || !context.prepared.journal->pending) &&
          (context.prepared.rtx_account_notice || (context.prepared.journal && context.prepared.journal->current))) {
        auto inactive = context.report.activation.plan;
        inactive.activate = false;
        const journal::Generation empty;
        const auto& generation = !context.prepared.workshop_withheld && context.prepared.journal && context.prepared.journal->current
                                     ? *context.prepared.journal->current : empty;
        const auto notice = context.prepared.rtx_account_notice;
        auto menu = presentation::prepare_main_menu(context.root, generation, &inactive, notice ? account::name(*notice) : "");
        for (auto& redirect : menu.redirects) context.read_redirects.emplace_back(std::move(redirect.source), std::move(redirect.replacement));
        for (auto& note : menu.notes) context.report.session.notes.push_back(std::move(note));
      }
      hide_rtx_addons(context);
    }
    if (context.report.deployment.outcome == "failed" && !context.report.deployment.error.empty())
      context.report.errors.push_back(context.report.deployment.error);
    if (context.report.activation.outcome == "failed") context.report.errors.push_back(context.report.activation.reason);
  } catch (const std::exception& error) {
    failed_startup(context, error.what(), 0);
    return;
  } catch (...) {
    failed_startup(context, "startup C++ exception; continuing vanilla", 0);
    return;
  }
  // Reporting last, outside the activation's failure path: a report that cannot be written is
  // logged, never retried here (each attempt may wait out a reader) and never undoes anything.
  try {
    finish_report(context);
  } catch (...) {
    emergency_log(context.runtime.committed() ? "startup report could not be written; the runtime stays active"
                                              : "startup report could not be written", 0);
  }
  context.update_start_finished = true;
}

// No destructible locals in the SEH frame. The rollback state is owned by its caller.
DWORD startup_seh(StartupContext* context) noexcept {
  __try { startup_cxx(*context); return 0; }
  __except (EXCEPTION_EXECUTE_HANDLER) { return GetExceptionCode(); }
}
DWORD report_seh(StartupContext* context, DWORD error) noexcept {
  __try { failed_startup(*context, "startup SEH fault; continuing vanilla", error); return 0; }
  __except (EXCEPTION_EXECUTE_HANDLER) { return GetExceptionCode(); }
}
}  // namespace

void emergency_log(const char* message, DWORD error) noexcept {
  char buffer[256]{};
  const int length = std::snprintf(buffer, sizeof(buffer), "failure=%s error=0x%08lx\n", message, error);
  OutputDebugStringA(buffer);
  if (!g_bootstrap.log_path[0] || length <= 0 || static_cast<std::size_t>(length) >= sizeof(buffer)) return;
  if (!log_path_ordinary()) return;  // the debugger line above is all a linked log gets
  const HANDLE file = CreateFileW(g_bootstrap.log_path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  DWORD written{};
  WriteFile(file, buffer, static_cast<DWORD>(length), &written, nullptr);
  CloseHandle(file);
}

void refusal_log(const char* why) noexcept {
  // A refused start has no session of its own to describe: these lines go behind the last session's log,
  // with their own time, so that whoever reads loader.log after "RTX no longer starts" finds the reason.
  char buffer[512]{};
  SYSTEMTIME now{};
  GetSystemTime(&now);
  const int length = std::snprintf(buffer, sizeof(buffer),
      "refusal=\"%s\"\nrefusal.proxy=%ls\nrefusal.pid=%lu\nrefusal.utc=%04u-%02u-%02uT%02u:%02u:%02uZ\n",
      why ? why : "", g_bootstrap.route_file ? g_bootstrap.route_file : g_bootstrap.system_name ? g_bootstrap.system_name : L"",
      GetCurrentProcessId(),
      now.wYear, now.wMonth, now.wDay, now.wHour, now.wMinute, now.wSecond);
  if (!g_bootstrap.log_path[0] || length <= 0 || static_cast<std::size_t>(length) >= sizeof(buffer)) return;
  // No session may have run here yet: make <root>\native-loader and its logs folder, as a start's own log
  // does. Each is made only if missing, and a link anywhere on the way stops the write below.
  static wchar_t folder[kPathCapacity];
  const std::size_t path_length = wcsnlen(g_bootstrap.log_path, kPathCapacity);
  const std::size_t root_length = wcsnlen(g_bootstrap.root, kPathCapacity);
  if (!path_length || path_length >= kPathCapacity || root_length >= path_length) return;
  for (std::size_t end = root_length + 1; end < path_length; ++end) {
    if (g_bootstrap.log_path[end] != L'\\' && g_bootstrap.log_path[end] != L'/') continue;
    wmemcpy(folder, g_bootstrap.log_path, end);
    folder[end] = L'\0';
    const DWORD attributes = GetFileAttributesW(folder);
    if (attributes == INVALID_FILE_ATTRIBUTES) {
      if (!CreateDirectoryW(folder, nullptr) && GetLastError() != ERROR_ALREADY_EXISTS) return;
    } else if (attributes & FILE_ATTRIBUTE_REPARSE_POINT) {
      return;  // nothing is made or written behind a link (R1-001)
    }
  }
  if (!log_path_ordinary()) return;  // never through a link (R1-001)
  const HANDLE file = CreateFileW(g_bootstrap.log_path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  LARGE_INTEGER size{};
  // A route refused at every start adds four lines each time: stop at a megabyte.
  if (GetFileSizeEx(file, &size) && size.QuadPart < 1024 * 1024) {
    DWORD written{};
    WriteFile(file, buffer, static_cast<DWORD>(length), &written, nullptr);
  }
  CloseHandle(file);
}

void startup_guarded() noexcept {
  if (!updater::before_start()) return;
  bool update_handoff = false;
  try {
    StartupContext context;
    const DWORD fault = startup_seh(&context);
    update_handoff = !fault && context.update_start_finished;
    if (fault) {
      rollback_guarded(context.runtime);
      if (report_seh(&context, fault)) emergency_log("startup SEH failure report unavailable", fault);
    }
  } catch (...) {
    emergency_log("startup context failed; continuing vanilla", 0);
  }
  // What the module watcher has seen so far is on disk before the game runs on (N6, ADR 0311).
  modules::flush_session_json(1000);
  // Start-up work is over on every path: an open loading window now waits for the game's window.
  loading::finish();
  if (update_handoff) updater::acknowledge();
}
}  // namespace nl::proxy
