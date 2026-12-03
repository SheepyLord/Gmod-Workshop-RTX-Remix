#pragma once
#include <windows.h>

// The forwarding wsock32.dll and the loader's winmm.dll beside it (ADR 0324). wsock32.dll holds none of the loader:
// when Windows loads it into a process, it asks the winmm.dll in its own folder to take the launcher route for it,
// through that DLL's export NativeLoaderLauncherRoute, and hands over what it knows. Both files come from one release,
// but either may meet another release's partner (a player replaces one file), so the struct only ever grows at its
// end: `size` says how much of it the caller filled, and a reader takes nothing beyond that.
struct NativeLoaderHandover {
  DWORD size;                 // sizeof(NativeLoaderHandover) as the forwarder was built
  const wchar_t* forwarder;   // the forwarder's own full path: <root>\bin\win64\wsock32.dll
  DWORD exports_resolved;     // its exports that reach System32's wsock32.dll
  DWORD exports_total;        // its exports: System32's 75
  DWORD system_load_error;    // GetLastError() of loading System32's wsock32.dll, 0 when it loaded
};

// TRUE when the process keeps something of the route (the hook in LauncherMain, a wait for launcher.dll, a refusal
// on its way to the loader's log): winmm.dll has then pinned itself. FALSE when this process is not one the route is
// for, or an off switch says no: nothing of the route was set up, and a caller that loaded winmm.dll may free it.
using NativeLoaderLauncherRouteFn = BOOL(WINAPI*)(const NativeLoaderHandover* handover);
inline constexpr char kNativeLoaderLauncherRoute[] = "NativeLoaderLauncherRoute";
