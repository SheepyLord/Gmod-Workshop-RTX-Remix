// The material switch end to end (material_mode.h) in a process of its own, against stand-ins of the game's modules
// (fake_source.cpp): what each refusal leaves behind, what the hardware configuration answers to whom in each family,
// which shader a name gets, when the game's materials are made again, and which copy of the engine guard hooks.
#include "fake_file_system.h"
#include "fake_source.h"
#include "material_mode.h"
#include "nl_test.h"
#include "prop_light.h"
#include "raster_mode.h"
#include "read_ahead.h"
#include "source_marker.h"

#include <windows.h>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <cwchar>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <limits>
#include <optional>
#include <string>
#include <string_view>
#include <thread>
#include <utility>
#include <vector>

namespace mode = nl::engine_guard::material_mode;
namespace marker = nl::engine_guard::source_marker;
using mode::Family;
using mode::Realm;

extern "C" int NativeLoaderSourceMaterialV1(int);

namespace {

const std::wstring kFolder = NL_SOURCE_FAKES_DIR;
constexpr int kLacking[] = {8, 9, 11, 12, 56, 57, 63, 64};  // what the device without shaders did not have
constexpr int kLevel = 32, kHdrType = 54, kHardwareHdr = 55, kHdrOn = 69, kCompression = 6;

HMODULE load(const std::wstring& file) {
  const auto module = LoadLibraryW((kFolder + L"\\" + file).c_str());
  if (!module) throw std::runtime_error("a stand-in is missing");
  return module;
}
template <class Fn>
Fn function(HMODULE module, const char* name) {
  const auto found = reinterpret_cast<Fn>(GetProcAddress(module, name));
  if (!found) throw std::runtime_error(name);
  return found;
}
void* object(HMODULE module, const char* name) { return function<fake::Create>(module, "CreateInterface")(name, nullptr); }
void** slots(void* thing) { return *static_cast<void***>(thing); }

// One pointer of a stand-in, changed for as long as this lives.
class Change {
 public:
  Change(void** place, void* value) : place_(place), old_(*place) { write(value); }
  ~Change() { write(old_); }
  Change(const Change&) = delete;
  Change& operator=(const Change&) = delete;

 private:
  void write(void* value) const {
    DWORD old = 0;
    VirtualProtect(place_, sizeof(void*), PAGE_READWRITE, &old);
    *place_ = value;
    VirtualProtect(place_, sizeof(void*), old, &old);
  }
  void** place_;
  void* old_;
};

// The second stage's parts from the rest of the engine guard and from the engine.
struct Parts {
  const char* queue = nullptr;
  bool flushed = true;
  int flushes = 0;
  bool lists = true;
  int cleared = 0;
  bool threaded = true;
  std::vector<bool> allowed;
  // Whether the RTX fixes' thread rests, asked as the queue is drained and as rendering gets its thread back.
  fake::Holds holds = nullptr;
  std::vector<int> held;
} parts;
const char* queue(void*) { return parts.queue; }
void look_at_fixes() {
  if (parts.holds) parts.held.push_back(parts.holds());
}
bool flush() {
  ++parts.flushes;
  look_at_fixes();
  return parts.flushed;
}
bool allow_threading(void*, bool allow, int) {
  parts.allowed.push_back(allow);
  if (allow) look_at_fixes();
  return parts.threaded;
}
bool (*threading(void*))(void*, bool, int) { return parts.queue ? nullptr : &allow_threading; }
void clear_lists() { ++parts.cleared; }
void (*world_lists(bool))() { return parts.lists ? &clear_lists : nullptr; }

// The game as the first realm finds it: every module loaded, no map, no frame, a device of level 95 with SM3.
struct Game {
  explicit Game(bool extended = false)
      : cvars(load(L"vstdlib.dll")), materials(load(extended ? L"extended\\materialsystem.dll" : L"materialsystem.dll")),
        api(load(L"shaderapidx9.dll")), runtime(load(L"d3d9.dll")), dx6(load(L"stdshader_dx6.dll")), dx7(load(L"stdshader_dx7.dll")),
        dx8(load(L"stdshader_dx8.dll")), dx9(load(L"stdshader_dx9.dll")), own(load(L"game_shader_generic_garrysmod.dll")),
        client(load(L"client.dll")), server(load(L"server.dll")), menu(load(L"menusystem.dll")), engine(load(L"engine.dll")),
        more(extended ? 4 : 0) {
    config = object(api, "MaterialSystemHardwareConfig012");
    system = object(materials, "VMaterialSystem080");
    shaders = static_cast<char*>(object(materials, "ShaderSystem002")) - sizeof(void*);
    state = function<fake::Materials_>(materials, "nl_materials")();
    *state = {};
    parts = {};
    device(95, true, true);
    fog = function<unsigned char* (*)()>(api, "nl_fog")();
    *fog = 0x3F;
    map();
    raster(0);
    version(extended ? "VEngineCvar007" : "VEngineCvar004");
    note = nl::test::scratch_dir("material_mode") / "source-shaders.json";
    restart();
    tables = {{config, 78}, {system, 130}, {shaders, 10}, {function<fake::Object>(materials, "nl_textures")(), 14},
              {function<fake::Object>(client, "nl_shadows")(), 3}};
    for (const auto [thing, count] : tables) before.emplace_back(slots(thing), slots(thing) + count);
  }
  ~Game() {
    mode::reset_for_test();
    for (const auto module : {engine, menu, server, client, own, dx9, dx8, dx7, dx6, runtime, api, materials, cvars}) FreeLibrary(module);
  }
  Game(const Game&) = delete;
  Game& operator=(const Game&) = delete;

  // The next start of the same game: nothing is installed.
  void restart() const {
    mode::reset_for_test();
    // The game keeps one engine.dll as long as it runs. Here each case loads its own, and now and then Windows puts it
    // elsewhere: the place of the list of props in the one before is not there any more.
    (void)nl::engine_guard::prop_light::prepare(nullptr, nullptr);
    mode::use_for_test({&queue, &flush, &threading, &world_lists, note.native()});
  }
  void device(int level, bool programs, bool sm3) const { function<void (*)(int, bool, bool)>(api, "nl_device")(level, programs, sm3); }
  void raster(std::uint64_t flags) const { function<fake::Raster>(runtime, "nl_raster")(flags); }
  void version(const char* name) const { function<void (*)(const char*)>(cvars, "nl_fake_cvar_version")(name); }
  void hide(HMODULE module, const char* name) const { function<fake::Hide>(module, "nl_hide")(name); }
  void* find(const char* name) const {
    return reinterpret_cast<void* (*)(void*, const char*)>(slots(shaders)[9])(shaders, name);
  }
  void* shader(HMODULE library, const char* name) const { return function<void* (*)(const char*)>(library, "nl_find")(name); }
  void frame() const { reinterpret_cast<void (*)(void*, float)>(slots(system)[37 + more])(system, 0.0f); }
  // Whether the game's tables are what they were before the engine guard came.
  bool untouched() const {
    for (std::size_t i = 0; i < before.size(); ++i)
      if (std::memcmp(before[i].data(), slots(tables[i].first), before[i].size() * sizeof(void*))) return false;
    return true;
  }
  // RTX has its materials and its answers.
  bool fixed() const {
    return find("LightmappedGeneric") == shader(dx6, "LightmappedGeneric") && ask(client, kLevel) == 80 && !asked(client, 8) &&
           *fog == 0x0F;
  }

