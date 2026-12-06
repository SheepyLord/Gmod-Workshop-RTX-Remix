#include "stock_lua.h"
#include "nl_test.h"
#include <string>

namespace stock = nl::client::stock_lua;

TEST_CASE("stock Lua: only pinned bytes of a checked build receive the early exception") {
  CHECK(stock::path_count() == 276);
  const auto field_init = stock::expected_sha256(stock::Build::field_main, "lua/includes/init.lua");
  CHECK(field_init.has_value());
  CHECK(field_init == "04a0d82fa01f39c7470ae266aabfd1b38fce6ee9abbe01e93d2b70bf561ed276");
  const auto old_panel = stock::expected_sha256(stock::Build::poc_x64, "lua/vgui/dpanel.lua");
  const auto new_panel = stock::expected_sha256(stock::Build::field_main, "lua/vgui/dpanel.lua");
  CHECK(old_panel.has_value());
  CHECK(new_panel.has_value());
  CHECK(old_panel != new_panel);
  CHECK(!stock::expected_sha256(stock::Build::none, "lua/includes/init.lua"));
  CHECK(!stock::expected_sha256(stock::Build::field_main, "lua/includes/modules/nl_root_view_probe.lua"));
  CHECK(!stock::expected_sha256(stock::Build::field_main, "lua/includes/../includes/init.lua"));
  CHECK(!stock::expected_sha256(stock::Build::field_main, "LUA/includes/init.lua"));
  CHECK(!stock::matches(stock::Build::field_main, "lua/includes/init.lua", "changed server bytes"));
  CHECK(!stock::matches(stock::Build::field_main, "lua/includes/init.lua", std::string((2U << 20) + 1, 'x')));
}
