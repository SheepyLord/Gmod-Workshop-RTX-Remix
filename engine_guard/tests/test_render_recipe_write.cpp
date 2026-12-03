// Private code pages exercise the same suspension and protection changes as the game's render sites (ADR 0309).
#include "nl_test.h"
#include "render_recipe_write.h"
#include <windows.h>
#include <array>
#include <bit>
#include <cstring>

namespace rr = nl::engine_guard::render_recipes;
namespace {
struct Page {
  std::uint8_t* data;
  explicit Page(std::size_t size)
      : data(static_cast<std::uint8_t*>(VirtualAlloc(nullptr, size, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE))) {}
  ~Page() { if (data) VirtualFree(data, 0, MEM_RELEASE); }
};

struct Parked {
  volatile LONG entered = 0;
  volatile LONG leave = 0;
  HANDLE thread = nullptr;
  ~Parked() {
    if (thread) {
      InterlockedExchange(&leave, 1);
      WaitForSingleObject(thread, INFINITE);  // keep its code and the two flags alive until it returns
      CloseHandle(thread);
    }
  }
};
static_assert(offsetof(Parked, leave) == 4);

// mov [rcx],1; again: cmp dword ptr [rcx+4],0; je again; xor eax,eax; ret.
// Once 'entered' is set, both possible instruction pointers in the loop are inside the six bytes to change.
constexpr std::array<std::uint8_t, 15> kPark{
    0xc7, 0x01, 1, 0, 0, 0, 0x83, 0x79, 0x04, 0x00, 0x74, 0xfa, 0x33, 0xc0, 0xc3};
constexpr std::array<std::uint8_t, 6> kSkipLoop{0x90, 0x90, 0x90, 0x90, 0x90, 0x90};
constexpr std::size_t kLoop = 6;

DWORD protection(const void* address) {
  MEMORY_BASIC_INFORMATION mem{};
  REQUIRE(VirtualQuery(address, &mem, sizeof(mem)) == sizeof(mem));
  return mem.Protect;
}
}  // namespace

TEST_CASE("render recipe write: a thread in the bytes backs off; after it leaves the protected page is patched once") {
  Page page(4096);
  REQUIRE(page.data);
  std::memcpy(page.data, kPark.data(), kPark.size());
  DWORD old = 0;
  REQUIRE(VirtualProtect(page.data, kPark.size(), PAGE_EXECUTE_READ, &old));
  REQUIRE(FlushInstructionCache(GetCurrentProcess(), page.data, kPark.size()));

  Parked parked;
  const auto run = std::bit_cast<LPTHREAD_START_ROUTINE>(page.data);
  parked.thread = CreateThread(nullptr, 0, run, &parked, 0, nullptr);
  REQUIRE(parked.thread);
  const auto deadline = GetTickCount64() + 5000;
  while (!InterlockedCompareExchange(&parked.entered, 0, 0) && GetTickCount64() < deadline) Sleep(1);
  REQUIRE(InterlockedCompareExchange(&parked.entered, 0, 0) == 1);

  const auto blocked = rr::write_verified(page.data, kPark, kLoop, kSkipLoop);
  CHECK(blocked.outcome == rr::WriteOutcome::busy);
  CHECK(blocked.attempts > 1);
  CHECK(std::memcmp(page.data, kPark.data(), kPark.size()) == 0);
  CHECK(protection(page.data) == PAGE_EXECUTE_READ);
  InterlockedExchange(&parked.leave, 1);
  REQUIRE(WaitForSingleObject(parked.thread, 5000) == WAIT_OBJECT_0);  // every one of our suspensions was released

  auto stale = kPark;
  stale.back() = 0xcc;  // the write bytes still agree, but the rest of the matched site changed
  CHECK(rr::write_verified(page.data, stale, kLoop, kSkipLoop).outcome == rr::WriteOutcome::failed);
  CHECK(std::memcmp(page.data, kPark.data(), kPark.size()) == 0);
  REQUIRE(rr::write_verified(page.data, kPark, kLoop, kSkipLoop).outcome == rr::WriteOutcome::applied);
  REQUIRE(std::memcmp(page.data + kLoop, kSkipLoop.data(), kSkipLoop.size()) == 0);
  CHECK(protection(page.data) == PAGE_EXECUTE_READ);
  CHECK(rr::write_verified(page.data, kPark, kLoop, kSkipLoop).outcome == rr::WriteOutcome::already);
  Parked next;
  CHECK(run(&next) == 0);  // the new code returns with 'leave' still zero
  CHECK(next.entered == 1);
}

TEST_CASE("render recipe write: a replacement spanning different protections keeps both pages intact") {
  SYSTEM_INFO sys{};
  GetSystemInfo(&sys);
  Page pages(2 * static_cast<std::size_t>(sys.dwPageSize));
  REQUIRE(pages.data);
  auto* other = pages.data + sys.dwPageSize;
  auto* site = other - kLoop - 1;  // the six bytes to change would straddle the protection boundary
  std::memcpy(site, kPark.data(), kPark.size());
  DWORD old = 0;
  REQUIRE(VirtualProtect(pages.data, sys.dwPageSize, PAGE_EXECUTE_READ, &old));
  REQUIRE(VirtualProtect(other, sys.dwPageSize, PAGE_EXECUTE_READWRITE, &old));
  CHECK(rr::write_verified(site, kPark, kLoop, kSkipLoop).outcome == rr::WriteOutcome::failed);
  CHECK(std::memcmp(site, kPark.data(), kPark.size()) == 0);
  CHECK(protection(pages.data) == PAGE_EXECUTE_READ);
  CHECK(protection(other) == PAGE_EXECUTE_READWRITE);
}

TEST_CASE("render recipe write: the unchanged pattern prefix can cross into a readable neighbouring page") {
  SYSTEM_INFO sys{};
  GetSystemInfo(&sys);
  Page pages(2 * static_cast<std::size_t>(sys.dwPageSize));
  REQUIRE(pages.data);
  auto* code = pages.data + sys.dwPageSize;
  auto* site = code - kLoop;
  std::memcpy(site, kPark.data(), kPark.size());
  DWORD old = 0;
  REQUIRE(VirtualProtect(pages.data, sys.dwPageSize, PAGE_READONLY, &old));
  REQUIRE(VirtualProtect(code, sys.dwPageSize, PAGE_EXECUTE_READ, &old));
  REQUIRE(rr::write_verified(site, kPark, kLoop, kSkipLoop).outcome == rr::WriteOutcome::applied);
  CHECK(std::memcmp(site, kPark.data(), kLoop) == 0);
  CHECK(std::memcmp(code, kSkipLoop.data(), kSkipLoop.size()) == 0);
  CHECK(protection(pages.data) == PAGE_READONLY);
  CHECK(protection(code) == PAGE_EXECUTE_READ);
}
