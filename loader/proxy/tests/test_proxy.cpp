#include <windows.h>
#include <mmsystem.h>
#include "nl_test.h"
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cwchar>
#include <filesystem>
#include <fstream>
#include <initializer_list>
#include <iterator>
#include <set>
#include <string>
#include <vector>

namespace {
namespace fs = std::filesystem;

struct Module {
  HMODULE handle{};
  explicit Module(const fs::path& path) : handle(LoadLibraryW(path.c_str())) {}
  ~Module() { if (handle) FreeLibrary(handle); }
  Module(const Module&) = delete;
  Module& operator=(const Module&) = delete;
};

fs::path system_dll(const wchar_t* name) {
  wchar_t path[32768]{};
  const auto size = GetSystemDirectoryW(path, 32768);
  REQUIRE(size && size < 32768);
  return fs::path(path) / name;
}
fs::path system_winmm() { return system_dll(L"winmm.dll"); }

std::string read(const fs::path& path) {
  std::ifstream stream(path, std::ios::binary);
  return {std::istreambuf_iterator<char>(stream), std::istreambuf_iterator<char>()};
}

// Waits for a stand-in game, two minutes at most: a hang, never a measure. The loader lowers some of its threads, and a
// start waits for those, beside other programs' work for seconds or minutes: they get the game's own priority, which is
// normal whatever this program's is (busy_computer.py).
bool ended(HANDLE process) {
  using NextThread = LONG(NTAPI*)(HANDLE, HANDLE, ACCESS_MASK, ULONG, ULONG, HANDLE*);
  const auto next = reinterpret_cast<NextThread>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtGetNextThread"));
  for (unsigned i = 0; next && i < 2400; ++i) {
    for (HANDLE thread = nullptr, following = nullptr;; thread = following) {
      const auto none_left = next(process, thread, THREAD_QUERY_INFORMATION | THREAD_SET_INFORMATION, 0, 0, &following);
      if (thread) CloseHandle(thread);
      if (none_left) break;
      if (GetThreadPriority(following) < 0) SetThreadPriority(following, THREAD_PRIORITY_NORMAL);
    }
    if (WaitForSingleObject(process, 50) == WAIT_OBJECT_0) return true;
  }
  return false;
}

// The x86-64 branch's game is <root>\bin\win64\gmod.exe; the main branches' is <root>\gmod_win64.exe. Both start
// through bin\win64\launcher.dll (ADR 0308).
struct MainLayout { const char* launcher = NL_MAIN_LAUNCHER_PATH; };
constexpr MainLayout kMainLayout{};

// What a temporary game folder holds.
struct Setup {
  fs::path host = L"bin\\win64\\gmod.exe";  // the executable, relative to the game root
  // With a fixture, the executable loads it as bin\win64\launcher.dll. Otherwise the plain host runs its own main.
  const char* launcher = nullptr;
  const char* winmm = NL_PROXY_DLL_PATH;  // which DLL to copy under each name in bin\win64
  const char* wsock32 = nullptr;
};

struct TempGame {
  fs::path root;
  fs::path host;
  fs::path log;
  fs::path marker;
  // The plain host in `directory` with the loader's winmm.dll beside it.
  TempGame(const wchar_t* name = L"gmod.exe", const wchar_t* directory = L"bin\\win64") {
    make(fs::path(directory) / name, fs::path(NL_PROXY_HOST_PATH));
    install([&] { fs::copy_file(fs::path(NL_PROXY_DLL_PATH), host.parent_path() / L"winmm.dll"); });
  }
  // The main layout: the executable in the game root, its launcher.dll and the loader's two files in bin\win64, as the
  // bundle installs them: the forwarding wsock32.dll that launcher.dll imports, and winmm.dll, which it hands the start
  // to (ADR 0324).
  explicit TempGame(MainLayout layout, const wchar_t* name = L"gmod_win64.exe")
      : TempGame(Setup{name, layout.launcher, NL_PROXY_DLL_PATH, NL_PROXY_WSOCK32_PATH}) {}
  explicit TempGame(const Setup& setup, const char* program = nullptr) {
    make(setup.host, fs::path(program ? program : (setup.launcher ? NL_MAIN_HOST_PATH : NL_PROXY_HOST_PATH)));
    install([&] {
      const auto bin = root / L"bin/win64";
      fs::create_directories(bin);
      if (setup.launcher) fs::copy_file(fs::path(setup.launcher), bin / L"launcher.dll");
      if (setup.winmm) fs::copy_file(fs::path(setup.winmm), bin / L"winmm.dll");
      if (setup.wsock32) fs::copy_file(fs::path(setup.wsock32), bin / L"wsock32.dll");
    });
  }
  ~TempGame() {
    std::error_code error;
    fs::remove_all(root, error);
  }
  TempGame(const TempGame&) = delete;
  TempGame& operator=(const TempGame&) = delete;

  // Puts whichever file of the bootstrap is missing beside the one that is there, as the bundle installs both.
  void add_other_proxy() {
    const auto bin = root / L"bin/win64";
    if (!fs::exists(bin / L"wsock32.dll")) fs::copy_file(fs::path(NL_PROXY_WSOCK32_PATH), bin / L"wsock32.dll");
    if (!fs::exists(bin / L"winmm.dll")) fs::copy_file(fs::path(NL_PROXY_DLL_PATH), bin / L"winmm.dll");
  }

