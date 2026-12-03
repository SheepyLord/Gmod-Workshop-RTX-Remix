// The four actual rendering sites from the default, dev and x86-64 game DLLs (ADR 0309).
#include "render_recipes.h"
#include "nl/patch.h"
#include "nl/memory.h"
#include "nl/status.h"
#include "nl_test.h"
#include <windows.h>
#include <algorithm>
#include <array>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <memory>
#include <span>
#include <sstream>

namespace r = nl::engine_guard::render_recipes;
namespace {
struct Site {
  r::Recipe recipe;
  const wchar_t* dll;
  std::array<std::size_t, 3> rvas;  // X, P, D; starts of the excerpts below
  const char* classic;
  const char* patched;
  const char* x86_64;
  nl::manifest::Patch loader;  // original recipe from PATCH_SETS, applied only to private test memory
};
const Site kSites[] = {
    {r::Recipe::world_lights, L"engine.dll", {0x1150fc, 0x11d27e, 0x11db7e},
     "ff90b001000085c00f84fc000000", "b8020000009085c00f84fc000000", "ff90b001000085c00f84fa000000",
     {"mod_loadworldlights_hdr", "ff90????????85c00f84fa000000", 0, "b80200000090"}},
    {r::Recipe::vertex_size, L"shaderapidx9.dll", {0x67b0, 0x67c0, 0x67c0},
     "4881ec38010000488bd14c8d44242033c9e88af2ffff8b4424684881c438010000c3cccccccccccccc",
     "4881ec38010000488bd14c8d44242033c9e88af2ffff8b44246885c07503b004904881c438010000c3",
     "4881ec48010000488b052a9a09004833c44889842430010000488bd14c8d44242033c9e848f2ffff8b442468"
     "488b8c24300100004833cce884e303004881c448010000c3cccccccccccccc",
     {"zero_size_buffer_returns_4", "4833cce8????03004881c448", 0, "85c0750466b80400"}},
    {r::Recipe::vertex_format, L"shaderapidx9.dll", {0xa200, 0xa146, 0xa146},
     "4885d27520488b4500", "4885d2eb20488b4500", "4885db7521498b4500",
     {"skip_invalid_vertex_format_error", "4885db75??498b4500", 3, "eb"}},
    {r::Recipe::vertex_limit, L"materialsystem.dll", {0x32be6, 0x31914, 0x31734},
     "f77c24683bc10f4fc14881c438010000c3cccccccccccccc", "837c2468007404f77c24683bc10f4fc14881c438010000c3",
     "f77c24683bc10f4fc1488b8c24300100004833cce8c1da04004881c448010000c3cccccccccccc",
     {"zero_size_buffer_guard", "f77c24683bc10f4fc1488b8c24300100004833cce8????04004881c448010000", 0,
      "448b4424684585c0740341f7f839c80f4fc14881c448010000c3"}}};

struct FreePages {
  void operator()(std::uint8_t* p) const { VirtualFree(p, 0, MEM_RELEASE); }
};
using Pages = std::unique_ptr<std::uint8_t, FreePages>;
Pages pages(std::size_t size) {
  Pages p(static_cast<std::uint8_t*>(VirtualAlloc(nullptr, size, MEM_RESERVE | MEM_COMMIT, PAGE_EXECUTE_READWRITE)));
  REQUIRE(p != nullptr);
  return p;
}

struct Image {
  Pages data = pages(0x3000);
  IMAGE_SECTION_HEADER* sections = nullptr;
  Image() {
    auto* dos = reinterpret_cast<IMAGE_DOS_HEADER*>(data.get());
    dos->e_magic = IMAGE_DOS_SIGNATURE;
    dos->e_lfanew = 0x80;
    auto* nt = reinterpret_cast<IMAGE_NT_HEADERS64*>(data.get() + dos->e_lfanew);
    nt->Signature = IMAGE_NT_SIGNATURE;
    nt->FileHeader.NumberOfSections = 2;
    nt->FileHeader.SizeOfOptionalHeader = sizeof(IMAGE_OPTIONAL_HEADER64);
    nt->OptionalHeader.Magic = IMAGE_NT_OPTIONAL_HDR64_MAGIC;
    nt->OptionalHeader.SizeOfHeaders = 0x1000;
    nt->OptionalHeader.SizeOfImage = 0x3000;
    sections = IMAGE_FIRST_SECTION(nt);
    sections[0].VirtualAddress = 0x1000;
    sections[0].Misc.VirtualSize = 0x1000;
    sections[0].Characteristics = IMAGE_SCN_MEM_READ | IMAGE_SCN_MEM_EXECUTE;
    sections[1].VirtualAddress = 0x2000;
    sections[1].SizeOfRawData = 0x1000;  // VirtualSize zero: the loader counts the raw size here
    sections[1].Characteristics = IMAGE_SCN_MEM_READ;
  }
};

const IMAGE_NT_HEADERS64& headers(const std::uint8_t* image) {
  const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(image);
  return *reinterpret_cast<const IMAGE_NT_HEADERS64*>(image + dos->e_lfanew);
}

// Map as a resource so no game code runs. Only the private copy can ever be passed to a patcher.
Pages private_image(const std::filesystem::path& path) {
  const auto mapping = LoadLibraryExW(path.c_str(), nullptr, LOAD_LIBRARY_AS_IMAGE_RESOURCE | LOAD_LIBRARY_AS_DATAFILE);
  REQUIRE(mapping != nullptr);
  const std::unique_ptr<HINSTANCE__, decltype(&FreeLibrary)> resource(mapping, FreeLibrary);
  const auto* image = reinterpret_cast<const std::uint8_t*>(reinterpret_cast<std::uintptr_t>(mapping) & ~std::uintptr_t{3});
  const auto* nt = &headers(image);
  auto copy = pages(nt->OptionalHeader.SizeOfImage);
  std::memcpy(copy.get(), image, nt->OptionalHeader.SizeOfHeaders);
  const auto* sections = IMAGE_FIRST_SECTION(nt);
  for (unsigned i = 0; i < nt->FileHeader.NumberOfSections; ++i) {
    const auto& s = sections[i];
    const auto raw = s.Misc.VirtualSize ? std::min(s.Misc.VirtualSize, s.SizeOfRawData) : s.SizeOfRawData;
    std::memcpy(copy.get() + s.VirtualAddress, image + s.VirtualAddress, raw);
  }
  DWORD previous = 0;
  REQUIRE(VirtualProtect(copy.get(), nt->OptionalHeader.SizeOfImage, PAGE_EXECUTE_READ, &previous));
  return copy;
}

// The guard opens after the loader. Run the entire released set for this DLL, in manifest order,
// so the test also catches another recipe creating a spurious original or 'already' signature.
void run_loader(void* image, r::Recipe recipe, bool beta) {
  const auto apply = [&](const nl::manifest::Patch& patch, bool present) {
    const auto result = nl::patch::apply(image, "fixture", patch);
    REQUIRE(result.result == (present ? "applied" : "skipped"));
  };
  switch (recipe) {
    case r::Recipe::world_lights:
      apply({"mod_loadlighting_hdr", "ff90????????85c0742b", 0, "b80200000090"}, true);
      apply(kSites[0].loader, beta);
      break;
    case r::Recipe::vertex_size:
    case r::Recipe::vertex_format:
      apply(kSites[1].loader, beta);
      apply({"shader_constants_return_0", "4883ec084c", 0, "31c0c3"}, true);
      apply(kSites[2].loader, beta);
      break;
    case r::Recipe::vertex_limit:
      apply(kSites[3].loader, beta);
      break;
    default: REQUIRE(false);
  }
}

// Use Windows' unwinder with the game's own .pdata/.xdata and a synthetic stack. Before and at add rsp
// the 0x138-byte frame is still live. At ret in the padding there is no function entry and rsp holds the return.
void check_unwind(std::uint8_t* image, const std::uint8_t* site, r::Recipe recipe) {
  const unsigned size_tail[] = {0, 2, 4, 6, 7, 14};
  const unsigned divide_tail[] = {0, 5, 7, 11, 13, 16, 23};
  std::span<const unsigned> offsets;
  if (recipe == r::Recipe::vertex_size) {
    site += 26;
    offsets = size_tail;
  } else if (recipe == r::Recipe::vertex_limit) {
    offsets = divide_tail;
  } else {
    return;
  }
  const auto& pdata = headers(image).OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXCEPTION];
  auto* table = reinterpret_cast<RUNTIME_FUNCTION*>(image + pdata.VirtualAddress);
  const auto base = reinterpret_cast<DWORD64>(image);
  REQUIRE(RtlAddFunctionTable(table, pdata.Size / sizeof(RUNTIME_FUNCTION), base));
  struct Registration {
    RUNTIME_FUNCTION* table;
    ~Registration() { RtlDeleteFunctionTable(table); }
  } registration{table};
  alignas(16) std::array<DWORD64, 0x138 / 8 + 2> stack{};
  auto* caller = &stack[0x138 / 8];
  *caller = 0x12345678;
  for (const auto offset : offsets) {
    const auto pc = reinterpret_cast<DWORD64>(site + offset);
    DWORD64 lookup_base = 0;
    auto* entry = RtlLookupFunctionEntry(pc, &lookup_base, nullptr);
    if (offset == offsets.back()) {
      CHECK(entry == nullptr);
      CHECK(site[offset] == 0xc3);
      continue;
    }
    REQUIRE(entry != nullptr && lookup_base == base);
    CONTEXT context{};
    context.Rip = pc;
    context.Rsp = reinterpret_cast<DWORD64>(stack.data());
    void* handler = nullptr;
    DWORD64 frame = 0;
    RtlVirtualUnwind(UNW_FLAG_NHANDLER, base, pc, entry, &context, &handler, &frame, nullptr);
    CHECK(context.Rip == *caller);
    CHECK(context.Rsp == reinterpret_cast<DWORD64>(caller + 1));
  }
}
}  // namespace

