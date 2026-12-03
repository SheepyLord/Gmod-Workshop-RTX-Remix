# menu_choices_harness.lua

Run with LuaJIT and the path to the loader's menu_choices.lua. Exercises the bounded release
cookie, the process token and a missing menu panel. Prints PASS on success and exits nonzero
on assertion failure. Uses in-memory fixtures.

The harness also checks that reading menu capability state detects the ReviewUpdate method without invoking it.
