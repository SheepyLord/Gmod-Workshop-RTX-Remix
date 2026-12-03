# 0324. wsock32.dll forwards, and winmm.dll starts the loader

**Status** Accepted 2026-12-03, the user's answer after loader 1.0.4's release: "A 1.0.5 with a small forwarding
wsock32.dll that holds none of the loader's code and starts the loader from winmm.dll. This sound good, go ahead.",
with "You are allowed to test candidates against Defender here. Do the releases and AV trial before you mark 1.0.5 the
latest release, do the usual update workflow after. Note current 1.0.4 user does not need to update to 1.0.5" and
"In the future, we should make the loader pass local AV test." Changes how [ADR 0308](0308-the-loader-on-the-main-branches.md)'s
second file starts the loader; its routes, its one start per process and its update resistance stay.

## Context

ADR 0308 built `bin\win64\wsock32.dll` from the whole loader, as `winmm.dll` is: the same 2.7 MB of code with
Winsock's 75 exports instead of the multimedia ones. Loader 1.0.4 was released with it on 2026-12-03. Minutes later
Windows Defender's cloud reported the released `wsock32.dll` as `Trojan:Win32/Tecabans.ST!cl` and removed it wherever
it was: in a download folder, in a game's `bin\win64`, in the RTX package's deployed payload (where that made loader
0.16.0's activation fail). The same release's `winmm.dll`, with the same code and the same KERNEL32 imports
(`CreateProcessW`, the Toolhelp snapshots, `OpenProcess`, `WriteProcessMemory`, `VirtualProtect`), was not reported.
A false positive, reported to Microsoft by the user; but until it is lifted, players with Defender cannot use 1.0.4 on
the default branch, whose game starts the loader only through `wsock32.dll`.

## Decision

1. **`wsock32.dll` is a forwarder** (`loader/proxy/forwarder.cpp`, about 120 KB with the static C runtime, KERNEL32
   imports only). It fills its 75 exports from System32's `wsock32.dll` exactly as the proxies do (by full path, a
   zero-returning stub for a missing one), and holds no other code of the loader: no deployment, no hook, no patching,
   no update, no observer. Its version resource keeps the loader's second file's identity (`nl_wsock32.dll`, product
   "GMod Native Loader", the release's version), so the installer, the updater's image check, the receipt, the
   package's leftover checks and loader 1.0.4's updater know it as before.
2. **It hands the start to `winmm.dll`.** In its `DllMain` it looks for the `winmm.dll` in its own folder: loaded
   already (the x86-64 branch's executable imports it), or, after reading that file's export table from a mapping of
   it as an image resource (no code runs), loaded by its full path. It calls that DLL's export
   `NativeLoaderLauncherRoute` with a small versioned struct (`loader/proxy/handover.h`: its own path, its exports
   resolved and total, the load error of System32's file; only ever extended at its end). A `winmm.dll` without that
   export (another program's, or a loader up to 1.0.4) is never loaded or run by the forwarder, and nothing starts. A
   `winmm.dll` it loaded and whose route is not for the process (an off switch, a Chromium helper, another folder) is
   freed again.
3. **`winmm.dll` takes the launcher route** for the forwarder with the same code and the same decisions the route had
   in its own file: the game root from the forwarder's place, the executable in the root or beside the file, the
   three off switches, the Chromium veto, one start per process (the claim), the hook in `LauncherMain` or the wait for
   `launcher.dll`, the refusal lines. A route that is not for the process changes nothing of the one that is (on the
   x86-64 branch the entry route has started when the forwarder asks). `winmm.dll` pins itself before it takes or
   waits for a route; the forwarder pins nothing, since nothing calls into it later but its forwarded exports.
4. **The loader is one file.** The running code is `winmm.dll` on both routes, so the updater's helper is always a
   copy of `winmm.dll`, `NATIVE_LOADER_UPDATE_PROXY` names it, the observer runs from it, and the diagnostics hash it.
   `loader.log` names the file whose route started the session (`proxy=wsock32.dll` on the launcher route, as before),
   the system lines are `winmm.dll`'s, and the forwarder's own lines follow
   (`forwarder.system_wsock32.load_error=`, `forwarder.exports.resolved=`, `forwarder.exports.total=`).
5. **A release passes a local antivirus check before it is announced** (the user: "In the future, we should make the
   loader pass local AV test."). `tools/av_check.py` scans files with Defender's command-line scanner without removing
   anything and reads Defender's detections; the release process ([docs/releases/README.md](../releases/README.md)) runs
   it on the candidate bundle before the tag and on the files the release published, marked as a browser download and
   given time for a cloud verdict, before the release is marked latest and before its files go into the RTX package. It
   changes no Defender setting and adds no exclusion.
6. **The release is published without being the latest** until that check and a session with the released files have
   passed; then it is marked latest, and the usual update follows (ADR 0323: the four files into the package, the
   package's record of the latest release, the package published).
7. **Players of 1.0.4 are not asked to take 1.0.5.** Its change is how `wsock32.dll` starts the loader; a 1.0.4 whose
   `wsock32.dll` is in place works on both branches. Loader 1.0.4's own main-menu reminder shows whenever the
   package's record names a newer release, so the package's menu script (`branch_notice.lua`, run in the menu realm
   of every RTX start before the reminder reads its state) sets that reminder's own "Don't remind me about 1.0.5" choice
   (the `nativeloader.loader-update-ignored` cookie) for a 1.0.4 whose `wsock32.dll` is in `bin\win64`. A 1.0.4 without
   it (Defender removed it) is reminded, and the x86-64 notice then shows the download step. Loader 0.16.0 is reminded
   of 1.0.5 as before; **Check for a loader update** still offers 1.0.5 to anyone who asks.

## Consequences

- A `wsock32.dll` alone starts nothing: the bundle and the release notes say to put both files in, as they always
  have. A 1.0.4 `winmm.dll` beside a 1.0.5 `wsock32.dll` starts nothing on the default branch (1.0.4 has no route to
  offer); a 1.0.5 `winmm.dll` beside 1.0.4's `wsock32.dll` starts 1.0.4's code there, as 1.0.4 did.
- On the default branch the loader's `winmm.dll` is a second module named `winmm.dll` in the game, beside System32's
  that the executable imports. Code that asks for `winmm.dll` by its bare name gets System32's; the loader and the RTX
  client module ask by full path.
- Detection is not ruled out: Defender's cloud judges each new file. The check of decision 5 sees what this computer's
  Defender says; the user's report to Microsoft covers 1.0.4's file. Signing the files would be the stronger answer and
  stays the user's decision.

## Alternatives considered

- **Leave 1.0.4 as it is and wait for Microsoft.** Players on the default branch with Defender would have no working
  loader meanwhile, and nothing keeps the next build from the same verdict.
- **The forwarder hooks `LauncherMain` itself and calls into `winmm.dll` only for the start-up.** Patching code is
  what a forwarder should not hold; the route's decisions and its tests would split across two files.
- **Export forwarders (`WS2_32.accept`) instead of a resolved table.** Smaller still, but which of System32's exports
  forward where differs between Windows versions, and a forwarder to a missing export fails the game's start; the
  resolved table answers 0 instead, as since ADR 0308.
- **A `wsock32.dll` without the C runtime** (about 8 KB). It would need its own entry point and builds without the
  debug runtime checks the Debug preset adds; the runtime costs some 100 KB and keeps the build like every other DLL.