  HMODULE cvars, materials, api, runtime, dx6, dx7, dx8, dx9, own, client, server, menu, engine;
  std::size_t more;
  void *config = nullptr, *system = nullptr, *shaders = nullptr;
  fake::Materials* state = nullptr;
  unsigned char* fog = nullptr;
  std::filesystem::path note;
  std::vector<std::pair<void*, std::size_t>> tables;
  std::vector<std::vector<void*>> before;

  int ask(HMODULE caller, int slot) const { return function<fake::Ask>(caller, "nl_ask_int")(config, slot); }
  bool asked(HMODULE caller, int slot) const { return function<fake::Ask>(caller, "nl_ask_bool")(config, slot) != 0; }
  // The engine loads a map that has HDR light. Whether it uses that light.
  bool map() const { return function<fake::ChooseHdr>(engine, "nl_choose_hdr")(config, true); }
  // The HDR type that the shader API gets as it sets the fog's colour.
  int fog_hdr() const { return reinterpret_cast<int (*)(void*)>(function<fake::Object>(api, "nl_fog_code")())(config); }
  // Whether the runtime was told that Source's materials follow a request. The question takes it back.
  bool materials_follow() const { return function<bool (*)()>(runtime, "nl_materials_follow")(); }
  // Whether the shader API lets the fixed pipeline draw the fog of a map.
  bool fixed_fog() const {
    return reinterpret_cast<bool (*)(void*, int)>(function<fake::Object>(api, "nl_fog_switch_code")())(config, 1);
  }
  // Whether the shader API draws a mesh with these vertex fields and a material that reads those.
  bool draws(std::uint64_t mesh, std::uint64_t material, int bones = 1) const {
    const auto code = function<void* (*)(int)>(api, "nl_fields_code")(bones);
    return reinterpret_cast<bool (*)(std::uint64_t, std::uint64_t)>(code)(mesh, material);
  }
  // The client draws its shadow depth passes. How many it has drawn.
  int shadow_passes() const { return function<fake::Draw>(client, "nl_draw_shadows")(); }
  // The client's references to a material of a screen effect, after a map started (1) or ended (-1).
  int effects(int count = 0) const { return function<fake::Effects>(client, "nl_effects")(config, count); }
  // An earlier start's note, or what another program or a server's script put there.
  void leave_note(const std::string& text) const { std::ofstream(note, std::ios::binary) << text; }
  std::string note_for_these_files(const char* reason) const {
    return marker::text({reason, *marker::identify(materials), *marker::identify(api)});
  }
};

bool stands(const char* state, const char* reason) {
  const auto at = mode::standing();
  if (std::string_view(at.state) == state && std::string_view(at.reason) == reason) return true;
  std::printf("  stands: %s (%s)\n", at.state, at.reason);
  return false;
}
// The note as this process writes it for the stand-ins.
bool says(const Game& game, const char* reason) {
  return marker::read(game.note.native()) == marker::Note{reason, *marker::identify(game.materials), *marker::identify(game.api)};
}
int other_question(void*) { return 1; }

constexpr std::uint64_t kSource = nl::engine_guard::raster::active | nl::engine_guard::raster::requested;
}  // namespace

TEST_CASE("material switch: renderer intent does not accept old frame flags or invalid acknowledgements") {
  namespace intent = nl::engine_guard::raster::intent;
  CHECK(intent::Snapshot{0x0000ffffffffffffULL}.state() == nullptr);
  CHECK(intent::Snapshot{0x5256000800000000ULL}.state() == nullptr);
  CHECK(intent::Snapshot{0x5256000001000000ULL}.state() == nullptr);
  CHECK(intent::Snapshot{0x52560000ff000001ULL}.state() == nullptr);
  const intent::Snapshot pending{0x5256000501000002ULL};
  CHECK(pending.ticket() == 2 && pending.source() && !pending.effective() && pending.submitted());
  CHECK(std::string_view(pending.state()) == "pending");
  CHECK(intent::choice("open", false) == 0xc1000000U);
  CHECK(intent::choice("choose", true) == 0xc4000000U);
  CHECK(intent::choice("toggle", true) == 0);
  CHECK(intent::reply("confirm", 2, true) == 0xc6000002U);
  CHECK(intent::reply("frame", 0xffffff) == 0xc7ffffffU);
  CHECK(intent::reply("shaders", 4) == 0xc8000004U);
  CHECK(intent::reply("replay", 5) == 0xc9000005U);
  CHECK(intent::reply("choose", 7) == 0);
  for (const double n : {0., -1., 1.5, 16777216., std::numeric_limits<double>::quiet_NaN(),
                         std::numeric_limits<double>::infinity()}) {
    CHECK(intent::reply("confirm", n) == 0);
  }
}

TEST_CASE("material switch: a start without Source's shaders takes back a note that has no ground any more") {
  Game game;
  FreeLibrary(game.dx9);
  FreeLibrary(game.dx8);
  CHECK(!mode::install(Realm::menu));
  CHECK(stands("fixed", "no shaders in this start"));
  CHECK(mode::request() == Family::unavailable && game.untouched());
  const auto kept = [&](Realm realm) {
    const auto text = game.note_for_these_files("an earlier start");
    game.leave_note(text);
    CHECK(!mode::install(realm));
    CHECK(game.untouched());
    std::ifstream file(game.note, std::ios::binary);
    return std::string{std::istreambuf_iterator<char>(file), {}} == text;
  };
  // This build of the game is still unknown, so the next start would be refused as well.
  game.hide(game.materials, "ShaderSystem002");
  CHECK(kept(Realm::menu));
  game.hide(game.materials, "VMaterialSystem080");
  CHECK(kept(Realm::menu));
  game.hide(game.materials, "");
  // The module knows it now. It does not matter who wrote the note, why, and in which form.
  CHECK(!kept(Realm::menu) && !std::filesystem::exists(game.note));
  for (const char* text : {"{\"schema\":1,\"refused\":true}", "a server's words", ""}) {
    game.leave_note(text);
    CHECK(!mode::install(Realm::menu));
    CHECK(!std::filesystem::exists(game.note));
  }
  // Without a menu the interface's materials need the queue and the world lists, as in the start that wrote the note.
  for (const auto realm : {Realm::server, Realm::client}) {
    parts.queue = "queue check unavailable";
    CHECK(kept(realm));
    parts.queue = nullptr;
    parts.lists = false;
    CHECK(kept(realm));
    parts.lists = true;
    CHECK(!kept(realm));
  }
  parts.queue = "queue check unavailable";
  parts.lists = false;
  CHECK(!kept(Realm::menu));
  game.dx8 = load(L"stdshader_dx8.dll");
  game.dx9 = load(L"stdshader_dx9.dll");
}

