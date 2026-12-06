# Stock Lua digest boundary tests

Checks the field and PoC digest columns, a known changed stock file, and
negative cases for unsupported builds, injected root files, traversal, case
changes, modified bytes and oversized source. The generator's `--check` mode
separately compares every generated digest with the existing game copies.