TEST_CASE("render recipes: every classic site changes to the verified bytes once") {
  for (const auto& s : kSites) {
    Image image;
    const auto before = nl::manifest::parse_hex(s.classic);
    const auto after = nl::manifest::parse_hex(s.patched);
    REQUIRE(before.size() == after.size());
    auto* site = image.data.get() + 0x1010;
    std::copy(before.begin(), before.end(), site);
    std::copy(before.begin(), before.end(), image.data.get() + 0x400);  // the header does not count
    auto expected = std::vector<std::uint8_t>(image.data.get(), image.data.get() + 0x3000);
    std::copy(after.begin(), after.end(), expected.begin() + 0x1010);
    CHECK(s.loader.name == r::name(s.recipe));
    CHECK(r::apply(s.recipe, image.data.get()) == r::Outcome::applied);
    CHECK(std::equal(expected.begin(), expected.end(), image.data.get()));
    CHECK(r::apply(s.recipe, image.data.get()) == r::Outcome::already);
    CHECK(std::equal(expected.begin(), expected.end(), image.data.get()));
  }
}

TEST_CASE("render recipes: the count includes other sections and previous replacements") {
  for (const auto& s : kSites) {
    Image image;
    const auto before = nl::manifest::parse_hex(s.classic);
    const auto after = nl::manifest::parse_hex(s.patched);
    auto* first = image.data.get() + 0x1000;
    auto* second = image.data.get() + 0x2000;
    std::copy(before.begin(), before.end(), first);
    for (const auto& other : {before, after}) {
      std::copy(other.begin(), other.end(), second);
      CHECK(r::apply(s.recipe, image.data.get()) == r::Outcome::ambiguous);
      CHECK(std::equal(before.begin(), before.end(), first));
      CHECK(std::equal(other.begin(), other.end(), second));
    }
    std::copy(after.begin(), after.end(), first);
    CHECK(r::apply(s.recipe, image.data.get()) == r::Outcome::ambiguous);
  }
}