TEST_CASE("material switch: a start without Remix is left alone") {
  Game game;
  FreeLibrary(game.runtime);
  CHECK(!mode::install(Realm::menu));
  CHECK(stands("fixed", "not a Remix start"));
  CHECK(game.untouched() && !std::filesystem::exists(game.note));
  game.runtime = load(L"d3d9.dll");
}

TEST_CASE("material switch: every refusal of the fixed materials changes nothing and tells the next start") {
  Game game;
  void** const answers = slots(game.config);
  void** const lookups = slots(game.shaders);
  void* const other_config = function<void* (*)()>(game.api, "nl_other_object")();
  void* const other_system = function<void* (*)()>(game.materials, "nl_other_object")();
  const auto refused = [&](const char* reason) {
    const auto config = std::vector<void*>(slots(game.config), slots(game.config) + 78);
    const auto shaders = std::vector<void*>(slots(game.shaders), slots(game.shaders) + 10);
    const auto system = std::vector<void*>(slots(game.system), slots(game.system) + 130);
    CHECK(mode::install(Realm::menu));
    CHECK(stands("refused", reason));
    CHECK(says(game, reason));
    CHECK(!std::memcmp(config.data(), slots(game.config), config.size() * sizeof(void*)));
    CHECK(!std::memcmp(shaders.data(), slots(game.shaders), shaders.size() * sizeof(void*)));
    CHECK(!std::memcmp(system.data(), slots(game.system), system.size() * sizeof(void*)));
    CHECK(*game.fog == 0x3F);
    CHECK(mode::request() == Family::unavailable);
    CHECK(!mode::install(Realm::server));  // said once
    game.restart();
    marker::remove(game.note.native());
  };
  const auto without = [&](HMODULE module, const char* name, const char* reason) {
    game.hide(module, name);
    refused(reason);
    game.hide(module, "");
  };
  without(game.materials, "ShaderSystem002", "missing shader system");
  {
    const Change change(static_cast<void**>(game.shaders), slots(other_system));
    refused("unknown shader system");
  }
  {
    const Change change(&lookups[9], reinterpret_cast<void*>(&other_question));
    refused("unknown shader system");
  }
  without(game.api, "MaterialSystemHardwareConfig012", "missing hardware config");
  {
    const Change change(static_cast<void**>(game.config), slots(other_config));
    refused("missing hardware config");
  }
  for (const int slot : {kCompression, kLevel, 8, 9, 11, 12, 56, 57, 63, 64, kHdrType, kHardwareHdr, kHdrOn}) {
    const Change change(&answers[slot], reinterpret_cast<void*>(&other_question));
    refused("unknown hardware config");
  }
  // A build of the game with its questions in another order: the neighbour's function stands in the slot.
  const std::pair<int, int> moved[] = {{8, 9}, {9, 11}, {11, 9}, {12, 8}, {56, 64}, {57, 64}, {64, 56}, {8, 7}, {kHdrType, 64},
                                       {kHardwareHdr, kHdrType}, {kHardwareHdr, kHdrOn}, {kHdrOn, kHdrType}, {kHdrOn, kHardwareHdr}};
  for (const auto [slot, neighbour] : moved) {
    const Change change(&answers[slot], answers[neighbour]);
    refused("unknown hardware config");
  }
  without(game.dx6, "ShaderDLL004", "missing fixed shaders");
  without(game.dx7, "ShaderDLL004", "missing fixed shaders");
  for (const char* name : {"LightmappedGeneric", "UnlitGeneric", "Water", "Wireframe"})
    without(game.dx6, name, "incomplete fixed shader catalog");
  without(game.dx7, "VertexLitGeneric_DX7", "incomplete fixed shader catalog");
}

TEST_CASE("material switch: a start that works again takes the note back") {
  Game game;
  game.hide(game.dx6, "ShaderDLL004");
  CHECK(mode::install(Realm::menu));
  CHECK(says(game, "missing fixed shaders"));
  CHECK(!game.materials_follow());
  game.hide(game.dx6, "");
  CHECK(mode::install(Realm::server));
  CHECK(stands("switchable", "fixed and SM3 materials"));
  CHECK(game.materials_follow());
  CHECK(!std::filesystem::exists(game.note));
}

TEST_CASE("material switch: a refusal of the switch leaves RTX its materials") {
  Game game;
  void** const system = slots(game.system);
  void* const constants = function<void* (*)()>(game.api, "nl_constants")();
  // `note`: the interface keeps programs from before this module, so the next start does without shaders.
  const auto refused = [&](const char* reason, bool note) {
    CHECK(mode::install(Realm::menu));
    CHECK(stands("fixed", reason));
    CHECK(note ? says(game, reason) : !std::filesystem::exists(game.note));
    CHECK(game.fixed());
    CHECK(mode::request() == Family::fixed);
    CHECK(mode::request(Family::probe) == Family::unavailable);
    CHECK(!game.materials_follow());
    game.raster(kSource);
    CHECK(mode::request(Family::source) == Family::unavailable);
    const int reloads = game.state->reloads;
    game.frame();
    // The menu's materials are made again without the queue and the world lists: no map, no render thread.
    CHECK(game.state->reloads == reloads + (note ? 0 : 1));
    game.frame();
    CHECK(game.state->reloads == reloads + (note ? 0 : 1));
    CHECK(game.fixed());
    // No map is ever shown with Source's shaders, so its light is what RTX always loaded.
    CHECK(!game.map() && game.ask(game.engine, kHdrType) == 0);
    game.raster(0);
    mode::reset_for_test();
    CHECK(game.untouched() && *game.fog == 0x3F);
    game.map();
    mode::use_for_test({&queue, &flush, &threading, &world_lists, game.note.native()});
    marker::remove(game.note.native());
  };
  game.version("VEngineCvar010");
  refused("unsupported engine", true);
  game.version("VEngineCvar004");
  game.hide(game.materials, "VMaterialSystem080");
  refused("missing material system", true);
  game.hide(game.materials, "");
  for (const int slot : {37, 69, 93, 115}) {
    void* const original = system[slot];
    {
      const Change change(&system[slot], reinterpret_cast<void*>(&other_question));
      CHECK(mode::install(Realm::menu));
      CHECK(stands("fixed", "unknown material system"));
      CHECK(game.fixed() && says(game, "unknown material system"));
      game.restart();
      marker::remove(game.note.native());
    }
    CHECK(system[slot] == original);
  }
  for (const int slot : {37, 69}) {
    const Change change(&system[slot], system[0]);
    CHECK(mode::install(Realm::menu));
    CHECK(stands("fixed", "material frame layout changed"));
    CHECK(game.fixed() && says(game, "material frame layout changed"));
    game.restart();
    marker::remove(game.note.native());
  }
  parts.queue = "queue check unavailable";
  refused("queue check unavailable", false);
  parts.queue = nullptr;
  parts.lists = false;
  refused("unrecognised world-list cache", false);
  parts.lists = true;
  {
    DWORD old = 0;
    std::uint8_t kept[32];
    std::memcpy(kept, constants, sizeof(kept));
    VirtualProtect(constants, sizeof(kept), PAGE_EXECUTE_READWRITE, &old);
    static_cast<std::uint8_t*>(constants)[8] ^= 1;
    refused("shader constant uploads unavailable", false);
    std::memcpy(constants, kept, sizeof(kept));
    VirtualProtect(constants, sizeof(kept), old, &old);
  }
  const std::tuple<int, bool, bool> devices[] = {{81, true, true}, {95, false, true}, {95, true, false}};
  for (const auto& [level, programs, sm3] : devices) {
    game.device(level, programs, sm3);
    refused("the selected DirectX level", false);
  }
  game.device(90, true, false);
  CHECK(mode::install(Realm::menu));
  CHECK(stands("switchable", "fixed and DX9 materials at the selected DirectX level"));
}

