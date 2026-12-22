#pragma once

#include <algorithm>
#include <cstddef>
#include <optional>
#include <string_view>
#include <utility>
#include <vector>

namespace RTXDebug {

// What this module changed for the session, each with what puts it back. Lua can come back into the module while one of
// its functions runs: RemixConfig is Lua, a console variable's change calls Lua's callbacks, and pushing a string or a
// table can take a step of the garbage collector, whose finalizers are Lua. That Lua may set and restore values itself.
// So the ledger only hands out copies: a function holds nothing of it across such a call, and asks again afterwards
// (the native loader's ADR 0454). Entry has a std::string `key`. No SDK: tests/ledger_test.cpp compiles it alone.
template <class Entry>
class Ledger {
public:
    std::optional<Entry> Find(std::string_view key) const {
        for (const Entry& entry : m_entries)
            if (entry.key == key) return entry;
        return std::nullopt;
    }
    std::vector<Entry> All() const { return m_entries; }
    std::size_t Size() const { return m_entries.size(); }

    // Replaces the entry of the same key, or adds this one as the newest.
    void Put(Entry entry) {
        for (Entry& existing : m_entries) {
            if (existing.key != entry.key) continue;
            existing = std::move(entry);
            return;
        }
        m_entries.push_back(std::move(entry));
    }
    void Forget(std::string_view key) {
        m_entries.erase(std::remove_if(m_entries.begin(), m_entries.end(),
            [key](const Entry& entry) { return entry.key == key; }), m_entries.end());
    }
    // Takes every entry out, the newest first, to undo them. What Lua changes meanwhile is entered as new.
    std::vector<Entry> TakeNewestFirst() {
        std::vector<Entry> entries = std::exchange(m_entries, {});
        std::reverse(entries.begin(), entries.end());
        return entries;
    }
    void Clear() { m_entries.clear(); }

private:
    std::vector<Entry> m_entries;
};

} // namespace RTXDebug
