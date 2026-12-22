#include "update_request.h"
#include "nl/fs.h"
#include "nl/json.h"
#include "nl/memory.h"
#include "nl/status.h"
#include "nl_test.h"
#include <windows.h>

TEST_CASE("client update request: only a current active capable menu can find the loaded bootstrap") {
  namespace fs = std::filesystem;
  const auto root = nl::test::scratch_dir("loader-update-menu");
  const auto file = root / L"bin/win64/winmm.dll";
  fs::create_directories(file.parent_path());
  fs::copy_file(NL_UPDATE_MENU_FIXTURE, file);
  const auto status = nl::fs::join(root, nl::status::kPath);
  fs::create_directories(status.parent_path());
  const auto token = nl::memory::process_token();
  REQUIRE(!token.empty());
  const auto report = [&](const std::string& current, const char* outcome, const char* caps) {
    nl::fs::write_atomic(nl::fs::win32(), status,
                         "{\"session_token\":" + nl::json::quote(current) +
                             ",\"activation\":{\"outcome\":" + nl::json::quote(outcome) + "}" + caps + "}");
  };
  constexpr auto caps = ",\"capabilities\":[\"self-update\"]";
  struct Environment {
    wchar_t saved[32768]{};
    DWORD size = GetEnvironmentVariableW(L"NATIVE_LOADER_UPDATE_PROXY", saved, 32768);
    ~Environment() { SetEnvironmentVariableW(L"NATIVE_LOADER_UPDATE_PROXY", size && size < 32768 ? saved : nullptr); }
  } env;
  SetEnvironmentVariableW(L"NATIVE_LOADER_UPDATE_PROXY", L"winmm.dll");
  report(token, "active", caps);
  CHECK(nl::client::update_request(root) == nullptr);  // cannot load a DLL to service a request
  HMODULE module = LoadLibraryExW(file.c_str(), nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  REQUIRE(module != nullptr);
  const auto request = nl::client::update_request(root);
  CHECK(request != nullptr);
  CHECK(request == reinterpret_cast<nl::client::ReviewUpdate>(GetProcAddress(module, "NativeLoaderReviewUpdate")));
  // ADR 0323: the explicit check is its own export; the two never resolve to each other.
  const auto check = nl::client::update_request(root, true);
  CHECK(check == reinterpret_cast<nl::client::ReviewUpdate>(GetProcAddress(module, "NativeLoaderCheckForUpdate")));
  CHECK(check != nullptr);
  CHECK(check != request);
  report(token, "active", "");
  CHECK(!nl::client::update_request(root));
  report(token, "active", ",\"capabilities\":[]");
  CHECK(!nl::client::update_request(root));
  report("old process", "active", caps);
  CHECK(!nl::client::update_request(root));
  report(token, "inactive", caps);
  CHECK(!nl::client::update_request(root));
  report(token, "active", caps);
  SetEnvironmentVariableW(L"NATIVE_LOADER_UPDATE_PROXY", L"arbitrary.dll");
  CHECK(!nl::client::update_request(root));
  FreeLibrary(module);
  nl::test::remove_scratch(root);
}