TEST_CASE("material switch: a runtime without a renderer switch still path traces") {
  Game game;
  FreeLibrary(game.runtime);
  const auto older = load(L"no_switch\\d3d9.dll");
  CHECK(mode::install(Realm::menu));
  CHECK(stands("fixed", "no renderer switch in the runtime"));
  CHECK(game.fixed() && !std::filesystem::exists(game.note));
  FreeLibrary(older);
  game.runtime = load(L"d3d9.dll");
}

TEST_CASE("material switch: with RTX the game meets the device it met before the switch") {
  Game game;
  CHECK(mode::install(Realm::menu));
  CHECK(stands("switchable", "fixed and SM3 materials"));
  const auto here = GetModuleHandleW(nullptr);
  // Every module of the game and of an add-on. The test program stands for the add-ons.
  for (const auto module : {game.client, game.server, game.menu, game.engine, game.materials, game.dx6, game.dx7}) {
    CHECK(game.ask(module, kLevel) == 80);
    for (const int slot : kLacking) CHECK(!game.asked(module, slot));
    CHECK(game.ask(module, kCompression) == 0);
  }
  CHECK(reinterpret_cast<int (*)(void*)>(slots(game.config)[kLevel])(game.config) + (here ? 0 : 1) == 80);
  // The shader API lays out its buffers and keeps the state of programs by the device.
  CHECK(game.ask(game.api, kLevel) == 95);
  for (const int slot : kLacking) CHECK(game.asked(game.api, slot) == (slot != 57));
  // Libraries whose shaders still run programs choose them by the device.
  for (const auto module : {game.dx8, game.dx9, game.own}) {
    CHECK(game.ask(module, kLevel) == 95);
    for (const int slot : kLacking) CHECK(game.asked(module, slot));
    CHECK(game.ask(module, kCompression) == 0);
  }
  // HDR: none for the game's own code, a material's file and the fog's colour. The lightmaps keep theirs.
  for (const auto module : {game.client, game.server, game.menu}) {
    CHECK(game.ask(module, kHdrType) == 0 && game.ask(module, kHardwareHdr) == 0);
    CHECK(!game.asked(module, kHdrOn));
  }
  CHECK(game.fog_hdr() == 0);
  CHECK(function<fake::Parse>(game.materials, "nl_parse_block")(game.config) == 0);
  CHECK(function<fake::Parse>(game.materials, "nl_parse_condition")(game.config) == 0);
  CHECK(function<fake::Parse>(game.materials, "nl_lightmaps")(game.config) == 1);
  for (const auto module : {game.engine, game.api, game.dx9}) {
    CHECK(game.ask(module, kHdrType) == 1 && game.ask(module, kHardwareHdr) == 1);
    CHECK(game.asked(module, kHdrOn));
  }
  // The engine chooses HDR for the next map as on this device, and the rest of the engine sees level 80.
  const auto choose = function<fake::ChooseHdr>(game.engine, "nl_choose_hdr");
  CHECK(choose(game.config, true));
  CHECK(game.asked(game.engine, kHdrOn));
  CHECK(!choose(game.config, false));
  CHECK(!game.asked(game.engine, kHdrOn));
  CHECK(choose(game.config, true));
  CHECK(game.ask(game.engine, kHdrType) == 1);
}

TEST_CASE("material switch: the map's fog keeps its colour with RTX") {
  Game game;
  *game.fog = 0x2B;  // one of the two bits, and others
  CHECK(mode::install(Realm::menu));
  CHECK(*game.fog == 0x0B);
  game.raster(kSource);
  mode::request(Family::source);
  *game.fog = 0x0A;  // the game changed another one meanwhile
  game.frame();
  CHECK(*game.fog == 0x2A);
  mode::request(Family::fixed);
  game.frame();
  CHECK(*game.fog == 0x0A);
  // Other code there: RTX does without.
  mode::reset_for_test();
  *game.fog = 0x3F;
  mode::use_for_test({&queue, &flush, &threading, &world_lists, game.note.native()});
  auto* const code = static_cast<std::uint8_t*>(function<fake::Object>(game.api, "nl_fog_code")()) + 8;  // from the load on
  DWORD old = 0;
  VirtualProtect(code, 64, PAGE_EXECUTE_READWRITE, &old);
  for (const int at : {2, 5, 7 + 1, 7 + 15}) {  // the load, its offset, and either test
    code[at] ^= 0x80;
    CHECK(mode::install(Realm::menu));
    CHECK(stands("switchable", "fixed and SM3 materials"));
    CHECK(*game.fog == 0x3F);
    code[at] ^= 0x80;
    game.restart();
  }
  VirtualProtect(code, 64, old, &old);
}

