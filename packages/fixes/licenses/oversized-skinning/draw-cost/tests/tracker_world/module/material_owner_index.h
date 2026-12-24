// Stand-in: hash -> the materials seen with it.
#pragma once
#include <cstdint>
#include <string>
#include <unordered_map>
#include <unordered_set>

using MaterialOwnerIndex = std::unordered_map<std::uint64_t, std::unordered_set<std::string>>;

inline std::size_t RemoveMaterialOwner(MaterialOwnerIndex& index, const std::string& material) {
    std::size_t removed = 0;
    for (auto at = index.begin(); at != index.end();) {
        removed += at->second.erase(material);
        at = at->second.empty() ? index.erase(at) : std::next(at);
    }
    return removed;
}
