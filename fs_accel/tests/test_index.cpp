// B: the per-add-on find index against a table laid out as GMod's Addon::FileSystem (built here with the same C++
// standard library, so the node layouts are the real ones): directories and files per add-on, markers, a title shared
// by two add-ons, a mount that owns nothing, wildcards, the top level, a rebuild after a change, a broken table.
#include "fs_accel.h"
#include "nl_test.h"

#include <windows.h>

#include <cstring>
#include <list>
#include <map>
#include <string>

namespace {
// The value of an entry node: at node + 0x40.
struct FakeEntry {
  std::string name;   // +0x40
  std::string dir;    // +0x60
  std::uint64_t size = 0;    // +0x80
  std::uint64_t offset = 0;  // +0x88
  const void* owner = nullptr;  // +0x90
  std::uint8_t flag = 0;        // +0x98: 1 for a directory marker
};
// The value of an add-on list node: at node + 0x10.
struct FakeAddon {
  std::string gma;    // +0x10
  std::string title;  // +0x30
  const void* filter = nullptr;  // +0x50
};
// Addon::FileSystem: its vtable, the directory map (+0x08), the add-on list (+0x18).
struct FakeTable {
  const void* vtable = nullptr;
  std::map<std::string, std::map<std::string, FakeEntry>> dirs;
  std::list<FakeAddon> addons;
};
static_assert(offsetof(FakeTable, dirs) == 0x08 && offsetof(FakeTable, addons) == 0x18);
static_assert(offsetof(FakeEntry, owner) == 0x50 && offsetof(FakeEntry, flag) == 0x58);
static_assert(offsetof(FakeAddon, title) == 0x20 && offsetof(FakeAddon, filter) == 0x40);

struct Owner {
  int id;
};

void add_file(FakeTable& table, const Owner& owner, const std::string& path) {
  const auto slash = path.rfind('/');
  const std::string dir = path.substr(0, slash);
  FakeEntry entry;
  entry.name = path.substr(slash + 1);
  entry.dir = dir + "/";
  entry.owner = &owner;
  table.dirs[dir][entry.name] = entry;
  // Every directory on the way holds a marker of the add-on.
  for (std::string d = dir;;) {
    FakeEntry marker;
    marker.owner = &owner;
    marker.flag = 1;
    table.dirs[d]["c:/workshop/" + std::to_string(owner.id) + ".gma"] = marker;
    const auto up = d.rfind('/');
    if (up == std::string::npos) break;
    d = d.substr(0, up);
  }
}

std::string joined(const std::vector<std::string>& items) {
  std::string out;
  for (const auto& item : items) out += (out.empty() ? "" : ",") + item;
  return out;
}

struct StandIn {
  HMODULE module;
  ~StandIn() { if (module) FreeLibrary(module); }
};

void check_mounted_table(const void* expected) {
  nl::fs_accel::TableAddress address;
  nl::fs_accel::FindResult result;
  nl::fs_accel::AddonIndex index;
  std::string reason;
  REQUIRE(index.locate(address, &reason));
  REQUIRE(address.addon_fs == expected);
  REQUIRE(index.find(address, "*", "Fixture", result, &reason));
  CHECK(result.dirs.empty() && result.files.empty());
  CHECK(index.builds() == 1);
}
}  // namespace

TEST_CASE("fs_accel index: the classic factory supplies the enclosing object and RTTI locates its mounted list") {
  const StandIn fixture{LoadLibraryW(NL_FS_TEST_CLASSIC_DLL)};
  REQUIRE(fixture.module != nullptr);
  CHECK(GetProcAddress(fixture.module, "?g_pFullFileSystem@@3PEAVIFileSystem@@EA") == nullptr);
  auto** object = reinterpret_cast<void**>(GetProcAddress(fixture.module, "nl_test_factory_object"));
  auto* code = reinterpret_cast<int*>(GetProcAddress(fixture.module, "nl_test_factory_result"));
  auto* calls = reinterpret_cast<unsigned*>(GetProcAddress(fixture.module, "nl_test_factory_calls"));
  REQUIRE(object && *object && code && calls);
  auto* const primary = static_cast<std::byte*>(*object);
  auto* const addon = primary + 0x4d0;
  check_mounted_table(addon);
  CHECK(*calls == 1);

  nl::fs_accel::TableAddress address{addon};
  std::string reason;
  *code = 1;  // A pointer accompanied by a failed lookup.
  CHECK(!nl::fs_accel::AddonIndex::locate(address, &reason));
  CHECK(address.addon_fs == nullptr);
  *code = 0;
  *object = nullptr;
  CHECK(!nl::fs_accel::AddonIndex::locate(address, &reason));
  *object = primary + sizeof(void*);  // Secondary vtable, same class name.
  CHECK(!nl::fs_accel::AddonIndex::locate(address, &reason));
  *object = addon;  // Its RTTI name also contains "FileSystem".
  CHECK(!nl::fs_accel::AddonIndex::locate(address, &reason));
  CHECK(reason == "the game's file system object was not found");

  // The right enclosing type still needs its embedded table. Restore the stand-in before it is unloaded.
  *object = primary;
  std::byte saved[sizeof(void*)];
  std::memcpy(saved, addon, sizeof(saved));
  std::memset(addon, 0, sizeof(saved));
  const bool found = nl::fs_accel::AddonIndex::locate(address, &reason);
  std::memcpy(addon, saved, sizeof(saved));
  CHECK(!found && address.addon_fs == nullptr);
  CHECK(reason == "Addon::FileSystem was not found in the file system object");
  check_mounted_table(addon);
}

