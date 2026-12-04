#include "poll.h"
#include "nl/fs.h"
#include "nl_test.h"

#include <cstddef>
#include <string>
#include <string_view>

namespace {
std::string module_source() { return nl::fs::read_file(NL_CLIENT_MODULE_SOURCE, std::size_t{1} << 20); }

// The function that starts at `signature`, up to its closing brace in the first column.
std::string body(const std::string& text, std::string_view signature) {
  const auto begin = text.find(signature);
  if (begin == std::string::npos) return {};
  const auto end = text.find("\n}", begin + signature.size());
  return text.substr(begin, end == std::string::npos ? std::string::npos : end - begin);
}
}

TEST_CASE("client poll: checks are throttled and a realm gets a bounded number of attempts") {
  nl::client::PollGate gate;
  CHECK(gate.due(1000));
  CHECK(!gate.due(1000));
  CHECK(!gate.due(1000 + nl::client::kPollIntervalMs - 1));
  CHECK(gate.due(1000 + nl::client::kPollIntervalMs));
  CHECK(!nl::client::attempt_allowed(0));
  CHECK(nl::client::attempt_allowed(1));
  CHECK(nl::client::attempt_allowed(nl::client::kMaxClientAttempts));
  CHECK(!nl::client::attempt_allowed(nl::client::kMaxClientAttempts + 1));
  // About two minutes of a realm without a valid local player, then the module gives up.
  static_assert(nl::client::kMaxClientAttempts * nl::client::kPollIntervalMs == 120000);
}

TEST_CASE("client module: the client realm is reached only raw and inside a protected call") {
  const auto text = module_source();
  // Server Lua can set metamethods on the client's _G: no field access through them, and the
  // temporary API is never published with SetField.
  CHECK(text.find("client->GetField(") == std::string::npos);
  CHECK(text.find("client->SetField(") == std::string::npos);
  CHECK(text.find("SetField(GarrysMod::Lua::INDEX_GLOBAL, \"__NATIVELOADER_CLIENT_API\")") == std::string::npos);
  const auto initialize = body(text, "LUA_FUNCTION_STATIC(InitializeClient)");
  REQUIRE(!initialize.empty());
  CHECK(initialize.find("GetField(") == std::string::npos);
  CHECK(initialize.find("SetField(") == std::string::npos);
  CHECK(initialize.find("raw_set(LUA, GarrysMod::Lua::SPECIAL_GLOB, kApi)") != std::string::npos);
  CHECK(initialize.find("RunStringEx(") != std::string::npos);
  CHECK(initialize.find("attempt_allowed(") != std::string::npos);
  // Poll touches the client realm only to push and protect-call the initializing step.
  const auto poll = body(text, "LUA_FUNCTION_STATIC(Poll)");
  REQUIRE(!poll.empty());
  CHECK(poll.find("client->PushCFunction(InitializeClient)") != std::string::npos);
  CHECK(poll.find("client->PCall(0, 0, 0)") != std::string::npos);
  CHECK(poll.find("RunStringEx(") == std::string::npos);
  CHECK(poll.find("gate.due(") != std::string::npos);
}

TEST_CASE("client module: the helper pins itself before handing out callbacks") {
  const auto text = module_source();
  const auto pin = text.find("GET_MODULE_HANDLE_EX_FLAG_PIN");
  const auto hook = text.find("hook(LUA, true);");
  REQUIRE(pin != std::string::npos);
  REQUIRE(hook != std::string::npos);
  CHECK(pin < hook);
}

TEST_CASE("client module: other verified packages never reach the menu realm or the prelude (ADR 0336)") {
  const auto text = module_source();
  const auto read = body(text, "LUA_FUNCTION_STATIC(MenuRead)");
  REQUIRE(!read.empty());
  CHECK(read.find("found->second.package != nl::client::kPackage") != std::string::npos);
  const auto run = body(text, "unsigned run_menu_scripts(ILuaBase* lua)");
  REQUIRE(!run.empty());
  CHECK(run.find("script.package != nl::client::kPackage") != std::string::npos);
  const auto prelude = body(text, "bool run_prelude(void* state) noexcept");
  REQUIRE(!prelude.empty());
  CHECK(prelude.find("script.package != nl::client::kPackage") != std::string::npos);
  // The client realm's bootstrap is told which packages joined.
  const auto initialize = body(text, "LUA_FUNCTION_STATIC(InitializeClient)");
  REQUIRE(!initialize.empty());
  CHECK(initialize.find("\"packages\"") != std::string::npos);
}

