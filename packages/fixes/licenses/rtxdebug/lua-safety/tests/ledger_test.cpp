// The list of what the module changed (source/ledger.h, the native loader's ADR 0454): Lua may come back into the module
// while an entry is applied, listed or restored, and change the list. Builds alone:
//   cl /EHsc /std:c++17 /W4 /WX /UNDEBUG tests/ledger_test.cpp
#include "../source/ledger.h"

#include <functional>
#include <iostream>
#include <string>

namespace {

int g_failures = 0;
void Expect(bool condition, const char* what) {
    if (condition) return;
    std::cout << "FAIL: " << what << "\n";
    ++g_failures;
}

struct Entry {
    std::string key, value, restore;
};
RTXDebug::Ledger<Entry> g_ledger;

// The module's own way of setting and restoring, over an apply() that runs `lua` first.
void Set(const std::string& key, const std::string& value, const std::function<void()>& lua = {}) {
    if (lua) lua();
    const auto existing = g_ledger.Find(key);
    g_ledger.Put({key, value, existing ? existing->restore : "baseline"});
}
bool Restore(const std::string& key, const std::function<void()>& lua = {}) {
    const auto entry = g_ledger.Find(key);
    if (!entry) return false;
    if (lua) lua();
    g_ledger.Forget(entry->key);
    return entry->restore == "baseline";
}

} // namespace

int main() {
    Expect(!g_ledger.Find("a") && g_ledger.Size() == 0, "an empty ledger");
    Set("a", "1");
    Set("a", "2", [] { for (int i = 0; i < 100; ++i) Set("inside" + std::to_string(i), "x"); });
    Expect(g_ledger.Find("a")->value == "2" && g_ledger.Size() == 101, "an entry set while the list grew");
    Expect(Restore("a", [] { for (int i = 0; i < 99; ++i) Restore("inside" + std::to_string(i)); }), "a restore");
    Expect(!g_ledger.Find("a") && g_ledger.Find("inside99") && g_ledger.Size() == 1, "only the restored entries went");
    Expect(!Restore("a"), "an entry that is gone");
    Set("b", "1");
    Set("c", "1");
    std::string order;
    for (const Entry& entry : g_ledger.TakeNewestFirst()) {
        order += entry.key + ' ';
        Set("late", "x");  // what is changed meanwhile is a new entry, not lost and not undone twice
    }
    Expect(order == "c b inside99 ", "undone newest first");
    Expect(g_ledger.Size() == 1 && g_ledger.Find("late"), "what came in meanwhile stays recorded");
    for (const Entry& entry : g_ledger.All()) {
        g_ledger.Clear();
        Expect(entry.key == "late", "a listing is a copy");
    }
    Expect(g_ledger.Size() == 0, "cleared");
    if (g_failures) return 1;
    std::cout << "Ledger tests passed\n";
    return 0;
}