  DWORD run(const std::wstring& arguments = L"", const std::wstring& disable_env = L"", const std::wstring& extra_env = L"") {
    std::vector<std::wstring> variables;
    wchar_t* inherited = GetEnvironmentStringsW();
    REQUIRE(inherited != nullptr);
    for (const wchar_t* value = inherited; *value; value += std::wcslen(value) + 1) {
      if (_wcsnicmp(value, L"NATIVE_LOADER_DISABLE=", 22) != 0 && _wcsnicmp(value, L"NATIVE_LOADER_CLAIM=", 20) != 0 &&
          _wcsnicmp(value, L"NL_TEST_", 8) != 0) variables.emplace_back(value);
    }
    FreeEnvironmentStringsW(inherited);
    if (!disable_env.empty()) variables.push_back(L"NATIVE_LOADER_DISABLE=" + disable_env);
    for (std::size_t begin = 0; begin < extra_env.size();) {  // one variable, or several as "A=1|B=2"
      const auto end = std::min(extra_env.find(L'|', begin), extra_env.size());
      if (end > begin) variables.push_back(extra_env.substr(begin, end - begin));
      begin = end + 1;
    }
    std::sort(variables.begin(), variables.end(), [](const auto& a, const auto& b) { return _wcsicmp(a.c_str(), b.c_str()) < 0; });
    std::vector<wchar_t> block;
    for (const auto& variable : variables) { block.insert(block.end(), variable.begin(), variable.end()); block.push_back(0); }
    block.push_back(0);
    std::wstring command = L"\"" + host.wstring() + L"\" \"" + marker.wstring() + L"\" \"" + log.wstring() + L"\" " + arguments;
    STARTUPINFOW startup{sizeof(startup)};
    PROCESS_INFORMATION process{};
    REQUIRE(CreateProcessW(host.c_str(), command.data(), nullptr, nullptr, FALSE,
                           CREATE_NO_WINDOW | CREATE_UNICODE_ENVIRONMENT | NORMAL_PRIORITY_CLASS, block.data(), root.c_str(),
                           &startup, &process));
    CloseHandle(process.hThread);
    const bool done = ended(process.hProcess);
    if (!done) TerminateProcess(process.hProcess, 99);
    DWORD exit_code{};
    const bool got_exit_code = GetExitCodeProcess(process.hProcess, &exit_code) != FALSE;
    CloseHandle(process.hProcess);
    REQUIRE(done);
    REQUIRE(got_exit_code);
    if (exit_code || !fs::exists(marker)) std::printf("host exited 0x%08lx; marker=%d; log=%s\n", exit_code,
        fs::exists(marker), fs::exists(log) ? read(log).c_str() : "<none>");
    REQUIRE(fs::exists(marker));
    return exit_code;
  }

 private:
  void make(const fs::path& relative_host, const fs::path& program) {
    static unsigned counter = 0;
    // Keep generated executables beside the build, inside the user's output root.
    root = fs::path(NL_PROXY_SCRATCH_ROOT) / (L"nl-proxy-测试-" + std::to_wstring(GetCurrentProcessId()) + L"-" + std::to_wstring(++counter));
    REQUIRE(!fs::exists(root));
    host = root / relative_host;
    log = root / L"native-loader/logs/loader.log";
    marker = root / L"host-main.txt";
    install([&] {
      fs::create_directories(host.parent_path());
      fs::copy_file(program, host);
    });
  }
  template <typename Step>
  void install(Step step) {
    try {
      step();
    } catch (...) {
      std::error_code error;
      fs::remove_all(root, error);
      throw;
    }
  }
};

unsigned long long number(const std::string& text, const std::string& key) {
  const auto pos = text.find(key + "=");
  REQUIRE(pos != std::string::npos);
  return std::stoull(text.substr(pos + key.size() + 1));
}
}  // namespace

// Every export of the system DLL, by ordinal and by name, is an export of the proxy that stands in for it.
void covers_system_exports(const fs::path& system_path, const fs::path& proxy_path) {
  Module system(system_path);
  Module proxy{proxy_path};
  REQUIRE(system.handle && proxy.handle && system.handle != proxy.handle);
  const auto* base = reinterpret_cast<const unsigned char*>(system.handle);
  const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
  const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
  const auto* exports = reinterpret_cast<const IMAGE_EXPORT_DIRECTORY*>(base + nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT].VirtualAddress);
  const auto* functions = reinterpret_cast<const DWORD*>(base + exports->AddressOfFunctions);
  const auto* names = reinterpret_cast<const DWORD*>(base + exports->AddressOfNames);
  const auto* indices = reinterpret_cast<const WORD*>(base + exports->AddressOfNameOrdinals);
  unsigned count = 0;
  for (DWORD i = 0; i < exports->NumberOfFunctions; ++i) {
    if (!functions[i]) continue;
    ++count;
    CHECK(GetProcAddress(proxy.handle, MAKEINTRESOURCEA(exports->Base + i)) != nullptr);
  }
  for (DWORD i = 0; i < exports->NumberOfNames; ++i) {
    const auto by_name = GetProcAddress(proxy.handle, reinterpret_cast<const char*>(base + names[i]));
    REQUIRE(by_name != nullptr);
    CHECK(by_name == GetProcAddress(proxy.handle, MAKEINTRESOURCEA(exports->Base + indices[i])));
  }
  std::printf("%ls: covered %u system ordinals and %lu names\n", system_path.filename().c_str(), count, exports->NumberOfNames);
}

TEST_CASE("proxy exports every system name and ordinal including ordinal-only entries") {
  covers_system_exports(system_winmm(), fs::path(NL_PROXY_DLL_PATH));
}

TEST_CASE("the wsock32 proxy exports every system name and ordinal") {
  // The proxy cannot be loaded from its build folder under its own name while System32's is loaded under
  // the same one, unless by full path: LoadLibraryW(full path) is what Module does.
  covers_system_exports(system_dll(L"wsock32.dll"), fs::path(NL_PROXY_WSOCK32_PATH));
}

TEST_CASE("the version resource identifies the loader and whether it claims a process") {
  // The forwarding wsock32.dll is the loader's file too, and claims nothing: winmm.dll takes both routes (ADR 0324).
  for (const char* path : {NL_PROXY_DLL_PATH, NL_PROXY_WSOCK32_PATH, NL_PROXY_BEFORE_CLAIM_PATH}) {
    Module module{fs::path(path)};
    REQUIRE(module.handle);
    const HRSRC version = FindResourceW(module.handle, MAKEINTRESOURCEW(1), RT_VERSION);
    REQUIRE(version);
    const auto bytes = SizeofResource(module.handle, version);
    const auto* data = static_cast<const wchar_t*>(LockResource(LoadResource(module.handle, version)));
    REQUIRE(data && bytes && bytes % sizeof(wchar_t) == 0);
    // Check the version data is in the section the other bootstrap reads, not a string in its code.
    const auto* base = reinterpret_cast<const unsigned char*>(module.handle);
    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    const auto* section = IMAGE_FIRST_SECTION(nt);
    const auto rva = reinterpret_cast<const unsigned char*>(data) - base;
    std::wstring_view resources;
    for (unsigned i = 0; i < nt->FileHeader.NumberOfSections; ++i, ++section) {
      if (std::memcmp(section->Name, ".rsrc\0\0\0", 8) == 0 && rva >= section->VirtualAddress &&
          rva - section->VirtualAddress + bytes <= section->Misc.VirtualSize) {
        resources = {reinterpret_cast<const wchar_t*>(base + section->VirtualAddress), section->Misc.VirtualSize / sizeof(wchar_t)};
        break;
      }
    }
    REQUIRE(!resources.empty());
    const bool claims = std::string_view(path) == NL_PROXY_DLL_PATH;
    for (const auto text : {std::wstring_view(data, bytes / sizeof(wchar_t)), resources}) {
      CHECK(text.find(L"GMod Native Loader") != text.npos);
      CHECK((text.find(L"NATIVE_LOADER_CLAIM") != text.npos) == claims);
    }
  }
}

