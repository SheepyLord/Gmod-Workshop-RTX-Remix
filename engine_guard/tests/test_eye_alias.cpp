// The eye alias (GitHub issue 1 again, ADR 0341), in a process of its own: a stand-in stdshader_dx6.dll that finds the
// fixes' client module as the eye shaders do, by GetModuleHandleA("gmcl_RTXFixesBinary_win64.dll"), and stand-ins of
// that module under both engine lines' names, loaded by path from a folder of their own.
#include "eye_alias.h"
#include "nl_test.h"

#include <windows.h>

#include <string>

namespace {

std::wstring fake(const wchar_t* name) { return std::wstring(NL_EYE_FAKES_DIR) + L"\\" + name; }

template <typename T>
T proc(HMODULE module, const char* name) {
  return reinterpret_cast<T>(GetProcAddress(module, name));
}

}  // namespace

TEST_CASE("eye alias: the one name it answers") {
  using namespace nl::engine_guard::eye_alias;
  CHECK(asks_for_fixes("gmcl_RTXFixesBinary_win64.dll"));
  CHECK(asks_for_fixes("GMCL_rtxfixesbinary_WIN64.DLL"));
  CHECK(!asks_for_fixes(nullptr));
  CHECK(!asks_for_fixes("gmcl_RTXFixesBinaryMain_win64.dll"));
  CHECK(!asks_for_fixes("C:\\game\\garrysmod\\lua\\bin\\gmcl_RTXFixesBinary_win64.dll"));
  CHECK(!asks_for_fixes("kernel32.dll"));
}

TEST_CASE("eye alias: an import slot and a text in this process's own image") {
  using namespace nl::engine_guard::eye_alias;
  const HMODULE self = GetModuleHandleW(nullptr);
  // This test calls GetModuleHandleA itself, so its image imports it from KERNEL32.dll.
  const HMODULE kernel = GetModuleHandleA("kernel32.dll");
  REQUIRE(kernel != nullptr);
  void** slot = find_import(self, "kernel32.dll", "GetModuleHandleA");
  REQUIRE(slot != nullptr);
  CHECK(*slot == reinterpret_cast<void*>(GetProcAddress(kernel, "GetModuleHandleA")));
  CHECK(find_import(self, "kernel32.dll", "NoSuchFunctionAnywhere") == nullptr);
  CHECK(find_import(self, "nl-no-such-module.dll", "GetModuleHandleA") == nullptr);
  CHECK(find_import(nullptr, "kernel32.dll", "GetModuleHandleA") == nullptr);
  CHECK(image_has_text(self, "eye alias: an import slot and a text"));
  const std::string absent = std::string("nl-absent-") + std::to_string(GetCurrentProcessId() * 7919u + 13u) + "-text";
  CHECK(!image_has_text(self, absent.c_str()));
  CHECK(!image_has_text(nullptr, "text"));
  CHECK(!image_has_text(self, ""));
}

TEST_CASE("eye alias: the eye shaders find the default branch's fixes, and the x86-64 branch's when it is loaded") {
  using namespace nl::engine_guard::eye_alias;
  const HMODULE main_fixes = LoadLibraryW(fake(L"gmcl_RTXFixesBinaryMain_win64.dll").c_str());
  REQUIRE(main_fixes != nullptr);
  const HMODULE shader = LoadLibraryW(fake(L"stdshader_dx6.dll").c_str());
  REQUIRE(shader != nullptr);
  const auto draw = proc<int (*)(int)>(shader, "nl_fake_eye_draw");
  const auto look = proc<HMODULE (*)(const char*)>(shader, "nl_fake_lookup");
  const auto main_calls = proc<int (*)()>(main_fixes, "nl_fake_eye_calls");
  const auto main_last = proc<int (*)()>(main_fixes, "nl_fake_eye_last");
  REQUIRE(draw != nullptr);
  REQUIRE(look != nullptr);
  REQUIRE(main_calls != nullptr);
  REQUIRE(main_last != nullptr);

  // The default branch before the fix: no module of the asked name, no helper called, every eye a plain sclera.
  CHECK(draw(1) == 0);
  CHECK(main_calls() == 0);
  REQUIRE(GetModuleHandleA(kShaderModule) == shader);

  const Status status = install();  // finds the loaded stdshader_dx6.dll by its name, as in the game
  CHECK(status.installed);
  CHECK(status.reason == "installed");
  CHECK(draw(1) == 1);
  CHECK(main_calls() == 1);
  CHECK(main_last() == 1);
  CHECK(draw(0) == 1);
  CHECK(main_last() == 0);
  CHECK(answered() == 2);

  // Every other lookup through the same import is the original's.
  CHECK(look("kernel32.dll") == GetModuleHandleA("kernel32.dll"));
  CHECK(look("nl-no-such-module.dll") == nullptr);
  CHECK(look(nullptr) == GetModuleHandleA(nullptr));
  CHECK(answered() == 2);

  // A second install changes nothing.
  const Status again = install_into(shader);
  CHECK(again.installed);
  CHECK(again.reason == "installed");
  CHECK(draw(1) == 1);
  CHECK(main_calls() == 3);

  // The x86-64 branch: with the asked module loaded, the shaders get that one, as before the fix.
  const HMODULE x86_fixes = LoadLibraryW(fake(L"gmcl_RTXFixesBinary_win64.dll").c_str());
  REQUIRE(x86_fixes != nullptr);
  const auto x86_calls = proc<int (*)()>(x86_fixes, "nl_fake_eye_calls");
  REQUIRE(x86_calls != nullptr);
  const auto before = answered();
  CHECK(draw(1) == 1);
  CHECK(x86_calls() == 1);
  CHECK(main_calls() == 3);
  CHECK(answered() == before);
}

TEST_CASE("eye alias: a module without the helper's name, as the game's own shader DLL, is left alone") {
  using namespace nl::engine_guard::eye_alias;
  const HMODULE kernel = GetModuleHandleA("kernel32.dll");
  REQUIRE(kernel != nullptr);
  void** slot_before = find_import(GetModuleHandleW(nullptr), "kernel32.dll", "GetModuleHandleA");
  REQUIRE(slot_before != nullptr);
  const void* own = *slot_before;
  const Status status = install_into(kernel);
  CHECK(!status.installed);
  CHECK(status.reason == "stdshader_dx6.dll is the game's own: no eye helper to find");
  CHECK(*slot_before == own);  // this process's own import is never touched
  const Status none = install_into(nullptr);
  CHECK(!none.installed);
  CHECK(none.reason == "stdshader_dx6.dll is not loaded");
}
