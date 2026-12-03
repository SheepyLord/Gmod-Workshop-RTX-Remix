#include "nl/patch.h"
#include "nl_test.h"
#include <windows.h>
#include <cstring>

namespace {
struct Image {
  std::uint8_t* base = static_cast<std::uint8_t*>(VirtualAlloc(nullptr, 0x3000, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE));
  Image() {
    REQUIRE(base);
    auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(base);
    dos->e_magic = IMAGE_DOS_SIGNATURE; dos->e_lfanew = 128;
    auto* nt = reinterpret_cast<IMAGE_NT_HEADERS64*>(base + 128);
    nt->Signature = IMAGE_NT_SIGNATURE;
    nt->FileHeader.NumberOfSections = 1;
    nt->FileHeader.SizeOfOptionalHeader = sizeof(IMAGE_OPTIONAL_HEADER64);
    nt->OptionalHeader.Magic = IMAGE_NT_OPTIONAL_HDR64_MAGIC;
    nt->OptionalHeader.SizeOfHeaders = 4096;
    nt->OptionalHeader.SizeOfImage = 0x3000;
    auto* section = IMAGE_FIRST_SECTION(nt);
    section->VirtualAddress = 4096; section->Misc.VirtualSize = 8192;
    std::memcpy(base + 8190, "ABCDEF", 6);
  }
  ~Image() { VirtualFree(base, 0, MEM_RELEASE); }
  void protect(std::size_t at, DWORD flags) {
    DWORD old{}; REQUIRE(VirtualProtect(base + at, 4096, flags, &old));
  }
  DWORD protection(std::size_t at) {
    MEMORY_BASIC_INFORMATION m{}; REQUIRE(VirtualQuery(base + at, &m, sizeof(m))); return m.Protect;
  }
};
}
TEST_CASE("patch pages: guard/no-access are explicit refusals, a later safe attempt still runs") {
  using namespace nl::patch;
  Image image;
  auto spec = compile({"fixture","414243444546",2,"7172"});
  for (const DWORD flags : {DWORD(PAGE_NOACCESS), DWORD(PAGE_READONLY | PAGE_GUARD)}) {
    image.protect(8192, flags);
    CHECK(apply_compiled(image.base, 12288, spec).code == Code::unreadable);
    CHECK(image.protection(8192) == flags);
  }
  image.protect(8192, PAGE_READONLY);
  auto crosses = compile({"cross","414243444546",1,"7172"});
  CHECK(apply_compiled(image.base, 12288, crosses).code == Code::protection);
  CHECK(std::memcmp(image.base + 8190, "ABCDEF", 6) == 0);
  for (const auto failure : {Code::flush_failed, Code::restore_failed}) {
    fail_next_write_step(failure);
    CHECK(apply_compiled(image.base, 12288, spec).code == failure);
    CHECK(image.protection(8192) == PAGE_READONLY && image.protection(4096) == PAGE_READWRITE);
    CHECK(std::memcmp(image.base + 8190, "ABCDEF", 6) == 0);
  }
  CHECK(apply_compiled(image.base, 12288, spec).code == Code::applied);
  CHECK(std::memcmp(image.base + 8190, "ABqrEF", 6) == 0);
  CHECK(image.protection(8192) == PAGE_READONLY);
}
