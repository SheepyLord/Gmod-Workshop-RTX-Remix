// A stand-in for the RTX fixes' stdshader_dx6.dll in the eye alias's test (ADR 0341): it finds the fixes' client module
// as the eye shaders do, with GetModuleHandleA("gmcl_RTXFixesBinary_win64.dll") through its import table, then the
// helper RTX_SetEyeTexGenState with GetProcAddress, and calls it.
#include <windows.h>

using SetEyeTexGen = void (*)(int);

// 1: the helper was called; 0: no module of that name; -1: the module has no helper.
extern "C" __declspec(dllexport) int nl_fake_eye_draw(int enable) {
  const HMODULE fixes = GetModuleHandleA("gmcl_RTXFixesBinary_win64.dll");
  if (fixes == nullptr) return 0;
  const auto set = reinterpret_cast<SetEyeTexGen>(GetProcAddress(fixes, "RTX_SetEyeTexGenState"));
  if (set == nullptr) return -1;
  set(enable);
  return 1;
}

// Any other lookup through the same import.
extern "C" __declspec(dllexport) HMODULE nl_fake_lookup(const char* name) { return GetModuleHandleA(name); }
