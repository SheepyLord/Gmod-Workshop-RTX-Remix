// The files of a packed map read ahead during a reload (read_ahead.h), against a stand-in of the game's file system whose
// archive unpacks a whole file for every read, as the game's does (fake_file_system.cpp).
#include "fake_file_system.h"
#include "nl_test.h"
#include "queue_check.h"
#include "read_ahead.h"

#include <windows.h>

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <optional>
#include <string>
#include <string_view>
#include <thread>
#include <vector>

namespace {
namespace ahead = nl::engine_guard::read_ahead;
using namespace fake_files;
constexpr unsigned kKilo = 1024;

template <class Fn>
Fn function(const char* name) {
  static const HMODULE module = LoadLibraryW(NL_FILE_SYSTEM_FIXTURE);
  const auto found = reinterpret_cast<Fn>(GetProcAddress(module, name));
  if (!found) throw std::runtime_error(name);
  return found;
}
HMODULE module() {
  static_cast<void>(function<Archive>("nl_archive"));
  return GetModuleHandleW(L"filesystem_stdio.dll");
}
int add(const std::string& name, unsigned size, int method = kLzma) {
  return function<Add>("nl_add")(name.c_str(), size, method);
}
int unpacked(int file) { return function<Of>("nl_unpacked")(file); }
int unpacked_here() { return function<Number>("nl_here")(); }
void pause(unsigned milliseconds) { function<Pause>("nl_pause")(milliseconds); }
void* own_function() { return function<Table>("nl_table")()[7]; }

bool wait_until_idle() {
  for (int i = 0; i < 400 && !ahead::idle(); ++i) Sleep(10);
  return ahead::idle();
}
// An archive without files, recognised, and nothing left of an earlier test.
void fresh(unsigned base = 0x28, unsigned list = 0xa0) {
  REQUIRE(wait_until_idle());
  function<Clear>("nl_clear")();
  function<Layout>("nl_layout")(base, list);
  ahead::limits_for_test(std::size_t{64} << 20, 40);
  REQUIRE(ahead::prepare(module()) == nullptr);
}

// As the engine reads: through the file system's functions, in one piece or with a look at the first bytes before.
bool right(const std::string& name, int file, unsigned head = 0) {
  void* const system = function<Create>("CreateInterface")("VBaseFileSystem011", nullptr);
  const auto call = [&](int slot) { return (*static_cast<void***>(system))[slot]; };
  const auto open = reinterpret_cast<void* (*)(void*, const char*, const char*, const char*)>(call(2));
  void* const handle = open(system, name.c_str(), "rb", "GAME");
  if (!handle) return false;
  const unsigned size = reinterpret_cast<unsigned (*)(void*, void*)>(call(7))(system, handle);
  const auto read = reinterpret_cast<int (*)(void*, void*, int, void*)>(call(0));
  std::vector<unsigned char> bytes(size);
  unsigned got = head ? static_cast<unsigned>(read(system, bytes.data(), static_cast<int>(head), handle)) : 0;
  got += static_cast<unsigned>(read(system, bytes.data() + got, static_cast<int>(size - got), handle));
  reinterpret_cast<void (*)(void*, void*)>(call(3))(system, handle);
  bool good = got == size;
  for (unsigned i = 0; i < size; ++i) good &= bytes[i] == byte_of(file, i);
  return good;
}

struct Item {
  std::string name;
  int file;
};
// A map as a packer leaves it: no order in the archive, and names with the slashes and capitals of whoever made them.
struct Map {
  std::vector<Item> models, lights, textures;  // in the order in which the engine asks
  Map(int props, unsigned vertices, unsigned mesh, unsigned light) {
    char name[80];
    std::vector<std::string> names;
    for (int i = 0; i < props; ++i) {
      std::snprintf(name, sizeof(name), "models\\%s\\%s_%02d", i % 2 ? "a" : "a2", i % 4 < 2 ? "Prop" : "prop", i);
      names.emplace_back(name);
    }
    for (int i = props - 1; i >= 0; --i) {
      const auto& model = names[static_cast<std::size_t>(i)];
      add(model + ".dx90.vtx", mesh);
      add(model + ".mdl", 3000);
      add(model + ".vvd", vertices);
      add(model + ".phy", 5000);
    }
    const int first = add("materials/one.vmt", 200);
    for (int i = 0; i < 2 * props; ++i) {
      std::snprintf(name, sizeof(name), "sp_hdr_%d.vhv", i);
      add(name, light);
      std::snprintf(name, sizeof(name), "sp_%d.vhv", i);
      add(name, light);
    }
    // "a/..." comes before "a2/...", whatever the slash in the archive.
    for (const int odd : {1, 0})
      for (int i = odd; i < props; i += 2) {
        const auto& model = names[static_cast<std::size_t>(i)];
        const int at = 4 * (props - 1 - i);
        models.push_back({model + ".vvd", at + 2});
        models.push_back({model + ".dx90.vtx", at});
      }
    for (int i = 2 * props - 1; i >= 0; --i) lights.push_back({"sp_hdr_" + std::to_string(i) + ".vhv", first + 1 + 2 * i});
  }
  void texture(const std::string& name, unsigned size) { textures.push_back({name, add(name, size)}); }
};

struct Result {
  int wrong = 0;
  int here = 0;  // models that the engine's own thread had to unpack
  ahead::Counts counts;
};
// A reload as the engine does it, with Source's textures or without them. The light is read by a thread of its own, which
// goes on when the reload is over.
Result reload(const Map& map, bool fixed) {
  Result result;
  std::thread light;
  std::vector<char> good(map.lights.size());
  {
    const ahead::During files;
    if (!fixed)
      for (const auto& item : map.textures) result.wrong += !right(item.name, item.file, 80);
    const int before = unpacked_here();
    for (const auto& item : map.models) {
      result.wrong += !right(item.name, item.file);
      if (&item == &map.models.front()) Sleep(150);  // time for the threads, however busy the computer is
    }
    result.here = unpacked_here() - before;
    light = std::thread([&] {
      for (std::size_t i = 0; i < map.lights.size(); ++i) good[i] = right(map.lights[i].name, map.lights[i].file);
    });
  }
  light.join();
  result.wrong += static_cast<int>(std::ranges::count(good, 0));
  result.counts = ahead::counts();
  return result;
}
}  // namespace

