// The threaded cancel (ADR 0406): the engine's two Cancel functions classified from their real bytes and refused when a
// byte differs; their vtables and slots found once in an installed game's client.dll and server.dll (skipped without a
// game); a cancel that ends at once run on a thread of its own, the HTTP flag set first, counted quick; one that does not
// end within the wait handed over and counted finished when it ends; the module's contract (every realm installs it and
// publishes how it went and the counts).
#include "nl_test.h"
#include "threaded_cancel.h"

#include <windows.h>

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

namespace tc = nl::engine_guard::threaded_cancel;

namespace {
// CLuaCurlHTTPRequest's and CPlaySoundThread's Cancel in client.dll of the public build 27128702 (rva 0xdb570 and
// 0x14a9d0), as loaded at the preferred base 0x180000000.
constexpr std::uint8_t kHttpBytes[] = {0x40, 0x53, 0x48, 0x83, 0xEC, 0x20, 0xB8, 0x01, 0x00, 0x00, 0x00, 0x48, 0x8D,
                                       0x59, 0xE0, 0x86, 0x41, 0x0A, 0x48, 0x8B, 0xCB, 0xE8, 0x66, 0x6A, 0x2F, 0x00,
                                       0x48, 0x85, 0xDB, 0x74, 0x13, 0x48, 0x8B, 0x03, 0xBA, 0x01, 0x00, 0x00, 0x00,
                                       0x48, 0x8B, 0xCB, 0x48, 0x83, 0xC4, 0x20, 0x5B, 0x48, 0xFF, 0x20, 0x48, 0x83};
constexpr std::uintptr_t kHttpAddress = 0x1800db570;
constexpr std::uint8_t kPlayUrlBytes[] = {
    0x48, 0x89, 0x5C, 0x24, 0x08, 0x57, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x8D, 0x59, 0xE0, 0x48, 0x8B, 0xF9, 0x48, 0x8B,
    0xCB, 0xE8, 0x07, 0x76, 0x28, 0x00, 0x48, 0x8B, 0x4F, 0x08, 0x48, 0x85, 0xC9, 0x74, 0x17, 0x48, 0x8B, 0x01, 0xFF,
    0x50, 0x08, 0x48, 0x8B, 0x4F, 0x08, 0x48, 0x8B, 0x01, 0xFF, 0x10, 0x48, 0xC7, 0x47, 0x08, 0x00, 0x00, 0x00, 0x00,
    0x48, 0x85, 0xDB, 0x74, 0x0D, 0x48, 0x8B, 0x03, 0xBA, 0x01, 0x00, 0x00, 0x00, 0x48, 0x8B, 0xCB, 0xFF, 0x10};
constexpr std::uintptr_t kPlayUrlAddress = 0x18014a9d0;

std::vector<std::uint8_t> copy(const std::uint8_t* bytes, std::size_t size) { return {bytes, bytes + size}; }

std::vector<std::wstring> steam_libraries() {
  std::vector<std::wstring> out;
  wchar_t steam[MAX_PATH]{};
  DWORD size = sizeof(steam);
  if (RegGetValueW(HKEY_CURRENT_USER, L"Software\\Valve\\Steam", L"SteamPath", RRF_RT_REG_SZ, nullptr, steam, &size) !=
      ERROR_SUCCESS)
    return out;
  std::ifstream file(std::wstring(steam) + L"\\steamapps\\libraryfolders.vdf");
  std::string line;
  while (std::getline(file, line)) {
    const auto key = line.find("\"path\"");
    if (key == std::string::npos) continue;
    const auto open = line.find('"', key + 6);
    const auto close = open == std::string::npos ? open : line.find('"', open + 1);
    if (close == std::string::npos) continue;
    std::string path;
    for (std::size_t i = open + 1; i < close; ++i) {
      if (line[i] == '\\' && i + 1 < close && line[i + 1] == '\\') ++i;
      path += line[i];
    }
    const int length = MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, nullptr, 0);
    std::wstring wide(static_cast<std::size_t>(length > 0 ? length : 1), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, wide.data(), length);
    wide.resize(std::wcslen(wide.c_str()));
    out.push_back(wide);
  }
  return out;
}

// A game DLL: the variable's path, else the PoC's (x86-64 layout) or the game's (either layout) in Steam's libraries.
std::wstring installed(const wchar_t* variable, const wchar_t* name) {
  wchar_t path[MAX_PATH]{};
  if (GetEnvironmentVariableW(variable, path, MAX_PATH)) return path;
  for (const auto& library : steam_libraries()) {
    for (const wchar_t* game : {L"GarrysMod_PoC", L"GarrysMod"}) {
      for (const wchar_t* folder : {L"\\bin\\win64\\", L"\\garrysmod\\bin\\win64\\"}) {
        const std::wstring candidate = library + L"\\steamapps\\common\\" + game + folder + name;
        if (GetFileAttributesW(candidate.c_str()) != INVALID_FILE_ATTRIBUTES) return candidate;
      }
    }
  }
  return {};
}

