// SPDX-License-Identifier: GPL-2.0-only
// Stand-ins for tier0, vstdlib and materialsystem in the linked module-open test.
#include <Windows.h>
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#ifdef NL_TEST_HOOKS
extern "C" void* OptionalInterface(const char*);
extern "C" void* OptionalContextGetter();
#endif
namespace {
const char* cvarVersion = "";
const int typeRecord = 42;
#pragma section(".testvt", read)
__declspec(allocate(".testvt")) const void* slots[154]{};
const void** materialTable = slots;
void MaterialMethod() { ExitProcess(21); } // The gate must never dispatch through the table.

class Allocator {
public:
    virtual void* AllocDebug(size_t size, const char*, int) { return std::malloc(size); }
    virtual void* Alloc(size_t size) { return std::malloc(size); }
    virtual void* ReallocDebug(void* p, size_t size, const char*, int) { return std::realloc(p, size); }
    virtual void* Realloc(void* p, size_t size) { return std::realloc(p, size); }
    virtual void FreeDebug(void* p, const char*, int) { std::free(p); }
    virtual void Free(void* p) { std::free(p); }
} allocator;
}

extern "C" {
__declspec(dllexport) void* g_pMemAlloc = &allocator;
__declspec(dllexport) void Warning(const char*, ...) {}
__declspec(dllexport) void Error(const char*, ...) { ExitProcess(22); }
__declspec(dllexport) void Msg(const char* format, ...) {
    // This is the first log after CheckEngineLine succeeds. Stop before any device or game work.
    if (std::strcmp(format, "[gmRTX - Binary Module] - Module loaded!\n") == 0) {
        std::puts("ACCEPT");
        std::fflush(stdout);
        ExitProcess(0);
    }
}
__declspec(dllexport) void SetCvarVersion(const char* version) { cvarVersion = version; }
__declspec(dllexport) void SetMaterialTable(unsigned length, unsigned allowSlot, const void* replacement,
                                           const void** copy) {
    if (length > 152 || allowSlot >= length) ExitProcess(23);
    DWORD saved{}, unused{};
    if (!VirtualProtect(slots, sizeof(slots), PAGE_READWRITE, &saved) || saved != PAGE_READONLY) ExitProcess(31);
    std::fill_n(slots, 154, reinterpret_cast<const void*>(&MaterialMethod));
    slots[length] = &typeRecord;
#ifdef NL_TEST_HOOKS
    slots[length == 151 ? 102 : 98] = OptionalContextGetter();
#endif
    if (replacement) slots[allowSlot] = replacement;
    if (!VirtualProtect(slots, sizeof(slots), saved, &unused)) ExitProcess(32);
    if (copy) std::copy_n(slots, 154, copy);
    materialTable = copy ? copy : slots;
}
__declspec(dllexport) void* CreateInterface(const char* name, int*) {
#ifdef NL_TEST_HOOKS
    if (std::strcmp(name, "VEngineCvar007") && std::strcmp(name, "VEngineCvar004"))
        if (auto* value = OptionalInterface(name)) return value;
    if (std::strcmp(name, cvarVersion) == 0) {
        if (auto* value = OptionalInterface(name)) return value;
        return &cvarVersion;
    }
#else
    if (std::strcmp(name, cvarVersion) == 0) return &cvarVersion;
#endif
    if (std::strcmp(name, "VMaterialSystem080") == 0) return &materialTable;
    return nullptr;
}
}