TEST_CASE("forwarded socket calls reach the separate system module") {
  Module system(system_dll(L"wsock32.dll"));
  Module proxy{fs::path(NL_PROXY_WSOCK32_PATH)};
  REQUIRE(system.handle && proxy.handle && system.handle != proxy.handle);
  // 71 of System32's 75 exports are forwarders (to ws2_32.dll and mswsock.dll): GetProcAddress follows them,
  // so the proxy's table holds the real functions. htonl is one, getsockopt is wsock32's own.
  using Htonl = unsigned long (WINAPI*)(unsigned long);
  using Startup = int (WINAPI*)(WORD, void*);
  using Cleanup = int (WINAPI*)();
  using LastError = int (WINAPI*)();
  using GetSockOpt = int (WINAPI*)(UINT_PTR, int, int, char*, int*);
  const auto htonl = reinterpret_cast<Htonl>(GetProcAddress(proxy.handle, "htonl"));
  const auto startup = reinterpret_cast<Startup>(GetProcAddress(proxy.handle, "WSAStartup"));
  const auto cleanup = reinterpret_cast<Cleanup>(GetProcAddress(proxy.handle, "WSACleanup"));
  const auto last_error = reinterpret_cast<LastError>(GetProcAddress(proxy.handle, "WSAGetLastError"));
  const auto getsockopt = reinterpret_cast<GetSockOpt>(GetProcAddress(proxy.handle, "getsockopt"));
  REQUIRE(htonl && startup && cleanup && last_error && getsockopt);
  CHECK(htonl(0x01020304ul) == 0x04030201ul);
  CHECK(htonl == reinterpret_cast<Htonl>(GetProcAddress(proxy.handle, MAKEINTRESOURCEA(8))));  // by ordinal, as System32 numbers it
  unsigned char data[512]{};  // WSADATA, larger than any Windows version's
  REQUIRE(startup(0x0101, data) == 0);
  // A call on no socket fails with Winsock's own error, WSAENOTSOCK: it went through wsock32's getsockopt.
  int value = 0, size = sizeof(value);
  CHECK(getsockopt(static_cast<UINT_PTR>(~0ull), 0xffff, 0x1008, reinterpret_cast<char*>(&value), &size) == -1);
  CHECK(last_error() == 10038);
  CHECK(cleanup() == 0);
}

// ADR 0324: the shipped wsock32.dll is a forwarder. The loader, its exports and its route decisions are winmm.dll's.
TEST_CASE("the forwarding wsock32.dll holds none of the loader") {
  Module forwarder{fs::path(NL_PROXY_WSOCK32_PATH)};
  Module loader{fs::path(NL_PROXY_DLL_PATH)};
  REQUIRE(forwarder.handle && loader.handle && forwarder.handle != loader.handle);
  for (const char* name : {"NativeLoaderLauncherRoute", "NativeLoaderReviewUpdate", "NativeLoaderCheckForUpdate",
                           "NativeLoaderObserveW", "NativeLoaderUpdateW", "NativeLoaderRepairW"}) {
    CHECK(GetProcAddress(forwarder.handle, name) == nullptr);
    CHECK(GetProcAddress(loader.handle, name) != nullptr);
  }
  CHECK(fs::file_size(fs::path(NL_PROXY_WSOCK32_PATH)) < 512 * 1024);
  CHECK(fs::file_size(fs::path(NL_PROXY_DLL_PATH)) > 1024 * 1024);
}

TEST_CASE("forwarded multimedia calls reach the separate system module") {
  Module system(system_winmm());
  Module proxy{fs::path(NL_PROXY_DLL_PATH)};
  REQUIRE(system.handle && proxy.handle && system.handle != proxy.handle);
  const auto proxy_time = reinterpret_cast<DWORD(WINAPI*)()>(GetProcAddress(proxy.handle, "timeGetTime"));
  const auto system_time = reinterpret_cast<DWORD(WINAPI*)()>(GetProcAddress(system.handle, "timeGetTime"));
  const auto begin = reinterpret_cast<MMRESULT(WINAPI*)(UINT)>(GetProcAddress(proxy.handle, "timeBeginPeriod"));
  const auto end = reinterpret_cast<MMRESULT(WINAPI*)(UINT)>(GetProcAddress(proxy.handle, "timeEndPeriod"));
  const auto proxy_devices = reinterpret_cast<UINT(WINAPI*)()>(GetProcAddress(proxy.handle, "waveOutGetNumDevs"));
  const auto system_devices = reinterpret_cast<UINT(WINAPI*)()>(GetProcAddress(system.handle, "waveOutGetNumDevs"));
  const auto proxy_version = reinterpret_cast<UINT(WINAPI*)()>(GetProcAddress(proxy.handle, "mmsystemGetVersion"));
  const auto system_version = reinterpret_cast<UINT(WINAPI*)()>(GetProcAddress(system.handle, "mmsystemGetVersion"));
  REQUIRE(proxy_time && system_time && begin && end && proxy_devices && system_devices && proxy_version && system_version);
  const DWORD before = system_time();
  const DWORD through_proxy = proxy_time();
  const DWORD after = system_time();
  CHECK(through_proxy - before <= after - before);
  CHECK(begin(1) == TIMERR_NOERROR);
  CHECK(end(1) == TIMERR_NOERROR);
  CHECK(proxy_devices() == system_devices());
  CHECK(proxy_version() == system_version());
}