struct Mapped {
  HMODULE module = nullptr;
  const std::uint8_t* base = nullptr;
  std::uintptr_t preferred = 0;
  explicit Mapped(const std::wstring& path) {
    // Mapped as an image (sections where they load) but not relocated: pointers hold preferred-base addresses.
    module = LoadLibraryExW(path.c_str(), nullptr, LOAD_LIBRARY_AS_IMAGE_RESOURCE | LOAD_LIBRARY_AS_DATAFILE);
    if (!module) return;
    base = reinterpret_cast<const std::uint8_t*>(reinterpret_cast<std::uintptr_t>(module) & ~std::uintptr_t{3});
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + reinterpret_cast<const IMAGE_DOS_HEADER*>(base)->e_lfanew);
    preferred = nt->OptionalHeader.ImageBase;
  }
  ~Mapped() {
    if (module) FreeLibrary(module);
  }
};

// Stand-ins for the engine's Cancel.
std::atomic<DWORD> g_ran_on{0};
std::atomic<int> g_ran{0};
void cancel_at_once(void*) {
  g_ran_on = GetCurrentThreadId();
  ++g_ran;
}

HANDLE g_release = nullptr;
std::atomic<int> g_slow_ran{0};
void cancel_slowly(void*) {
  WaitForSingleObject(g_release, 10000);
  ++g_slow_ran;
}
}  // namespace

TEST_CASE("threaded cancel: the engine's two Cancel functions are classified from their bytes") {
  const tc::Shape http = tc::classify(kHttpBytes, sizeof(kHttpBytes), kHttpAddress);
  CHECK(http.kind == tc::Kind::http);
  CHECK(http.flag == 0x0A);
  CHECK(http.join == kHttpAddress + 21 + 5 + 0x2F6A66);
  const tc::Shape sound = tc::classify(kPlayUrlBytes, sizeof(kPlayUrlBytes), kPlayUrlAddress);
  CHECK(sound.kind == tc::Kind::playurl);
  CHECK(sound.flag == -1);
  CHECK(sound.join == kPlayUrlAddress + 20 + 5 + 0x287607);
  // The same join in the build: both call Bootil's thread join.
  CHECK(http.join == sound.join);
}

TEST_CASE("threaded cancel: code that differs in any fixed byte, or is cut short, is not the engine's Cancel") {
  for (std::size_t i = 0; i < 50; ++i) {
    if (i >= 22 && i < 26) continue;  // the join's rel32
    auto bytes = copy(kHttpBytes, sizeof(kHttpBytes));
    bytes[i] ^= 0x01;
    CHECK(tc::classify(bytes.data(), bytes.size(), kHttpAddress).kind == tc::Kind::none);
  }
  for (std::size_t i = 0; i < sizeof(kPlayUrlBytes); ++i) {
    if (i >= 21 && i < 25) continue;
    auto bytes = copy(kPlayUrlBytes, sizeof(kPlayUrlBytes));
    bytes[i] ^= 0x01;
    CHECK(tc::classify(bytes.data(), bytes.size(), kPlayUrlAddress).kind == tc::Kind::none);
  }
  CHECK(tc::classify(kHttpBytes, 49, kHttpAddress).kind == tc::Kind::none);
  CHECK(tc::classify(kPlayUrlBytes, sizeof(kPlayUrlBytes) - 1, kPlayUrlAddress).kind == tc::Kind::none);
  CHECK(tc::classify(nullptr, 100, kHttpAddress).kind == tc::Kind::none);
}

