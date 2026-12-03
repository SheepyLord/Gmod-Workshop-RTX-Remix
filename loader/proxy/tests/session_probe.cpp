#include "session_probe.h"
#include "nl/fs.h"
#include "nl/json.h"
#include "nl/status.h"
#include <filesystem>
#include <fstream>
#include <string>

namespace {
std::string utf8(std::wstring_view text) { return nl::fs::utf8(std::filesystem::path(text)); }
std::string module_path(HMODULE module) {
  if (!module) return {};
  wchar_t buffer[32768]{};
  const auto length = GetModuleFileNameW(module, buffer, 32768);
  return length && length < 32768 ? utf8({buffer, length}) : std::string{};
}
std::string call_text(HMODULE module, const char* name) {
  if (!module) return {};
  const auto function = reinterpret_cast<const char* (*)()>(GetProcAddress(module, name));
  return function ? std::string(function()) : std::string{};
}
// The host exits immediately after its probe, unlike a playing game. Wait for the actual
// observations requested by this fixture so process exit cannot kill the report writer mid-flush.
void await_report(bool engine_loaded, bool dependency, bool retried, bool redirected) {
  const auto root = std::filesystem::current_path();
  const auto dir = root / "garrysmod/data/native-loader";
  std::size_t patches = 0, deps = 0, hidden = 0;
  try {
    const auto start = nl::json::parse(nl::fs::read_file(dir / "status.json", 1 << 20));
    if (start.find("process_id")->as_int() != GetCurrentProcessId()) return;
    const auto& session = *start.find("session");
    patches = engine_loaded && session.find("patches_allowed")->as_bool() ? 1 : 0;
    if (dependency && !session.find("module_dependencies")->as_array().empty()) deps = retried ? 2 : 1;
    if (!session.find("hidden_addons")->as_array().empty()) hidden = 1;
  } catch (...) { return; }
  wchar_t expected[12]{};
  if (GetEnvironmentVariableW(L"NL_M5_EXPECT_PATCH_ROWS", expected, 12)) patches = wcstoul(expected, nullptr, 10);
  if (!patches && !deps && !hidden && !redirected) return;
  for (unsigned i = 0; i < 300; ++i) {
    try {
      const auto report = nl::json::parse(nl::fs::read_file(dir / "session.json", 4 << 20));
      if (report.find("process_id")->as_int() == GetCurrentProcessId() &&
          report.find("patches")->as_array().size() >= patches &&
          report.find("module_dependencies")->find("loaded")->as_array().size() >= deps &&
          report.find("hidden_addons")->find("left_out")->as_array().size() >= hidden &&
          (!redirected || !report.find("overrides")->as_array().empty())) return;
    } catch (...) {}
    Sleep(10);
  }
}
}  // namespace

