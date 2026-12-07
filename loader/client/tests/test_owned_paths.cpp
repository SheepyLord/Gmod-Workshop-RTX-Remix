#include "owned_paths.h"
#include "nl_test.h"

TEST_CASE("owned paths: package files use each GMod search path without hiding unrelated add-ons") {
  nl::journal::Generation generation;
  auto add = [&](std::string path, std::string owner) {
    nl::journal::File file;
    file.path = std::move(path);
    file.package = std::move(owner);
    generation.files.push_back(std::move(file));
  };
  add("garrysmod/addons/nativeloader/lua/autorun/client/menu.lua", "gmod-rtx-remix");
  add("garrysmod/lua/bin/gmsv_nlrtxclient_win64.dll", "gmod-rtx-remix");
  add("garrysmod/addons/map_rtx/lua/autorun/client/map.lua", "other-rtx");
  add("garrysmod/addons/ordinary/lua/autorun/client/ordinary.lua", "other-addon");
  nl::journal::Package package;
  package.id = "gmod-rtx-remix";
  package.payload = "native-loader/packages/gmod-rtx-remix/v1";
  generation.packages.push_back(std::move(package));
  nl::journal::Package workshop;
  workshop.id = "other-rtx";
  workshop.source = "workshop";
  workshop.location = "workshop/content/4000/987654321/other-rtx.gma";
  generation.packages.push_back(std::move(workshop));
  nl::journal::Package unrelated_workshop;
  unrelated_workshop.id = "ordinary";
  unrelated_workshop.source = "workshop";
  unrelated_workshop.location = "workshop/content/4000/1153306104/dlib.gma";
  generation.packages.push_back(std::move(unrelated_workshop));

  const nl::client::OwnedPaths paths(generation, {"other-rtx"});
  CHECK(paths.hidden("addons\\NATIVELOADER\\lua/autorun/client/menu.lua", "GAME"));
  CHECK(paths.hidden("autorun/client/menu.lua", "LUA"));
  CHECK(paths.hidden("autorun/client/map.lua", "LUA"));
  CHECK(!paths.hidden("autorun/client/ordinary.lua", "LUA"));
  CHECK(paths.hidden("addons/nativeloader", "GAME"));
  CHECK(paths.hidden("addons/nativeloader/*", "GAME"));
  CHECK(paths.hidden("lua/bin/gmsv_nlrtxclient_win64.dll", "GAME"));
  CHECK(paths.hidden("bin/gmsv_nlrtxclient_win64.dll", "LUA"));
  CHECK(paths.hidden("garrysmod/addons/map_rtx/lua/autorun/client/map.lua", "BASE_PATH"));
  CHECK(paths.hidden("addons/map_rtx", "GAME"));
  CHECK(paths.hidden("native-loader/packages/gmod-rtx-remix/v1/runtime/d3d9.dll", "BASE_PATH"));
  CHECK(paths.hidden("native-loader/status.json", "DATA"));
  CHECK(paths.hidden("native-loader/rtx-session.txt", "DATA"));
  CHECK(paths.owns_workshop_item("3829070317"));
  CHECK(paths.owns_workshop_item("987654321"));
  CHECK(!paths.owns_workshop_item("1153306104"));
  CHECK(!paths.owns_workshop_item("987654321garbage"));
  CHECK(!paths.hidden("addons/ordinary/lua/autorun/client/ordinary.lua", "GAME"));
  CHECK(!paths.hidden("addons/*", "GAME"));
  CHECK(!paths.hidden("lua/includes/init.lua", "GAME"));
  CHECK(paths.hidden("addons/nativeloader/../ordinary", "GAME"));
  CHECK(paths.hidden("C:/outside", "GAME"));
  // ADR 0370: another search path is a part of the game's. Its files are there for a server's Lua (a mounted game's
  // models, an add-on's by its title, downloads), the package's are not, and no package's native/ folder is.
  CHECK(!paths.hidden("models/props/cs_office/chair_office.mdl", "cstrike"));
  CHECK(!paths.hidden("models/*", "Some Workshop Addon"));
  CHECK(!paths.hidden("sound/server/intro.mp3", "DOWNLOAD"));
  CHECK(!paths.hidden("maps/*.bsp", "WORKSHOP"));
  CHECK(!paths.hidden("materials/maps/cubemap.vtf", "BSP"));
  CHECK(paths.hidden("addons/nativeloader/lua/autorun/client/menu.lua", "THIRDPARTY"));
  CHECK(paths.hidden("lua/bin/gmsv_nlrtxclient_win64.dll", "WORKSHOP"));
  CHECK(paths.hidden("C:/outside", "WORKSHOP"));
  CHECK(paths.hidden("native/manifest.json", "GAME"));
  CHECK(paths.hidden("native/manifest.json", "WORKSHOP"));
  CHECK(paths.hidden("NATIVE", "Some Workshop Addon"));
  CHECK(paths.hidden("native/*", "GAME"));
  CHECK(!paths.hidden("natives/readme.txt", "GAME"));
  CHECK(!paths.hidden("native/manifest.json", "DATA"));
}
