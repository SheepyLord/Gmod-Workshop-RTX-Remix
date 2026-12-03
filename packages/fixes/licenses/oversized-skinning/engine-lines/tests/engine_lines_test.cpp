// SPDX-License-Identifier: GPL-2.0-only
#include "../source/engine_line_policy.h"
#include "../source/game_root_policy.h"
#include "test_culling.h"
#include "test_studio_model.h"

#include <algorithm>
#include <array>
#include <cassert>
#include <cstdio>

namespace {
void TestEngineLine() {
    using namespace EngineLine;
    constexpr auto x = FromCvar("VEngineCvar007");
    constexpr auto classic = FromCvar("VEngineCvar004");
    static_assert(x == Line::X && classic == Line::Classic);
    static_assert(FromCvar("VEngineCvar006") == Line::Unknown);
    static_assert(FromCvar("VEngineCvar0040") == Line::Unknown);
    static_assert(SelectFor<x>(151, 147) == 151 && SelectFor<classic>(151, 147) == 147);

    constexpr auto isCode = [](unsigned address) {
        return (address >= 16 && address < 32) || address == 64; // 64 is code in another allocation.
    };
    constexpr unsigned separated[] = {16, 31, 32, 17};
    static_assert(CountCodePointers(separated, 4, isCode) == 2);
    static_assert(CountCodePointers(separated, 0, isCode) == 0);
    for (const std::size_t expected : {147u, 151u}) {
        std::array<unsigned, 152> slots{};
        std::fill_n(slots.begin(), expected, 24);
        const auto allowThreading = expected == 147 ? 118u : 122u;
        slots[allowThreading] = 64;
        assert(CountCodePointers(slots.data(), expected + 1, isCode) == expected);
        slots[allowThreading] = 65; // A non-executable replacement still ends the apparent table.
        assert(CountCodePointers(slots.data(), expected + 1, isCode) == allowThreading);
        slots[allowThreading] = 64;
        slots[expected] = 20;
        assert(CountCodePointers(slots.data(), expected + 1, isCode) == expected + 1);
        slots[expected - 1] = 0;
        assert(CountCodePointers(slots.data(), expected + 1, isCode) == expected - 1);
    }
}

void TestRoot() {
    namespace fs = std::filesystem;
    using GameRoot::FromModulePath;
    const auto base = fs::current_path().root_path();
    const auto root = base / L"Game installs" / L"Remix-\u2605";
    for (const auto name : {L"gmcl_RTXFixesBinary_win64.dll", L"gmcl_RTXFixesBinaryMain_win64.DLL"}) {
        const auto relative = fs::path(L"GarrysMOD") / L"Lua" / L"BIN" / name;
        assert(FromModulePath(root / relative) == root);
        assert(FromModulePath(base / relative) == base);
        assert(!FromModulePath(relative));
        assert(!FromModulePath(root / L"bin" / L"win64" / name));
        assert(!FromModulePath(root / L"garrysmod" / L"lua-old" / L"bin" / name));
        assert(!FromModulePath(root / L".." / relative));
        assert(!FromModulePath(root / relative / L""));
    }
    assert(FromModulePath(root / L"garrysmod/LUA\\bin/Test.DlL") == root);
    assert(!FromModulePath(root / L"garrysmod/lua/bin/.dll"));
    assert(!FromModulePath(root / L"garrysmod/lua/bin/other.exe"));
    assert(!FromModulePath(root / L"gmod_win64.exe"));
    assert(!FromModulePath({}));
}
} // namespace

int main() {
    TestEngineLine();
    TestRoot();
    TestCulling();
    TestStudioModel();
    std::puts("PASS engine lines: SDK selection, module root, vtable count, grouped patches and studio/model sites");
}