int session_probe(const wchar_t* output, const wchar_t* bin) {
  SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX);
  const std::filesystem::path folder(bin);
  // The engine loads its DLLs by full path; filesystem_stdio uses LoadLibraryExA with this flag.
  const HMODULE engine = LoadLibraryW((folder / L"engine.dll").c_str());
  const std::string shader_path = nl::fs::utf8(folder / L"stdshader_dx6.dll");
  const HMODULE shader = LoadLibraryExA(shader_path.c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
  const DWORD shader_error = shader ? 0 : GetLastError();
  // R19 (proxy F-05): a caller that passes a LOAD_LIBRARY_SEARCH_* flag gets the override too.
  const HMODULE shader_search = LoadLibraryExA(shader_path.c_str(), nullptr, LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
  const DWORD shader_search_error = shader_search ? 0 : GetLastError();
  // GMod's add-on searches (ADR 0013): relative to the working directory (the game root) for the A
  // functions, absolute for the W ones; and a folder that is not garrysmod\addons.
  std::string addons_a, addons_w, other_a;
  std::string grant_a, grant_w, grant_disk;
  if (const HMODULE filesystem = LoadLibraryW((folder / L"filesystem_stdio.dll").c_str())) {
    const auto list_a = reinterpret_cast<const char* (*)(const char*)>(GetProcAddress(filesystem, "nl_m5_list_a"));
    const auto list_w = reinterpret_cast<const char* (*)(const wchar_t*)>(GetProcAddress(filesystem, "nl_m5_list_w"));
    const auto root = folder.parent_path().parent_path();
    if (list_a) addons_a = list_a("garrysmod\\addons\\*");
    if (list_w) addons_w = list_w((root / L"garrysmod" / L"addons" / L"*").c_str());
    if (list_a) other_a = list_a("garrysmod\\cfg\\*");
    const auto status = nl::fs::join(root, nl::status::kPath);
    if (nl::fs::stat(status).exists) {
      const auto report = nl::json::parse(nl::fs::read_file(status, 8 * 1024 * 1024));
      const auto* token = report.find("session_token");
      if (token && token->is_string()) {
        const std::string marker = "accelerator-" + token->as_string() + ".txt";
        if (list_a) grant_a = list_a(("garrysmod\\data\\native-loader\\status.json\\" + marker).c_str());
        if (list_w) {
          grant_w = list_w((status / marker).c_str());
          grant_disk = list_w((status.parent_path() / marker).c_str());
        }
      }
    }
  }
  // A binary module loaded the way GMod's lua_shared.dll loads one for require() (ADR 0024),
  // relative to the working directory (the game root).
  std::string dep_module, dep_retry;
  if (const HMODULE lua_shared = LoadLibraryW((folder / L"lua_shared.dll").c_str())) {
    const auto require = reinterpret_cast<const char* (*)(const char*)>(GetProcAddress(lua_shared, "nl_dep_require"));
    // R19 (proxy F-04): with NL_M5_DEP_RETRY set, the module's runtime is away for a first require,
    // as when a scanner holds it for a moment, and back for the second.
    const auto runtime = folder.parent_path().parent_path() / L"garrysmod" / L"lua" / L"bin" / L"nl_dep_runtime_win64.dll";
    const auto aside = std::filesystem::path(runtime.wstring() + L".aside");
    if (require && GetEnvironmentVariableW(L"NL_M5_DEP_RETRY", nullptr, 0) && MoveFileW(runtime.c_str(), aside.c_str())) {
      dep_retry = require("garrysmod\\lua\\bin\\gmcl_nl_dep_win64.dll");
      MoveFileW(aside.c_str(), runtime.c_str());
    }
    if (require) dep_module = require("garrysmod\\lua\\bin\\gmcl_nl_dep_win64.dll");
  }
  std::string out = "{\n  \"process_id\": " + std::to_string(GetCurrentProcessId()) +
                    ",\n  \"command_line_w\": " + nl::json::quote(utf8(GetCommandLineW())) +
                    ",\n  \"engine_path\": " + nl::json::quote(module_path(engine)) +
                    ",\n  \"engine_at_attach\": " + nl::json::quote(call_text(engine, "nl_m5_at_attach")) +
                    ",\n  \"reviewed_lighting_at_attach\": " + nl::json::quote(call_text(engine, "nl_lighting_seen")) +
                    ",\n  \"reviewed_world_at_attach\": " + nl::json::quote(call_text(engine, "nl_world_seen")) +
                    ",\n  \"engine_now\": " + nl::json::quote(call_text(engine, "nl_m5_now")) +
                    ",\n  \"shader_path\": " + nl::json::quote(module_path(shader)) +
                    ",\n  \"shader_error\": " + std::to_string(shader_error) +
                    ",\n  \"shader_search_path\": " + nl::json::quote(module_path(shader_search)) +
                    ",\n  \"shader_search_error\": " + std::to_string(shader_search_error) +
                    ",\n  \"dep_retry\": " + nl::json::quote(dep_retry) +
                    ",\n  \"addons_a\": " + nl::json::quote(addons_a) + ",\n  \"addons_w\": " + nl::json::quote(addons_w) +
                    ",\n  \"grant_a\": " + nl::json::quote(grant_a) + ",\n  \"grant_w\": " + nl::json::quote(grant_w) +
                    ",\n  \"grant_disk\": " + nl::json::quote(grant_disk) +
                    ",\n  \"other_a\": " + nl::json::quote(other_a) + ",\n  \"dep_module\": " + nl::json::quote(dep_module) + "\n}\n";
  await_report(engine != nullptr, !dep_module.empty(), !dep_retry.empty(), shader && module_path(shader).find("native-loader") != std::string::npos);
  std::ofstream(std::filesystem::path(output), std::ios::binary) << out;
  return 0;
}