TEST_CASE("client module: menu scripts are the companion's own verified files, run once with a narrow API (R24)") {
  const auto text = module_source();
  CHECK(text.find("kMenuScripts = \"nativeloader/nativeloader/menu/\"") != std::string::npos);
  CHECK(text.find("kMenuReadable = \"nativeloader/\"") != std::string::npos);
  // The read callback answers only in the menu realm, only for the companion's catalog entries.
  const auto read = body(text, "LUA_FUNCTION_STATIC(MenuRead)");
  REQUIRE(!read.empty());
  CHECK(read.find("LUA != menu") != std::string::npos);
  CHECK(read.find("key.starts_with(kMenuReadable)") != std::string::npos);
  CHECK(read.find("catalog->scripts.find(key)") != std::string::npos);
  // Only direct children of the menu folder run, and the API is gone once they have.
  const auto run = body(text, "unsigned run_menu_scripts(ILuaBase* lua)");
  REQUIRE(!run.empty());
  CHECK(run.find("name.starts_with(kMenuScripts)") != std::string::npos);
  CHECK(run.find("name.find('/', kMenuScripts.size()) != std::string::npos") != std::string::npos);
  const auto ran = run.find("RunStringEx(");
  const auto cleared = run.rfind("lua->PushNil();");
  REQUIRE(ran != std::string::npos);
  REQUIRE(cleared != std::string::npos);
  CHECK(ran < cleared);
  CHECK(run.find("SetField(GarrysMod::Lua::INDEX_GLOBAL, kMenuApi)", cleared) != std::string::npos);
  // They run once, after the module is pinned and verified, never from the client realm's poll.
  const auto pin = text.find("GET_MODULE_HANDLE_EX_FLAG_PIN");
  const auto call = text.find("run_menu_scripts(LUA)");
  REQUIRE(call != std::string::npos);
  CHECK(pin < call);
  CHECK(body(text, "LUA_FUNCTION_STATIC(Poll)").find("run_menu_scripts") == std::string::npos);
}

TEST_CASE("client module: only the engine's own menu state takes the menu's part (R24 review)") {
  const auto text = module_source();
  // Any realm's Lua can set MENU_DLL; a server realm that passed for the menu would take over `menu` and, when it
  // closed, end the catalog for the session.
  const auto state = body(text, "bool is_menu_state(ILuaBase* lua)");
  REQUIRE(!state.empty());
  CHECK(state.find("GetLuaInterface(GarrysMod::Lua::State::MENU)") != std::string::npos);
  CHECK(state.find("== lua") != std::string::npos);
  const auto open = body(text, "GMOD_MODULE_OPEN()");
  REQUIRE(!open.empty());
  const auto check = open.find("!is_menu_state(LUA)) {");
  REQUIRE(check != std::string::npos);
  const auto leave = open.find("return 0;", check);
  REQUIRE(leave != std::string::npos);
  CHECK(leave < open.find("menu = LUA;"));
}