TEST_CASE("read ahead: a reload gets every file as it is, and none is unpacked twice") {
  fresh();
  const Map map(30, 60 * kKilo, 20 * kKilo, 2 * kKilo);
  void* const own = own_function();
  pause(1);
  const auto got = reload(map, true);
  CHECK(got.wrong == 0);
  for (const auto& item : map.models) CHECK(unpacked(item.file) == 1);
  for (const auto& item : map.lights) CHECK(unpacked(item.file) == 1);
  CHECK(got.counts.ahead + got.counts.asked == map.models.size() + map.lights.size());
  CHECK(got.here <= 2 && got.counts.ahead > got.counts.asked);
  CHECK(function<Number>("nl_at_once")() > 1);
  CHECK(wait_until_idle() && own_function() == own);
  // What nobody asked for stayed packed, but for the light of the other sort: that one was never wanted.
  for (int file = 0; file < 4 * 30; ++file)
    if (file % 4 == 1 || file % 4 == 3) CHECK(unpacked(file) == 0);
  CHECK(unpacked(4 * 30) == 0 && unpacked(4 * 30 + 2) == 0);
  // Outside a reload the engine reads as ever.
  CHECK(right(map.models[0].name, map.models[0].file, 80) && unpacked(map.models[0].file) == 3);
}