TEST_CASE("material switch: the fixed pipeline draws the map's fog with RTX, pixel shaders with Source") {
  Game game;
  CHECK(!game.fixed_fog());
  CHECK(mode::install(Realm::menu));
  CHECK(game.fixed_fog());
  CHECK(game.asked(game.api, 56));  // the rest of the shader API gets the device's answer
  game.raster(kSource);
  mode::request(Family::source);
  game.frame();
  CHECK(!game.fixed_fog());
  mode::request(Family::fixed);
  game.frame();
  CHECK(game.fixed_fog());
  // Other code there: RTX does without, and everything else works.
  mode::reset_for_test();
  mode::use_for_test({&queue, &flush, &threading, &world_lists, game.note.native()});
  auto* const code = static_cast<std::uint8_t*>(function<fake::Object>(game.api, "nl_fog_switch_code")());
  constexpr std::uint8_t kLevelTest[] = {0x41, 0x83, 0xb9, 0xf8, 0x04};
  std::uint8_t* const test = std::search(code, code + 64, std::begin(kLevelTest), std::end(kLevelTest));
  CHECK(test != code + 64);
  DWORD old = 0;
  VirtualProtect(test, 1, PAGE_EXECUTE_READWRITE, &old);
  *test ^= 0x80;
  CHECK(mode::install(Realm::menu));
  CHECK(stands("switchable", "fixed and SM3 materials"));
  CHECK(game.fixed() && game.asked(game.api, 56));
  *test ^= 0x80;
  VirtualProtect(test, 1, old, &old);
}

TEST_CASE("material switch: a mesh that Lua made for a material of one renderer is drawn in the other") {
  // Position, normal and colour, then two and three numbers for a picture, and two bone weights.
  constexpr std::uint64_t kPosition = 1, kNormal = 2, kColour = 4, kTwo = 2ull << 17, kThree = 3ull << 17, kWeights = 2ull << 11;
  Game game;
  CHECK(mode::install(Realm::menu));
  // Before the first switch RTX draws what it drew without one.
  CHECK(game.draws(kPosition | kNormal | kTwo, kPosition | kNormal | kTwo));
  CHECK(!game.draws(kPosition | kNormal | kTwo, kPosition | kColour | kTwo));
  CHECK(!game.draws(kPosition | kNormal | kTwo, kPosition | kNormal | kThree));
  game.raster(kSource);
  mode::request(Family::source);
  game.frame();
  for (int visit = 0; visit < 3; ++visit) {
    CHECK(game.draws(kPosition | kNormal | kTwo, kPosition | kColour | kTwo));
    CHECK(game.draws(kPosition | kNormal | kTwo, kPosition | kNormal | kThree));
    // The bones are still counted: a model without weights has no place for its vertices.
    CHECK(game.draws(kPosition | kWeights, kPosition | kColour, 3));
    CHECK(!game.draws(kPosition | kWeights, kPosition | kColour, 4));
    CHECK(!game.draws(kPosition | kNormal | kTwo, kPosition, 2));
    mode::request(visit ? Family::source : Family::fixed);
    game.frame();
  }
}

TEST_CASE("material switch: with Source every question gets the device's own answer") {
  Game game;
  CHECK(mode::install(Realm::menu));
  game.raster(kSource);
  CHECK(mode::request(Family::source) == Family::fixed);  // from the next frame on
  game.frame();
  CHECK(mode::request() == Family::source);
  for (const auto module : {game.client, game.server, game.menu, game.engine, game.materials, game.dx6, game.dx7, game.dx8, game.dx9,
                            game.own, game.api}) {
    CHECK(game.ask(module, kLevel) == 95);
    for (const int slot : kLacking) CHECK(game.asked(module, slot));
    CHECK(game.ask(module, kHdrType) == 1 && game.ask(module, kHardwareHdr) == 1);
    CHECK(game.asked(module, kHdrOn));
    CHECK(game.ask(module, kCompression) == 0);  // models keep their buffers across the switch
  }
  CHECK(game.fog_hdr() == 1);
  CHECK(function<fake::Parse>(game.materials, "nl_parse_block")(game.config) == 1);
  CHECK(function<fake::Parse>(game.materials, "nl_parse_condition")(game.config) == 1);
}

TEST_CASE("material switch: every shader name gets its material in RTX, and the game's own in Source") {
  Game game;
  CHECK(mode::install(Realm::menu));
  struct Expected {
    const char* name;
    HMODULE rtx;
    const char* as;
    HMODULE source;  // nullptr: nobody knows the name
  };
  const Expected all[] = {
      {"LightmappedGeneric", game.dx6, "LightmappedGeneric", game.dx9},
      {"unlitgeneric", game.dx6, "UnlitGeneric", game.dx9},
      {"VertexLitGeneric", game.dx7, "VertexLitGeneric", game.dx9},  // DX7 before DX6
      {"g_sky", game.dx6, "UnlitGeneric", game.own},
      {"g_premultiplied", game.dx6, "UnlitGeneric", game.own},
      {"g_blurx", game.own, "g_blurx", game.own},
      // A form for a hardware level is the plain shader.
      {"Refract_DX90", game.dx6, "Refract", game.dx9},
      {"unlittwotexture_dx9", game.dx6, "UnlitTwoTexture", game.dx9},
      {"LightmappedGeneric_NoBump_DX8", game.dx6, "LightmappedGeneric", game.dx8},
      // Surfaces without a fixed form.
      {"SolidEnergy", game.dx6, "Wireframe", game.dx9},
      {"LightmappedReflective", game.dx6, "Wireframe", game.dx9},
      {"LightmappedReflective_DX90", game.dx6, "Wireframe", game.dx9},
      {"Detail", game.dx6, "Wireframe", game.dx8},
      {"screenspace_general_8tex", game.dx6, "Wireframe", game.dx9},  // an ExoPBR model
      // Screen passes and engine helpers.
      {"DepthWrite", game.dx9, "DepthWrite", game.dx9},
      {"Engine_Post", game.dx9, "Engine_Post", game.dx9},
      {"WriteStencil_DX8", game.dx8, "WriteStencil_DX8", game.dx8},
      // What the game does not know it handles itself.
      {"zp_grass", nullptr, nullptr, nullptr},
  };
  for (const auto& item : all) CHECK(game.find(item.name) == (item.rtx ? game.shader(item.rtx, item.as) : nullptr));
  game.raster(kSource);
  mode::request(Family::source);
  game.frame();
  for (const auto& item : all) CHECK(game.find(item.name) == (item.source ? game.shader(item.source, item.name) : nullptr));
}

TEST_CASE("material switch: what the game made before the menu's module is made once more") {
  Game game;
  CHECK(mode::install(Realm::menu));
  CHECK(game.fixed());  // new materials at once
  CHECK(game.state->reloads == 0);
  game.state->in_frame = true;  // the menu's module can come inside a frame
  game.frame();
  CHECK(game.state->reloads == 0);
  game.state->in_frame = false;
  parts.flushed = false;  // and wait for the queued render calls
  game.frame();
  CHECK(game.state->reloads == 0 && parts.flushes == 1);
  parts.flushed = true;
  game.frame();
  CHECK(game.state->reloads == 1 && parts.cleared == 1);
  CHECK((parts.allowed == std::vector<bool>{false, true}));
  CHECK(game.state->shader == game.shader(game.dx6, "LightmappedGeneric") && game.state->level == 80);
  for (int i = 0; i < 3; ++i) game.frame();
  CHECK(game.state->reloads == 1 && parts.flushes == 2);
  CHECK(game.state->frames == 5);  // every frame but the nested one goes on to the engine
}

