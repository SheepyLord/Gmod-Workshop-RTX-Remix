// The matrix stack guard (ADR 0292): PopMatrix's core read from the game's own bytes (and refused when any part
// differs), the refusal rule, both slots found once in a synthetic image (never with the slots apart, twice, another
// text or another layout), both found in an installed game's materialsystem.dll, nothing installed outside a Remix
// start, and the module's contract (every realm installs it and publishes how it went).
#include "matrix_guard.h"
#include "nl_test.h"
#include "queue_check.h"

#include <windows.h>

#include <cstdio>
#include <cstring>
#include <cwchar>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

namespace mg = nl::engine_guard::matrix_guard;
namespace qc = nl::engine_guard::queue_check;

namespace {
// The game's bytes (materialsystem.dll of 2026-11): CMatRenderContext's PopMatrix at 0x3b750 and the base class's pop
// at 0x3b810, both warning with the text at 0xbca68; CMatQueuedRenderContext's PopMatrix at 0x343d0 calls the latter.
const std::vector<std::uint8_t> kHardware = {0x48, 0x83, 0xEC, 0x28, 0x4C, 0x8B, 0xC1, 0x48, 0x63, 0x89, 0x88, 0x00,
                                             0x00, 0x00, 0x48, 0xC1, 0xE1, 0x05, 0x42, 0x8B, 0x84, 0x01, 0xA8, 0x00,
                                             0x00, 0x00, 0x83, 0xF8, 0x01, 0x7D, 0x1F, 0x48, 0x8D, 0x0D, 0xF2, 0x12,
                                             0x08, 0x00, 0xFF, 0x15, 0xAC, 0x8B, 0x07, 0x00, 0xC3};
const std::vector<std::uint8_t> kBase = {0x4C, 0x8B, 0xC1, 0x48, 0x63, 0x89, 0x88, 0x00, 0x00, 0x00, 0x48, 0xC1,
                                         0xE1, 0x05, 0x42, 0x8B, 0x84, 0x01, 0xA8, 0x00, 0x00, 0x00, 0x83, 0xF8,
                                         0x01, 0x7D, 0x0E, 0x48, 0x8D, 0x0D, 0x36, 0x12, 0x08, 0x00, 0xC3};
constexpr std::uintptr_t kHardwareRva = 0x3b750, kBaseRva = 0x3b810, kText = 0xbca68;

bool at_text(const void*, std::uintptr_t rva) { return rva == kText; }
bool never(const void*, std::uintptr_t) { return false; }

void put32(std::vector<std::uint8_t>& code, std::size_t at, std::uint32_t value) {
  for (int i = 0; i < 4; ++i) code[at + i] = static_cast<std::uint8_t>(value >> (8 * i));
}

// A synthetic materialsystem.dll mapped as an image: headers, a code section (padded with int3) and a read-only data
// section holding the two vtables and the underflow text.
struct FakeImage {
  static constexpr std::uintptr_t kLoaded = 0x180000000;
  static constexpr std::uint32_t kCode = 0x1000, kData = 0x5000, kSize = 0x6000;
  static constexpr std::uint32_t kHardwareTable = kData, kQueuedTable = kData + 0x200;
  static constexpr std::uint32_t kUnderflow = kData + 0x400, kOther = kData + 0x440, kFiller = 0x4F00;
  std::vector<std::uint8_t> bytes;
  std::uint32_t next = kCode;
  FakeImage() : bytes(kSize, 0) {
    std::fill(bytes.begin() + kCode, bytes.begin() + kData, std::uint8_t{0xCC});
    auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(bytes.data());
    dos->e_magic = IMAGE_DOS_SIGNATURE;
    dos->e_lfanew = 0x80;
    auto* nt = reinterpret_cast<IMAGE_NT_HEADERS64*>(bytes.data() + 0x80);
    nt->Signature = IMAGE_NT_SIGNATURE;
    nt->FileHeader.Machine = IMAGE_FILE_MACHINE_AMD64;
    nt->FileHeader.NumberOfSections = 2;
    nt->FileHeader.SizeOfOptionalHeader = sizeof(IMAGE_OPTIONAL_HEADER64);
    nt->OptionalHeader.Magic = IMAGE_NT_OPTIONAL_HDR64_MAGIC;
    nt->OptionalHeader.ImageBase = kLoaded;
    nt->OptionalHeader.SizeOfImage = kSize;
    auto* sections = IMAGE_FIRST_SECTION(nt);
    std::memcpy(sections[0].Name, ".text", 5);
    sections[0].VirtualAddress = kCode;
    sections[0].Misc.VirtualSize = kData - kCode;
    sections[0].SizeOfRawData = kData - kCode;
    sections[0].Characteristics = IMAGE_SCN_CNT_CODE | IMAGE_SCN_MEM_EXECUTE | IMAGE_SCN_MEM_READ;
    std::memcpy(sections[1].Name, ".rdata", 6);
    sections[1].VirtualAddress = kData;
    sections[1].Misc.VirtualSize = kSize - kData;
    sections[1].SizeOfRawData = kSize - kData;
    sections[1].Characteristics = IMAGE_SCN_CNT_INITIALIZED_DATA | IMAGE_SCN_MEM_READ;
    const char underflow[] = "CMatRenderContextBase::PopMatrix: Underflow!\n";
    std::memcpy(bytes.data() + kUnderflow, underflow, sizeof(underflow));
    const char other[] = "CMatRenderContextBase::PushMatrix: Overflow!\n";
    std::memcpy(bytes.data() + kOther, other, sizeof(other));
    bytes[kFiller] = 0xC3;  // a function the other slots point at
    for (std::size_t i = 0; i < 24; ++i) {
      table(kHardwareTable)[i] = kLoaded + kFiller;
      table(kQueuedTable)[i] = kLoaded + kFiller;
    }
  }
  std::uintptr_t* table(std::uint32_t at) { return reinterpret_cast<std::uintptr_t*>(bytes.data() + at); }
  // Places a function in the code section (int3 after it); returns its RVA.
  std::uint32_t put(const std::vector<std::uint8_t>& code) {
    const std::uint32_t rva = next;
    std::memcpy(bytes.data() + rva, code.data(), code.size());
    next += static_cast<std::uint32_t>((code.size() + 0x20) & ~std::size_t{0xF});
    return rva;
  }
  // A pop whose core's lea points at `text`, with or without the hardware function's prologue.
  std::uint32_t put_pop(bool prologue, std::uint32_t text = kUnderflow, std::uint32_t mode = 0x88) {
    std::vector<std::uint8_t> code = prologue ? kHardware : kBase;
    const std::size_t core = prologue ? 4 : 0;
    put32(code, core + 6, mode);
    const std::uint32_t rva = next;
    put32(code, core + 30, text - static_cast<std::uint32_t>(rva + core + 34));
    return put(code);
  }
  // The queued context's pop: push rbx; sub rsp,20h; mov rbx,rcx; call <target>; ...; ret.
  std::uint32_t put_queued(std::uint32_t target) {
    std::vector<std::uint8_t> code = {0x40, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x8B, 0xD9, 0xE8, 0, 0, 0, 0,
                                      0x48, 0x83, 0xC4, 0x20, 0x5B, 0xC3};
    const std::uint32_t rva = next;
    put32(code, 10, target - (rva + 14));
    return put(code);
  }
  mg::Slots find(std::size_t slots = 24) {
    return mg::find_slots(bytes.data(), kLoaded, table(kHardwareTable), slots, table(kQueuedTable), slots);
  }
};

// The game's file at `relative` in its install: the variable's path, else the PoC's or the game's install found in
// Steam's libraries (its registry key and libraryfolders.vdf). "" when there is none (CI).
std::wstring installed(const wchar_t* variable, const wchar_t* relative) {
  wchar_t path[MAX_PATH]{};
  if (GetEnvironmentVariableW(variable, path, MAX_PATH)) return path;
  wchar_t steam[MAX_PATH]{};
  DWORD size = sizeof(steam);
  if (RegGetValueW(HKEY_CURRENT_USER, L"Software\\Valve\\Steam", L"SteamPath", RRF_RT_REG_SZ, nullptr, steam, &size) !=
      ERROR_SUCCESS)
    return {};
  std::ifstream file(std::wstring(steam) + L"\\steamapps\\libraryfolders.vdf");
  std::string line;
  while (std::getline(file, line)) {
    const auto key = line.find("\"path\"");
    if (key == std::string::npos) continue;
    const auto open = line.find('"', key + 6);
    const auto close = open == std::string::npos ? open : line.find('"', open + 1);
    if (close == std::string::npos) continue;
    std::string library;
    for (std::size_t i = open + 1; i < close; ++i) {
      if (line[i] == '\\' && i + 1 < close && line[i + 1] == '\\') ++i;
      library += line[i];
    }
    const int length = MultiByteToWideChar(CP_UTF8, 0, library.c_str(), -1, nullptr, 0);
    std::wstring wide(static_cast<std::size_t>(length > 0 ? length : 1), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, library.c_str(), -1, wide.data(), length);
    wide.resize(std::wcslen(wide.c_str()));
    for (const wchar_t* game : {L"GarrysMod_PoC", L"GarrysMod"}) {
      const std::wstring candidate = wide + L"\\steamapps\\common\\" + game + L"\\" + relative;
      if (GetFileAttributesW(candidate.c_str()) != INVALID_FILE_ATTRIBUTES) return candidate;
    }
  }
  return {};
}
}  // namespace