TEST_CASE("render recipes: a short section or missing epilogue padding leaves the function alone") {
  for (const auto& s : kSites) {
    Image image;
    const auto bytes = nl::manifest::parse_hex(s.classic);
    auto* site = image.data.get() + 0x2000 - (bytes.size() - 1);
    std::copy(bytes.begin(), bytes.end(), site);  // last byte lies in another, adjacent section
    CHECK(r::apply(s.recipe, image.data.get()) == r::Outcome::absent);
    CHECK(std::equal(bytes.begin(), bytes.end(), site));
    if (s.recipe == r::Recipe::vertex_size || s.recipe == r::Recipe::vertex_limit) {
      site = image.data.get() + 0x1100;
      auto short_padding = bytes;
      short_padding.back() = 0x55;  // next function starts where the seventh int3 would be
      std::copy(short_padding.begin(), short_padding.end(), site);
      CHECK(r::apply(s.recipe, image.data.get()) == r::Outcome::absent);
      CHECK(std::equal(short_padding.begin(), short_padding.end(), site));
    }
  }
}

TEST_CASE("render recipes: a discarded section has no bytes, an unreadable mapped section has an unknown count") {
  Image image;
  const auto before = nl::manifest::parse_hex(kSites[0].classic);
  auto* site = image.data.get() + 0x1000;
  std::copy(before.begin(), before.end(), site);
  auto* other = image.data.get() + 0x2000;
  image.sections[1].Characteristics |= IMAGE_SCN_MEM_DISCARDABLE;
  DWORD previous = 0;
  REQUIRE(VirtualProtect(other, 0x1000, PAGE_NOACCESS, &previous));
  CHECK(r::apply(kSites[0].recipe, image.data.get()) == r::Outcome::failed);
  CHECK(std::equal(before.begin(), before.end(), site));
  REQUIRE(VirtualFree(other, 0x1000, MEM_DECOMMIT));
  CHECK(r::apply(kSites[0].recipe, image.data.get()) == r::Outcome::applied);
}

TEST_CASE("render recipes: the x86-64 sites are absent both before and after the loader's writes") {
  for (const auto& s : kSites) {
    Image image;
    const auto x = nl::manifest::parse_hex(s.x86_64);
    std::copy(x.begin(), x.end(), image.data.get() + 0x1000);
    CHECK(r::apply(s.recipe, image.data.get()) == r::Outcome::absent);
    REQUIRE(nl::patch::apply(image.data.get(), "fixture", s.loader).result == "applied");
    CHECK(r::apply(s.recipe, image.data.get()) == r::Outcome::absent);
  }
}

