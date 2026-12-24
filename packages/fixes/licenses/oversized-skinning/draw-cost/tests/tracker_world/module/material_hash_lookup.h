// Stand-in: the ownership index the tracker feeds (the real one is not what these tests are about).
#pragma once
#include <cstdint>
#include <map>
#include <string>
#include <vector>

class MaterialHashLookup {
    std::map<std::string, std::map<std::uintptr_t, std::uint64_t>> seen;
    std::uint64_t revision = 1;

public:
    void Observe(const std::string& name, std::uintptr_t texture, std::uint64_t hash) { seen[name][texture] = hash; ++revision; }
    void RemoveMaterial(const std::string& name) { seen.erase(name); ++revision; }
    void Clear() { seen.clear(); ++revision; }
    std::uint64_t HashFor(const std::string& name, std::uintptr_t texture) const {
        const auto at = seen.find(name);
        if (at == seen.end()) return 0;
        const auto known = at->second.find(texture);
        return known == at->second.end() ? 0 : known->second;
    }
    std::vector<std::string> Find(std::uint64_t) const { return {}; }
    std::uint64_t Revision() const { return revision; }
    std::size_t MaterialCount() const { return seen.size(); }
    std::size_t HashCount() const { return 0; }
    std::size_t VariantCount() const { return 0; }
};