TEST_CASE("matrix guard: PopMatrix's core is read from the game's own bytes") {
  const mg::Layout hardware = mg::parse_core(kHardware.data() + 4, kHardware.size() - 4, kHardwareRva + 4, &at_text, nullptr);
  CHECK(hardware.found());
  CHECK(hardware.mode == 0x88);
  CHECK(hardware.count == 0xa8);
  CHECK(hardware.shift == 5);
  const mg::Layout base = mg::parse_core(kBase.data(), kBase.size(), kBaseRva, &at_text, nullptr);
  CHECK(base.found());
  CHECK(base == hardware);
  // Not at the function's start: the prologue comes first.
  CHECK(!mg::parse_core(kHardware.data(), kHardware.size(), kHardwareRva, &at_text, nullptr).found());
  // Another text, no check of it, too few bytes.
  CHECK(!mg::parse_core(kBase.data(), kBase.size(), kBaseRva, &never, nullptr).found());
  CHECK(!mg::parse_core(kBase.data(), kBase.size(), kBaseRva, nullptr, nullptr).found());
  CHECK(!mg::parse_core(kBase.data(), 33, kBaseRva, &at_text, nullptr).found());
  // Any fixed byte changed (the operands may differ, the instructions may not).
  for (std::size_t i : {0u, 1u, 2u, 3u, 4u, 5u, 10u, 11u, 12u, 14u, 15u, 16u, 17u, 22u, 23u, 24u, 25u, 27u, 28u, 29u}) {
    std::vector<std::uint8_t> changed = kBase;
    changed[i] ^= 0x01;
    CHECK(!mg::parse_core(changed.data(), changed.size(), kBaseRva, &at_text, nullptr).found());
  }
  // A shift that is no stack's size, a mode or count offset beyond any object.
  std::vector<std::uint8_t> shift = kBase;
  shift[13] = 0x20;
  CHECK(!mg::parse_core(shift.data(), shift.size(), kBaseRva, &at_text, nullptr).found());
  std::vector<std::uint8_t> distant = kBase;
  distant[8] = 0x01;  // mode at +0x10088
  CHECK(!mg::parse_core(distant.data(), distant.size(), kBaseRva, &at_text, nullptr).found());
}