TEST_CASE("read ahead: a texture that is read in two pieces is unpacked once, and others with such a name ahead") {
  fresh();
  Map map(4, 60 * kKilo, 20 * kKilo, kKilo);
  char name[40];
  for (int i = 0; i < 12; ++i) {
    std::snprintf(name, sizeof(name), "materials/wall%d_Normal.vtf", i * 7 % 12);
    map.texture(name, 90 * kKilo);
  }
  map.texture("materials/plain.vtf", 90 * kKilo);
  map.texture("materials/small_normal.vtf", 5 * kKilo);
  const int colour = add("materials/wall1_color.vtf", 90 * kKilo);
  pause(2);
  const auto got = reload(map, false);
  CHECK(got.wrong == 0);
  for (std::size_t i = 0; i < 13; ++i) CHECK(unpacked(map.textures[i].file) == 1);
  CHECK(unpacked(map.textures[13].file) == 2);  // below what is worth a thread: as the engine does it
  CHECK(unpacked(colour) == 0);
  CHECK(got.counts.ahead > 12);
  // Two that nobody foresaw, one of them given up after its first bytes.
  {
    const ahead::During files;
    const int first = add("materials/first.vtf", 90 * kKilo), second = add("materials/second.vtf", 90 * kKilo);
    unsigned char bytes[80];
    const auto start = 30 + first * 40 + [&] {
      std::int64_t sum = 0;
      for (int i = 0; i < first; ++i) sum += function<Size>("nl_size")(i);
      return sum;
    }();
    CHECK(reinterpret_cast<Read>(own_function())(function<Archive>("nl_archive")(), first, bytes, 80, 80, kBegin + start) == 80);
    CHECK(bytes[79] == byte_of(first, 79) && right("materials/second.vtf", second, 80) && right("materials/first.vtf", first, 80));
    CHECK(unpacked(second) == 1);
  }
  // RTX asks for none of them, so none is read.
  CHECK(reload(map, true).wrong == 0);
  for (std::size_t i = 0; i < 13; ++i) CHECK(unpacked(map.textures[i].file) == 1);
}

TEST_CASE("read ahead: of several sorts of mesh files only the one that the engine reads") {
  for (const bool usual : {true, false}) {
    fresh();
    pause(1);
    std::vector<Item> models;
    std::vector<int> unused;
    for (int i = 0; i < 24; ++i) {
      const std::string model = "models/m" + std::string(1, static_cast<char>('a' + i));
      models.push_back({model + ".vvd", add(model + ".vvd", 9000)});
      for (const char* sort : {".dx80.vtx", ".dx90.vtx", ".sw.vtx", ".vtx"}) {
        const int file = add(model + sort, 4000);
        if (std::string_view(sort) == (usual ? ".dx90.vtx" : ".sw.vtx"))
          models.push_back({model + sort, file});
        else if (usual || std::string_view(sort) != ".dx90.vtx")
          unused.push_back(file);
      }
    }
    {
      const ahead::During files;
      for (const auto& item : models) CHECK(right(item.name, item.file));
    }
    CHECK(wait_until_idle());
    for (const auto& item : models) CHECK(unpacked(item.file) == 1);
    for (const int file : unused) CHECK(unpacked(file) == 0);
    CHECK(ahead::counts().ahead > models.size() / 2);
  }
}

TEST_CASE("read ahead: with one sort of mesh files there is no question which") {
  fresh();
  for (const char* name : {"models/a.vvd", "models/a.vtx", "models/b.vvd", "models/b.vtx"}) add(name, 9000);
  const ahead::During files;
  CHECK(right("models/a.vvd", 0));
  Sleep(100);
  CHECK(unpacked(1) == 1 && unpacked(3) == 1);
}

TEST_CASE("read ahead: a map without packed files is left alone") {
  fresh();
  const int file = add("models/a.vvd", 50 * kKilo, kStored);
  void* const own = own_function();
  {
    const ahead::During files;
    CHECK(own_function() != own);
    CHECK(right("models/a.vvd", file) && right("models/a.vvd", file, 80));
  }
  CHECK(ahead::idle() && own_function() == own);  // at once: there never was a thread
  const auto counts = ahead::counts();
  CHECK(counts.ahead == 0 && counts.asked == 0);
}

TEST_CASE("read ahead: only what comes from this archive counts") {
  fresh();
  std::vector<Item> models;
  for (int i = 0; i < 8; ++i) models.push_back({"models/m" + std::to_string(i) + ".vvd", add("models/m" + std::to_string(i) + ".vvd", 9000)});
  function<Of>("nl_elsewhere")(models[3].file);  // a loose file of the same name lies in front of the map
  function<Of>("nl_broken")(models[5].file);
  void* const archive = function<Archive>("nl_archive")();
  std::vector<unsigned char> bytes(9000), copy(0x140);
  const auto read = [&](void* from, int file) {
    return reinterpret_cast<Read>(own_function())(from, file, bytes.data(), 9000, 9000, kBegin + 30 + file * 9040);
  };
  {
    const ahead::During files;
    CHECK(right(models[0].name, models[0].file));
    Sleep(60);
    CHECK(read(archive, 3) == 9000 && bytes[100] == byte_of(3, 100));
    CHECK(read(archive, 5) == 3);  // the engine's own answer, whatever it is
    // The archive of something else that is mounted.
    std::memcpy(copy.data(), archive, copy.size());
    const auto before = ahead::counts();
    CHECK(read(copy.data(), 6) == 9000 && bytes[200] == byte_of(6, 200));
    CHECK(ahead::counts().ahead == before.ahead);
    CHECK(read(archive, 7) == 9000 && ahead::counts().ahead == before.ahead + 1);
  }
  CHECK(wait_until_idle());
}

