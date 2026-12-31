#include "packed_reader.h"
#include "nl_test.h"

#include <limits>
#include <string>

namespace pr = nl::engine_guard::packed_reader;
namespace {
struct Image {
  HMODULE handle;
  ~Image() { if (handle) FreeLibrary(handle); }
};
unsigned calls;
std::uint32_t WINAPI oversized(const char*, std::uint32_t, std::uint64_t, std::uint64_t, void*, std::uint32_t n) {
  ++calls;
  return n ? n + 1 : 2;
}
}  // namespace

TEST_CASE("packed reader: only the already loaded bootstrap of this game can serve a packet") {
  namespace fs = std::filesystem;
  const auto root = fs::absolute(nl::test::scratch_dir("packed_reader"));
  const auto dll = root / L"bin/win64/winmm.dll";
  fs::create_directories(dll.parent_path());
  fs::copy_file(NL_PACKED_READER_FIXTURE, dll);
  CHECK(!pr::find(root));
  CHECK(!GetModuleHandleW(dll.c_str()));
  CHECK(!pr::find({}));
  {
    Image module{LoadLibraryExW(dll.c_str(), nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32)};
    REQUIRE(module.handle);
    CHECK(!pr::find(root / L"another"));
    CHECK(!pr::find_dds(root / L"another"));
    const auto reader = pr::find(root);
    REQUIRE(reader);
    const std::string name(64, 'a');
    constexpr double packed = 0x80000080ull;
    pr::Chunk chunk{};
    CHECK(pr::read(reader, name, packed, 0, 0, chunk) == 1);
    CHECK(pr::read(reader, name, packed + 1, 0, 0, chunk) == 0);
    CHECK(pr::read(reader, std::string(64, 'b'), packed, 0, 0, chunk) == 0);
    CHECK(pr::read(reader, name, packed, 0, 2048, chunk) == 1024);
    CHECK(chunk[0] == 0 && static_cast<unsigned char>(chunk[1023]) == 255);
    CHECK(pr::read(reader, name, packed, 1024, 49152, chunk) == 49152);
    CHECK(pr::read(reader, name, packed, packed - 1, 1, chunk) == 1);
    CHECK(chunk[0] == 127);

    const auto dds = pr::find_dds(root);
    REQUIRE(dds);
    pr::DdsInfo info;
    const auto filename = "rtx-remix/mods/test/maps/a.dds";
    CHECK(pr::read_dds(dds, filename, 0, 0, chunk, info) == 1);
    CHECK(info.size == 49153 && std::string(info.digest.data()) == std::string(64, '1'));
    CHECK(pr::read_dds(dds, filename, 1, 49152, chunk, info) == 49152);
    CHECK(chunk.front() == 1 && chunk.back() == 0);
    CHECK(!pr::read_dds(dds, filename, 2, 49152, chunk, info));
    CHECK(!pr::read_dds(dds, filename, 0, 49153, chunk, info));
    CHECK(!pr::read_dds(dds, filename, 1, 0, chunk, info));
    for (const double invalid : {-1., .75, std::numeric_limits<double>::infinity(), std::numeric_limits<double>::quiet_NaN()}) {
      CHECK(!pr::read_dds(dds, filename, invalid, 1, chunk, info));
      CHECK(!pr::read_dds(dds, filename, 1, invalid, chunk, info));
    }
    for (const auto bad : {"", "/x.dds", "rtx-remix/mods/t.dds", "rtx-remix/mods/a/b.dds:x",
                           "rtx-remix/mods/x/../a.dds", "rtx-remix/mods//b.dds", "rtx-remix/mods/x/.dds",
                           "rtx-remix/mods/x/./b.dds", "rtx-remix/mods/X/s.dds", "rtx-remix/mods/x/a\\z.dds",
                           "rtx-remix/mods/~gmod_topbr/a.dds", "rtx-remix/mods/!advanced_material_editor/a.dds",
                           "rtx-remix/mods/a/b.dat", "rtx-remix/mods/a/b ./.dds", "garrysmod/addons/m/a.dds"})
      CHECK(!pr::read_dds(dds, bad, 0, 0, chunk, info));
    CHECK(!pr::read_dds(dds, std::string("rtx-remix/mods/q/") + '\0' + "a.dds", 0, 0, chunk, info));
  }
  CHECK(!pr::find(root));

  // The renderer's reader of packed textures (ADR 0750): no other module's, and none while there is no renderer.
  CHECK(!pr::find_renderer_dds());
  CHECK(!pr::find_dds_readers(root));
  const auto renderer = root / L"d3d9.dll";
  fs::copy_file(NL_PACKED_READER_FIXTURE, renderer);
  {
    Image module{LoadLibraryExW(renderer.c_str(), nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32)};
    REQUIRE(module.handle && module.handle == GetModuleHandleW(L"d3d9.dll"));
    const auto packed = pr::find_renderer_dds();
    REQUIRE(packed);
    pr::Chunk chunk{};
    pr::DdsInfo info;
    CHECK(pr::read_dds(packed, "rtx-remix/mods/test/textures/a.dds", 0, 0, chunk, info) == 1);
    CHECK(info.size == 777 && pr::read_dds(packed, "rtx-remix/mods/test/textures/a.dds", 7, 770, chunk, info) == 770);

    // A loader from before 1.1.1 has no reader: the renderer's alone serves.
    const auto alone = pr::find_dds_readers(root);
    REQUIRE(alone);
    CHECK(!alone.loader && alone.renderer == packed);
    CHECK(pr::read_dds(alone, "rtx-remix/mods/test/textures/a.dds", 0, 0, chunk, info) == 1 && info.size == 777);
    CHECK(pr::read_dds(alone, "rtx-remix/mods/test/textures/a.dds", 7, 770, chunk, info) == 770);
    CHECK(pr::find_dds_readers({}));

    // With both, the loader comes first, and what it does not have is asked from the renderer.
    Image bootstrap{LoadLibraryExW(dll.c_str(), nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32)};
    REQUIRE(bootstrap.handle);
    const auto both = pr::find_dds_readers(root);
    REQUIRE(both.loader && both.renderer == packed);
    CHECK(pr::read_dds(both, "rtx-remix/mods/test/textures/a.dds", 0, 0, chunk, info) == 1 && info.size == 49153);
    CHECK(pr::read_dds(both, "rtx-remix/mods/test/textures/only_packed.dds", 0, 0, chunk, info) == 1 && info.size == 777);
  }
  CHECK(!pr::find_renderer_dds());
  nl::test::remove_scratch(root);
}