TEST_CASE("matrix guard: a pop is refused when it would leave its stack empty") {
  CHECK(mg::refuse(0, 1));   // the view stack's base entry
  CHECK(mg::refuse(1, 1));   // the projection's
  CHECK(mg::refuse(10, 1));  // the model's
  CHECK(mg::refuse(0, 0));   // already empty: the engine warns and does nothing
  CHECK(mg::refuse(0, -1));
  CHECK(!mg::refuse(0, 2));
  CHECK(!mg::refuse(10, 33));
  CHECK(!mg::refuse(-1, 1));  // a mode that is no stack's: the engine's own business
  CHECK(!mg::refuse(mg::kModes, 1));
}

TEST_CASE("matrix guard: both slots found once in a synthetic image") {
  {
    FakeImage image;
    const std::uint32_t hardware = image.put_pop(true);
    const std::uint32_t base = image.put_pop(false);
    const std::uint32_t queued = image.put_queued(base);
    image.table(FakeImage::kHardwareTable)[20] = FakeImage::kLoaded + hardware;
    image.table(FakeImage::kQueuedTable)[20] = FakeImage::kLoaded + queued;
    const mg::Slots slots = image.find();
    if (!slots.found()) std::printf("  %s\n", slots.reason.c_str());
    CHECK(slots.found());
    CHECK(slots.slot == 20);
    CHECK(slots.hardware_rva == hardware);
    CHECK(slots.queued_rva == queued);
    CHECK(slots.base_rva == base);
    CHECK(slots.layout.mode == 0x88 && slots.layout.count == 0xa8 && slots.layout.shift == 5);
    // The vtables read no further than they may: two slots are not enough.
    CHECK(!image.find(2).found());
  }
  {  // the queued pop in another slot
    FakeImage image;
    image.table(FakeImage::kHardwareTable)[20] = FakeImage::kLoaded + image.put_pop(true);
    image.table(FakeImage::kQueuedTable)[19] = FakeImage::kLoaded + image.put_queued(image.put_pop(false));
    const mg::Slots slots = image.find();
    CHECK(!slots.found());
    CHECK(slots.reason.find("same slot") != std::string::npos);
  }
  {  // two hardware candidates
    FakeImage image;
    image.table(FakeImage::kHardwareTable)[20] = FakeImage::kLoaded + image.put_pop(true);
    image.table(FakeImage::kHardwareTable)[21] = FakeImage::kLoaded + image.put_pop(true);
    image.table(FakeImage::kQueuedTable)[20] = FakeImage::kLoaded + image.put_queued(image.put_pop(false));
    const mg::Slots slots = image.find();
    CHECK(!slots.found());
    CHECK(slots.reason.find("more than once") != std::string::npos);
  }
  {  // another text: not PopMatrix
    FakeImage image;
    image.table(FakeImage::kHardwareTable)[20] = FakeImage::kLoaded + image.put_pop(true, FakeImage::kOther);
    image.table(FakeImage::kQueuedTable)[20] = FakeImage::kLoaded + image.put_queued(image.put_pop(false));
    CHECK(!image.find().found());
  }
  {  // the queued pop calls a function that is not the base class's pop
    FakeImage image;
    image.table(FakeImage::kHardwareTable)[20] = FakeImage::kLoaded + image.put_pop(true);
    image.table(FakeImage::kQueuedTable)[20] = FakeImage::kLoaded + image.put_queued(FakeImage::kFiller);
    const mg::Slots slots = image.find();
    CHECK(!slots.found());
    CHECK(slots.reason.find("CMatQueuedRenderContext") != std::string::npos);
  }
  {  // the two read different stacks
    FakeImage image;
    image.table(FakeImage::kHardwareTable)[20] = FakeImage::kLoaded + image.put_pop(true);
    image.table(FakeImage::kQueuedTable)[20] =
        FakeImage::kLoaded + image.put_queued(image.put_pop(false, FakeImage::kUnderflow, 0x90));
    const mg::Slots slots = image.find();
    CHECK(!slots.found());
    CHECK(slots.reason.find("different stacks") != std::string::npos);
  }
  {  // no vtables
    FakeImage image;
    CHECK(!mg::find_slots(image.bytes.data(), FakeImage::kLoaded, nullptr, 24, image.table(FakeImage::kQueuedTable), 24).found());
    CHECK(!mg::find_slots(image.bytes.data(), FakeImage::kLoaded, image.table(FakeImage::kHardwareTable), 24, nullptr, 24).found());
  }
}

