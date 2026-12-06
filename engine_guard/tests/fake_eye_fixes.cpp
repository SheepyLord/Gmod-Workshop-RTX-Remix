// A stand-in for the RTX fixes' client module in the eye alias's test (ADR 0341), built twice: as
// gmcl_RTXFixesBinaryMain_win64.dll (the default, prerelease and dev branches' build) and as
// gmcl_RTXFixesBinary_win64.dll (the x86-64 branch's). Each counts the calls of its helper.
#include <windows.h>

namespace {
int g_calls = 0;
int g_last = -1;
}  // namespace

extern "C" __declspec(dllexport) void RTX_SetEyeTexGenState(int enable) {
  ++g_calls;
  g_last = enable;
}

extern "C" __declspec(dllexport) int nl_fake_eye_calls() { return g_calls; }
extern "C" __declspec(dllexport) int nl_fake_eye_last() { return g_last; }