TEST_CASE("material switch: without a menu the first client realm makes them, before other Lua runs") {
  Game game;
  CHECK(mode::install(Realm::server));
  CHECK(stands("switchable", "fixed and SM3 materials"));
  CHECK(game.fixed());
  for (int i = 0; i < 3; ++i) game.frame();  // the loading screen
  mode::install(Realm::client);
  CHECK(game.state->reloads == 0);
  game.state->sort_ids = 12;  // the map's geometry is complete
  game.frame();
  mode::install(Realm::server);
  CHECK(game.state->reloads == 0);
  game.state->in_frame = true;
  CHECK(!mode::install(Realm::client));
  CHECK(game.state->reloads == 0);
  game.state->in_frame = false;
  CHECK(!mode::install(Realm::client));
  CHECK(game.state->reloads == 1 && parts.cleared == 1);
  CHECK(!mode::install(Realm::client));
  game.frame();
  CHECK(game.state->reloads == 1);
}

TEST_CASE("material switch: a join without a menu is complete in one step") {
  Game game;
  game.state->sort_ids = 12;
  CHECK(mode::install(Realm::client));
  CHECK(game.fixed() && game.state->reloads == 1);
  CHECK(mode::request(Family::probe) == Family::fixed);
}

TEST_CASE("material switch: without a menu and without the world lists the next start does without shaders") {
  Game game;
  parts.lists = false;
  game.state->sort_ids = 12;
  CHECK(mode::install(Realm::client));
  CHECK(stands("fixed", "unrecognised world-list cache"));
  CHECK(game.fixed() && game.state->reloads == 0);
  CHECK(says(game, "unrecognised world-list cache"));
}

TEST_CASE("material switch: only a live family change holds model decals, and an unknown interface stays untouched") {
  for (bool available : {true, false}) {
    Game game;
    auto clear = function<fake::Draw>(game.engine, "nl_clear_model_decals");
    const int baseline = clear();
    if (!available) game.hide(game.engine, "VEngineModel016");
    CHECK(mode::install(Realm::menu));
    game.frame();  // The ordinary menu refresh still clears the lists.
    CHECK(clear() == baseline + 2);
    game.state->sort_ids = 12;
    game.raster(kSource);
    mode::request(Family::source);
    game.frame();
    CHECK(mode::request() == Family::source);
    CHECK(clear() == baseline + (available ? 3 : 4));
    mode::request(Family::fixed);
    game.frame();
    CHECK(mode::request() == Family::fixed);
    CHECK(clear() == baseline + (available ? 4 : 6));
    game.hide(game.engine, "");
  }
}

TEST_CASE("material switch: its own reloads compute no light of props in advance, and the game's do") {
  for (const bool known : {true, false}) {
    Game game;
    const auto computed = function<fake::Draw>(game.engine, "nl_light_computed");
    void* const model = object(game.engine, "VEngineModel016");
    std::optional<Change> other;
    if (!known) other.emplace(&slots(model)[16], reinterpret_cast<void*>(&other_question));
    CHECK(mode::install(Realm::menu));
    game.frame();
    game.raster(kSource);
    for (const auto family : {Family::source, Family::fixed, Family::source}) {
      const int before = computed();
      mode::request(family);
      game.frame();
      // The model renderer's function, where it is another one, computes nothing here.
      CHECK(mode::request() == family && computed() == before + (known ? 0 : 1));
    }
    const int before = computed();
    reinterpret_cast<void (*)(void*, const char*)>(slots(game.system)[69])(game.system, nullptr);
    CHECK(computed() == before + (known ? 2 : 1));
  }
}

namespace {
// The values of the two console variables that the engine's reload finds.
using Value = int (*)(const char*);
Value g_value = nullptr;
int g_radiosity = 0, g_lights = 0;
void note_variables() {
  g_radiosity = g_value("r_radiosity");
  g_lights = g_value("r_worldlights");
}
}  // namespace
TEST_CASE("material switch: Source's values of the props' light come with the reload, and go with the next") {
  for (const bool extended : {false, true}) {
    Game game(extended);
    g_value = function<Value>(game.cvars, "nl_fake_value");
    const auto choose = function<void (*)(const char*, const char*)>(game.cvars, "nl_fake_choose");
    const auto wrong = function<int (*)()>(game.cvars, "nl_fake_wrong_calls");
    game.state->reading = &note_variables;
    const auto visit = [&](Family family, int radiosity, int lights) {
      mode::request(family);
      game.frame();
      CHECK(mode::request() == family && g_radiosity == radiosity && g_lights == lights);
      CHECK(g_value("r_radiosity") == radiosity && g_value("r_worldlights") == lights);
    };
    choose("r_radiosity", "0");
    choose("r_worldlights", "2");
    CHECK(mode::install(Realm::menu));
    game.frame();
    game.raster(kSource);
    CHECK(g_value("r_radiosity") == 0 && g_value("r_worldlights") == 2);
    visit(Family::source, 4, 4);
    visit(Family::fixed, 0, 2);
    // Values that are high enough stay, and so does what somebody chooses meanwhile.
    choose("r_worldlights", "6");
    visit(Family::source, 4, 6);
    choose("r_radiosity", "3");
    visit(Family::fixed, 3, 6);
    choose("r_worldlights", "2");
    visit(Family::source, 4, 4);
    choose("r_radiosity", "0");
    choose("r_worldlights", "2");
    visit(Family::fixed, 0, 2);
    visit(Family::source, 4, 4);
    visit(Family::fixed, 0, 2);
    // A value that Source found is not the guard's to change.
    choose("r_radiosity", "4");
    visit(Family::source, 4, 4);
    visit(Family::fixed, 4, 2);
    choose("r_radiosity", "0");
    visit(Family::source, 4, 4);
    visit(Family::fixed, 0, 2);
    CHECK(wrong() == 0);
  }
  // Without one of them, or with another one in its place, neither is touched, and the switch works.
  for (const char* const name : {"r_radiosity", "r_worldlights", "*", "+"}) {
    Game game;
    g_value = function<Value>(game.cvars, "nl_fake_value");
    for (const char* const each : {"r_radiosity", "r_worldlights", "another"})
      function<void (*)(const char*, const char*)>(game.cvars, "nl_fake_choose")(each, "1");
    function<void (*)(const char*)>(game.cvars, "nl_fake_missing")(name);
    CHECK(mode::install(Realm::menu));
    game.frame();
    game.raster(kSource);
    mode::request(Family::source);
    game.frame();
    function<void (*)(const char*)>(game.cvars, "nl_fake_missing")("");
    CHECK(mode::request() == Family::source && g_value("r_radiosity") == 1 && g_value("r_worldlights") == 1);
    CHECK(g_value("another") == 1);
  }
}