TEST_CASE("matrix guard: both slots found once in an installed game's materialsystem.dll") {
  const std::wstring path = installed(L"NL_MATERIALSYSTEM_DLL", L"bin\\win64\\materialsystem.dll");
  if (path.empty()) return;  // no game on this machine (CI)
  // Mapped as an image (sections where they load) but not relocated: the slots hold preferred-base addresses.
  const HMODULE mapped = LoadLibraryExW(path.c_str(), nullptr, LOAD_LIBRARY_AS_IMAGE_RESOURCE | LOAD_LIBRARY_AS_DATAFILE);
  REQUIRE(mapped != nullptr);
  const auto* base = reinterpret_cast<const std::uint8_t*>(reinterpret_cast<std::uintptr_t>(mapped) & ~std::uintptr_t{3});
  const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + reinterpret_cast<const IMAGE_DOS_HEADER*>(base)->e_lfanew);
  const std::uintptr_t preferred = nt->OptionalHeader.ImageBase;
  const std::uintptr_t* hardware = qc::find_vtable(base, preferred, ".?AVCMatRenderContext@@");
  const std::uintptr_t* queued = qc::find_vtable(base, preferred, ".?AVCMatQueuedRenderContext@@");
  CHECK(hardware != nullptr);
  CHECK(queued != nullptr);
  const mg::Slots slots = mg::find_slots(base, preferred, hardware, mg::kMaxSlots, queued, mg::kMaxSlots);
  if (!slots.found()) std::printf("  not found: %s\n", slots.reason.c_str());
  CHECK(slots.found());
  if (slots.found()) {
    std::printf("  PopMatrix in slot %zu: CMatRenderContext's at 0x%llx, CMatQueuedRenderContext's at 0x%llx calling 0x%llx; "
                "mode at +0x%x, counts at +0x%x, stacks of %u bytes\n",
                slots.slot, static_cast<unsigned long long>(slots.hardware_rva),
                static_cast<unsigned long long>(slots.queued_rva), static_cast<unsigned long long>(slots.base_rva),
                slots.layout.mode, slots.layout.count, 1u << slots.layout.shift);
    CHECK(slots.layout.shift == 5);
    CHECK(slots.hardware_rva != slots.base_rva);
  }
  // CMaterialSystem's vtable is no render context's.
  const std::uintptr_t* system = qc::find_vtable(base, preferred, ".?AVCMaterialSystem@@");
  if (system) CHECK(!mg::find_slots(base, preferred, system, mg::kMaxSlots, queued, mg::kMaxSlots).found());
  FreeLibrary(mapped);
}

