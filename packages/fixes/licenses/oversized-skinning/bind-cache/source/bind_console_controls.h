#pragma once

#include <atomic>
#include <cstring>

namespace BindConsole {
constexpr char Cache[] = "rtx_texture_bind_cache";
constexpr char Check[] = "rtx_texture_bind_cache_check";
constexpr char Stats[] = "rtx_texture_bind_cache_stats";

// Registration and notification happen through the engine. The render hooks
// only read the two atomics updated by the setters.
template<class Registry, class Command>
class Controls {
public:
    using Set = void (*)(bool);
    struct Status { bool cache, check, stats; };

    Controls(Set cache, Set check) : setCache(cache), setCheck(check) {}
    Controls(const Controls&) = delete;
    Controls& operator=(const Controls&) = delete;

    template<class Factory, class Callback>
    Status Open(Registry& console, Factory* factory, Command& stats, Callback changed,
                int flags, int archiveFlag) {
        if (registry.load() != &console) {
            Close(changed);
            registry.store(&console);
            console.InstallGlobalChangeCallback(changed);
        }

        const auto ensure = [&](const char* name, const char* initial, const char* help) {
            auto* live = console.FindVar(name);
            if (!live && factory && !console.FindCommandBase(name)) {
                auto* created = factory->CreateConVar(name, initial, help, flags);
                live = console.FindVar(name);
                // GMod normally publishes the variable itself. Register a
                // returned, as-yet unpublished object once, then verify it.
                if (!live && created && !console.FindCommandBase(name)) {
                    console.RegisterConCommand(created);
                    live = console.FindVar(name);
                }
            }
            if (live && live->IsFlagSet(archiveFlag)) live->RemoveFlags(archiveFlag);
            return live;
        };
        auto* cache = ensure(Cache, "1", "Cache material and verified texture bind decisions");
        auto* check = ensure(Check, "0", "Compare cached and fresh decisions on every bind");
        setCache(cache ? cache->GetBool() : true);
        setCheck(check ? check->GetBool() : false);

        if (!console.FindCommandBase(Stats)) console.RegisterConCommand(&stats);
        statsCommand = console.FindCommand(Stats) == &stats ? &stats : nullptr;
        return {cache != nullptr, check != nullptr, statsCommand != nullptr};
    }

    // Only called for a live notification. Read the published ConVar by name
    // so no pointer into the Lua state's managed variables survives teardown.
    void Changed(const char* name) const {
        if (!name) return;
        const bool cacheChanged = _stricmp(name, Cache) == 0;
        if (!cacheChanged && _stricmp(name, Check) != 0) return;
        if (auto* console = registry.load()) {
            if (auto* var = console->FindVar(cacheChanged ? Cache : Check))
                (cacheChanged ? setCache : setCheck)(var->GetBool());
        }
    }

    template<class Callback>
    void Close(Callback changed) {
        auto* console = registry.exchange(nullptr);
        if (!console) return;
        console->RemoveGlobalChangeCallback(changed);
        if (statsCommand && console->FindCommand(Stats) == statsCommand)
            console->UnregisterConCommand(statsCommand);
        statsCommand = nullptr;
        setCache(true);
        setCheck(false);
    }

private:
    Set setCache, setCheck;
    std::atomic<Registry*> registry{nullptr};
    Command* statsCommand = nullptr;
};
} // namespace BindConsole