TEST_CASE("read ahead: no more lies ready than may, and what the engine passes over goes") {
  fresh();
  ahead::limits_for_test(1000 * kKilo, 40);
  std::vector<Item> models;
  char name[40];
  for (int i = 0; i < 40; ++i) {
    std::snprintf(name, sizeof(name), "models/m%02d.vvd", i);
    models.push_back({name, add(name, 300 * kKilo)});
  }
  const auto in_all = [&] {
    int count = 0;
    for (const auto& item : models) count += unpacked(item.file);
    return count;
  };
  {
    const ahead::During files;
    CHECK(right(models[0].name, 0));
    Sleep(150);
    CHECK(in_all() == 4);  // the one that was asked for, and three
    // Room comes free with each file that is taken, and with each that is passed over.
    int before = unpacked_here();
    for (int i = 1; i < 20; ++i) CHECK(right(models[static_cast<std::size_t>(i)].name, i));
    CHECK(unpacked_here() - before < 12);
    before = unpacked_here();
    for (int i = 21; i < 40; i += 2) {
      Sleep(20);
      CHECK(right(models[static_cast<std::size_t>(i)].name, i));
    }
    CHECK(unpacked_here() - before < 4);
  }
  CHECK(wait_until_idle());
  for (const auto& item : models) CHECK(unpacked(item.file) <= 1);
  // Textures have no order in which they could be passed. Each makes room when its last bytes are read.
  fresh();
  ahead::limits_for_test(300 * kKilo, 40);
  std::vector<Item> textures;
  for (int i = 0; i < 16; ++i) {
    std::snprintf(name, sizeof(name), "materials/m%02d_n.vtf", i);
    textures.push_back({name, add(name, 90 * kKilo)});
  }
  {
    const ahead::During files;
    const int before = unpacked_here();
    for (const auto& item : textures) {
      CHECK(right(item.name, item.file, 80));
      Sleep(20);
    }
    CHECK(unpacked_here() - before < 6);
  }
  // One that is larger than all that may lie ready is read ahead too, alone.
  fresh();
  ahead::limits_for_test(1000 * kKilo, 40);
  add("models/a.vvd", 100);
  add("models/b.vvd", 3000 * kKilo);
  const ahead::During files;
  CHECK(right("models/a.vvd", 0));
  Sleep(100);
  CHECK(unpacked(1) == 1 && right("models/b.vvd", 1) && unpacked(1) == 1);
}

TEST_CASE("read ahead: a switch can follow while the light of the last one is on its way") {
  fresh();
  const Map map(12, 30 * kKilo, 10 * kKilo, 20 * kKilo);
  void* const own = own_function();
  pause(3);
  std::thread late;
  {
    const ahead::During files;
    for (const auto& item : map.models) CHECK(right(item.name, item.file));
    late = std::thread([&] {
      for (const auto& item : map.lights) CHECK(right(item.name, item.file));
    });
  }
  CHECK(reload(map, false).wrong == 0);
  CHECK(reload(map, true).wrong == 0);
  late.join();
  CHECK(wait_until_idle() && own_function() == own);
}

TEST_CASE("read ahead: it ends although somebody goes on to read other files of the map") {
  fresh();
  add("models/a.vvd", 9000);
  const int material = add("materials/one.vmt", 200), texture = add("materials/a_color.vtf", 90 * kKilo);
  void* const own = own_function();
  {
    const ahead::During files;
    CHECK(right("models/a.vvd", 0));
  }
  CHECK(!ahead::idle());
  for (int i = 0; i < 40; ++i) {
    CHECK(right("materials/one.vmt", material) && right("materials/a_color.vtf", texture, 80));
    Sleep(5);
  }
  CHECK(ahead::idle() && own_function() == own);
}