TEST_CASE("fs_accel index: x86-64 uses its data export even when its factory also exists") {
  const StandIn fixture{LoadLibraryW(NL_FS_TEST_BETA_DLL)};
  REQUIRE(fixture.module != nullptr);
  auto** global = reinterpret_cast<void**>(GetProcAddress(fixture.module, "?g_pFullFileSystem@@3PEAVIFileSystem@@EA"));
  auto* calls = reinterpret_cast<unsigned*>(GetProcAddress(fixture.module, "nl_test_factory_calls"));
  REQUIRE(global && *global && calls);
  check_mounted_table(static_cast<const std::byte*>(*global) + 0x550);
  CHECK(*calls == 0);
  *global = nullptr;
  nl::fs_accel::TableAddress address;
  std::string reason;
  CHECK(!nl::fs_accel::AddonIndex::locate(address, &reason));
  CHECK(*calls == 0);
}

TEST_CASE("fs_accel index: file.Find(pattern, title) from the add-on table") {
  const Owner alpha{1}, beta{2}, gamma{3}, empty{4};
  FakeTable table;
  add_file(table, alpha, "lua/autorun/alpha.lua");
  add_file(table, alpha, "lua/alpha/core.lua");
  add_file(table, alpha, "materials/models/alpha/skin.vmt");
  add_file(table, alpha, "materials/models/alpha/skin.vtf");
  add_file(table, beta, "lua/autorun/beta.lua");
  add_file(table, beta, "sound/beta/hit.wav");
  add_file(table, gamma, "lua/autorun/gamma.lua");
  add_file(table, gamma, "materials/gamma.vmt");
  table.addons.push_back({"c:/workshop/1.gma", "Alpha", &alpha});
  table.addons.push_back({"c:/workshop/2.gma", "Shared Title", &beta});
  table.addons.push_back({"c:/workshop/3.gma", "Shared Title", &gamma});
  table.addons.push_back({"c:/workshop/4.gma", "Alpha", &empty});  // mounted again: owns nothing
  nl::fs_accel::AddonIndex index;
  nl::fs_accel::TableAddress address{&table};
  nl::fs_accel::FindResult result;
  std::string reason;

  REQUIRE(index.find(address, "*", "Alpha", result, &reason));
  CHECK(joined(result.files).empty());
  CHECK(joined(result.dirs) == "lua,materials");
  REQUIRE(index.find(address, "lua/*", "Alpha", result, &reason));
  CHECK(joined(result.dirs) == "alpha,autorun");
  CHECK(result.files.empty());
  REQUIRE(index.find(address, "lua/autorun/*.lua", "Alpha", result, &reason));
  CHECK(joined(result.files) == "alpha.lua");
  CHECK(result.dirs.empty());
  REQUIRE(index.find(address, "materials/models/alpha/*.vtf", "Alpha", result, &reason));
  CHECK(joined(result.files) == "skin.vtf");
  REQUIRE(index.find(address, "MATERIALS\\Models\\*", "Alpha", result, &reason));  // case and slashes as GMod's
  CHECK(joined(result.dirs) == "alpha");
  REQUIRE(index.find(address, "materials", "Alpha", result, &reason));  // no wildcard: the name itself
  CHECK(joined(result.dirs) == "materials");
  REQUIRE(index.find(address, "nothing/*", "Alpha", result, &reason));
  CHECK(result.files.empty() && result.dirs.empty());

  // Two add-ons with one title: both answer, as GMod walks every list node with that title, and a name comes once.
  REQUIRE(index.find(address, "lua/autorun/*", "Shared Title", result, &reason));
  CHECK(joined(result.files) == "beta.lua,gamma.lua");
  REQUIRE(index.find(address, "*", "Shared Title", result, &reason));
  CHECK(joined(result.dirs) == "lua,materials,sound");
  CHECK(index.builds() == 1);

  // A wildcard in the folder part: left to GMod.
  CHECK(!index.find(address, "lua/?utorun/*", "Alpha", result, &reason));
  CHECK(!index.find(address, "*/autorun/*.lua", "Alpha", result, &reason));

  // Not an add-on's title: left to GMod.
  CHECK(!index.find(address, "*", "GAME", result, &reason));
  CHECK(!index.find(address, "*", "alpha", result, &reason));  // titles compare exactly

  // A new mount changes the table: the index is built again, but not twice within 2 s (GMod answers meanwhile).
  const Owner delta{5};
  add_file(table, delta, "lua/autorun/delta.lua");
  table.addons.push_back({"c:/workshop/5.gma", "Delta", &delta});
  CHECK(!index.find(address, "lua/autorun/*", "Delta", result, &reason));
  CHECK(reason == "GMod's add-on table is changing");
  index.set_min_rebuild_ms(0);
  REQUIRE(index.find(address, "lua/autorun/*", "Delta", result, &reason));
  CHECK(joined(result.files) == "delta.lua");
  CHECK(index.builds() == 2);

  // Delta unmounted and another add-on of that title mounted with the same files: every size stays the same, and the
  // list's fingerprint (a new owner) still sees the change.
  const Owner epsilon{6};
  for (auto& [dir, files] : table.dirs) files.erase("c:/workshop/5.gma");
  table.dirs["lua/autorun"].erase("delta.lua");
  table.addons.pop_back();
  add_file(table, epsilon, "lua/autorun/delta.lua");
  table.addons.push_back({"c:/workshop/6.gma", "Delta", &epsilon});
  REQUIRE(index.find(address, "lua/autorun/*", "Delta", result, &reason));
  CHECK(joined(result.files) == "delta.lua");
  CHECK(index.builds() == 3);
}