TEST_CASE("render recipes: complete installed images agree with the excerpts and the second-open results") {
  // Optional on CI. Each supplied variable names an install root. Missing or incorrect files under
  // a supplied root fail the test. The read-only mappings are released before any private bytes change.
  const wchar_t* variables[] = {L"NL_RENDER_RECIPE_X", L"NL_RENDER_RECIPE_P", L"NL_RENDER_RECIPE_D"};
  for (std::size_t branch = 0; branch < std::size(variables); ++branch) {
    std::wstring root(32768, L'\0');
    const auto length = GetEnvironmentVariableW(variables[branch], root.data(), static_cast<DWORD>(root.size()));
    if (!length) continue;
    REQUIRE(length < root.size());
    root.resize(length);
    for (const auto& s : kSites) {
      auto image = private_image(std::filesystem::path(root) / L"bin" / L"win64" / s.dll);
      const auto before = nl::manifest::parse_hex(branch ? s.classic : s.x86_64);
      REQUIRE(s.rvas[branch] + before.size() <= headers(image.get()).OptionalHeader.SizeOfImage);
      const auto* at = image.get() + s.rvas[branch];
      REQUIRE(std::equal(before.begin(), before.end(), at));
      if (branch == 0) CHECK(r::apply(s.recipe, image.get()) == r::Outcome::absent);
      run_loader(image.get(), s.recipe, branch == 0);
      if (branch == 0) {
        CHECK(r::apply(s.recipe, image.get()) == r::Outcome::absent);
      } else {
        CHECK(r::apply(s.recipe, image.get()) == r::Outcome::applied);
        const auto after = nl::manifest::parse_hex(s.patched);
        CHECK(std::equal(after.begin(), after.end(), at));
        CHECK(r::apply(s.recipe, image.get()) == r::Outcome::already);
        check_unwind(image.get(), at, s.recipe);
      }
    }
  }
}

TEST_CASE("render recipes: each realm publishes the outcomes of its own open") {
  std::ifstream source(NL_ENGINE_GUARD_MODULE_SOURCE);
  REQUIRE(source.good());
  std::stringstream read;
  read << source.rdbuf();
  const auto text = read.str();
  const auto open = text.find("GMOD_MODULE_OPEN()");
  const auto realm = text.find("if (menu) {", open);
  REQUIRE(open != text.npos && realm != text.npos);
  CHECK(text.find("recipes::install(recipes_allowed)", open) < realm);
  CHECK(text.find("SetField(-2, \"render_recipes\")", open) < realm);
  CHECK(text.find("PushCClosure(Status,", open) < realm);
}

TEST_CASE("render guard: only this process's explicit recipe opt-out disables legacy fallback") {
  const auto root = nl::test::scratch_dir("guard_recipe_policy");
  const auto file = root / nl::status::kPath;
  std::filesystem::create_directories(file.parent_path());
  const auto write = [&](std::string token, std::string session) {
    std::ofstream(file) << "{\"session_token\":\"" << token << "\",\"session\":" << session << "}";
  };
  CHECK(r::player_allows(root));
  write(nl::memory::process_token(), "{}"); CHECK(r::player_allows(root));
  write("stale", "{\"render_recipes_allowed\":false}"); CHECK(r::player_allows(root));
  write(nl::memory::process_token(), "{\"render_recipes_allowed\":true}"); CHECK(r::player_allows(root));
  write(nl::memory::process_token(), "{\"render_recipes_allowed\":false}"); CHECK(!r::player_allows(root));
  // A game folder moved with a junction, a report another process holds open for writing and a parent
  // folder held open for deletion: the explicit opt-out is still read.
  const auto moved = root.parent_path() / "guard_recipe_policy_moved";
  RemoveDirectoryW(moved.c_str());
  const auto command = "cmd /c mklink /J \"" + moved.string() + "\" \"" + root.string() + "\" >nul";
  REQUIRE(std::system(command.c_str()) == 0);
  CHECK(!r::player_allows(moved));
  constexpr DWORD all = FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE;
  const HANDLE writer = CreateFileW(file.c_str(), GENERIC_WRITE, all, nullptr, OPEN_EXISTING, 0, nullptr);
  REQUIRE(writer != INVALID_HANDLE_VALUE);
  const HANDLE deleter = CreateFileW(file.parent_path().c_str(), DELETE, all, nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  REQUIRE(deleter != INVALID_HANDLE_VALUE);
  CHECK(!r::player_allows(moved));
  CloseHandle(deleter);
  CloseHandle(writer);
  RemoveDirectoryW(moved.c_str());
  std::filesystem::remove_all(root);
}