TEST_CASE("packed reader: malformed inputs never reach the transport or escape the chunk bound") {
  const std::string name(64, 'b');
  pr::Chunk chunk{};
  calls = 0;
  CHECK(!pr::read(nullptr, name, 128, 0, 1, chunk));
  for (const auto& bad : {std::string(63, '3'), std::string(65, 'f'), std::string(64, 'A'),
                          name.substr(1) + "/", name.substr(1) + '\0', name.substr(1) + "g"})
    CHECK(!pr::read(oversized, bad, 128, 0, 4, chunk));
  for (const double bad : {-1., .75, std::numeric_limits<double>::infinity(), std::numeric_limits<double>::quiet_NaN(),
                           4294967296.}) {
    CHECK(!pr::read(oversized, name, bad, 0, 1, chunk));
    CHECK(!pr::read(oversized, name, 128, bad, 1, chunk));
    CHECK(!pr::read(oversized, name, 128, 0, bad, chunk));
  }
  CHECK(!pr::read(oversized, name, 79, 0, 1, chunk));
  CHECK(!pr::read(oversized, name, 50000, 0, 49153, chunk));
  CHECK(!pr::read(oversized, name, 128, 1, 0, chunk));
  CHECK(!pr::read(oversized, name, 128, 128, 1, chunk));
  CHECK(!pr::read(oversized, name, 128, 126, 3, chunk));
  CHECK(calls == 0);
  CHECK(!pr::read(oversized, name, 128, 0, 0, chunk));
  CHECK(!pr::read(oversized, name, 128, 0, 12, chunk));
  CHECK(calls == 2);
}