TEST_CASE("material switch: the switch waits for the runtime, for a frame and for its own thread") {
  Game game;
  CHECK(mode::install(Realm::menu));
  game.frame();
  game.state->sort_ids = 12;  // in a map
  CHECK(game.state->reloads == 1);
  for (const std::uint64_t flags : {std::uint64_t{0}, nl::engine_guard::raster::active, nl::engine_guard::raster::requested}) {
    game.raster(flags);
    CHECK(mode::request(Family::source) == Family::fixed);
    game.frame();
    CHECK(game.state->reloads == 1);
  }
  game.raster(kSource);
  std::thread([] { mode::request(Family::source); }).join();
  game.frame();
  CHECK(game.state->reloads == 1);
  parts.allowed.clear();
  mode::request(Family::source);
  CHECK(mode::request() == Family::fixed && game.state->reloads == 1);
  game.frame();
  CHECK(mode::request() == Family::source && game.state->reloads == 2 && parts.cleared == 2);
  CHECK(*game.fog == 0x3F);
  CHECK((parts.allowed == std::vector<bool>{false, true}));
  // The reload itself already meets the new family.
  CHECK(game.state->shader == game.shader(game.dx9, "LightmappedGeneric") && game.state->level == 95);
  mode::request(Family::fixed);
  game.frame();
  CHECK(mode::request() == Family::fixed && game.state->reloads == 3 && game.fixed());
  CHECK(game.state->shader == game.shader(game.dx6, "LightmappedGeneric") && game.state->level == 80);
}

TEST_CASE("material switch: textures stay where they are through a reload") {
  for (const bool extended : {false, true}) {
    Game game(extended);
    // The second run of these cases has the option for the old way (CMakeLists.txt).
    const bool again = std::wcsstr(GetCommandLineW(), L"-nl_reload_textures") != nullptr;
    const auto reloaded = [&](int times, bool all) {
      const auto& now = *game.state;
      return now.reloads == times && now.dropped == times && now.released == (all ? times : 0) && now.targets == now.released &&
             now.restored == now.released;
    };
    CHECK(mode::install(Realm::menu));
    game.frame();  // the menu's
    CHECK(reloaded(1, again));
    game.raster(kSource);
    mode::request(Family::source);
    game.frame();
    CHECK(reloaded(2, again));
    // The game's own reloads are as before.
    reinterpret_cast<void (*)(void*, const char*)>(slots(game.system)[69 + game.more])(game.system, nullptr);
    CHECK(game.state->released == (again ? 3 : 1) && game.state->dropped == 3);
  }
}

// The file system's stand-in has tests of its own (test_read_ahead.cpp). Here a packed map belongs to the game.
namespace {
int g_wrong = 0, g_replaced = 0;
void read_models() {
  const auto files = GetModuleHandleW(L"filesystem_stdio.dll");
  void* const archive = function<fake_files::Archive>(files, "nl_archive")();
  void* const read = slots(archive)[7];
  g_replaced += read != static_cast<void*>(function<fake_files::Code>(files, "nl_code")());
  unsigned char bytes[5000];
  for (int file = 0; file < 30; ++file) {
    const std::int64_t at = fake_files::kBegin + 30 + file * (5000 + 40);
    g_wrong += reinterpret_cast<fake_files::Read>(read)(archive, file, bytes, 5000, 5000, at) != 5000 ||
               bytes[4999] != fake_files::byte_of(file, 4999);
  }
}
}  // namespace
TEST_CASE("material switch: the files of a packed map are read ahead, in its own reloads only") {
  const auto files = LoadLibraryW(NL_FILE_SYSTEM_FIXTURE);
  if (!files) throw std::runtime_error("the stand-in file system is missing");
  {
    Game game;
    const auto idle = [] {
      for (int i = 0; i < 400 && !nl::engine_guard::read_ahead::idle(); ++i) Sleep(10);
      return nl::engine_guard::read_ahead::idle();
    };
    nl::engine_guard::read_ahead::limits_for_test(1 << 20, 20);
    function<fake_files::Clear>(files, "nl_clear")();
    for (int i = 0; i < 30; ++i) {
      char name[40];
      std::snprintf(name, sizeof(name), "models/m%02d.vvd", i);
      function<fake_files::Add>(files, "nl_add")(name, 5000, fake_files::kLzma);
    }
    game.state->reading = &read_models;
    CHECK(mode::install(Realm::menu));
    game.raster(kSource);
    for (const auto family : {Family::source, Family::fixed}) {
      g_wrong = g_replaced = 0;
      mode::request(family);
      game.frame();
      CHECK(mode::request() == family && g_wrong == 0 && g_replaced == 1);
      const auto counts = nl::engine_guard::read_ahead::counts();
      CHECK(counts.ahead + counts.asked == 30);
      CHECK(idle());
    }
    // The game's own reload reads as ever.
    g_wrong = g_replaced = 0;
    reinterpret_cast<void (*)(void*, const char*)>(slots(game.system)[69])(game.system, nullptr);
    CHECK(g_wrong == 0 && g_replaced == 0);
  }
  FreeLibrary(files);
}

TEST_CASE("material switch: a texture manager of another build costs only time") {
  Game game;
  const Change change(&slots(game.system)[68], reinterpret_cast<void*>(&other_question));
  CHECK(mode::install(Realm::menu));
  CHECK(stands("switchable", "fixed and SM3 materials"));
  game.frame();
  CHECK(game.fixed() && game.state->reloads == 1 && game.state->released == 1 && game.state->dropped == 1);
}

TEST_CASE("material switch: shadow depth is drawn for Source only") {
  Game game;
  CHECK(game.shadow_passes() == 1);
  CHECK(mode::install(Realm::menu));
  CHECK(game.shadow_passes() == 1);
  game.raster(kSource);
  mode::request(Family::source);
  game.frame();
  CHECK(game.shadow_passes() == 2);
  mode::request(Family::fixed);
  game.frame();
  CHECK(game.shadow_passes() == 2);
}

TEST_CASE("material switch: shadow depth of a client that comes later, and of one that is not known") {
  Game game;
  FreeLibrary(game.client);
  CHECK(mode::install(Realm::menu));
  CHECK(stands("switchable", "fixed and SM3 materials"));
  game.client = load(L"client.dll");
  CHECK(game.shadow_passes() == 1);
  CHECK(!mode::install(Realm::server));
  CHECK(game.shadow_passes() == 1);
  game.restart();
  void** const table = slots(function<fake::Object>(game.client, "nl_shadows")());
  const Change change(&table[2], table[1]);  // the name twice
  CHECK(mode::install(Realm::menu));
  CHECK(stands("switchable", "fixed and SM3 materials"));
  CHECK(game.shadow_passes() == 2);
}