TEST_CASE("threaded cancel: both slots found once in an installed game's client.dll, the HTTP one in its server.dll") {
  const std::wstring client = installed(L"NL_CLIENT_DLL", L"client.dll");
  if (client.empty()) return;  // no game on this machine (CI)
  {
    Mapped image(client);
    REQUIRE(image.module != nullptr);
    const tc::Plan plan = tc::plan(image.base, image.preferred, true);
    if (!plan.reason.empty()) std::printf("  client.dll: %s\n", plan.reason.c_str());
    CHECK(plan.reason.empty());
    CHECK(plan.http_slot != 0);
    CHECK(plan.playurl_slot != 0);
    CHECK(plan.http.kind == tc::Kind::http);
    CHECK(plan.http.flag == 0x0A);
    CHECK(plan.playurl.kind == tc::Kind::playurl);
    CHECK(plan.http.join == plan.playurl.join);
    CHECK(!plan.http_wrapped && !plan.playurl_wrapped);
    // The sub-object's table is not the class's own (offset 0), which is found too.
    const std::uintptr_t* primary = tc::find_vtable(image.base, image.preferred, ".?AVCLuaCurlHTTPRequest@@", 0);
    CHECK(primary != nullptr);
    CHECK(reinterpret_cast<std::uintptr_t>(primary) + 3 * 8 != plan.http_slot);
    // A wrapper the module would recognise is found without a shape.
    const tc::Plan wrapped = tc::plan(image.base, image.preferred, true, [](std::uintptr_t) { return true; });
    CHECK(wrapped.http_wrapped && wrapped.playurl_wrapped);
    CHECK(wrapped.http_slot == plan.http_slot && wrapped.playurl_slot == plan.playurl_slot);
    CHECK(tc::find_vtable(image.base, image.preferred, ".?AVNoSuchClassAnywhere@@", 0x20) == nullptr);
  }
  const std::wstring server = installed(L"NL_SERVER_DLL", L"server.dll");
  if (server.empty()) return;
  Mapped image(server);
  REQUIRE(image.module != nullptr);
  const tc::Plan plan = tc::plan(image.base, image.preferred, false);
  if (!plan.reason.empty()) std::printf("  server.dll: %s\n", plan.reason.c_str());
  CHECK(plan.reason.empty());
  CHECK(plan.http_slot != 0);
  CHECK(plan.http.kind == tc::Kind::http);
  CHECK(plan.playurl_slot == 0);
}

TEST_CASE("threaded cancel: a cancel that ends at once runs on its own thread, flag first, and counts as quick") {
  const auto before = tc::status();
  std::uint8_t request[64]{};
  g_ran_on = 0;
  g_ran = 0;
  CHECK(tc::cancel_for_test(&cancel_at_once, request, 0x0A, nullptr, 2000));
  CHECK(g_ran == 1);
  CHECK(g_ran_on != 0 && g_ran_on != GetCurrentThreadId());
  CHECK(request[0x0A] == 1);
  CHECK(request[0x09] == 0 && request[0x0B] == 0);
  const auto after = tc::status();
  CHECK(after.quick == before.quick + 1);
  CHECK(after.handed == before.handed);
}

TEST_CASE("threaded cancel: one that does not end within the wait is handed over and finishes later") {
  g_release = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  REQUIRE(g_release != nullptr);
  const auto before = tc::status();
  g_slow_ran = 0;
  std::uint8_t request[64]{};
  const auto started = std::chrono::steady_clock::now();
  CHECK(!tc::cancel_for_test(&cancel_slowly, request, -1, nullptr, 50));
  const auto waited = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - started);
  CHECK(waited.count() >= 40);
  CHECK(waited.count() < 1000);
  CHECK(g_slow_ran == 0);
  auto middle = tc::status();
  CHECK(middle.handed == before.handed + 1);
  CHECK(middle.finished == before.finished);
  CHECK(request[0x0A] == 0);  // no flag asked for
  SetEvent(g_release);
  for (int i = 0; i < 200 && tc::status().finished == before.finished; ++i)
    std::this_thread::sleep_for(std::chrono::milliseconds(10));
  CHECK(g_slow_ran == 1);
  CHECK(tc::status().finished == before.finished + 1);
  CloseHandle(g_release);
  g_release = nullptr;
}

TEST_CASE("threaded cancel: outside a game nothing is wrapped and the status says why") {
  const tc::Status status = tc::install();
  CHECK(!status.installed);
  CHECK(!status.reason.empty());
  CHECK(status.slots == 0);
}

TEST_CASE("threaded cancel: module.cpp installs it in every realm and publishes how it went and the counts") {
  std::ifstream file(NL_ENGINE_GUARD_MODULE_SOURCE);
  REQUIRE(file.good());
  std::stringstream read;
  read << file.rdbuf();
  const std::string text = read.str();
  const auto open = text.find("GMOD_MODULE_OPEN()");
  REQUIRE(open != std::string::npos);
  const auto call = text.find("threaded_cancel::install()", open);
  const auto menu = text.find("if (menu) {", open);
  REQUIRE(call != std::string::npos);
  REQUIRE(menu != std::string::npos);
  CHECK(call < menu);
  const auto reason = text.find("SetField(-2, \"threaded_cancel\")", open);
  const auto function = text.find("SetField(-2, \"ThreadedCancel\")", open);
  CHECK(reason != std::string::npos && reason < menu);
  CHECK(function != std::string::npos && function < menu);
}
