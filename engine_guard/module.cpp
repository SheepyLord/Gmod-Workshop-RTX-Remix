// The engine guard as a GMod binary module (R23, ADR 0130): gmcl_nlengineguard_win64.dll and
// gmsv_nlengineguard_win64.dll from the same source. The companion requires it from an autorun that
// sorts before every add-on's; the first realm to load it installs the detour for the whole process.
// Lua: nlengineguard.installed, nlengineguard.reason, nlengineguard.Status() -> table,
// nlengineguard.StartupDone([seconds]) -> recovered, nlengineguard.SetMessage(title, body) (the first call
// counts; the companion removes it from the table after its call).
// R24 (ADR 0134): in the menu realm (the companion's menu script requires the gmsv_ copy there at menu start) it
// installs the guard and drives the load overlay instead: nlengineguard.LoadStart(heading, {lua=, file=}),
// LoadHeading(text), LoadStatus(text), LoadEnd() -> {seconds=, lua={{name=, seconds=}, ...}}. No watchdog runs
// there, and the client and server realms, where any server's Lua runs, have no overlay functions: the menu realm is
// the engine's own menu state (lua_shared's interface), never the MENU_DLL global, which any Lua can set, and only the
// gmsv_ copy (the one the menu loads) has the overlay functions at all (NL_ENGINE_GUARD_MENU).
// R28 (ADR 0142): every realm's load also switches off Windows Error Reporting's snapshot of this process
// (crash_report.h); nlengineguard.crash_snapshots_off and .crash_snapshots say how that went.
// ADR 0190: every realm's load also caps material colours above 1 for Remix (colour_cap.h, Remix starts only);
// nlengineguard.colour_cap says how that went, nlengineguard.ColourCap([enabled]) -> enabled, capped switches it
// for a comparison and counts the calls it capped.
// ADR 0214 and 0215 (menu realm only, like the rest of the overlay): LoadSettling() keeps the overlay up after the
// engine's load until the game runs steadily, LoadExpect(seconds, confidence) gives it the estimated end of the wait,
// LoadTimes() -> text and LoadTimesSave(text) -> saved read and replace the history the estimate is learned from
// (garrysmod/data/nativeloader/load_times.txt). LoadStart's labels gain the activity line's and the estimate's words.
// ADR 0226 (GitHub issue 3; the gmcl_ copy, in an RTX start): the client realm's load takes GMod's `poster` command
// over for the process, and RTX renders the poster in tiles of the window's size (poster.h); nlengineguard.poster says
// how that went, nlengineguard.PosterStatus() -> {state=, ...} or nil reads the runtime's poster (read only), and a
// Think hook (nlengineguard_poster) prints the poster's console lines from the main thread.
// ADR 0247: every realm's load also checks the material system's queued render calls before the game leaves threaded
// rendering (queue_check.h, Remix starts only); nlengineguard.queue_check says how that went and
// nlengineguard.QueueCheck() -> checks, dropped counts the checks and the stale calls they dropped (read only).
// ADR 0254: and checks them again while the game runs them (run_check.h); nlengineguard.run_check says how that went,
// and QueueCheck() also returns the runs watched and the elements put back, calls skipped and lists ended early.
// ADR 0261: nlengineguard.queue_flush and nlengineguard.target_check say how the queued context's flush and the target
// check installed (every realm); QueueCheck() also returns the flushes done and the calls skipped because their
// material variable was gone; in the client and server realms nlengineguard.RunQueuedRenderCalls() -> ok, calls, why
// runs the calls this thread has queued (the RTX fixes call it before their map-exit cleanup).
// ADR 0292: every realm's load also refuses a render matrix pop that would empty its stack (matrix_guard.h, Remix
// starts only); nlengineguard.matrix_guard says how that went and nlengineguard.MatrixGuard() -> refused, queued counts
// the pops refused (read only). A refusal names the client's and the menu's running Lua, from lua_shared's interface.
// ADR 0309: render_recipes records this open's four classic rendering fixes, also in Status().
// ADR 0309: watchdog, queue_log, matrix_log and the menu's load_history report whether this copy can use its
// game folder. The poster's installation reports its own path failure. These statuses omit the installation path.
// ADR 0341 (GitHub issue 1 on the default, prerelease and dev branches): every realm's load points the RTX fixes'
// stdshader_dx6.dll's GetModuleHandleA at eye_alias::lookup, so its eye shaders find gmcl_RTXFixesBinaryMain_win64.dll
// when they ask for gmcl_RTXFixesBinary_win64.dll; nlengineguard.eye_alias says how that went and
// nlengineguard.EyeAlias() -> answered counts the lookups it answered (read only).
// ADR 0406: every realm's load also hands a pending web request's or stream's Cancel to a thread of its own when a
// realm's Lua closes, so leaving a game waits at most 50 ms for each (threaded_cancel.h); nlengineguard.threaded_cancel
// says how that went and nlengineguard.ThreadedCancel() -> quick, handed, finished, slots counts them (read only).
// ADR 0424 (GitHub issue 42; the menu realm of a Remix start, once a process): RTX sessions' ReShade settings from a
// ReShade.ini beside <root>\gmod_win64.exe, which released loaders never read (reshade_settings.h);
// nlengineguard.reshade_settings says what it did and nlengineguard.reshade_prepared whether it made them now.
// ADR 0599: on a device that has Source's shaders the first realm to open, the menu's in most starts, gives RTX its fixed
// materials and adds the live switch where it can (material_mode.h). The menu realm alone has
// nlengineguard.SourceStateV1() -> state, reason, which says how that went ("switchable", "fixed" or "refused"), and
// nlengineguard.RasterReadV1() -> flags, the runtime's renderer flags as a number (raster_mode.h; read only).
// ADR 0662 (GitHub issue 67; Remix starts): a map's surfaces of one material are drawn in as many parts as the engine's
// index buffer needs (world_batches.h). nlengineguard.world_batches says how that went and nlengineguard.WorldBatches() ->
// divided counts the groups drawn in parts (read only).
// ADR 0658 (GitHub issue 68; Remix starts): the runtime asks which texels a draw's tint belongs to and how wide an eye's
// pupil is (source_material.h). nlengineguard.source_material says how that went.
#include "colour_cap.h"
#include "crash_report.h"
#include "eye_alias.h"
#include "game_root.h"
#include "guard.h"
#include "load_overlay.h"
#include "matrix_guard.h"
#include "model_files.h"
#include "poster.h"
#include "packed_reader.h"
#include "queue_check.h"
#include "raster_mode.h"
#include "render_recipes.h"
#include "reshade_settings.h"
#include "source_material.h"
#include "threaded_cancel.h"
#include "watchdog.h"
#include "world_batches.h"
#include <GarrysMod/Lua/Interface.h>
#include <GarrysMod/Lua/LuaInterface.h>
#include <GarrysMod/Lua/LuaShared.h>
#include <windows.h>
#include <cstdint>
#include <string>
#include <string_view>

