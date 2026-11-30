#include "../source/bind_console_controls.h"
#include <cassert>
#include <cstdio>
#include <map>
#include <memory>
#include <vector>
#include <string>

namespace {
constexpr int Archive = 1 << 7;
struct Variable {
    std::string name;
    bool value;
    int flags;
    bool GetBool() const { return value; }
    bool IsFlagSet(int flag) const { return (flags & flag) != 0; }
    void RemoveFlags(int flag) { flags &= ~flag; }
};
struct Command { std::string name; void (*run)(); };
struct Registry {
    using Callback = void (*)(const char*);
    std::map<std::string, Variable*> vars;
    std::map<std::string, Command*> commands;
    Callback listener = nullptr;
    bool publishVars = true;
    unsigned installs = 0, removals = 0, varRegistrations = 0, commandRegistrations = 0;
    Variable* FindVar(const char* name) const {
        auto it = vars.find(name);
        return it == vars.end() ? nullptr : it->second;
    }
    Command* FindCommand(const char* name) const {
        auto it = commands.find(name);
        return it == commands.end() ? nullptr : it->second;
    }
    void* FindCommandBase(const char* name) const {
        if (auto* var = FindVar(name)) return var;
        return FindCommand(name);
    }
    void RegisterConCommand(Variable* var) {
        assert(!FindCommandBase(var->name.c_str()));
        if (!publishVars) return;
        vars.emplace(var->name, var);
        ++varRegistrations;
    }
    void RegisterConCommand(Command* cmd) {
        assert(!FindCommandBase(cmd->name.c_str()));
        commands.emplace(cmd->name, cmd);
        ++commandRegistrations;
    }
    void UnregisterConCommand(Command* cmd) {
        assert(FindCommand(cmd->name.c_str()) == cmd);
        commands.erase(cmd->name);
    }
    void InstallGlobalChangeCallback(Callback fn) { assert(!listener); listener = fn; ++installs; }
    void RemoveGlobalChangeCallback(Callback fn) { assert(listener == fn); listener = nullptr; ++removals; }
    void Set(const char* name, bool value) {
        auto* var = FindVar(name);
        assert(var);
        var->value = value;
        if (listener) listener(name);
    }
    void RunStats() const { assert(FindCommand(BindConsole::Stats)); FindCommand(BindConsole::Stats)->run(); }
};
struct Factory {
    Registry& console;
    bool autoPublish;
    std::vector<std::unique_ptr<Variable>> managed;
    Variable* CreateConVar(const char* name, const char* initial, const char*, int flags) {
        assert(flags == 0 && !console.FindCommandBase(name));
        managed.push_back(std::make_unique<Variable>(Variable{name, std::strcmp(initial, "1") == 0, flags}));
        auto* result = managed.back().get();
        if (autoPublish) console.RegisterConCommand(result);
        return result;
    }
    void DestroyManaged() {
        for (const auto& var : managed) console.vars.erase(var->name);
        managed.clear();
    }
};

bool cacheEnabled, checkEnabled, printedCache, printedCheck;
unsigned updates;
BindConsole::Controls<Registry, Command> controls(
    [](bool value) { cacheEnabled = value; ++updates; }, [](bool value) { checkEnabled = value; ++updates; });
void OnChange(const char* name) { controls.Changed(name); }
void Print() { printedCache = cacheEnabled; printedCheck = checkEnabled; }

void Lifecycle(bool autoPublish) {
    Registry console;
    Factory factory{console, autoPublish, {}};
    Command stats{BindConsole::Stats, Print};
    const auto open = [&] {
        const auto status = controls.Open(console, &factory, stats, OnChange, 0, Archive);
        assert(status.cache && status.check && status.stats);
    };
    open();
    assert(cacheEnabled && !checkEnabled && factory.managed.size() == 2 && console.varRegistrations == 2);
    open();
    assert(console.installs == 1 && console.commandRegistrations == 1 && console.varRegistrations == 2);
    console.Set(BindConsole::Check, true);
    console.Set(BindConsole::Cache, false);
    console.RunStats();
    assert(!printedCache && printedCheck);
    auto* originalCheck = console.FindVar(BindConsole::Check);
    assert(originalCheck->GetBool() && !originalCheck->IsFlagSet(Archive));

    const auto before = updates;
    console.listener("unrelated");
    assert(updates == before);
    controls.Close(OnChange);
    controls.Close(OnChange);
    assert(console.removals == 1 && !console.listener && !console.FindCommand(BindConsole::Stats));
    assert(cacheEnabled && !checkEnabled && console.FindVar(BindConsole::Check) == originalCheck);
    console.Set(BindConsole::Check, false);
    assert(updates == before + 2); // just the close, no stale listener
    console.Set(BindConsole::Check, true);
    open();
    console.RunStats();
    assert(!printedCache && printedCheck && factory.managed.size() == 2);
    assert(console.installs == 2 && console.commandRegistrations == 2);

    factory.DestroyManaged(); // GMod tears down the old realm before the module closes
    controls.Close(OnChange);
    open();
    console.RunStats();
    assert(printedCache && !printedCheck && console.varRegistrations == 4);
    controls.Close(OnChange);
    factory.DestroyManaged();
}

void ExistingNamesAndPartialRegistration() {
    Registry console;
    Factory factory{console, true, {}};
    Variable existing{BindConsole::Cache, false, Archive | 8};
    console.RegisterConCommand(&existing);
    Command collision{BindConsole::Check, Print}, foreignStats{BindConsole::Stats, Print}, stats{BindConsole::Stats, Print};
    console.RegisterConCommand(&collision);
    console.RegisterConCommand(&foreignStats);
    auto status = controls.Open(console, &factory, stats, OnChange, 0, Archive);
    assert(status.cache && !status.check && !status.stats && !cacheEnabled && !checkEnabled);
    assert(existing.flags == 8 && factory.managed.empty());
    controls.Close(OnChange);
    assert(console.FindVar(BindConsole::Cache) == &existing && console.FindCommand(BindConsole::Stats) == &foreignStats);
    console.UnregisterConCommand(&foreignStats);
    console.UnregisterConCommand(&collision);
    status = controls.Open(console, static_cast<Factory*>(nullptr), stats, OnChange, 0, Archive);
    assert(status.cache && !status.check && status.stats);
    controls.Close(OnChange);

    // A non-null factory result invisible to the console cannot drive a switch.
    console.publishVars = false;
    status = controls.Open(console, &factory, stats, OnChange, 0, Archive);
    assert(factory.managed.size() == 1 && !console.FindVar(BindConsole::Check));
    assert(status.cache && !status.check && status.stats);
    controls.Close(OnChange);
}
}

int main() {
    Lifecycle(true);
    Lifecycle(false);
    ExistingNamesAndPartialRegistration();
    std::puts("PASS bind console controls");
}
