// GPL-2.0, like the rest of the RTX fixes. The security review of 2026-12-21 (the native loader's ADR 0454): reading a
// material can run Lua. Its first use after a load starts its proxies, and matproxy.Add makes those Lua functions. What
// such a function asks of the texture tracker comes in on the same thread, through the tracker's recursive mutex.
// While a hook or a scan goes over the tracker's cache, a request that would take the cache, or a material's part of it,
// away therefore waits until the outermost walk ends. The tracker's mutex guards this class. No SDK:
// tests/cache_walks_test.cpp compiles this file alone.
#pragma once

#include <string>
#include <utility>
#include <vector>

class CacheWalks {
public:
    struct Requests {
        bool clear = false;                  // the whole cache; the materials below are then gone with it
        std::vector<std::string> materials;  // each once, in the order they were asked for
    };

    void Begin() { ++m_running; }

    // Ends a walk. True when it was the outermost one and something waits: Take it and do it.
    bool End() { return --m_running == 0 && (m_waiting.clear || !m_waiting.materials.empty()); }
    Requests Take() { return std::exchange(m_waiting, Requests()); }

    // Whether a request has to wait. It is kept if so; otherwise the caller does it now.
    bool ClearWaits() {
        if (m_running == 0) return false;
        m_waiting.materials.clear();
        m_waiting.clear = true;
        return true;
    }
    bool MaterialWaits(const std::string& name) {
        if (m_running == 0) return false;
        if (!m_waiting.clear) {
            for (const auto& waiting : m_waiting.materials)
                if (waiting == name) return true;
            m_waiting.materials.push_back(name);
        }
        return true;
    }

private:
    int m_running = 0;
    Requests m_waiting;
};
