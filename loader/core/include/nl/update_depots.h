#pragma once
#include "nl/fs.h"
namespace nl::update {
// Throws for a claimed bootstrap/symbol, an incomplete install, or unrecognised depot data.
void check_depot(std::string_view bytes, std::uint64_t depot, std::uint64_t manifest);
fs::Path steam_client_root();
void check_steam_ownership(const fs::Path& game_root, const fs::Path& steam_root);
}  // namespace nl::update
