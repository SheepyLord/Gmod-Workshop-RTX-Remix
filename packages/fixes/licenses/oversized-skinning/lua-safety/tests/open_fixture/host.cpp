// SPDX-License-Identifier: GPL-2.0-only
// A separate process per open. Only our three fixture DLLs and the client under test are present.
#include <Windows.h>
#include <GarrysMod/Lua/Interface.h>
#include <array>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace {
#ifdef NL_TEST_HOOKS
bool optionalOpen = false;
[[noreturn]] void Accepted() { std::puts("ACCEPT"); std::fflush(stdout); ExitProcess(0); }
#endif
[[noreturn]] void UnexpectedCall() { ExitProcess(24); }
[[noreturn]] void ObserveError(void*, const char* reason) {
#ifdef NL_TEST_HOOKS
    if (optionalOpen) std::puts(reason); else
#endif
    std::printf("ERROR %s\n", reason);
    std::fflush(stdout);
    ExitProcess(0);
}
template<typename Fn>
Fn Export(HMODULE module, const char* name) {
    const auto address = module ? GetProcAddress(module, name) : nullptr;
    if (!address) {
        std::fprintf(stderr, "Missing test export %s (%lu)\n", name, GetLastError());
        ExitProcess(25);
    }
    // FARPROC is untyped. Copy its representation into the declared Windows x64 ABI.
    Fn function;
    static_assert(sizeof(function) == sizeof(address));
    std::memcpy(&function, &address, sizeof(function));
    return function;
}
}

#ifdef NL_TEST_HOOKS
#include "optional_behavior.h"
#endif

int main(int argc, char** argv) {
    if ((argc != 5 && argc != 6) || !SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_APPLICATION_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32))
        return 26;
#ifdef NL_TEST_HOOKS
    optionalOpen = argc == 6;
    if (optionalOpen && (std::strcmp(argv[4], "lifetime") == 0 || std::strcmp(argv[4], "flag") == 0 || std::strcmp(argv[4], "neighbor") == 0 || std::strcmp(argv[4], "privacy") == 0 ||
        std::strcmp(argv[4], "restore") == 0 || std::strcmp(argv[4], "owner") == 0 || std::strcmp(argv[4], "surface") == 0 || std::strcmp(argv[4], "reenter") == 0 ||
        std::strcmp(argv[4], "repeat") == 0 || std::strcmp(argv[4], "cleanup") == 0)) {
        try { return behavior::run(argv); }
        catch (const std::exception& e) { std::fprintf(stderr, "%s\n",e.what()); return 47; }
    }
#endif
    const auto cvar = LoadLibraryW(L"vstdlib.dll");
    const auto material = LoadLibraryW(L"materialsystem.dll");
    if (!LoadLibraryW(L"tier0.dll") || !material || !cvar) return 27;
    Export<void(*)(const char*)>(cvar, "SetCvarVersion")(argv[2]);
    const unsigned length = static_cast<unsigned>(std::strtoul(argv[3], nullptr, 10));
    const unsigned allowSlot = std::strcmp(argv[2], "VEngineCvar004") == 0 ? 118 : 122;
    const void* replacement = nullptr;
    const int readOnly = 42;
    std::array<const void*, 154> copiedTable{};
    if ((std::strcmp(argv[4], "foreign") == 0 || std::strcmp(argv[4], "external") == 0)) replacement = reinterpret_cast<const void*>(&UnexpectedCall);
    if (std::strcmp(argv[4], "private") == 0) {
        // An empty private executable page models a trampoline's protection; it is never run.
        replacement = VirtualAlloc(nullptr, 4096, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READ);
        if (!replacement) return 28;
    }
    if (std::strcmp(argv[4], "data") == 0) replacement = &readOnly;
    Export<void(*)(unsigned, unsigned, const void*, const void**)>(material, "SetMaterialTable")(
        length, allowSlot, replacement, std::strcmp(argv[4], "copied") == 0 ? copiedTable.data() : nullptr);

    const auto client = LoadLibraryA(argv[1]);
    if (!client || GetModuleHandleW(L"shaderapidx9.dll") || GetModuleHandleW(L"lua_shared.dll")) return 29;
    // The early failure calls only ILuaBase::ThrowError (slot 18 in both GMod Lua interfaces).
    std::array<const void*, 64> errorOnly;
    errorOnly.fill(reinterpret_cast<const void*>(&UnexpectedCall));
    errorOnly[18] = reinterpret_cast<const void*>(&ObserveError);
#ifdef NL_TEST_HOOKS
    if (optionalOpen) errorOnly[std::strcmp(argv[5], "water") == 0 ? 38 : 0] = reinterpret_cast<const void*>(&Accepted);
#endif
    auto luaTable = errorOnly.data();
    lua_State state{};
    state.luabase = reinterpret_cast<GarrysMod::Lua::ILuaBase*>(&luaTable);
    Export<int(*)(lua_State*)>(client, "gmod13_open")(&state);
    return 30; // Neither the next initialization step nor a mismatch was observed.
}