TEST_CASE("entry hook logs before main and restores the executable entry point") {
  TempGame game;
  REQUIRE(game.run() == 0);
  REQUIRE(fs::exists(game.log));
  const auto log = read(game.log);
  const auto marker = read(game.marker);
  CHECK(number(marker, "log_present_at_main") == 1);
  CHECK(number(log, "startup_filetime") <= number(marker, "host_main_filetime"));
  CHECK(log.find("phase=exe_entry_point\nentry_point_restored=1") != std::string::npos);
  CHECK(log.find("module.engine.dll=0\nmodule.shaderapidx9.dll=0\nmodule.d3d9.dll=0") != std::string::npos);
  CHECK(number(log, "exports.resolved") == number(log, "exports.total"));
  CHECK(log.find("off_switch.command_line=0\noff_switch.environment=0\noff_switch.disable_file=0") != std::string::npos);
  CHECK(log.find("startup.complete=1") != std::string::npos);
}

TEST_CASE("command line off switch leaves the host a pure pass through") {
  TempGame game;
  CHECK(game.run(L"\"-nonativeloader\"") == 0);
  CHECK(!fs::exists(game.root / L"native-loader"));
  CHECK(number(read(game.marker), "log_present_at_main") == 0);
}

TEST_CASE("environment off switch leaves the host a pure pass through") {
  TempGame game;
  CHECK(game.run(L"", L"1") == 0);
  CHECK(!fs::exists(game.root / L"native-loader"));
}

TEST_CASE("disable file off switch leaves the host a pure pass through") {
  TempGame game;
  fs::create_directory(game.root / L"native-loader");
  std::ofstream(game.root / L"native-loader/disable") << "test";
  CHECK(game.run() == 0);
  CHECK(!fs::exists(game.log));
  CHECK(!fs::exists(game.log.parent_path()));
}

TEST_CASE("another host name and the x86 bin path stay inert") {
  TempGame tool(L"hlmv.exe");
  CHECK(tool.run() == 0);
  CHECK(!fs::exists(tool.root / L"native-loader"));
  TempGame x86_path(L"gmod.exe", L"bin");
  CHECK(x86_path.run() == 0);
  CHECK(!fs::exists(x86_path.root / L"native-loader"));
}

TEST_CASE("logging failures cannot prevent the host from reaching main") {
  TempGame game;
  std::ofstream(game.root / L"native-loader") << "block directory creation";
  CHECK(game.run() == 0);
  CHECK(!fs::exists(game.log));
  CHECK(number(read(game.marker), "log_present_at_main") == 0);
}

TEST_CASE("Chromium child roles never hook or write logs") {
  for (const auto* arguments : {L"--type=renderer", L"--type=gpu-process", L"--type=utility", L"--type renderer"}) {
    TempGame game;
    CHECK(game.run(arguments) == 0);
    CHECK(!fs::exists(game.root / L"native-loader"));
    CHECK(number(read(game.marker), "log_present_at_main") == 0);
  }
}

// --- The main branches' layout (ADR 0308): <root>\gmod_win64.exe, bin\win64\launcher.dll, bin\win64\wsock32.dll ---

