// M5 test fixture, copied into a synthetic game's bin\win64 as engine.dll. Its marker is what the
// test's patch set rewrites; DllMain copies it, so the probe can tell whether the patch was in place
// before this module's own code ran.
#include <windows.h>
#include <cstring>

extern "C" __declspec(dllexport) const char nl_m5_marker[] = "NLM5PATCH:BEFORE";
// Inert data for both reviewed engine HDR sites. Volatile loads capture the actual six bytes in DllMain.
extern "C" __declspec(dllexport) volatile unsigned char nl_reviewed_lighting[] = {0xff,0x90,1,2,3,4,0x85,0xc0,0x74,0x2b};
extern "C" __declspec(dllexport) volatile unsigned char nl_reviewed_world[] = {0xff,0x90,5,6,7,8,0x85,0xc0,0x0f,0x84,0xfa,0,0,0};
static char seen_lighting[13]{}, seen_world[13]{};
static void capture(volatile unsigned char* source, char* dest) {
  constexpr char digits[] = "0123456789abcdef";
  for (int i = 0; i < 6; ++i) { const auto v = source[i]; dest[2*i] = digits[v >> 4]; dest[2*i+1] = digits[v & 15]; }
}
extern "C" __declspec(dllexport) const char* nl_lighting_seen() { return seen_lighting; }
extern "C" __declspec(dllexport) const char* nl_world_seen() { return seen_world; }
static char g_at_attach[sizeof(nl_m5_marker)];

BOOL WINAPI DllMain(HINSTANCE, DWORD reason, LPVOID) {
  if (reason == DLL_PROCESS_ATTACH) {
    std::memcpy(g_at_attach, nl_m5_marker, sizeof(g_at_attach));
    capture(nl_reviewed_lighting, seen_lighting);
    capture(nl_reviewed_world, seen_world);
  }
  return TRUE;
}

extern "C" __declspec(dllexport) const char* nl_m5_at_attach() { return g_at_attach; }
extern "C" __declspec(dllexport) const char* nl_m5_now() { return nl_m5_marker; }