#ifndef NL_ENGINE_GUARD_MENU
#define NL_ENGINE_GUARD_MENU 0
#endif

#include "material_mode.h"

namespace {
namespace recipes = nl::engine_guard::render_recipes;
// lua_shared's interface: the engine's Lua states (set at the module's open, on the main thread).
GarrysMod::Lua::ILuaShared* g_shared = nullptr;

GarrysMod::Lua::ILuaShared* find_lua_shared() {
  const auto library = GetModuleHandleW(L"lua_shared.dll");
  using Factory = void*(__cdecl*)(const char*, int*);
  const auto factory = library ? reinterpret_cast<Factory>(GetProcAddress(library, "CreateInterface")) : nullptr;
  return factory ? static_cast<GarrysMod::Lua::ILuaShared*>(factory(GMOD_LUASHARED_INTERFACE, nullptr)) : nullptr;
}

namespace packed = nl::engine_guard::packed_reader;
packed::Reader packet_reader() noexcept {
  static const auto reader = []() -> packed::Reader {
    try {
      return packed::find(std::filesystem::path(nl::engine_guard::garrysmod_folder()).parent_path());
    } catch (...) {
      return nullptr;
    }
  }();
  return reader;
}

// Packed .dat only. Lua never supplies a path, archive index, OS handle or output pointer.
LUA_FUNCTION_STATIC(ReadPackedV1) {
  using namespace GarrysMod::Lua;
  if (LUA->Top() != 4 || !LUA->IsType(1, Type::String) || !LUA->IsType(2, Type::Number) ||
      !LUA->IsType(3, Type::Number) || !LUA->IsType(4, Type::Number)) {
    LUA->PushNil();
    return 1;
  }
  unsigned length = 0;
  const char* name = LUA->GetString(1, &length);
  const double count = LUA->GetNumber(4);
  packed::Chunk bytes{};
  const auto got = name ? packed::read(packet_reader(), {name, length}, LUA->GetNumber(2), LUA->GetNumber(3), count, bytes) : 0;
  // No stream, native lock or heap object remains live across the Lua push.
  if (!got) LUA->PushNil();
  else if (count == 0) LUA->PushBool(true);
  else LUA->PushString(bytes.data(), got);
  return 1;
}

#if !NL_ENGINE_GUARD_MENU
const packed::DdsReaders& dds_readers() noexcept {
  static const auto readers = []() -> packed::DdsReaders {
    try {
      return packed::find_dds_readers(std::filesystem::path(nl::engine_guard::garrysmod_folder()).parent_path());
    } catch (...) {
      return packed::find_dds_readers({});
    }
  }();
  return readers;
}

// ReadDdsV1(path, 0, 0) -> size, sha256. A nonzero count returns a single binary chunk.
LUA_FUNCTION_STATIC(ReadDdsV1) {
  using namespace GarrysMod::Lua;
  if (LUA->Top() != 3 || !LUA->IsType(1, Type::String) || !LUA->IsType(2, Type::Number) ||
      !LUA->IsType(3, Type::Number)) {
    LUA->PushNil();
    return 1;
  }
  unsigned length = 0;
  const char* name = LUA->GetString(1, &length);
  const double count = LUA->GetNumber(3);
  packed::Chunk bytes{};
  packed::DdsInfo info;
  const auto got = name ? packed::read_dds(dds_readers(), {name, length}, LUA->GetNumber(2), count, bytes, info) : 0;
  if (!got) LUA->PushNil();
  else if (count == 0) {
    LUA->PushNumber(static_cast<double>(info.size));
    LUA->PushString(info.digest.data(), 64);
    return 2;
  } else LUA->PushString(bytes.data(), got);
  return 1;
}
#endif

// The matrix stack guard's Lua states (ADR 0292): the client's and the menu's as lua_shared has them now. Main thread.
std::size_t lua_states(void* states[], std::size_t room) {
  std::size_t count = 0;
  if (!g_shared) return 0;
  for (const int which : {GarrysMod::Lua::State::CLIENT, GarrysMod::Lua::State::MENU}) {
    if (count >= room) break;
    if (auto* state = g_shared->GetLuaInterface(static_cast<unsigned char>(which)))
      states[count++] = static_cast<GarrysMod::Lua::ILuaBase*>(state)->GetState();
  }
  return count;
}

void push_status(GarrysMod::Lua::ILuaBase* LUA, const nl::engine_guard::Status& status) {
  LUA->CreateTable();
  LUA->PushBool(status.installed);
  LUA->SetField(-2, "installed");
  LUA->PushString(status.reason.c_str());
  LUA->SetField(-2, "reason");
  LUA->PushNumber(static_cast<double>(status.site_rva));
  LUA->SetField(-2, "site");
  LUA->PushNumber(static_cast<double>(status.cut));
  LUA->SetField(-2, "cut");
  LUA->PushString(status.last_material.c_str());
  LUA->SetField(-2, "last_material");
  LUA->PushString(status.last_fallback.c_str());
  LUA->SetField(-2, "last_fallback");
}

LUA_FUNCTION_STATIC(Status) {
  push_status(LUA, nl::engine_guard::status());
  // The menu and server can share one DLL. Each realm's closure keeps the answers from its own open.
  LUA->CreateTable();
  for (std::size_t i = 0; i < static_cast<std::size_t>(recipes::Recipe::count); ++i) {
    LUA->Push(GarrysMod::Lua::ILuaBase::GetUpvalueIndex(static_cast<int>(i) + 1));
    LUA->SetField(-2, recipes::name(static_cast<recipes::Recipe>(i)));
  }
  LUA->SetField(-2, "render_recipes");
  return 1;
}

// nlengineguard.StartupDone() -> recovered: start-up reached the game; the watchdog stands down. True when
// this start was reported as stalled and went on after all. StartupDone(seconds): the gamemode has loaded;
// the watch ends at the latest that many seconds later (returns false).
LUA_FUNCTION_STATIC(StartupDone) {
  if (LUA->IsType(1, GarrysMod::Lua::Type::Number)) {
    const double seconds = LUA->GetNumber(1);
    if (seconds > 0 && seconds < 3600) {
      nl::engine_guard::watchdog::finish_after(static_cast<std::uint64_t>(seconds * 1000));
      LUA->PushBool(false);
      return 1;
    }
  }
  LUA->PushBool(nl::engine_guard::watchdog::done());
  return 1;
}

// nlengineguard.ColourCap([enabled]) -> enabled, capped: material colours above 1 capped at 1 for Remix (ADR 0190).
// A boolean switches it for the process (both copies share it); capped counts the colour calls it changed.
LUA_FUNCTION_STATIC(ColourCap) {
  namespace cap = nl::engine_guard::colour_cap;
  const auto status = LUA->IsType(1, GarrysMod::Lua::Type::Bool) ? cap::set_enabled(LUA->GetBool(1)) : cap::status();
  LUA->PushBool(status.enabled);
  LUA->PushNumber(static_cast<double>(status.capped));
  return 2;
}

// nlengineguard.QueueCheck() -> checks, dropped, runs, put_back, skipped, ended, flushes, gone: the checks of the queued
// render calls made before the game left threaded rendering and the stale calls they dropped (ADR 0247); the runs the
// run check watched, the elements it put back, the calls it skipped and the lists it ended early (ADR 0254); the
// flushes RunQueuedRenderCalls() ran and the calls skipped because their material variable was gone (also in skipped;
// ADR 0261). Read only, every realm.
LUA_FUNCTION_STATIC(QueueCheck) {
  const auto status = nl::engine_guard::queue_check::status();
  LUA->PushNumber(static_cast<double>(status.checks));
  LUA->PushNumber(static_cast<double>(status.dropped));
  LUA->PushNumber(static_cast<double>(status.runs));
  LUA->PushNumber(static_cast<double>(status.put_back));
  LUA->PushNumber(static_cast<double>(status.skipped));
  LUA->PushNumber(static_cast<double>(status.ended));
  LUA->PushNumber(static_cast<double>(status.flushes));
  LUA->PushNumber(static_cast<double>(status.gone));
  return 8;
}

// nlengineguard.MatrixGuard() -> refused, queued: the render matrix pops refused because they would have emptied their
// stack, and of them those in the main thread's queued context (ADR 0292). Read only, every realm.
LUA_FUNCTION_STATIC(MatrixGuard) {
  const auto status = nl::engine_guard::matrix_guard::status();
  LUA->PushNumber(static_cast<double>(status.refused));
  LUA->PushNumber(static_cast<double>(status.queued));
  return 2;
}

// nlengineguard.EyeAlias() -> answered: the eye shaders' lookups of the x86-64 branch's fixes module answered with the
// default branch's (ADR 0341). Read only, every realm.
LUA_FUNCTION_STATIC(EyeAlias) {
  LUA->PushNumber(static_cast<double>(nl::engine_guard::eye_alias::answered()));
  return 1;
}

// nlengineguard.WorldBatches() -> divided: the groups of a map's surfaces that were drawn in parts so far (ADR 0662). Read
// only, every realm.
LUA_FUNCTION_STATIC(WorldBatches) {
  LUA->PushNumber(static_cast<double>(nl::engine_guard::world_batches::status().divided));
  return 1;
}

// nlengineguard.ThreadedCancel() -> quick, handed, finished, slots: the Cancels of pending web requests and streams that
// ended within the wait, those left to their own thread and of them those finished, and the slots wrapped (ADR 0406).
// Read only, every realm.
LUA_FUNCTION_STATIC(ThreadedCancel) {
  const auto status = nl::engine_guard::threaded_cancel::status();
  LUA->PushNumber(static_cast<double>(status.quick));
  LUA->PushNumber(static_cast<double>(status.handed));
  LUA->PushNumber(static_cast<double>(status.finished));
  LUA->PushNumber(static_cast<double>(status.slots));
  return 4;
}

// nlengineguard.MatrixGuardTest(n) -> ok (only with the launch option -nl_matrix_guard_test; ADR 0292): the main
// thread's next n pops of the view stack happen twice, as a native caller with one pop too many would.
LUA_FUNCTION_STATIC(MatrixGuardTest) {
  const double pops = LUA->IsType(1, GarrysMod::Lua::Type::Number) ? LUA->GetNumber(1) : 1.0;
  LUA->PushBool(pops >= 0 && pops <= 16 && nl::engine_guard::matrix_guard::test(static_cast<int>(pops)));
  return 1;
}

// nlengineguard.RunQueuedRenderCalls() -> ok, calls, why (client and server realms; ADR 0261): runs the render calls
// this thread has queued through the queued context's own flush, as the engine runs them when it leaves threaded
// rendering (checked, watched, calls on a material variable that is gone skipped). ok: what this thread had queued has
// run (the flush ran, this thread records into no queued context, or the test option -nl_queue_check_no_flush); false
// with a reason when it could not make sure. Main thread only.
LUA_FUNCTION_STATIC(RunQueuedRenderCalls) {
  const auto result = nl::engine_guard::queue_check::flush();
  LUA->PushBool(result.ok);
  LUA->PushNumber(static_cast<double>(result.calls));
  LUA->PushString(result.why.c_str());
  return 3;
}

// nlengineguard.SetMessage(title, body): the player's message in their language; body has %s for the file.
LUA_FUNCTION_STATIC(SetMessage) {
  const char* title = LUA->IsType(1, GarrysMod::Lua::Type::String) ? LUA->GetString(1) : "";
  const char* body = LUA->IsType(2, GarrysMod::Lua::Type::String) ? LUA->GetString(2) : "";
  nl::engine_guard::watchdog::set_message(title ? title : "", body ? body : "");
  return 0;
}

#if NL_ENGINE_GUARD_MENU
std::string text_arg(GarrysMod::Lua::ILuaBase* LUA, int index) {
  if (!LUA->IsType(index, GarrysMod::Lua::Type::String)) return {};
  unsigned length = 0;
  const char* text = LUA->GetString(index, &length);
  return text ? std::string(text, length) : std::string();
}

std::string field(GarrysMod::Lua::ILuaBase* LUA, int table, const char* name, const char* fallback) {
  if (!LUA->IsType(table, GarrysMod::Lua::Type::Table)) return fallback;
  LUA->GetField(table, name);
  std::string value = LUA->IsType(-1, GarrysMod::Lua::Type::String) ? std::string(LUA->GetString(-1)) : std::string(fallback);
  LUA->Pop();
  return value;
}

// Menu realm only. nlengineguard.LoadStart(heading, labels): the loading panel activated. labels: the window's words
// in the player's language (lua, file; ADR 0214: remix, scripts, spawnmenu, files; ADR 0215: secondsLeft,
// minutesLeft, secondsRough, minutesRough, longer, learning); a missing one keeps its English.
LUA_FUNCTION_STATIC(LoadStart) {
  nl::engine_guard::overlay::Labels labels;
  const nl::engine_guard::overlay::Labels english;
  labels.lua = field(LUA, 2, "lua", english.lua.c_str());
  labels.file = field(LUA, 2, "file", english.file.c_str());
  labels.remix = field(LUA, 2, "remix", english.remix.c_str());
  labels.scripts = field(LUA, 2, "scripts", english.scripts.c_str());
  labels.spawnmenu = field(LUA, 2, "spawnmenu", english.spawnmenu.c_str());
  labels.files = field(LUA, 2, "files", english.files.c_str());
  labels.seconds_left = field(LUA, 2, "secondsLeft", english.seconds_left.c_str());
  labels.minutes_left = field(LUA, 2, "minutesLeft", english.minutes_left.c_str());
  labels.seconds_rough = field(LUA, 2, "secondsRough", english.seconds_rough.c_str());
  labels.minutes_rough = field(LUA, 2, "minutesRough", english.minutes_rough.c_str());
  labels.longer = field(LUA, 2, "longer", english.longer.c_str());
  labels.learning = field(LUA, 2, "learning", english.learning.c_str());
  nl::engine_guard::overlay::start(text_arg(LUA, 1), labels);
  return 0;
}

// nlengineguard.LoadExpect(seconds, confidence): the whole wait should last `seconds` from LoadStart; confidence 2
// good, 1 rough, 0 none (no estimate: the window says the load is timed for the next one). ADR 0215.
LUA_FUNCTION_STATIC(LoadExpect) {
  const double seconds = LUA->IsType(1, GarrysMod::Lua::Type::Number) ? LUA->GetNumber(1) : 0.0;
  const double level = LUA->IsType(2, GarrysMod::Lua::Type::Number) ? LUA->GetNumber(2) : 0.0;
  using nl::engine_guard::overlay::Confidence;
  const Confidence confidence = level >= 2 ? Confidence::good : level >= 1 ? Confidence::rough : Confidence::none;
  nl::engine_guard::overlay::expect(seconds, confidence);
  return 0;
}

// nlengineguard.LoadSettling(): the engine's load ended; the window stays until LoadEnd() (ADR 0214).
LUA_FUNCTION_STATIC(LoadSettling) {
  nl::engine_guard::overlay::settling();
  return 0;
}

// nlengineguard.LoadTimes() -> text or nil: garrysmod/data/nativeloader/load_times.txt (ADR 0215).
LUA_FUNCTION_STATIC(LoadTimes) {
  const auto text = nl::engine_guard::overlay::history();
  if (!text) {
    LUA->PushNil();
    return 1;
  }
  LUA->PushString(text->data(), static_cast<unsigned>(text->size()));
  return 1;
}

// nlengineguard.LoadTimesSave(text) -> saved: replaces that file (at most 64 KiB, no NUL); the menu realm cannot
// write files itself.
LUA_FUNCTION_STATIC(LoadTimesSave) {
  if (!LUA->IsType(1, GarrysMod::Lua::Type::String)) {
    LUA->PushBool(false);
    return 1;
  }
  unsigned length = 0;
  const char* text = LUA->GetString(1, &length);
  LUA->PushBool(text && nl::engine_guard::overlay::save_history(std::string_view(text, length)));
  return 1;
}

LUA_FUNCTION_STATIC(LoadHeading) {
  nl::engine_guard::overlay::heading(text_arg(LUA, 1));
  return 0;
}

LUA_FUNCTION_STATIC(LoadStatus) {
  nl::engine_guard::overlay::status(text_arg(LUA, 1));
  return 0;
}

// nlengineguard.LoadEnd() -> {seconds = n, loading = n, lua = {{name = "lua/x.lua", seconds = n}, ...},
// activity = {remix = n, scripts = n, spawnmenu = n, files = n}}: the whole wait, the engine's load (to
// LoadSettling), the Lua files seen running longest and the seconds the main thread was seen in each activity.
LUA_FUNCTION_STATIC(LoadEnd) {
  using nl::engine_guard::overlay::Activity;
  const auto summary = nl::engine_guard::overlay::finish();
  LUA->CreateTable();
  LUA->PushNumber(summary.seconds);
  LUA->SetField(-2, "seconds");
  LUA->PushNumber(summary.loading);
  LUA->SetField(-2, "loading");
  LUA->CreateTable();
  double index = 0;
  for (const auto& [name, seconds] : summary.lua) {
    LUA->PushNumber(++index);
    LUA->CreateTable();
    LUA->PushString(name.c_str());
    LUA->SetField(-2, "name");
    LUA->PushNumber(seconds);
    LUA->SetField(-2, "seconds");
    LUA->SetTable(-3);
  }
  LUA->SetField(-2, "lua");
  LUA->CreateTable();
  const std::pair<Activity, const char*> activities[] = {
      {Activity::remix, "remix"}, {Activity::scripts, "scripts"}, {Activity::spawnmenu, "spawnmenu"}, {Activity::files, "files"}};
  for (const auto& [activity, name] : activities) {
    LUA->PushNumber(summary.activity[static_cast<std::size_t>(activity)]);
    LUA->SetField(-2, name);
  }
  LUA->SetField(-2, "activity");
  return 1;
}

// The engine's own menu state, from lua_shared's interface: a client or server realm cannot pass for it.
bool menu_realm(GarrysMod::Lua::ILuaBase* LUA) {
  auto* shared = find_lua_shared();
  auto* state = shared ? shared->GetLuaInterface(GarrysMod::Lua::State::MENU) : nullptr;
  return state && static_cast<GarrysMod::Lua::ILuaBase*>(state) == LUA;
}

// The menu can choose the next renderer, never switch an active device or edit a client convar.
LUA_FUNCTION_STATIC(LaunchRTXV1) {
  namespace mode = nl::engine_guard::raster;
  const auto control = mode::control();
  if (!control) return 0;
  auto action = mode::read;
  if (LUA->IsType(1, GarrysMod::Lua::Type::Bool))
    action = LUA->GetBool(1) ? mode::prefer_rtx : mode::prefer_source;
  LUA->PushBool((control(action) & mode::preferred) == 0);
  return 1;
}

// Menu realm only. nlengineguard.SourceStateV1() -> state, reason: what this start can do (material_mode.h, Standing).
LUA_FUNCTION_STATIC(SourceStateV1) {
  const auto at = nl::engine_guard::material_mode::standing();
  LUA->PushString(at.state);
  LUA->PushString(at.reason);
  return 2;
}

// nlengineguard.RasterReadV1() -> flags: the runtime's renderer flags (raster_mode.h) as one number. It asks for nothing.
LUA_FUNCTION_STATIC(RasterReadV1) {
  namespace mode = nl::engine_guard::raster;
  const auto control = mode::control();
  if (!control) return 0;
  LUA->PushNumber(static_cast<double>(control(mode::read)));
  return 1;
}
#else
bool menu_realm(GarrysMod::Lua::ILuaBase*) { return false; }  // gmcl_: never the menu's

// Three small enums. Reject fractional and out-of-range numbers before the cast and
// publish the entire profile in one call, so intermediate combinations cannot leak.
LUA_FUNCTION_STATIC(SourceProfileV1) {
  const auto profile = nl::engine_guard::raster::profile();
  if (!profile) return 0;
  std::uint32_t value = 0;
  for (int i = 1; i <= 3; ++i) {
    if (!LUA->IsType(i, GarrysMod::Lua::Type::Number)) return 0;
    const auto n = LUA->GetNumber(i);
    if (!(n >= 0 && n <= (i == 2 ? 4 : 3)) || static_cast<std::uint32_t>(n) != n) return 0;
    value |= static_cast<std::uint32_t>(n) << (4 * (i - 1));
  }
  LUA->PushBool(profile(value) == value);
  return 1;
}

// The menu and any other Lua may change the local cvar. Only known operations on an absolute
// selection or a particular request id cross this optional client-to-runtime interface.
LUA_FUNCTION_STATIC(RendererIntentV1) {
  namespace mode = nl::engine_guard::raster;
  using namespace GarrysMod::Lua;
  const auto control = mode::control();
  if (!control) return 0;
  auto action = mode::intent::inspect;
  const int count = LUA->Top();
  if (count) {
    if (count < 2 || count > 3 || !LUA->IsType(1, Type::String)) return 0;
    unsigned length = 0;
    const char* name = LUA->GetString(1, &length);
    if (!name || length > 7) return 0;
    const std::string_view op{name, length};
    if (count == 2 && LUA->IsType(2, Type::Bool)) {
      action = mode::intent::choice(op, LUA->GetBool(2));
    } else {
      if (!LUA->IsType(2, Type::Number) || (op == "confirm") != (count == 3) ||
          (count == 3 && !LUA->IsType(3, Type::Bool))) return 0;
      action = mode::intent::reply(op, LUA->GetNumber(2), count == 3 && LUA->GetBool(3));
    }
    if (!action) return 0;
  }
  const mode::intent::Snapshot view{control(action)};
  const char* state = view.state();
  if (!state) return 0;
  LUA->PushNumber(view.ticket());
  LUA->PushBool(view.source());
  LUA->PushString(state);
  LUA->PushBool(view.effective());
  LUA->PushBool(view.submitted());
  return 5;
}

// A local, process-only choice. No names, addresses or configuration strings cross Lua.
LUA_FUNCTION_STATIC(RasterV1) {
  namespace mode = nl::engine_guard::raster;
  const auto control = mode::control();
  if (!control) return 0;
  auto action = mode::read;
  if (LUA->IsType(1, GarrysMod::Lua::Type::Bool)) {
    action = LUA->GetBool(1) ? mode::request_source : mode::request_rtx;
    if (LUA->IsType(2, GarrysMod::Lua::Type::Bool) && LUA->GetBool(2)) action = mode::leave_map;
  }
  if (action == mode::request_rtx || action == mode::leave_map)
    nl::engine_guard::material_mode::request(nl::engine_guard::material_mode::Family::fixed);
  const auto status = control(action);
  LUA->PushBool((status & mode::active) != 0);
  LUA->PushBool((status & mode::requested) != 0);
  LUA->PushNumber(static_cast<double>((status >> 16U) & 0xffffU));
  LUA->PushNumber(static_cast<double>((status >> 32U) & 0xffffU));
  LUA->PushString((status & mode::dlss) ? "DLSS" : ((status & mode::fsr) ? "FSR" : ""));
  LUA->PushString((status & mode::dlfg) ? "DLSS-G" : ((status & mode::fsr_fg) ? "FSR" : ""));
  LUA->PushBool((status & mode::preferred) != 0);
  return 7;
}

// nlengineguard.PosterStatus() -> {state = "idle"|"starting"|"rendering"|"writing"|"done"|"failed", generation =,
// error =, why =, width =, height =, columns =, rows =, done =, frame =, frames =, path =}, or nil without the
// runtime's poster (ADR 0226). Read only: the companion's sky holds its clock while a poster renders. Any client Lua,
// a server's included, can call it: path is "screenshots/<name>.png", never the absolute path the runtime writes,
// and why names the poster the same way (poster::view; review finding 18).
LUA_FUNCTION_STATIC(PosterStatus) {
  namespace poster = nl::engine_guard::poster;
  const auto status = poster::view(poster::runtime());
  if (!status) {
    LUA->PushNil();
    return 1;
  }
  LUA->CreateTable();
  LUA->PushString(status->state);
  LUA->SetField(-2, "state");
  const std::pair<const char*, double> numbers[] = {
      {"generation", status->generation}, {"error", status->error}, {"width", status->width}, {"height", status->height},
      {"columns", status->columns}, {"rows", status->rows}, {"done", status->done}, {"frame", status->frame},
      {"frames", status->frames}};
  for (const auto& [name, value] : numbers) {
    LUA->PushNumber(value);
    LUA->SetField(-2, name);
  }
  LUA->PushString(status->why.c_str());
  LUA->SetField(-2, "why");
  LUA->PushString(status->path.c_str());
  LUA->SetField(-2, "path");
  return 1;
}

// The client realm's Think hook "nlengineguard_poster": the console's lines about the poster the command started, from
// the main thread (poster.h's poll).
LUA_FUNCTION_STATIC(PosterThink) {
  nl::engine_guard::poster::poll();
  return 0;
}

void add_poster_hook(GarrysMod::Lua::ILuaBase* LUA) {
  LUA->PushSpecial(GarrysMod::Lua::SPECIAL_GLOB);
  LUA->GetField(-1, "hook");
  if (LUA->IsType(-1, GarrysMod::Lua::Type::Table)) {
    LUA->GetField(-1, "Add");
    if (LUA->IsType(-1, GarrysMod::Lua::Type::Function)) {
      LUA->PushString("Think");
      LUA->PushString("nlengineguard_poster");
      LUA->PushCFunction(PosterThink);
      if (LUA->PCall(3, 0, 0) != 0) LUA->Pop();  // the error message
    } else {
      LUA->Pop();
    }
  }
  LUA->Pop(2);
}
#endif

LUA_FUNCTION_STATIC(SourceShadersV1) {
  namespace mode = nl::engine_guard::material_mode;
  auto action = mode::Family::read;
#if !NL_ENGINE_GUARD_MENU
  if (LUA->IsType(1, GarrysMod::Lua::Type::Bool))
    action = LUA->GetBool(1) ? mode::Family::source : mode::Family::fixed;
#endif
  const auto result = mode::request(action);
  if (result == mode::Family::unavailable) return 0;
  const bool source = result == mode::Family::source;
  namespace raster = nl::engine_guard::raster;
  const auto control = source ? raster::control() : nullptr;
  constexpr auto observed = raster::active | raster::observed_sm3;
  LUA->PushBool(source);
  LUA->PushBool(control && (control(raster::read) & observed) == observed);
  return 2;
}
}  // namespace