namespace {
void check_launcher_start(const TempGame& game) {
  REQUIRE(fs::exists(game.log));
  const auto log = read(game.log);
  const auto marker = read(game.marker);
  CHECK(number(marker, "launcher_main") == 1);  // the game's own LauncherMain ran, once the loader had
  CHECK(number(marker, "log_present_at_main") == 1);
  CHECK(number(log, "startup_filetime") <= number(marker, "host_main_filetime"));
  CHECK(log.find("phase=launcher_main\nentry_point_restored=1") != std::string::npos);
  CHECK(log.find("\nproxy=wsock32.dll\n") != std::string::npos);
  // The loader runs from winmm.dll on this route too (ADR 0324): its own system DLL's lines, then the forwarder's.
  CHECK(log.find("\nsystem_winmm=") != std::string::npos);
  CHECK(log.find("\nsystem_winmm.load_error=0\n") != std::string::npos);
  CHECK(log.find("module.engine.dll=0\nmodule.shaderapidx9.dll=0\nmodule.d3d9.dll=0") != std::string::npos);
  CHECK(number(log, "exports.resolved") == number(log, "exports.total"));
  CHECK(number(log, "exports.total") == 181);
  CHECK(log.find("\nforwarder.system_wsock32.load_error=0\n") != std::string::npos);
  CHECK(number(log, "forwarder.exports.resolved") == 75);
  CHECK(number(log, "forwarder.exports.total") == 75);
  CHECK(log.find("off_switch.command_line=0\noff_switch.environment=0\noff_switch.disable_file=0") != std::string::npos);
  CHECK(log.find("startup.complete=1") != std::string::npos);
  // The launcher's own Winsock call went through the forwarder to System32's, and LauncherMain was given the
  // command line as it is now.
  CHECK(number(marker, "wsa_startup") == 0);
  CHECK(number(marker, "launcher_arguments_current") == 1);
  // The executable's own WINMM.dll import is System32's: the loader's winmm.dll came in later, with wsock32.dll.
  CHECK(number(marker, "winmm_from_system32") == 1);
}

// Read the known fixture instructions in an unhooked copy to check what the linker actually exported.
const char* relative_target(const char* next) {
  std::int32_t displacement{};
  std::memcpy(&displacement, next - sizeof(displacement), sizeof(displacement));
  return next + displacement;
}

const char* indirect_jump_target(const char* instruction) {
  REQUIRE(std::memcmp(instruction, "\xff\x25", 2) == 0);
  const char* target{};
  std::memcpy(&target, relative_target(instruction + 6), sizeof(target));
  return target;
}

enum class Jump { e9, ff25 };
void check_launcher_jumps(const char* fixture, std::initializer_list<Jump> jumps) {
  Module original{fs::path(fixture)};
  REQUIRE(original.handle);
  const auto* entry = reinterpret_cast<const char*>(GetProcAddress(original.handle, "LauncherMain"));
  const auto* body = reinterpret_cast<const char*>(GetProcAddress(original.handle, "FixtureLauncherMain"));
  REQUIRE(entry && body && entry != body);
  const char* target = entry;
  for (const auto jump : jumps) {
    if (jump == Jump::e9) {
      REQUIRE(static_cast<unsigned char>(*target) == 0xe9);
      target = relative_target(target + 5);
    } else {
      target = indirect_jump_target(target);
    }
  }
  REQUIRE(target == body);

  const std::size_t width = *jumps.begin() == Jump::e9 ? 5 : 6;
  TempGame game(MainLayout{fixture});
  REQUIRE(game.run(L"", L"", L"NL_TEST_LAUNCHER_JUMP_BYTES=" + std::to_wstring(width)) == 0);
  check_launcher_start(game);
  const auto before = read(game.root / L"launcher-before.bin");
  const auto after = read(game.root / L"launcher-after.bin");
  REQUIRE(before.size() == width + 14);
  REQUIRE(after.size() == width + 14);
  CHECK(before.compare(0, width, entry, width) == 0);
  CHECK(after.compare(0, width, entry, width) == 0);
  CHECK(before.compare(width, 6, "\xff\x25\0\0\0\0", 6) == 0);  // the hook was on the real body
  CHECK(after.compare(width, 14, body, 14) == 0);
}

void check_refusal(const TempGame& game, const char* refusal) {
  REQUIRE(fs::exists(game.log));
  const auto log = read(game.log);
  const auto marker = read(game.marker);
  CHECK(log.find(std::string("refusal=\"") + refusal + "\"\nrefusal.proxy=wsock32.dll\nrefusal.pid=") == 0);
  CHECK(number(log, "refusal.pid") == number(marker, "host_pid"));
  CHECK(marker.find("\nclaim=unset\n") != std::string::npos);
  CHECK(log.find("\nrefusal.utc=20") != std::string::npos);
  CHECK(log.find("phase=") == std::string::npos);  // no session's lines: none started
  CHECK(log.find("startup.complete=1") == std::string::npos);
}

// A launcher whose LauncherMain cannot be hooked: the game runs without the loader, and the log says why.
void check_vanilla_launcher(TempGame& game, const char* refusal) {
  REQUIRE(game.run(L"", L"", L"NL_TEST_LOAD_WSOCK32=1|NL_TEST_AWAIT_LOG=1") == 0);
  const auto marker = read(game.marker);
  CHECK(number(marker, "launcher_main") == 1);
  CHECK(number(marker, "wsa_startup") == 0);
  CHECK(number(marker, "wsock32_from_system32") == 0);
  CHECK(number(marker, "wsock32_htonl") == 0x04030201ul);
  CHECK(number(marker, "winmm_from_system32") == 1);
  check_refusal(game, refusal);
}

// `loader` is the winmm.dll that the forwarding wsock32.dll hands the launcher route to (ADR 0324).
TempGame fallback_game(const wchar_t* image, const char* launcher = nullptr, const char* loader = NL_PROXY_DLL_PATH) {
  return TempGame(Setup{image, launcher, loader, NL_PROXY_WSOCK32_PATH}, NL_FALLBACK_HOST_PATH);
}

std::set<fs::path> tree(const fs::path& root) {
  std::set<fs::path> paths;
  for (const auto& entry : fs::recursive_directory_iterator(root)) paths.insert(entry.path());
  return paths;
}

void check_waiting_host(TempGame& game, bool tool, const wchar_t* mode, const char* refusal, const wchar_t* environment = L"") {
  auto expected = tree(game.root);
  expected.insert(game.marker);
  REQUIRE(game.run(mode, L"", environment) == 0);
  if (tool) {
    CHECK(tree(game.root) == expected);  // the host's marker is the only new file or folder anywhere in the game
    CHECK(read(game.marker).find("\nclaim=unset\n") != std::string::npos);
  } else {
    check_refusal(game, refusal);
  }
}

void check_start_log(const fs::path& file, const char* phase) {
  REQUIRE(fs::is_regular_file(file));
  const auto log = read(file);
  CHECK(log.find(std::string("\nphase=") + phase + "\nentry_point_restored=1\n") != std::string::npos);
  CHECK(log.find(std::string_view(phase) == "exe_entry_point" ? "\nproxy=winmm.dll\n" : "\nproxy=wsock32.dll\n") != std::string::npos);
  CHECK(log.find("\nstartup.complete=1\n") != std::string::npos);
  CHECK(log.find("\nrefusal=") == std::string::npos);
}
}  // namespace

TEST_CASE("the launcher hook logs before LauncherMain's work and restores it") {
  TempGame game(kMainLayout);
  REQUIRE(game.run() == 0);
  check_launcher_start(game);
}

TEST_CASE("LauncherMain follows an E9 jump") {
  check_launcher_jumps(NL_MAIN_LAUNCHER_E9_PATH, {Jump::e9});
}

TEST_CASE("LauncherMain follows an FF 25 jump") {
  check_launcher_jumps(NL_MAIN_LAUNCHER_FF25_PATH, {Jump::ff25});
}

TEST_CASE("LauncherMain follows an FF 25 jump and an E9 jump") {
  check_launcher_jumps(NL_MAIN_LAUNCHER_CHAIN_PATH, {Jump::ff25, Jump::e9});
}

TEST_CASE("bootstrap fallback: a short LauncherMain beside another function stays vanilla") {
  Module original{fs::path(NL_MAIN_LAUNCHER_SHORT_PATH)};
  REQUIRE(original.handle);
  const auto address = reinterpret_cast<DWORD64>(GetProcAddress(original.handle, "LauncherMain"));
  DWORD64 base{};
  const auto* first = RtlLookupFunctionEntry(address, &base, nullptr);
  REQUIRE(first && base + first->BeginAddress == address);
  REQUIRE(first->EndAddress - first->BeginAddress < 14);
  const auto* next = RtlLookupFunctionEntry(base + first->EndAddress, &base, nullptr);
  REQUIRE(next && next->BeginAddress == first->EndAddress);
  REQUIRE(next->EndAddress - first->BeginAddress >= 14);
  TempGame game(MainLayout{NL_MAIN_LAUNCHER_SHORT_PATH});
  check_vanilla_launcher(game, "LauncherMain is not one function of at least 14 bytes in launcher.dll's function table");
}