TEST_CASE("client module: a server realm gets only the clean-up of RTX a removed loader left (ADR 0206)") {
  const auto text = module_source();
  // Outside the engine's menu state, the module takes no menu part: in the engine's server state it only publishes
  // NativeLoaderLeftovers, raw, and returns.
  const auto open = body(text, "GMOD_MODULE_OPEN()");
  REQUIRE(!open.empty());
  const auto check = open.find("!is_menu_state(LUA)) {");
  const auto server = open.find("if (is_server_state(LUA)) expose_leftovers(LUA);");
  REQUIRE(check != std::string::npos);
  REQUIRE(server != std::string::npos);
  CHECK(check < server);
  CHECK(server < open.find("return 0;", check));
  const auto state = body(text, "bool is_server_state(ILuaBase* lua)");
  CHECK(state.find("GetLuaInterface(GarrysMod::Lua::State::SERVER)") != std::string::npos);
  const auto expose = body(text, "void expose_leftovers(ILuaBase* lua)");
  REQUIRE(!expose.empty());
  CHECK(expose.find("raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, \"NativeLoaderLeftovers\")") != std::string::npos);
  CHECK(expose.find("SetField(") == std::string::npos);
  // It acts only for that state, only for a Garry's Mod client of the module's own folder, with no path from Lua.
  const auto remove = body(text, "LUA_FUNCTION_STATIC(LeftoversRemove)");
  REQUIRE(!remove.empty());
  CHECK(remove.find("LUA != server") != std::string::npos);
  CHECK(remove.find("GetString(") == std::string::npos);
  CHECK(remove.find("remove_leftovers(*root, utc_stamp(), GetCurrentProcessId())") != std::string::npos);
  CHECK(remove.find("catch (const std::exception& error)") != std::string::npos);
  const auto check_fn = body(text, "LUA_FUNCTION_STATIC(LeftoversCheck)");
  CHECK(check_fn.find("LUA == server") != std::string::npos);
  const auto root = body(text, "std::optional<std::filesystem::path> client_root(std::string& why)");
  REQUIRE(!root.empty());
  CHECK(root.find("nl::client::kModule") != std::string::npos);
  // The process must be this folder's 64-bit game, in either of its layouts (nl/game.h, ADR 0308).
  CHECK(root.find("nl::game::layout_of_image(root, module_path(nullptr).wstring()) == nl::game::Layout::none") != std::string::npos);
  const auto close = body(text, "GMOD_MODULE_CLOSE()");
  CHECK(close.find("if (server == LUA) server = nullptr;") != std::string::npos);
}

TEST_CASE("client module: former RTX files are archived only in a verified RTX start, before its callbacks (ADR 0188)") {
  const auto text = module_source();
  const auto verified = text.find("catalog = std::move(snapshot);");
  const auto archive = text.find("status += archive_former_rtx(root, *journal);");
  const auto hook = text.find("hook(LUA, true);");
  REQUIRE(verified != std::string::npos);
  REQUIRE(archive != std::string::npos);
  REQUIRE(hook != std::string::npos);
  CHECK(verified < archive);
  CHECK(archive < hook);
  // Whatever the archive meets, the module goes on: it only adds to the status line.
  const auto helper = body(text, "std::string archive_former_rtx(");
  REQUIRE(!helper.empty());
  CHECK(helper.find("catch (const std::exception& error)") != std::string::npos);
}

TEST_CASE("client module: adopted former RTX files move only when the menu state closes without a client realm (ADR 0188)") {
  const auto text = module_source();
  const auto close = body(text, "GMOD_MODULE_CLOSE()");
  REQUIRE(!close.empty());
  CHECK(close.find("release_adopted_files();") != std::string::npos);
  const auto release = body(text, "void release_adopted_files() noexcept");
  REQUIRE(!release.empty());
  CHECK(release.find("GetLuaInterface(GarrysMod::Lua::State::CLIENT)") != std::string::npos);
  CHECK(release.find("verified_root.empty()") != std::string::npos);
  CHECK(release.find("another_game_running(verified_root)") != std::string::npos);
  CHECK(release.find("journal->pending") != std::string::npos);
  CHECK(release.find("catch (...)") != std::string::npos);
}