TEST_CASE("fs_accel index: a table that does not hold together is refused") {
  const Owner alpha{1};
  FakeTable table;
  add_file(table, alpha, "lua/autorun/alpha.lua");
  table.addons.push_back({"c:/workshop/1.gma", "Alpha", &alpha});
  // The directory map's size says one more than it holds (its size field at +0x10).
  auto* size = reinterpret_cast<std::uint64_t*>(reinterpret_cast<std::uint8_t*>(&table) + 0x10);
  const std::uint64_t real = *size;
  *size = real + 1;
  nl::fs_accel::AddonIndex index;
  nl::fs_accel::TableAddress address{&table};
  nl::fs_accel::FindResult result;
  std::string reason;
  CHECK(!index.find(address, "*", "Alpha", result, &reason));
  CHECK(!reason.empty());
  *size = real;
  CHECK(!index.find(address, "*", "Alpha", result, &reason));  // within 2 s of the attempt: GMod answers
  index.set_min_rebuild_ms(0);
  CHECK(index.find(address, "*", "Alpha", result, &reason));
}

TEST_CASE("fs_accel index: links that never end are refused, not followed") {
  const Owner alpha{1};
  FakeTable table;
  add_file(table, alpha, "lua/autorun/alpha.lua");
  add_file(table, alpha, "materials/a.vmt");
  add_file(table, alpha, "sound/a.wav");
  add_file(table, alpha, "models/a.mdl");
  table.addons.push_back({"c:/workshop/1.gma", "Alpha", &alpha});
  // The directory map's root and its right child (MSVC: the head's _Parent is the root; _Left 0, _Right 0x10).
  auto* const head = *reinterpret_cast<std::uint8_t**>(reinterpret_cast<std::uint8_t*>(&table) + 0x08);
  auto* const root = *reinterpret_cast<std::uint8_t**>(head + 0x08);
  auto* const right = *reinterpret_cast<std::uint8_t**>(root + 0x10);
  REQUIRE(right != head && right[0x19] == 0);
  // Its left link pointing back at itself: an in-order walk would descend forever. (Only CHECK until it is put back:
  // the map's destructor needs the real link.)
  auto** const left = reinterpret_cast<std::uint8_t**>(right + 0x00);
  std::uint8_t* const real = *left;
  *left = right;
  nl::fs_accel::AddonIndex index;
  nl::fs_accel::TableAddress address{&table};
  nl::fs_accel::FindResult result;
  std::string reason;
  const bool answered = index.find(address, "*", "Alpha", result, &reason);
  *left = real;
  CHECK(!answered);
  CHECK(reason == "the directory map's links do not end");
  index.set_min_rebuild_ms(0);
  CHECK(index.find(address, "*", "Alpha", result, &reason));
  CHECK(joined(result.dirs) == "lua,materials,models,sound");
}