TEST_CASE("bootstrap fallback: a launcher without LauncherMain stays vanilla") {
  Module original{fs::path(NL_MAIN_LAUNCHER_MISSING_PATH)};
  REQUIRE(original.handle);
  REQUIRE(!GetProcAddress(original.handle, "LauncherMain"));
  REQUIRE(GetProcAddress(original.handle, "FixtureVanillaMain"));
  TempGame game(MainLayout{NL_MAIN_LAUNCHER_MISSING_PATH});
  check_vanilla_launcher(game, "launcher.dll has no export LauncherMain of its own");
}

TEST_CASE("bootstrap fallback: a LauncherMain jump outside launcher.dll stays vanilla") {
  const fs::path destination(NL_MAIN_LAUNCHER_MISSING_PATH);
  Module other{destination};
  Module original{fs::path(NL_MAIN_LAUNCHER_EXTERNAL_PATH)};
  REQUIRE(other.handle && original.handle && other.handle != original.handle);
  const auto* entry = reinterpret_cast<const char*>(GetProcAddress(original.handle, "LauncherMain"));
  const auto* body = reinterpret_cast<const char*>(GetProcAddress(other.handle, "FixtureVanillaMain"));
  REQUIRE(entry && body);
  REQUIRE(indirect_jump_target(entry) == body);
  TempGame game(MainLayout{NL_MAIN_LAUNCHER_EXTERNAL_PATH});
  fs::copy_file(destination, game.root / L"bin/win64" / destination.filename());
  check_vanilla_launcher(game, "LauncherMain's code is not inside launcher.dll");
}

TEST_CASE("the x86-64 layout's log names its proxy and phase") {
  TempGame game;
  REQUIRE(game.run() == 0);
  const auto log = read(game.log);
  CHECK(log.find("\nproxy=winmm.dll\n") != std::string::npos);
  CHECK(log.find("\nsystem_winmm=") != std::string::npos);
  CHECK(log.find("\nsystem_winmm.load_error=0\n") != std::string::npos);
  CHECK(number(log, "exports.total") == 181);
  CHECK(number(read(game.marker), "winmm_from_system32") == 0);
}

TEST_CASE("the off switches leave the main layout a pure pass through") {
  {
    TempGame game(kMainLayout);
    CHECK(game.run(L"\"-nonativeloader\"") == 0);
    CHECK(!fs::exists(game.root / L"native-loader"));
    CHECK(number(read(game.marker), "launcher_main") == 1);
    CHECK(number(read(game.marker), "log_present_at_main") == 0);
    CHECK(number(read(game.marker), "wsa_startup") == 0);  // still a working wsock32.dll
  }
  {
    TempGame game(kMainLayout);
    CHECK(game.run(L"", L"1") == 0);
    CHECK(!fs::exists(game.root / L"native-loader"));
  }
  {
    TempGame game(kMainLayout);
    fs::create_directory(game.root / L"native-loader");
    std::ofstream(game.root / L"native-loader/disable") << "test";
    CHECK(game.run() == 0);
    CHECK(!fs::exists(game.log));
    CHECK(!fs::exists(game.log.parent_path()));
  }
}

TEST_CASE("Chromium child roles stay inert in the main layout") {
  for (const auto* arguments : {L"--type=renderer", L"--type=gpu-process", L"--type=utility", L"--type renderer"}) {
    TempGame game(kMainLayout);
    CHECK(game.run(arguments) == 0);
    CHECK(!fs::exists(game.root / L"native-loader"));
    CHECK(number(read(game.marker), "log_present_at_main") == 0);
  }
}

// Update resistance (ADR 0308): what marks the game on the launcher route is the call of LauncherMain in this
// folder's launcher.dll, not what the executable is called or where in the game folder it sits.
TEST_CASE("the launcher route does not depend on the executable's name or place") {
  for (const auto* name : {L"gmod.exe", L"garrysmod64.exe"}) {
    TempGame renamed(kMainLayout, name);
    REQUIRE(renamed.run() == 0);
    const auto log = read(renamed.log);
    CHECK(log.find("phase=launcher_main\nentry_point_restored=1") != std::string::npos);
    CHECK(log.find("startup.complete=1") != std::string::npos);
    CHECK(number(read(renamed.marker), "log_present_at_main") == 1);
  }
  // In bin\win64, as the x86-64 branch has it, under a name winmm.dll does not know: wsock32.dll starts it.
  Setup moved;
  moved.host = L"bin\\win64\\garrysmod64.exe";
  moved.launcher = NL_MAIN_LAUNCHER_PATH;
  moved.wsock32 = NL_PROXY_WSOCK32_PATH;
  TempGame game(moved);
  REQUIRE(game.run() == 0);
  const auto log = read(game.log);
  CHECK(log.find("phase=launcher_main\nentry_point_restored=1") != std::string::npos);
  CHECK(log.find("\nproxy=wsock32.dll\n") != std::string::npos);
  CHECK(number(read(game.marker), "winmm_from_system32") == 0);  // the loader's winmm.dll loaded, and left the start alone
  CHECK(!fs::exists(fs::path(game.log.wstring() + L".1")));
}

TEST_CASE("a launcher.dll that loads after wsock32.dll is hooked when it arrives") {
  TempGame game(kMainLayout);
  REQUIRE(game.run(L"", L"", L"NL_TEST_WSOCK32_FIRST=1") == 0);
  const auto log = read(game.log);
  const auto marker = read(game.marker);
  CHECK(log.find("phase=launcher_main\nentry_point_restored=1") != std::string::npos);
  CHECK(log.find("startup.complete=1") != std::string::npos);
  CHECK(number(marker, "log_present_at_main") == 1);
  CHECK(number(marker, "launcher_arguments_current") == 1);
}

TEST_CASE("bootstrap fallback: a waiting proxy survives FreeLibrary and a later notification") {
  for (const auto* image : {L"gmod_win64.exe", L"bin/win64/hlmv.exe"}) {
    auto game = fallback_game(image);
    fs::copy_file(NL_ENGINE_FIXTURE_PATH, game.root / L"bin/win64/notice.dll");
    REQUIRE(game.run(L"free-proxy") == 0);
    const auto marker = read(game.marker);
    CHECK(number(marker, "proxy_mapped") == 1);
    CHECK(marker.find("\nclaim=unset\n") != std::string::npos);
    CHECK(!fs::exists(game.root / L"native-loader"));
  }
}

