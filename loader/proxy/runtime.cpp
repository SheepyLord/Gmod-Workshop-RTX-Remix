#include "runtime.h"
#include "update_package.h"
#include "backend.h"
#include "../client/catalog.h"
#include "modules.h"
#include "presentation.h"
#include "nl/fs.h"
#include "nl/json.h"
#include "nl/memory.h"
#include "nl/paths.h"
#include <algorithm>
#include <atomic>
#include <stdexcept>

namespace nl::proxy {
namespace {
// The bootstrap commits once. Never make a late engine/renderer callback depend on
// StartupContext or on C++ destruction order while other modules are shutting down.
std::atomic<const enhancements::Registry*> current_enhancements{nullptr};

// Shared Win64 data-only ABI with the bundled renderer. The callee snapshots the
// strings and creates its own read-only sections of the already verified handles.
struct NativeLoaderEnhancementV1 {
  const char* path;
  void* file;
  std::uint64_t offset;
  std::uint64_t size;
  std::uint64_t mtime;
};
static_assert(sizeof(NativeLoaderEnhancementV1) == 40);

bool install_textures(HMODULE runtime, const std::filesystem::path& root, const enhancements::Registry& mounts) {
  using Install = int(WINAPI*)(const wchar_t*, const NativeLoaderEnhancementV1*, std::uint32_t, std::uint32_t);
  if (mounts.textures().empty()) return true;
  const auto address = GetProcAddress(runtime, "NativeLoaderMountEnhancementsV1");
  HMODULE owner{};
  if (!address || !GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                      reinterpret_cast<LPCWSTR>(address), &owner) || owner != runtime) return false;
  std::vector<NativeLoaderEnhancementV1> entries;
  entries.reserve(mounts.textures().size());
  for (const auto& item : mounts.textures()) {
    entries.push_back({item.path.c_str(), item.member.archive.native_handle(), item.member.offset, item.member.size, item.mtime});
  }
  const auto folder = std::filesystem::absolute(root).lexically_normal();
  return reinterpret_cast<Install>(address)(folder.c_str(), entries.data(), static_cast<std::uint32_t>(entries.size()),
                                            sizeof(NativeLoaderEnhancementV1)) == 1;
}
std::wstring wide(std::string_view value) {
  if (value.empty()) return {};
  const int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(), static_cast<int>(value.size()), nullptr, 0);
  if (!count) throw std::runtime_error("activation value is not valid UTF-8");
  std::wstring result(static_cast<std::size_t>(count), L'\0');
  if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(), static_cast<int>(value.size()), result.data(), count))
    throw std::runtime_error("cannot convert activation value to UTF-16");
  return result;
}
std::filesystem::path system_directory() {
  wchar_t buffer[32768]{};
  const UINT size = GetSystemDirectoryW(buffer, 32768);
  if (!size || size >= 32768) throw std::runtime_error("cannot locate System32");
  return std::filesystem::path(buffer);
}
// The Windows Vulkan loader can ignore both search variables at high integrity.
// Query only our own integrity level, for a hint. Do not change any token or
// registry setting, or treat a failed diagnostic as a reason to stop activation.
std::optional<bool> high_integrity() noexcept {
  const HMODULE api = LoadLibraryExW(L"advapi32.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (!api) return std::nullopt;
  const auto open = reinterpret_cast<decltype(&OpenProcessToken)>(GetProcAddress(api, "OpenProcessToken"));
  const auto query = reinterpret_cast<decltype(&GetTokenInformation)>(GetProcAddress(api, "GetTokenInformation"));
  const auto count = reinterpret_cast<decltype(&GetSidSubAuthorityCount)>(GetProcAddress(api, "GetSidSubAuthorityCount"));
  const auto rid = reinterpret_cast<decltype(&GetSidSubAuthority)>(GetProcAddress(api, "GetSidSubAuthority"));
  std::optional<bool> elevated;
  HANDLE token{};
  if (open && query && count && rid && open(GetCurrentProcess(), TOKEN_QUERY, &token)) {
    alignas(TOKEN_MANDATORY_LABEL) unsigned char buffer[sizeof(TOKEN_MANDATORY_LABEL) + SECURITY_MAX_SID_SIZE]{};
    DWORD used{};
    if (query(token, TokenIntegrityLevel, buffer, sizeof(buffer), &used)) {
      const auto sid = reinterpret_cast<const TOKEN_MANDATORY_LABEL*>(buffer)->Label.Sid;
      if (sid && *count(sid)) elevated = *rid(sid, *count(sid) - 1) >= SECURITY_MANDATORY_HIGH_RID;
    }
    CloseHandle(token);
  }
  FreeLibrary(api);
  return elevated;
}

bool same_path(const std::filesystem::path& a, const std::filesystem::path& b) {
  const auto left = a.lexically_normal().make_preferred();
  const auto right = b.lexically_normal().make_preferred();
  return CompareStringOrdinal(left.c_str(), -1, right.c_str(), -1, TRUE) == CSTR_EQUAL;
}
// Writes `text` to `relative` unless the file already holds exactly that (no-op starts write nothing).
void write_if_changed(const std::filesystem::path& root, std::string_view relative, const std::string& text) {
  fs::refuse_links(root, relative);
  const auto path = fs::join(root, relative);
  const auto info = fs::stat(path);
  if (info.exists && !info.directory && info.size == text.size() && fs::read_file(path, text.size() + 1) == text) return;
  fs::write_atomic(fs::win32(), path, text);
}
std::string options(const std::vector<std::string>& args) {
  std::string result;
  for (const auto& arg : args) { if (!result.empty()) result += ' '; result += arg; }
  return result;
}
void release_vram_pins(std::array<HANDLE, 3>& pins) noexcept {
  for (auto& h : pins) {
    if (h && h != INVALID_HANDLE_VALUE) CloseHandle(h);
    h = nullptr;
  }
}

void write_vram_layer(const std::filesystem::path& root, bool low, std::array<HANDLE, 3>& pins) {
  const auto pin = [&](unsigned index, std::string_view path, bool directory) {
    auto& h = pins[index];
    const DWORD flags = FILE_FLAG_OPEN_REPARSE_POINT | (directory ? FILE_FLAG_BACKUP_SEMANTICS : 0);
    h = CreateFileW(fs::long_path(fs::join(root, path)).c_str(), directory ? FILE_READ_ATTRIBUTES : GENERIC_READ,
                    FILE_SHARE_READ, nullptr, OPEN_EXISTING, flags, nullptr);
    BY_HANDLE_FILE_INFORMATION info{};
    if (h == INVALID_HANDLE_VALUE || !GetFileInformationByHandle(h, &info) ||
        (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) || bool(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != directory)
      throw std::runtime_error("cannot pin the generated VRAM layer or its folder");
  };
  pin(0, "native-loader", true);
  pin(1, activate::kLayerFolder, true);
  fs::refuse_links(root, performance::kVramLayer);
  const std::string text = low ? "rtx.lowMemoryGpu = True\r\n" : "rtx.lowMemoryGpu = False\r\n";
  fs::write_atomic(fs::win32(), fs::join(root, performance::kVramLayer), text);
  // Check the just-published bytes and retain the file and directory names through the
  // game's deferred creation of its D3D device.
  pin(2, performance::kVramLayer, false);
  char bytes[64]{};
  DWORD count{};
  if (!ReadFile(pins[2], bytes, sizeof(bytes), &count, nullptr) || std::string_view(bytes, count) != text)
    throw std::runtime_error("published VRAM layer changed before the runtime could read it");
}
}  // namespace

RuntimeActivation::~RuntimeActivation() { if (!committed_) rollback_guarded(*this); }
double RuntimeActivation::elapsed_ms() const noexcept {
  return started_ ? std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - began_).count() : 0;
}
bool RuntimeActivation::rollback() noexcept {
  if (committed_) return true;
  bool ok = true;
  if (hooks_installed_) {
    modules::uninstall();
    hooks_installed_ = false;
  }
  while (!preloaded_.empty()) {
    if (!FreeLibrary(preloaded_.back())) ok = false;
    preloaded_.pop_back();
  }
  if (runtime_) { if (FreeLibrary(runtime_)) runtime_ = nullptr; else ok = false; }
  mounts_.reset();
  release_vram_pins(vram_pins_);
  if (directory_changed_) { if (SetDllDirectoryW(nullptr)) directory_changed_ = false; else ok = false; }
  if (dll_directory_) { if (RemoveDllDirectory(dll_directory_)) dll_directory_ = nullptr; else ok = false; }
  if (vulkan_) { if (FreeLibrary(vulkan_)) vulkan_ = nullptr; else ok = false; }
  if (!command_line_.restore()) ok = false;
  for (auto it = environment_.rbegin(); it != environment_.rend(); ++it) {
    if (!it->attempted) continue;
    if (SetEnvironmentVariableW(it->name.c_str(), it->previous ? it->previous->c_str() : nullptr)) it->attempted = false;
    else ok = false;
  }
  return ok;
}
bool rollback_guarded(RuntimeActivation& activation) noexcept {
  __try { return activation.rollback(); }
  __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
void RuntimeActivation::commit(status::Activation& report) noexcept {
  command_line_.commit();
  committed_ = true;  // no later reporting failure can roll back a signed write
  if (mounts_) {
    const auto* owner = mounts_.release();  // the process keeps the checked archive handles
    current_enhancements.store(owner->get(), std::memory_order_release);
    report.enhancements_active = true;
  }
  if (signed_prepared_) modules::publish_signed();
}

std::vector<std::string> session_cvars(const std::filesystem::path& root, bool rtx, const session::Values& cvars,
                                       status::Session& report) {
  fs::refuse_links(root, session::kRecordPath);
  const auto record_path = fs::join(root, session::kRecordPath);
  std::optional<session::Record> record;
  if (fs::stat(record_path).exists) record = session::parse_record(fs::read_file(record_path, 1 << 20));
  fs::refuse_links(root, session::kConfigCfg);
  const auto config_path = fs::join(root, session::kConfigCfg);
  std::map<std::string, std::string> config;
  if (fs::stat(config_path).exists) config = session::parse_config(fs::read_file(config_path, 8 << 20));
  const auto plan = session::plan(rtx, cvars, record, config);
  const auto write_cfg = [&](std::string_view relative, const session::Values& values, std::string_view purpose) {
    if (!session::ours_or_absent(fs::join(root, relative))) {
      throw std::runtime_error(std::string(relative) + " exists and was not written by the loader");
    }
    write_if_changed(root, relative, session::cfg_text(values, purpose));
  };
  if (plan.write_session) write_cfg(session::kSessionCfg, plan.session, "RTX session");
  if (plan.write_restore) write_cfg(session::kRestoreCfg, plan.restore, "restore after RTX");
  if (plan.record.empty()) {
    if (fs::stat(record_path).exists) fs::win32().remove_file(record_path);
  } else {
    write_if_changed(root, session::kRecordPath, session::serialize(session::Record{plan.record, false, plan.record_session}));
  }
  report.cvars = plan.write_session ? plan.session.size() : 0;
  report.cvars_exec = plan.write_session ? "nativeloader_session.cfg" : "";
  report.recorded = plan.record.size();
  report.restore_values = plan.write_restore ? plan.restore.size() : 0;
  report.restore_exec = plan.write_restore ? "nativeloader_restore.cfg" : "";
  return plan.exec_args;
}

void mark_restore_issued(const std::filesystem::path& root) {
  auto record = session::parse_record(fs::read_file(fs::join(root, session::kRecordPath), 1 << 20));
  record.restore_issued = true;
  write_if_changed(root, session::kRecordPath, session::serialize(record));
}

bool RuntimeActivation::apply(const std::filesystem::path& root, const journal::Generation& generation,
                              status::Activation& report, status::Session& session, const config::Config& config,
                              const std::vector<std::pair<std::filesystem::path, std::filesystem::path>>& read_redirects,
                              std::shared_ptr<const enhancements::Registry> mounts) {
  began_ = std::chrono::steady_clock::now();
  started_ = true;
  const auto& plan = report.plan;
  if (!plan.runtime_dll.empty()) {
    report.runtime_dll = fs::utf8(std::filesystem::absolute(fs::join(root, plan.runtime_dll)));
    report.runtime_folder = fs::utf8(std::filesystem::absolute(fs::join(root, plan.runtime_dir)));
  }
  report.reason = plan.reason;
  if (!plan.activate) { report.elapsed_ms = elapsed_ms(); return false; }
  if (plan.reset_gpu_crash_dumps) {
    try { gpu_diagnostics::reset_next_start(root); }
    catch (const std::exception& error) {
      session.notes.push_back(std::string("GPU diagnostics next_start was not rearmed: ") + error.what());
    }
  }
  const auto fail = [&](std::string reason, DWORD error = 0) {
    report.outcome = "failed";
    report.reason = std::move(reason);
    report.windows_error = error;
    report.rolled_back = touched_;
    if (!rollback_guarded(*this)) report.reason += "; activation rollback failed";
    report.environment_set.clear();
    report.arguments_added.clear();
    report.vulkan_path.clear();
    report.reshade.rolled_back();
    report.elapsed_ms = elapsed_ms();
    return false;
  };

  wchar_t cwd[32768]{};
  const DWORD cwd_size = GetCurrentDirectoryW(32768, cwd);
  if (!cwd_size || cwd_size >= 32768 || !same_path(std::filesystem::absolute(root), std::filesystem::path(cwd)))
    return fail("working directory is not the game root");
  const auto dll = std::filesystem::absolute(fs::join(root, plan.runtime_dll)).lexically_normal();
  if (dll.native().size() >= MAX_PATH) return fail("runtime d3d9.dll path does not fit MAX_PATH");
  // Every file this start loads or hands to the runtime must be as deployed: the size and time the
  // journal recorded. A file changed since (in place, or while a second instance kept this start from
  // deploying) is not loaded (R1-008). Deployment checked the SHA-256 of everything it placed;
  // hashing the whole runtime (about 1 GiB) again at every start would cost seconds.
  const auto check_record = [&](const journal::File& record) {
    fs::refuse_links(root, record.path);
    const auto file = fs::stat(fs::join(root, record.path));
    if (!file.exists || file.directory || file.link || file.size != record.size || file.mtime != record.mtime)
      throw std::runtime_error("activation file is absent or changed since it was deployed: " + record.path);
  };
  const auto check_file = [&](const std::string& relative) {
    const auto key = paths::fold(relative);
    const auto record = std::find_if(generation.files.begin(), generation.files.end(), [&](const auto& item) {
      return paths::fold(item.path) == key;
    });
    if (record == generation.files.end()) throw std::runtime_error("activation file is not recorded in the journal: " + relative);
    check_record(*record);
  };
  check_file(plan.runtime_dll);
  const auto runtime = std::find_if(generation.packages.begin(), generation.packages.end(), [&](const auto& package) {
    return package.id == plan.runtime_id && package.remix.has_value();
  });
  if (runtime == generation.packages.end()) return fail("runtime package is absent from the committed generation");
  bool recipe_owner = false;
  if (runtime->id == client::kPackage && config.from_file && config.enabled && config.remix_enabled) {
    try {
      recipe_owner = render_recipes::unique_owner(generation, *runtime, plan.runtime_dll) && client::allowed_runtime_source(root, config, *runtime);
      if (!recipe_owner && plan.allow_secure_rtx_render_patches)
        session.notes.push_back("Render recipes: using manifest patches (ambiguous runtime ownership or source outside the allowlist)");
    } catch (const std::exception&) {
      session.notes.push_back("Render recipes: cannot identify the runtime source; using manifest patches");
    }
  }
  const auto recipe_path = paths::fold(runtime->payload + "/" + std::string(render_recipes::kPath));
  const auto signature_path = recipe_path + ".sig";
  // ADR 0323: a loader update the package delivers is read and checked only when the player reviews it; damage to
  // those files costs the update, never this start.
  const auto delivered_update = paths::fold(runtime->payload + "/loader/");
  for (const auto& record : generation.files) {
    if (runtime->payload.empty() || !paths::within(record.path, runtime->payload)) continue;
    // Optional signed metadata has its own size/SHA-256 check. Damage to it must cost only the file.
    if (recipe_owner && record.package == runtime->id &&
        (record.path.size() == recipe_path.size() || record.path.size() == signature_path.size())) {
      const auto folded = paths::fold(record.path);
      if (folded == recipe_path || folded == signature_path) continue;
    }
    // Only the four names a delivered update has (M2); any other file there is checked like the rest of the payload.
    if (record.package == runtime->id && record.path.size() > delivered_update.size() &&
        paths::fold(record.path).starts_with(delivered_update) &&
        updater::delivered_name(std::string_view(record.path).substr(delivered_update.size())))
      continue;
    check_record(record);
  }
  for (const auto& layer : runtime->remix->rtx_conf_layers) check_file(runtime->payload + '/' + layer);
  for (const auto& layer : runtime->remix->dxvk_conf_layers) check_file(runtime->payload + '/' + layer);
  for (const auto& item : plan.module_overrides) check_file(item.file);

  const auto layer_folder = [&] {
    const std::string folder(activate::kLayerFolder);
    fs::refuse_links(root, folder);
    if (!fs::stat(fs::join(root, folder)).exists) fs::win32().create_directory(fs::join(root, folder));
  };
  // The package's layers reach the runtime as copies with short names (ADR 0036, R3-017), written from
  // the files just checked, byte for byte. One that cannot be written is replaced by its source in the
  // lists, which may then be too long for the runtime; a note says so.
  std::vector<std::string> unwritten;
  for (const auto& layer : plan.layer_copies) {
    try {
      layer_folder();
      write_if_changed(root, layer.copy, fs::read_file(fs::join(root, layer.source), std::size_t{1} << 24));
    } catch (const std::exception& error) {
      unwritten.push_back(layer.copy);
      session.notes.push_back("the Remix layer " + layer.copy + " was not written (" + error.what() + "); the runtime reads " +
                              layer.source + " instead");
    }
  }
  if (!unwritten.empty()) activate::use_sources(report.plan, unwritten);

  if (plan.low_tier_fallback) {
    try {
      layer_folder();
      write_if_changed(root, activate::kTierLayer, activate::low_tier_layer_text());
    } catch (const std::exception& error) {
      activate::disable_performance_tier(report.plan, std::string("the built-in low-tier Remix layer was not written: ") + error.what());
    }
  }

  if (plan.performance_tier.vram_layer_listed) {
    try {
      layer_folder();
      write_vram_layer(root, *plan.performance_tier.low_memory_gpu, vram_pins_);
    } catch (const std::exception& error) {
      release_vram_pins(vram_pins_);
      activate::disable_vram_layer(report.plan, std::string("VRAM default unavailable: ") + error.what());
    }
  }

  // Without an NVIDIA GPU, the loader's own Remix layer (ADR 0030), which DXVK_CONFIG_FILE lists. A
  // layer that cannot be written costs Remix's automatic preset, not the session (Remix skips a missing file).
  if (plan.non_nvidia) {
    try {
      layer_folder();
      write_if_changed(root, activate::kNonNvidiaLayer, activate::non_nvidia_layer_text());
    } catch (const std::exception& error) {
      session.notes.push_back(std::string("the non-NVIDIA Remix layer was not written: ") + error.what());
    }
  }

  // The memory profile's runtime budgets (R13, ADR 0101). A layer that cannot be written leaves the
  // runtime its own automatic budgets; an older memory.conf must not be read instead.
  if (!plan.memory.layer.empty()) {
    try {
      layer_folder();
      write_if_changed(root, activate::kMemoryLayer, memory_profile::layer_text(plan.memory));
    } catch (const std::exception& error) {
      activate::disable_memory_layer(report.plan, std::string("the memory layer was not written: ") + error.what());
    }
  }

  if (plan.gpu_crash_dumps) {
    try {
      const auto path = gpu_diagnostics::prepare(root);
      for (auto& [name, value] : report.plan.env) if (name == gpu_diagnostics::kDumpVariable) value = path;
      // Claim only after preparing the layer and destination, before the runtime can crash during
      // initialization. CREATE_NEW makes simultaneous game starts share a single next_start request.
      if (plan.gpu_crash_dumps_once && !gpu_diagnostics::consume_next_start(root))
        activate::disable_gpu_crash_dumps(report.plan, "GPU diagnostics next_start was claimed by another start; continuing without diagnostics");
    } catch (const std::exception& error) {
      activate::disable_gpu_crash_dumps(report.plan, std::string("GPU diagnostics were not enabled: ") + error.what());
    }
  }

  // Capture every previous value and allocate every new value before applying the first setting.
  environment_.reserve(plan.env.size());
  for (const auto& [name, value] : plan.env) {
    const auto previous = activate::environment_value(name);
    environment_.push_back({wide(name), wide(value), previous ? std::optional(wide(*previous)) : std::nullopt, false});
  }
  for (auto& variable : environment_) {
    touched_ = true;
    variable.attempted = true;
    if (!SetEnvironmentVariableW(variable.name.c_str(), variable.value.c_str())) {
      const auto error = GetLastError();
      return fail("SetEnvironmentVariableW failed", error);
    }
  }
  // Session console variables (M5): record the user's values, write the session cfg, +exec it. A
  // failure here costs the variables, not the session.
  std::vector<std::string> arguments = plan.launch_args;
  if (!plan.session_cvars.empty()) {
    try {
      const auto exec = session_cvars(root, true, plan.session_cvars, session);
      arguments.insert(arguments.end(), exec.begin(), exec.end());
    } catch (const std::exception& error) {
      session.notes.push_back(std::string("session console variables not applied: ") + error.what());
    }
  }
  const std::wstring original_command_line(GetCommandLineW());
  const auto backend_selection = backend::select(original_command_line, true);
  command_line_ = backend_selection.changed
      ? cmdline::rewrite_arguments(original_command_line, backend_selection.line, arguments)
      : cmdline::append_arguments(arguments);
  if (!command_line_.ok) {
    report.fallback_launch_options = options(plan.launch_args);
    return fail("command-line swap refused: " + command_line_.detail);
  }
  if (!arguments.empty() || backend_selection.changed) touched_ = true;
  if (plan.prefer_system_vulkan) {
    const auto path = system_directory() / L"vulkan-1.dll";
    vulkan_ = LoadLibraryW(path.c_str());
    if (!vulkan_) { const auto error = GetLastError(); return fail("System32 vulkan-1.dll preload failed", error); }
    report.vulkan_path = fs::utf8(path);
    touched_ = true;
  }
  // The runtime folder first among the PATH entries (ADR 0010), for bare-name loads early in the start.
  // It does not last: the process's PATH is rewritten without it before the runtime's late loads, which
  // are preloaded below instead (ADR 0030, RESEARCH.md section 27). SetDllDirectoryW would also take the
  // working directory out of the search, and the RTX fixes look up their engine modules as
  // "bin/win64/<name>.dll" relative to it (RESEARCH.md section 13).
  {
    const auto previous = activate::environment_value("PATH");
    std::wstring value = dll.parent_path().native();
    if (previous && !previous->empty()) value += L";" + wide(*previous);
    environment_.push_back({L"PATH", value, previous ? std::optional(wide(*previous)) : std::nullopt, true});
    touched_ = true;
    if (!SetEnvironmentVariableW(L"PATH", value.c_str())) { const auto error = GetLastError(); return fail("PATH update failed", error); }
  }
  // The runtime folder as a user folder too: loads that search the "safe" set (LOAD_LIBRARY_SEARCH_USER_DIRS,
  // or every load once some module calls SetDefaultDllDirectories, as Chromium's code in GMod can) read
  // it; the standard search does not (RESEARCH.md section 27).
  dll_directory_ = AddDllDirectory(dll.parent_path().c_str());
  if (dll_directory_) touched_ = true;
  else session.notes.push_back("AddDllDirectory for the runtime folder failed (Windows error " + std::to_string(GetLastError()) +
                               "); loads that search user folders will not find the runtime's DLLs");

  // ReShade (ADR 0028): the package's Vulkan layer, with its own settings folder, for this session.
  // The Vulkan loader reads the layer variables when the runtime creates its instance, ReShade its
  // base path when the layer loads. A ReShade that cannot be prepared costs ReShade, not the session.
  auto& shade = report.reshade;
  if (shade.plan.enable) {
    std::vector<std::pair<std::string, std::wstring>> values;
    try {
      check_file(shade.plan.layer_manifest);
      check_file(shade.plan.library);
      const auto folder = std::filesystem::absolute(fs::join(root, reshade::kFolder)).lexically_normal();
      const auto layers = std::filesystem::absolute(fs::join(root, shade.plan.layer_dir)).lexically_normal();
      if (folder.native().find(L';') != std::wstring::npos || layers.native().find(L';') != std::wstring::npos)
        throw std::runtime_error("the game's path holds a ';', which the Vulkan loader takes for a list separator");
      const auto prepared = reshade::prepare(root, shade.plan.settings, shade.plan.source);
      shade.folder = fs::utf8(folder);
      shade.settings = prepared.settings;
      shade.presets = prepared.presets;
      shade.notes = prepared.notes;
      // Vulkan ignores VK_ADD_LAYER_PATH whenever VK_LAYER_PATH exists. Preserve the user's
      // override (including the otherwise significant empty value) and never create one by default.
      const auto listed_first = [](const std::wstring& ours, const std::optional<std::string>& previous) {
        if (!previous || previous->empty()) return ours;
        auto list = ours + L";" + wide(*previous);
        if (list.size() >= 32767) throw std::runtime_error("the combined Vulkan layer list is too long");
        return list;
      };
      shade.high_integrity = high_integrity();
      shade.disable_filter = GetEnvironmentVariableW(L"VK_LOADER_LAYERS_DISABLE", nullptr, 0) > 1;
      if (const auto paths = activate::environment_value("VK_LAYER_PATH")) {
        shade.layer_path_override = true;
        values.emplace_back("VK_LAYER_PATH", listed_first(layers.native(), paths));
      } else {
        values.emplace_back("VK_ADD_LAYER_PATH", listed_first(layers.native(), activate::environment_value("VK_ADD_LAYER_PATH")));
      }
      values.emplace_back("VK_INSTANCE_LAYERS", listed_first(wide(shade.plan.layer_name), activate::environment_value("VK_INSTANCE_LAYERS")));
      if (activate::environment_value("RESHADE_BASE_PATH_OVERRIDE"))
        shade.notes.push_back("RESHADE_BASE_PATH_OVERRIDE already set, using native-loader/reshade for this process");
      values.emplace_back("RESHADE_BASE_PATH_OVERRIDE", folder.native());
      if (!activate::environment_value(std::string(reshade::kGlobalLayerOff))) values.emplace_back(reshade::kGlobalLayerOff, L"1");
    } catch (const std::exception& error) {
      shade.outcome = "failed";
      shade.reason = std::string("ReShade not enabled: ") + error.what();
      values.clear();
    }
    if (!values.empty()) {
      // The renderer creates Vulkan later. session.json records mapping of the actual layer DLL.
      shade.outcome = "requested";
      shade.reason = shade.plan.reason;
    }
    for (const auto& [name, value] : values) {
      const auto previous = activate::environment_value(name);
      environment_.push_back({wide(name), value, previous ? std::optional(wide(*previous)) : std::nullopt, true});
      touched_ = true;
      if (!SetEnvironmentVariableW(wide(name).c_str(), value.c_str())) {
        const auto error = GetLastError();
        return fail("SetEnvironmentVariableW failed for " + name, error);
      }
      // Report the portion we supplied. Inherited search paths stay private.
      shade.environment.emplace_back(name, fs::utf8(std::filesystem::path(value.substr(0, value.find(L';')))));
    }
  }

  // Patch sets and module overrides (M5) for the engine DLLs that load after this point, and what
  // binary modules need loaded before them (ADR 0024).
  const auto describe_session = [&](modules::Setup& setup) {
    setup.root = std::filesystem::absolute(root);
    setup.session_json_base = "  \"process_id\": " + std::to_string(GetCurrentProcessId()) + ",\n";
    if (shade.outcome == "requested") {
      setup.reshade_library = fs::join(setup.root, shade.plan.library).lexically_normal();
      setup.session_json_base += "  \"session_token\": " + json::quote(memory::process_token()) + ",\n";
    }
  };
  auto redirects = read_redirects;
  // Tier copies/fallbacks have now been prepared. The menu must describe this effective plan,
  // including a failed tier write, rather than a second hardware/config preview.
  const auto menu = presentation::prepare_main_menu(root, generation, &plan);
  for (const auto& redirect : menu.redirects) redirects.emplace_back(redirect.source, redirect.replacement);
  for (const auto& note : menu.notes) session.notes.push_back(note);
  if (!plan.patch_sets.empty() || !plan.module_overrides.empty() || !plan.module_dependencies.empty() || !redirects.empty()) {
    modules::Setup setup;
    describe_session(setup);
    setup.read_redirects = std::move(redirects);
    const bool general_patches = !plan.patch_sets_need_insecure || cmdline::has_arg(GetCommandLineW(), L"-insecure");
    std::size_t skipped_patches = 0;
    // Classify the complete manifest set before filtering any patch: ADR 0052 hashes the ordered group.
    for (const auto& set : plan.patch_sets) {
      const bool reviewed = plan.allow_secure_rtx_render_patches && client::secure_render_patch_set(set.package, set.set);
      if (!general_patches && !reviewed) { ++skipped_patches; continue; }
      setup.patch_sets.push_back({set.set, recipe_owner && reviewed, {}});
      session.patches += set.set.patches.size();
    }
    session.patches_allowed = !setup.patch_sets.empty();
    if (!general_patches && session.patches_allowed) session.notes.push_back("reviewed RTX rendering patches enabled without -insecure");
    if (skipped_patches) session.notes.push_back("other patch sets not applied: they need -insecure (config patch_sets.require_insecure)");
    for (const auto& item : plan.module_overrides) {
      setup.overrides.emplace_back(item.module, std::filesystem::absolute(fs::join(root, item.file)).lexically_normal());
      session.overrides.push_back(item.module);
    }
    for (const auto& item : plan.module_dependencies) {
      std::vector<std::filesystem::path> files;
      for (const auto& file : session::deployed_files(generation, root, item.load_first, session.notes)) {
        files.push_back(std::filesystem::absolute(fs::join(root, file)).lexically_normal());
      }
      setup.dependencies.emplace_back(std::filesystem::absolute(fs::join(root, item.module)).lexically_normal(), std::move(files));
      session.module_dependencies.push_back(item.module);
    }
    std::string error;
    if (!setup.patch_sets.empty() || !setup.overrides.empty() || !setup.dependencies.empty() || !setup.read_redirects.empty()) {
      // Owned before the call: install() can fail after publishing hooks, and rollback must undo them
      // then too (R1-002); uninstall() is safe whatever install() got to.
      hooks_installed_ = true;
      touched_ = true;
      if (!modules::install(std::move(setup), error)) return fail("module hooks: " + error);
      session.hooks = "installed";
    } else {
      session.hooks = "not needed";
    }
  } else {
    session.hooks = "not needed";
  }
  for (const auto& note : plan.notes) session.notes.push_back(note);
  runtime_ = LoadLibraryExW(dll.c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
  if (!runtime_) {
    const DWORD error = GetLastError();
    const auto system = system_directory();
    for (const char* name : {"msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll", "vulkan-1.dll"}) {
      if (GetFileAttributesW((system / wide(name)).c_str()) == INVALID_FILE_ATTRIBUTES)
        report.missing_system_dependencies.emplace_back(name);
    }
    return fail("runtime LoadLibraryExW failed (Windows error " + std::to_string(error) + ")", error);
  }
  wchar_t loaded[32768]{};
  const DWORD loaded_length = GetModuleFileNameW(runtime_, loaded, 32768);
  if (!loaded_length || loaded_length >= 32768 || !same_path(dll, std::filesystem::path(loaded)))
    return fail("loaded d3d9.dll does not match the selected runtime path");
  // shaderapidx9.dll imports "d3d9.dll" by base name; that must now resolve to this module. A
  // d3d9.dll loaded before the entry point (from elsewhere) would win the binding instead.
  if (GetModuleHandleW(L"d3d9.dll") != runtime_)
    return fail("another d3d9.dll was already loaded; the engine would bind to it, not the runtime");
  if (mounts && mounts->count() && enhancements::supported(generation) && plan.runtime_id == client::kPackage) {
    if (!install_textures(runtime_, root, *mounts))
      return fail("the selected runtime could not register the checked Workshop enhancement archives");
    session.notes.push_back("Registered " + std::to_string(mounts->count()) + " files in " +
        std::to_string(mounts->archives()) + " Workshop enhancement archives (" + std::to_string(mounts->bytes()) +
        " bytes served directly, " + std::to_string(mounts->cache_hits()) + " archive verification receipts reused)");
    mounts_ = std::make_unique<std::shared_ptr<const enhancements::Registry>>(std::move(mounts));
  }
  // The runtime's late bare-name loads (ADR 0030): the fork probes its FSR DLL by name when it creates
  // the device, and NRC loads CUDA's runtime and compiler by name seconds later. By then no search finds
  // the runtime folder: the game's loads use the standard search, which never reads an AddDllDirectory
  // folder, and the process's PATH has been rewritten without it (RESEARCH.md section 27). Loaded now,
  // by absolute path (checked as deployed above), the late loads bind to these modules. One that does not
  // load costs its feature, as before, not the session.
  for (const auto& relative : plan.preload) {
    const auto file = std::filesystem::absolute(fs::join(root, relative)).lexically_normal();
    if (HMODULE module = LoadLibraryExW(file.c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH)) {
      preloaded_.push_back(module);
      report.preloaded.push_back(fs::utf8(file));
    } else {
      session.notes.push_back("could not load " + fs::utf8(file.filename()) + " with the runtime (Windows error " +
                              std::to_string(GetLastError()) + "); the runtime will not find it later either");
    }
  }
  report.outcome = "active";
  if (backend_selection.changed)
    session.notes.push_back("RTX compatibility: shader API selection uses stock shaderapidx9 for this process; launch settings are unchanged");
  report.reason = plan.reason;
  report.environment_set = plan.env;
  report.arguments_added = arguments;
  report.elapsed_ms = elapsed_ms();
  // The runtime is now the actual process d3d9. No signed file can affect a failed or vanilla start.
  // Engine mapping, including DllMain, follows this startup callback. An earlier mapping sees the
  // original manifest policy and is never revisited; subsequent mappings see one immutable selection.
  if (recipe_owner && plan.allow_secure_rtx_render_patches) {
    try {
      auto verified = render_recipes::load(root, generation, *runtime);
      if (!hooks_installed_) {
        modules::Setup setup;
        describe_session(setup);
        std::string error;
        hooks_installed_ = true;  // include an interrupted install in activation rollback
        if (!modules::install(std::move(setup), error)) {
          hooks_installed_ = false;  // install undoes a normal refusal
          throw std::runtime_error("module hooks: " + error);
        }
        session.hooks = "installed";
      }
      auto ready = session;
      ready.render_recipes = verified.receipt;
      ready.render_recipe_not_applicable = verified.skipped;
      ready.notes.insert(ready.notes.end(), verified.notes.begin(), verified.notes.end());
      ready.notes.push_back("Render recipes: sequence " + std::to_string(verified.receipt.sequence) + " verified by " + verified.receipt.key);
      ready.patches = modules::prepare_signed(verified);
      ready.patches_allowed = ready.patches != 0;
      static_assert(std::is_nothrow_move_assignable_v<status::Session>);
      session = std::move(ready);
      signed_prepared_ = true;
    } catch (const std::exception& error) {
      session.notes.push_back(std::string("Render recipes: using manifest patches (") + error.what() + ")");
    }
  }
  return true;
}

// Only content-addressed Hotloader packets from this game session can be read.
// No Lua-controlled file path, offset in an archive or user-supplied handle.
extern "C" __declspec(dllexport) std::uint32_t WINAPI NativeLoaderReadPackedV1(
    const char* name, std::uint32_t length, std::uint64_t packed, std::uint64_t offset,
    void* output, std::uint32_t count) noexcept {
  if (!name || length != 64) return 0;
  const auto* registry = current_enhancements.load(std::memory_order_acquire);
  return registry ? registry->read_packed({name, length}, packed, offset, output, count) : 0;
}
extern "C" __declspec(dllexport) std::uint32_t WINAPI NativeLoaderReadDdsV1(
    const char* path, std::uint32_t length, std::uint64_t offset, void* output, std::uint32_t count,
    std::uint64_t* size, char* digest_out) noexcept {
  if (!path || !length || length > paths::kMaxPathBytes) return 0;
  const auto* registry = current_enhancements.load(std::memory_order_acquire);
  return registry ? registry->read_dds({path, length}, offset, output, count, size, digest_out) : 0;
}
}  // namespace nl::proxy