TEST_CASE("read ahead: another map's archive in the same place gets its own files") {
  fresh();
  ahead::limits_for_test(std::size_t{64} << 20, 400);
  for (const char* name : {"models/a.vvd", "models/b.vvd", "models/c.vvd", "models/d.vvd"}) add(name, 9000);
  {
    const ahead::During files;
    CHECK(right("models/a.vvd", 0));
    Sleep(60);
  }
  CHECK(!ahead::idle() && unpacked(1) == 1 && unpacked(3) == 1);
  // The threads still wait for questions. Now the numbers mean other files, and there are more of them.
  function<Clear>("nl_clear")();
  for (const char* name : {"models/x.vvd", "models/y.vvd", "models/z.vvd"}) add(name, 7000);
  add("models/d.vvd", 9000);
  add("models/e.vvd", 5000);
  const auto before = ahead::counts().ahead;
  CHECK(right("models/y.vvd", 1) && right("models/z.vvd", 2) && right("models/d.vvd", 3) && right("models/e.vvd", 4));
  CHECK(ahead::counts().ahead == before);
}

TEST_CASE("read ahead: the x86-64 branch's archive") {
  fresh(0x20, 0xa8);
  const Map map(6, 30 * kKilo, 10 * kKilo, 2 * kKilo);
  const auto got = reload(map, true);
  CHECK(got.wrong == 0 && got.counts.ahead > 0);
  for (const auto& item : map.models) CHECK(unpacked(item.file) == 1);
}

TEST_CASE("read ahead: nothing unknown is touched") {
  fresh();
  const auto says = [](const char* text, std::string_view expected) { return text && text == expected; };
  unsigned char* const code = function<Code>("nl_code")();
  void* const own = own_function();
  for (const auto& [from, size] : {std::pair{0x4b, 12}, std::pair{0x280, 42}})
    for (int i = from; i < from + size; ++i) {
      // The offsets themselves, and how far a jump goes.
      if (i == 0x4e || i == 0x52 || i == 0x53 || i == 0x283 || i == 0x284 || i == 0x296 || i == 0x297) continue;
      code[i] ^= 1;
      CHECK(says(ahead::prepare(module()), "another way to read an archive"));
      { const ahead::During files; }
      CHECK(ahead::idle() && own_function() == own);
      code[i] ^= 1;
    }
  std::memcpy(code + 0x300, code + 0x280, 42);
  CHECK(says(ahead::prepare(module()), "another way to read an archive"));
  std::memset(code + 0x300, 0, 42);
  CHECK(says(ahead::prepare(nullptr), "no file system"));
  CHECK(says(ahead::prepare(GetModuleHandleW(L"kernel32.dll")), "no archive of a map"));
  // Somebody else's function in the table: it stays there.
  CHECK(ahead::prepare(module()) == nullptr);
  void** const table = function<Table>("nl_table")();
  table[7] = table[6];
  { const ahead::During files; }
  CHECK(ahead::idle() && own_function() == table[6]);
  table[7] = own;
}

// NL_ENGINE_DLL names the engine.dll of an installed game; its file system lies beside it. Mapped as data, nothing runs.
TEST_CASE("read ahead: the installed game's archive reads as expected") {
  wchar_t path[MAX_PATH]{};
  const auto length = GetEnvironmentVariableW(L"NL_ENGINE_DLL", path, MAX_PATH);
  if (!length) return;
  REQUIRE(length < MAX_PATH);
  const auto file = std::filesystem::path(path).parent_path() / L"filesystem_stdio.dll";
  const auto handle = LoadLibraryExW(file.c_str(), nullptr, LOAD_LIBRARY_AS_IMAGE_RESOURCE | LOAD_LIBRARY_AS_DATAFILE);
  REQUIRE(handle);
  const auto* image = reinterpret_cast<const std::uint8_t*>(reinterpret_cast<std::uintptr_t>(handle) & ~std::uintptr_t{3});
  const auto& nt = *reinterpret_cast<const IMAGE_NT_HEADERS64*>(image + reinterpret_cast<const IMAGE_DOS_HEADER*>(image)->e_lfanew);
  const auto* table = nl::engine_guard::queue_check::find_vtable(image, nt.OptionalHeader.ImageBase, ".?AVCZipPackFile@@");
  REQUIRE(table);
  const auto places = ahead::places({image + (table[7] - nt.OptionalHeader.ImageBase), ahead::kCode});
  CHECK((places.base == 0x28 && places.list == 0xa0) || (places.base == 0x20 && places.list == 0xa8));
  FreeLibrary(handle);
}