TEST_CASE("bootstrap fallback: the refusal writer survives freeing its launcher") {
  auto game = fallback_game(L"gmod_win64.exe", NL_MAIN_LAUNCHER_MISSING_PATH);
  REQUIRE(game.run(L"free-launcher", L"", L"NL_TEST_AWAIT_LOG=1") == 0);
  CHECK(number(read(game.marker), "proxy_mapped") == 1);
  check_refusal(game, "launcher.dll has no export LauncherMain of its own");
}

TEST_CASE("bootstrap fallback: wsock32 arriving inside a running LauncherMain leaves its bytes alone") {
  TempGame game(MainLayout{NL_LATE_LAUNCHER_PATH});
  fs::copy_file(NL_ENGINE_FIXTURE_PATH, game.root / L"bin/win64/engine.dll");
  REQUIRE(game.run(L"", L"", L"NL_TEST_AWAIT_LOG=1") == 0);
  const auto marker = read(game.marker);
  CHECK(number(marker, "launcher_main") == 1);
  CHECK(number(marker, "launcher_unchanged") == 1);
  check_refusal(game, "the game was already running when this file was loaded: launcher.dll no longer brings it in");
}

TEST_CASE("bootstrap fallback: engine before launcher is reported only for a root executable") {
  for (const bool tool : {false, true}) {
    auto game = fallback_game(tool ? L"bin/win64/hlmv.exe" : L"gmod_win64.exe");
    fs::copy_file(NL_ENGINE_FIXTURE_PATH, game.root / L"bin/win64/engine.dll");
    check_waiting_host(game, tool, L"engine", "engine.dll was loaded and no launcher.dll before it: the game no longer starts through LauncherMain");
  }
}

TEST_CASE("bootstrap fallback: missing notification registration is reported only for a root executable") {
  for (const bool tool : {false, true}) {
    for (const auto* environment : {L"", L"NL_TEST_NO_NOTIFICATION_API=1"}) {
      auto game = fallback_game(tool ? L"bin/win64/hlmv.exe" : L"gmod_win64.exe", nullptr, NL_NO_NOTIFICATION_PATH);
      check_waiting_host(game, tool, L"no-notification", "there is no launcher.dll in the process and Windows gives no notice of one", environment);
    }
  }
}

TEST_CASE("bootstrap fallback: the refusal writer leaves junction targets empty") {
  for (const bool at_logs : {false, true}) {
    auto game = fallback_game(L"gmod_win64.exe", NL_MAIN_LAUNCHER_MISSING_PATH);
    const auto outside = nl::test::scratch_dir("refusal-junction-" + std::to_string(GetCurrentProcessId()));
    const auto link = at_logs ? game.log.parent_path() : game.root / L"native-loader";
    fs::create_directories(link.parent_path());
    const auto command = L"cmd /d /v:off /c mklink /J \"" + link.wstring() + L"\" \"" + outside.wstring() + L"\" >nul";
    if (_wsystem(command.c_str()) != 0) {
      std::printf("  (skipped: could not create %s junction)\n", at_logs ? "logs" : "native-loader");
      fs::remove(outside);
      continue;
    }
    REQUIRE(fs::equivalent(link, outside));
    REQUIRE((GetFileAttributesW(link.c_str()) & FILE_ATTRIBUTE_REPARSE_POINT) != 0);
    REQUIRE(game.run(L"free-launcher") == 0);  // waits for the writer, even when it has no log to signal completion
    CHECK(read(game.marker).find("\nclaim=unset\n") != std::string::npos);
    CHECK(!fs::exists(game.log));
    CHECK(fs::is_empty(outside));  // even an empty logs directory behind the first link is a failure
    REQUIRE(RemoveDirectoryW(link.c_str()));
    nl::test::remove_scratch(outside);
  }
}

TEST_CASE("both entry names select the expected starts for each winmm") {
  constexpr auto entry = "exe_entry_point";
  // The forwarding wsock32.dll starts nothing itself (ADR 0324): it asks the winmm.dll beside it for the launcher
  // route. The loader's winmm.dll starts once, at the entry. The before-claim stand-in, which never claims, starts at
  // the entry as a loader up to 0.16.0 does and, like those, has no launcher route to offer, so the start stays one.
  // Another program's winmm.dll, or none, starts nothing, and wsock32.dll is still a working Winsock.
  struct Row { const wchar_t* name; const char* winmm; const char* start; };
  const Row rows[] = {
      {L"gmod.exe", NL_PROXY_DLL_PATH, entry}, {L"gmod_win64.exe", NL_PROXY_DLL_PATH, entry},
      {L"gmod.exe", NL_PROXY_BEFORE_CLAIM_PATH, entry}, {L"gmod_win64.exe", NL_PROXY_BEFORE_CLAIM_PATH, entry},
      {L"gmod.exe", NL_OTHER_WINMM_PATH, nullptr}, {L"gmod_win64.exe", NL_OTHER_WINMM_PATH, nullptr},
      {L"gmod.exe", nullptr, nullptr}, {L"gmod_win64.exe", nullptr, nullptr},
  };
  for (const auto& row : rows) {
    std::printf("  %ls, winmm=%s: %s\n", row.name, row.winmm ? row.winmm : "none", row.start ? row.start : "no start");
    TempGame game(Setup{fs::path(L"bin/win64") / row.name, NL_MAIN_LAUNCHER_PATH, row.winmm, NL_PROXY_WSOCK32_PATH});
    REQUIRE(game.run(L"", L"", L"NL_TEST_LOAD_WSOCK32=1") == 0);
    const auto marker = read(game.marker);
    CHECK(number(marker, "launcher_main") == 1);
    CHECK(number(marker, "log_present_at_main") == (row.start ? 1 : 0));
    CHECK(number(marker, "wsa_startup") == 0);
    CHECK(number(marker, "wsock32_from_system32") == 0);
    CHECK(number(marker, "wsock32_htonl") == 0x04030201ul);
    CHECK(number(marker, "winmm_from_system32") == (row.winmm == nullptr));
    if (row.winmm && std::string_view(row.winmm) == NL_PROXY_DLL_PATH) CHECK(number(marker, "claim") == number(marker, "host_pid"));
    else CHECK(marker.find("\nclaim=unset\n") != std::string::npos);
    if (row.start) check_start_log(game.log, row.start);
    else CHECK(!fs::exists(game.root / L"native-loader"));
    CHECK(!fs::exists(fs::path(game.log.wstring() + L".1")));
  }
  TempGame off(Setup{L"bin/win64/gmod.exe", NL_MAIN_LAUNCHER_PATH, NL_PROXY_BEFORE_CLAIM_PATH, NL_PROXY_WSOCK32_PATH});
  CHECK(off.run(L"-nonativeloader") == 0);
  CHECK(!fs::exists(off.root / L"native-loader"));
}