#ifndef NL_ENGINE_GUARD_REALM
#define NL_ENGINE_GUARD_REALM "client"
#endif

GMOD_MODULE_OPEN() {
  static const bool recipes_allowed = recipes::player_allows(std::filesystem::path(nl::engine_guard::garrysmod_folder()).parent_path());
  const auto rendering = recipes::install(recipes_allowed);
  const auto status = nl::engine_guard::install();
  const auto snapshots = nl::engine_guard::crash_report::disable_snapshots();
  const auto colours = nl::engine_guard::colour_cap::install();
  const auto queue = nl::engine_guard::queue_check::install();
  g_shared = find_lua_shared();
  nl::engine_guard::matrix_guard::set_lua_states(&lua_states);
  const auto matrices = nl::engine_guard::matrix_guard::install();
  const auto eyes = nl::engine_guard::eye_alias::install();
  const auto cancels = nl::engine_guard::threaded_cancel::install();
  const char* const models = nl::engine_guard::model_files::install(GetModuleHandleW(L"datacache.dll"));
  const auto batches = nl::engine_guard::world_batches::install();
  const char* const answers = nl::engine_guard::source_material::install();
  const bool menu = menu_realm(LUA);
  // After the queue check, whose wrapper the switch uses, and whatever the player allows the render recipes.
  namespace materials = nl::engine_guard::material_mode;
#if NL_ENGINE_GUARD_MENU
  const auto realm = menu ? materials::Realm::menu : materials::Realm::server;
#else
  const auto realm = materials::Realm::client;
#endif
  if (materials::install(realm)) {
    using MsgFn = void (*)(const char*, ...);
    const auto print = reinterpret_cast<MsgFn>(GetProcAddress(GetModuleHandleW(L"tier0.dll"), "Msg"));
    const auto at = materials::standing();
    if (print) print("[NativeLoader] Source renderer: %s (%s)\n", at.state, at.reason);
  }
  const bool game_files = !nl::engine_guard::garrysmod_folder().empty();
  const char* watch = menu ? "off in the menu realm" : nl::engine_guard::watchdog::start(NL_ENGINE_GUARD_REALM);
#if !NL_ENGINE_GUARD_MENU
  nl::engine_guard::poster::Status poster;
#endif
  LUA->PushSpecial(GarrysMod::Lua::SPECIAL_GLOB);
  LUA->CreateTable();
  LUA->PushBool(status.installed);
  LUA->SetField(-2, "installed");
  LUA->PushString(status.reason.c_str());
  LUA->SetField(-2, "reason");
  LUA->CreateTable();
  for (std::size_t i = 0; i < rendering.size(); ++i) {
    LUA->PushString(recipes::describe(rendering[i]));
    LUA->SetField(-2, recipes::name(static_cast<recipes::Recipe>(i)));
  }
  LUA->SetField(-2, "render_recipes");
  for (auto outcome : rendering) LUA->PushString(recipes::describe(outcome));
  LUA->PushCClosure(Status, static_cast<int>(rendering.size()));
  LUA->SetField(-2, "Status");
  LUA->PushBool(snapshots.applied);
  LUA->SetField(-2, "crash_snapshots_off");
  LUA->PushString(snapshots.reason.c_str());
  LUA->SetField(-2, "crash_snapshots");
  LUA->PushString(colours.reason.c_str());
  LUA->SetField(-2, "colour_cap");
  LUA->PushCFunction(ColourCap);
  LUA->SetField(-2, "ColourCap");
  LUA->PushString(queue.reason.c_str());
  LUA->SetField(-2, "queue_check");
  LUA->PushString(game_files ? queue.reason.c_str() : nl::engine_guard::kNoGameRoot);
  LUA->SetField(-2, "queue_log");
  LUA->PushString(queue.run_reason.c_str());
  LUA->SetField(-2, "run_check");
  LUA->PushString(queue.flush_reason.c_str());
  LUA->SetField(-2, "queue_flush");
  LUA->PushString(queue.target_reason.c_str());
  LUA->SetField(-2, "target_check");
  LUA->PushCFunction(QueueCheck);
  LUA->SetField(-2, "QueueCheck");
  LUA->PushString(matrices.reason.c_str());
  LUA->SetField(-2, "matrix_guard");
  LUA->PushString(game_files ? matrices.reason.c_str() : nl::engine_guard::kNoGameRoot);
  LUA->SetField(-2, "matrix_log");
  LUA->PushString(watch);
  LUA->SetField(-2, "watchdog");
  LUA->PushCFunction(MatrixGuard);
  LUA->SetField(-2, "MatrixGuard");
  LUA->PushString(eyes.reason.c_str());
  LUA->SetField(-2, "eye_alias");
  LUA->PushCFunction(EyeAlias);
  LUA->SetField(-2, "EyeAlias");
  LUA->PushString(cancels.reason.c_str());
  LUA->SetField(-2, "threaded_cancel");
  LUA->PushString(models);
  LUA->SetField(-2, "model_files");
  LUA->PushString(batches.reason.c_str());
  LUA->SetField(-2, "world_batches");
  LUA->PushCFunction(WorldBatches);
  LUA->SetField(-2, "WorldBatches");
  LUA->PushString(answers);
  LUA->SetField(-2, "source_material");
  LUA->PushCFunction(ThreadedCancel);
  LUA->SetField(-2, "ThreadedCancel");
  if (nl::engine_guard::matrix_guard::test_enabled()) {
    LUA->PushCFunction(MatrixGuardTest);
    LUA->SetField(-2, "MatrixGuardTest");
  }
  if (materials::request(materials::Family::probe) != materials::Family::unavailable) {
    LUA->PushCFunction(SourceShadersV1);
    LUA->SetField(-2, "SourceShadersV1");
#if NL_ENGINE_GUARD_MENU
    if (menu && nl::engine_guard::raster::control() && nl::engine_guard::raster::profile()) {
      LUA->PushCFunction(LaunchRTXV1);
      LUA->SetField(-2, "LaunchRTXV1");
    }
#else
    namespace raster = nl::engine_guard::raster;
    if (const auto control = raster::control();
        control && raster::intent::Snapshot{control(raster::intent::inspect)}.state()) {
      LUA->PushCFunction(RendererIntentV1);
      LUA->SetField(-2, "RendererIntentV1");
    }
#endif
  }
  if (menu) {
#if NL_ENGINE_GUARD_MENU
    LUA->PushCFunction(LoadStart);
    LUA->SetField(-2, "LoadStart");
    LUA->PushCFunction(LoadHeading);
    LUA->SetField(-2, "LoadHeading");
    LUA->PushCFunction(LoadStatus);
    LUA->SetField(-2, "LoadStatus");
    LUA->PushCFunction(LoadExpect);
    LUA->SetField(-2, "LoadExpect");
    LUA->PushCFunction(LoadSettling);
    LUA->SetField(-2, "LoadSettling");
    LUA->PushCFunction(LoadEnd);
    LUA->SetField(-2, "LoadEnd");
    LUA->PushString(game_files ? "available" : nl::engine_guard::kNoGameRoot);
    LUA->SetField(-2, "load_history");
    LUA->PushCFunction(LoadTimes);
    LUA->SetField(-2, "LoadTimes");
    LUA->PushCFunction(LoadTimesSave);
    LUA->SetField(-2, "LoadTimesSave");
    LUA->PushCFunction(SourceStateV1);
    LUA->SetField(-2, "SourceStateV1");
    if (nl::engine_guard::raster::control()) {
      LUA->PushCFunction(RasterReadV1);
      LUA->SetField(-2, "RasterReadV1");
    }
    const auto& shade = nl::engine_guard::reshade_settings::run_once();
    LUA->PushString(shade.reason.c_str());
    LUA->SetField(-2, "reshade_settings");
    LUA->PushBool(shade.prepared);
    LUA->SetField(-2, "reshade_prepared");
#endif
  } else {
    if (packet_reader()) {
      LUA->PushCFunction(ReadPackedV1);
      LUA->SetField(-2, "ReadPackedV1");
    }
    LUA->PushCFunction(StartupDone);
    LUA->SetField(-2, "StartupDone");
    LUA->PushCFunction(SetMessage);
    LUA->SetField(-2, "SetMessage");
    LUA->PushCFunction(RunQueuedRenderCalls);
    LUA->SetField(-2, "RunQueuedRenderCalls");
#if !NL_ENGINE_GUARD_MENU
    if (dds_readers()) {
      LUA->PushCFunction(ReadDdsV1);
      LUA->SetField(-2, "ReadDdsV1");
    }
    if (nl::engine_guard::raster::control()) {
      LUA->PushCFunction(RasterV1);
      LUA->SetField(-2, "RasterV1");
      if (nl::engine_guard::raster::profile()) {
        LUA->PushCFunction(SourceProfileV1);
        LUA->SetField(-2, "SourceProfileV1");
      }
    }
    // The client realm (ADR 0226): GMod's poster command, when this start's runtime renders posters.
    poster = nl::engine_guard::poster::take_command();
    LUA->PushString(poster.reason.c_str());
    LUA->SetField(-2, "poster");
    LUA->PushCFunction(PosterStatus);
    LUA->SetField(-2, "PosterStatus");
#endif
  }
  LUA->SetField(-2, "nlengineguard");
  LUA->Pop();
#if !NL_ENGINE_GUARD_MENU
  if (poster.installed) add_poster_hook(LUA);
#endif
  return 0;
}

GMOD_MODULE_CLOSE() {
#if !NL_ENGINE_GUARD_MENU
  nl::engine_guard::material_mode::request(nl::engine_guard::material_mode::Family::fixed);
  // Client Lua is going away. Do not carry a map's renderer over to the menu or another server.
  if (const auto control = nl::engine_guard::raster::control()) control(nl::engine_guard::raster::leave_map);
#endif
  return 0;
}