TEST_CASE("matrix guard: nothing installs outside a Remix start") {
  if (GetModuleHandleW(L"d3d9.dll")) return;  // never in this test process
  const auto status = mg::install();
  CHECK(!status.installed);
  CHECK(status.reason == "not a Remix start");
  CHECK(mg::status().refused == 0);
}

TEST_CASE("matrix guard: the module installs it in every realm and publishes how it went") {
  std::ifstream file(NL_ENGINE_GUARD_MODULE_SOURCE);
  REQUIRE(file.good());
  std::stringstream read;
  read << file.rdbuf();
  const std::string text = read.str();
  const auto open = text.find("GMOD_MODULE_OPEN()");
  REQUIRE(open != std::string::npos);
  const auto states = text.find("matrix_guard::set_lua_states(&lua_states)", open);
  const auto call = text.find("matrix_guard::install()", open);
  const auto menu = text.find("if (menu) {", open);
  REQUIRE(states != std::string::npos);
  REQUIRE(call != std::string::npos);
  REQUIRE(menu != std::string::npos);
  CHECK(states < call);
  CHECK(call < menu);
  const auto reason = text.find("SetField(-2, \"matrix_guard\")", open);
  const auto function = text.find("SetField(-2, \"MatrixGuard\")", open);
  CHECK(reason != std::string::npos && reason < menu);
  CHECK(function != std::string::npos && function < menu);
}