// A winmm.dll without the launcher route beside the forwarder: a loader up to 1.0.4 (the before-claim stand-in has
// no route to offer either), another program's, or none. The forwarder reads that from the file's export table without
// running it, and the game of the main layout runs as Steam ships it.
TEST_CASE("on the main layout a winmm.dll without the launcher route starts nothing") {
  for (const char* winmm : {NL_PROXY_BEFORE_CLAIM_PATH, NL_OTHER_WINMM_PATH, static_cast<const char*>(nullptr)}) {
    std::printf("  winmm=%s\n", winmm ? winmm : "none");
    TempGame game(Setup{L"gmod_win64.exe", NL_MAIN_LAUNCHER_PATH, winmm, NL_PROXY_WSOCK32_PATH});
    REQUIRE(game.run() == 0);
    const auto marker = read(game.marker);
    CHECK(number(marker, "launcher_main") == 1);
    CHECK(number(marker, "log_present_at_main") == 0);
    CHECK(number(marker, "wsa_startup") == 0);  // the launcher's Winsock call still reached System32's
    CHECK(marker.find("\nclaim=unset\n") != std::string::npos);
    CHECK(!fs::exists(game.root / L"native-loader"));
  }
}

TEST_CASE("a child replaces its parent's claim in both layouts") {
  const auto inherited = L"NATIVE_LOADER_CLAIM=" + std::to_wstring(GetCurrentProcessId());
  for (const fs::path image : {L"bin/win64/gmod.exe", L"bin/win64/gmod_win64.exe", L"gmod_win64.exe"}) {
    TempGame game(Setup{image, NL_MAIN_LAUNCHER_PATH, NL_PROXY_DLL_PATH, NL_PROXY_WSOCK32_PATH});
    REQUIRE(game.run(L"", L"", inherited) == 0);
    check_start_log(game.log, image.has_parent_path() ? "exe_entry_point" : "launcher_main");
    CHECK(!fs::exists(fs::path(game.log.wstring() + L".1")));
    const auto marker = read(game.marker);
    CHECK(number(marker, "host_pid") != GetCurrentProcessId());
    CHECK(number(marker, "claim") == number(marker, "host_pid"));
    CHECK(number(marker, "wsa_startup") == 0);
  }
}

TEST_CASE("an unclaimed modern winmm leaves the launcher route open in gmod.exe") {
  // With winmm loaded but its entry route switched off, its product name alone must not suppress wsock32.
  TempGame game(Setup{L"bin/win64/gmod.exe", NL_MAIN_LAUNCHER_PATH, NL_PROXY_DLL_PATH, NL_PROXY_WSOCK32_PATH});
  REQUIRE(game.run(L"", L"1", L"NL_TEST_ENABLE_AT_LAUNCHER=1") == 0);
  const auto marker = read(game.marker);
  CHECK(number(marker, "winmm_from_system32") == 0);
  CHECK(number(marker, "wsa_startup") == 0);
  CHECK(number(marker, "claim") == number(marker, "host_pid"));
  check_start_log(game.log, "launcher_main");
  CHECK(!fs::exists(fs::path(game.log.wstring() + L".1")));
}

TEST_CASE("with both files installed each layout starts the loader once") {
  {
    // The x86-64 layout: winmm.dll starts the loader; wsock32.dll, which an engine DLL's import loads later,
    // is a plain proxy of System32's.
    TempGame game;
    game.add_other_proxy();
    REQUIRE(game.run(L"", L"", L"NL_TEST_LOAD_WSOCK32=1") == 0);
    const auto log = read(game.log);
    const auto marker = read(game.marker);
    CHECK(log.find("phase=exe_entry_point\nentry_point_restored=1") != std::string::npos);
    CHECK(log.find("\nproxy=winmm.dll\n") != std::string::npos);
    CHECK(log.find("startup.complete=1") != std::string::npos);
    CHECK(number(marker, "wsock32_loaded") == 1);
    CHECK(number(marker, "wsock32_from_system32") == 0);  // the loader's file, beside the executable
    CHECK(number(marker, "wsock32_htonl") == 0x04030201ul);
    CHECK(!fs::exists(fs::path(game.log.wstring() + L".1")));  // one start, one log
  }
  {
    // The main layout: wsock32.dll brings the loader's winmm.dll in and hands it the launcher route; the executable's
    // own WINMM.dll import stays System32's.
    TempGame game(kMainLayout);
    game.add_other_proxy();
    REQUIRE(game.run() == 0);
    const auto log = read(game.log);
    CHECK(log.find("phase=launcher_main\nentry_point_restored=1") != std::string::npos);
    CHECK(log.find("startup.complete=1") != std::string::npos);
    CHECK(number(read(game.marker), "winmm_from_system32") == 1);
    CHECK(!fs::exists(fs::path(game.log.wstring() + L".1")));
  }
}

TEST_CASE("the main layout's log rotates like the other") {
  TempGame game(kMainLayout);
  for (int i = 0; i < 3; ++i) REQUIRE(game.run() == 0);
  CHECK(fs::exists(game.log));
  CHECK(fs::exists(fs::path(game.log.wstring() + L".1")));
  CHECK(fs::exists(fs::path(game.log.wstring() + L".2")));
  CHECK(!fs::exists(fs::path(game.log.wstring() + L".3")));
}

TEST_CASE("log rotation keeps the current log and five previous logs") {
  TempGame game;
  for (int i = 0; i < 8; ++i) REQUIRE(game.run() == 0);
  CHECK(fs::exists(game.log));
  for (int i = 1; i <= 5; ++i) CHECK(fs::exists(fs::path(game.log.wstring() + L"." + std::to_wstring(i))));
  CHECK(!fs::exists(fs::path(game.log.wstring() + L".6")));
  CHECK(std::distance(fs::directory_iterator(game.log.parent_path()), fs::directory_iterator{}) == 6);
}