TEST_CASE("material switch: a map can start with one renderer and end with the other") {
  Game game;
  CHECK(mode::install(Realm::menu));
  const auto choose = [&](Family family) {
    game.raster(family == Family::source ? kSource : 0);
    mode::request(family);
    game.frame();
  };
  // Four maps that start with RTX and end with Source: never fewer references than the maps that count on them.
  for (int map = 0; map < 4; ++map) {
    CHECK(game.effects(1) == 0);
    choose(Family::source);
    CHECK(game.effects() == 1);
    CHECK(game.effects(-1) == 0);
    choose(Family::fixed);
    CHECK(game.effects() == 0);
  }
  // There and back in one map, then a map that has Source from its start to its end.
  choose(Family::source);
  choose(Family::fixed);
  CHECK(game.effects(-1) == 1);
  choose(Family::source);
  CHECK(game.effects(1) == 3);
  CHECK(game.effects(-1) == 2);
}

TEST_CASE("material switch: a client that counts another way is left alone") {
  Game game;
  auto* const code = static_cast<unsigned char*>(function<fake::Object>(game.client, "nl_effects_code")());
  for (const int at : {15, 27, 48}) {  // the head, the level, and what is called for up and down
    DWORD old = 0;
    CHECK(VirtualProtect(code + at, 1, PAGE_EXECUTE_READWRITE, &old));
    code[at] ^= 1;
    VirtualProtect(code + at, 1, old, &old);
    game.restart();
    CHECK(mode::install(Realm::menu));
    CHECK(stands("switchable", "fixed and SM3 materials"));
    game.raster(kSource);
    mode::request(Family::source);
    game.frame();
    CHECK(game.effects() == 0);
    CHECK(VirtualProtect(code + at, 1, PAGE_EXECUTE_READWRITE, &old));
    code[at] ^= 1;
    VirtualProtect(code + at, 1, old, &old);
  }
}

TEST_CASE("material switch: the RTX fixes' thread rests while materials are made again") {
  Game game;
  const auto rests = [&](const wchar_t* name) {
    const auto fixes = load(name);
    parts = {};
    parts.holds = function<fake::Holds>(fixes, "nl_holds");
    parts.flushed = false;
    CHECK(mode::install(Realm::menu));
    const int reloads = game.state->reloads;
    // It is in the middle of something: the materials are left alone until a later frame.
    function<fake::Busy>(fixes, "nl_busy")(true);
    game.frame();
    CHECK(game.state->reloads == reloads && parts.flushes == 0 && parts.allowed.empty());
    function<fake::Busy>(fixes, "nl_busy")(false);
    game.frame();
    CHECK((parts.held == std::vector<int>{1}) && parts.holds() == 0);  // nor does it rest for good when the queue is stuck
    parts.flushed = true;
    game.frame();
    CHECK((parts.held == std::vector<int>{1, 1, 1}) && parts.holds() == 0 && game.state->reloads == reloads + 1);
    game.frame();
    CHECK(parts.held.size() == 3);
    parts = {};
    game.restart();
    FreeLibrary(fixes);
  };
  rests(L"gmcl_RTXFixesBinaryMain_win64.dll");
  rests(L"gmcl_RTXFixesBinary_win64.dll");
  const auto older = load(L"older\\gmcl_RTXFixesBinary_win64.dll");  // one without a hold
  CHECK(mode::install(Realm::menu));
  const int reloads = game.state->reloads;
  game.frame();
  CHECK(game.state->reloads == reloads + 1);
  FreeLibrary(older);
}

TEST_CASE("material switch: only one copy of the engine guard hooks, and the other passes everything on") {
  Game game;
  for (const wchar_t* name : {L"gmsv_nlengineguard_win64.dll", L"gmcl_nlengineguard_win64.dll"}) {
    const auto copy = load(name);
    const auto answer = function<fake::Other>(copy, "nl_other_copy");
    const auto asked = function<fake::Asked>(copy, "nl_asked");
    answer(static_cast<int>(Family::fixed));
    CHECK(!mode::install(Realm::client));
    CHECK(asked() == static_cast<int>(Family::opened));  // its client realm is the owner's too
    CHECK(game.untouched());
    CHECK(stands("switchable", "said by the other copy"));
    CHECK(mode::request(Family::source) == Family::fixed && asked() == static_cast<int>(Family::source));
    answer(static_cast<int>(Family::source));
    CHECK(mode::request() == Family::source && asked() == static_cast<int>(Family::read));
    CHECK(NativeLoaderSourceMaterialV1(static_cast<int>(Family::own)) == -1);
    // A copy that is there without the hooks does not keep this one from them.
    game.restart();
    answer(-1);
    CHECK(mode::request() == Family::unavailable);
    CHECK(mode::install(Realm::client));
    CHECK(game.fixed() && NativeLoaderSourceMaterialV1(static_cast<int>(Family::own)) == static_cast<int>(Family::fixed));
    mode::reset_for_test();
    CHECK(game.untouched());
    mode::use_for_test({&queue, &flush, &threading, &world_lists, game.note.native()});
    FreeLibrary(copy);
  }
}

TEST_CASE("material switch: the x86-64 branch's material system") {
  Game game(true);
  CHECK(mode::install(Realm::menu));
  CHECK(stands("switchable", "fixed and SM3 materials"));
  CHECK(game.fixed());
  game.frame();
  CHECK(game.state->reloads == 1 && game.state->frames == 1);
  game.raster(kSource);
  mode::request(Family::source);
  game.frame();
  CHECK(mode::request() == Family::source && game.state->level == 95);
}

// The module itself needs a Lua state, so its text is checked, as the other parts of the engine guard do.
TEST_CASE("material switch: every realm's module installs it, and only the menu's Lua reads how it went") {
  std::ifstream file(NL_ENGINE_GUARD_MODULE_SOURCE);
  const std::string text{std::istreambuf_iterator<char>(file), {}};
  const auto count = [&](std::string_view what) {
    int found = 0;
    for (auto at = text.find(what); at != text.npos; at = text.find(what, at + 1)) ++found;
    return found;
  };
  const auto open = text.find("GMOD_MODULE_OPEN()"), queue = text.find("queue_check::install()", open),
             install = text.find("\n  if (materials::install(realm)) {", open), menu = text.find("\n  if (menu) {", open),
             other = text.find("\n  } else {", menu);
  REQUIRE(open != text.npos && queue != text.npos && install != text.npos && menu != text.npos && other != text.npos);
  CHECK(queue < install && install < menu);
  CHECK(count("materials::install(") == 1);
  CHECK(count("recipes_allowed") == 2);  // read once, for the render recipes alone
  CHECK(text.compare(text.rfind("\n#", install), 7, "\n#endif") == 0);  // in both modules
  for (const char* name : {"\"SourceStateV1\"", "\"RasterReadV1\""}) {
    CHECK(count(name) == 1);
    CHECK(text.find(name) > menu && text.find(name) < other);
  }
}