TEST_CASE("client module: the add-on list changes only the verified RTX item, from the menu realm (ADR 0189)") {
  const auto text = module_source();
  const auto list = body(text, "LUA_FUNCTION_STATIC(MenuAddonList)");
  REQUIRE(!list.empty());
  CHECK(list.find("LUA != menu") != std::string::npos);
  CHECK(list.find("GetString(") == std::string::npos);  // no id or path from Lua
  CHECK(list.find("add_to_addon_list(verified_root, rtx_item)") != std::string::npos);
  CHECK(list.find("remove_from_addon_list(verified_root, rtx_item)") != std::string::npos);
  CHECK(list.find("listed_by_us") != std::string::npos);  // only its own entry is taken out again
  CHECK(list.find("catch (const std::exception& error)") != std::string::npos);
  const auto item = body(text, "std::string workshop_item(const nl::journal::Generation& generation)");
  REQUIRE(!item.empty());
  CHECK(item.find("package.source != \"workshop\"") != std::string::npos);
  const auto run = body(text, "unsigned run_menu_scripts(ILuaBase* lua)");
  CHECK(run.find("lua->PushCFunction(MenuAddonList); lua->SetField(-2, \"rtx_addon_list\");") != std::string::npos);
}

TEST_CASE("client module: Steam's switch is read for the verified RTX item only, from the menu realm (ADR 0189)") {
  const auto text = module_source();
  const auto state = body(text, "LUA_FUNCTION_STATIC(MenuSteamState)");
  REQUIRE(!state.empty());
  CHECK(state.find("LUA != menu") != std::string::npos);
  CHECK(state.find("GetString(") == std::string::npos);  // no id from Lua
  CHECK(state.find("signed_in_steam_item(rtx_item)") != std::string::npos);
  CHECK(state.find("catch (...)") != std::string::npos);
  const auto run = body(text, "unsigned run_menu_scripts(ILuaBase* lua)");
  CHECK(run.find("lua->PushCFunction(MenuSteamState); lua->SetField(-2, \"rtx_steam_state\");") != std::string::npos);
}

TEST_CASE("client module: the client prelude runs the companion's verified prelude scripts, client realms only (ADR 0246)") {
  const auto text = module_source();
  const auto run = body(text, "bool run_prelude(void* state) noexcept");
  REQUIRE(!run.empty());
  // Only in a client realm of a verified start, only the catalog's prelude scripts, the marker raw-set while they run.
  CHECK(run.find("if (!catalog || !lua || !lua->IsClient()) return false;") != std::string::npos);
  CHECK(run.find("is_prelude_script(name)") != std::string::npos);
  CHECK(run.find("GetField(") == std::string::npos);
  CHECK(run.find("SetField(") == std::string::npos);
  const auto marked = run.find("raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, nl::client::prelude::kMarker)");
  const auto ran = run.find("RunStringEx(");
  const auto cleared = run.rfind("raw_set(lua, GarrysMod::Lua::SPECIAL_GLOB, nl::client::prelude::kMarker)");
  REQUIRE(marked != std::string::npos);
  REQUIRE(ran != std::string::npos);
  CHECK(marked < ran);
  CHECK(ran < cleared);
  CHECK(run.find("catch (...)") != std::string::npos);
  // The hook goes in once the start is verified and the module pinned, from the engine's own menu state.
  const auto install = body(text, "std::string install_prelude()");
  REQUIRE(!install.empty());
  CHECK(install.find("GetLuaInterface(GarrysMod::Lua::State::MENU)") != std::string::npos);
  CHECK(install.find("GetModuleHandleW(L\"lua_shared.dll\")") != std::string::npos);
  // Only once client.dll is seen to start a realm through the hooked slot in this build.
  const auto confirmed = install.find("confirm_engine_call(GetModuleHandleW(L\"client.dll\"))");
  REQUIRE(confirmed != std::string::npos);
  CHECK(confirmed < install.find("prelude::install("));
  CHECK(install.find("if (why.empty())") != std::string::npos);
  const auto open = body(text, "GMOD_MODULE_OPEN()");
  const auto verified = open.find("catalog = std::move(snapshot);");
  const auto pin = open.find("GET_MODULE_HANDLE_EX_FLAG_PIN");
  const auto call = open.find("install_prelude()");
  REQUIRE(call != std::string::npos);
  CHECK(verified < call);
  CHECK(pin < call);
  CHECK(body(text, "LUA_FUNCTION_STATIC(Poll)").find("prelude") == std::string::npos);
}
