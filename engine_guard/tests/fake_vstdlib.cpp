// A stand-in vstdlib.dll for the render-recipe test (ADR 0309): its factory answers for one console-variable
// interface version at a time, as the game's does (VEngineCvar004 on the default and dev branches' engine,
// VEngineCvar007 on the x86-64 branch's). The test chooses the version.
#include <cstring>

namespace {
const char* g_version = "VEngineCvar007";
int g_object = 0;
}  // namespace

extern "C" __declspec(dllexport) void* CreateInterface(const char* name, int* code) {
  const bool known = name && std::strcmp(name, g_version) == 0;
  if (code) *code = known ? 0 : 1;
  return known ? &g_object : nullptr;
}

// The pointer is kept: pass a string that lives as long as the test.
extern "C" __declspec(dllexport) void nl_fake_cvar_version(const char* version) { g_version = version; }
