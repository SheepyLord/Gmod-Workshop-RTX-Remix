#include "server_keys.h"
#include "nl_test.h"
#include <string>
#include <unordered_set>

namespace keys = nl::client::server_keys;

TEST_CASE("server keys: the key and mouse enums a server's Lua names (ADR 0368)") {
  std::unordered_set<std::string> names;
  keys::collect("hook.Add('PlayerButtonDown', 'voice', function(ply, b) if b == KEY_P then end end)\n"
                "if input.IsKeyDown(KEY_F3) or input.IsMouseDown(MOUSE_4) then end\n"
                "local t = {KEY_LSHIFT, KEY_PAD_1}",
                names);
  CHECK(names.size() == 5);
  CHECK(names.contains("KEY_P"));
  CHECK(names.contains("KEY_F3"));
  CHECK(names.contains("MOUSE_4"));
  CHECK(names.contains("KEY_LSHIFT"));
  CHECK(names.contains("KEY_PAD_1"));
}

TEST_CASE("server keys: only whole upper-case tokens, never the enums' bounds") {
  std::unordered_set<std::string> names;
  keys::collect("MY_KEY_P = 1; KEY_Pressed = 2; local KEY_ = 3; x = KEY_NONE + KEY_COUNT + KEY_FIRST + KEY_LAST\n"
                "y = MOUSE_FIRST + MOUSE_LAST + MOUSE_COUNT; z = 'KEY_E'; w = vkey_q; v = KEY_Q2",
                names);
  CHECK(names.size() == 2);
  CHECK(names.contains("KEY_E"));
  CHECK(names.contains("KEY_Q2"));
}

TEST_CASE("server keys: the set stops growing at its limit") {
  std::unordered_set<std::string> names;
  keys::collect("KEY_A KEY_B KEY_C KEY_D", names, 2);
  CHECK(names.size() == 2);
  keys::collect("KEY_E", names, 2);
  CHECK(names.size() == 2);
  keys::collect("KEY_A", names, 3);
  CHECK(names.size() == 2);
  keys::collect("", names);
  CHECK(names.size() == 2);
}
