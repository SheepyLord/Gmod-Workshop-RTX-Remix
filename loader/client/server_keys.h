#pragma once
#include <cstddef>
#include <string>
#include <string_view>
#include <unordered_set>

namespace nl::client::server_keys {
// ADR 0368: the names of GMod's key and mouse-button enums (KEY_P, MOUSE_4) that a server's client Lua names, as
// whole upper-case tokens. KEY_NONE, KEY_FIRST, KEY_LAST, KEY_COUNT and their MOUSE_ forms are not keys and are left
// out. `names` grows to at most `limit` entries; what a source adds beyond that is dropped.
void collect(std::string_view source, std::unordered_set<std::string>& names, std::size_t limit = 1024);
}
