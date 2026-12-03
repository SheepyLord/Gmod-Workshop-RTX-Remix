// SPDX-License-Identifier: GPL-2.0-only
#pragma once

#include "engine_line_policy.h"
#include <Windows.h>
#include <cstdint>

namespace LiveVTable {

inline bool ImageAddress(HMODULE provider, const void* address) {
    MEMORY_BASIC_INFORMATION page{};
    return provider && address && VirtualQuery(address, &page, sizeof(page)) &&
        page.AllocationBase == provider && page.Type == MEM_IMAGE && page.State == MEM_COMMIT &&
        !(page.Protect & (PAGE_GUARD | PAGE_NOACCESS));
}

template<std::size_t N>
bool ReadImageSlots(HMODULE provider, const void* object, const void* (&slots)[N]) {
    const void* table = nullptr;
    SIZE_T read = 0;
    if (!object || !ReadProcessMemory(GetCurrentProcess(), object, &table, sizeof(table), &read) ||
        read != sizeof(table) || !ImageAddress(provider, table)) return false;
    const auto begin = reinterpret_cast<std::uintptr_t>(table);
    const auto last = begin + (sizeof(slots) - 1);
    if (last < begin || !ImageAddress(provider, reinterpret_cast<const void*>(last))) return false;
    // Both ends are in the same image allocation. ReadProcessMemory checks the entire range,
    // including intervening pages if protection changes in the middle of the table.
    return ReadProcessMemory(GetCurrentProcess(), table, slots, sizeof(slots), &read) && read == sizeof(slots);
}

inline bool ExecutableTarget(const void* target, MEMORY_BASIC_INFORMATION& page) {
    if (!target || !VirtualQuery(target, &page, sizeof(page)) || page.State != MEM_COMMIT ||
        (page.Protect & PAGE_GUARD)) return false;
    const DWORD access = page.Protect & 0xff;
    return access == PAGE_EXECUTE || access == PAGE_EXECUTE_READ ||
           access == PAGE_EXECUTE_READWRITE || access == PAGE_EXECUTE_WRITECOPY;
}

template<std::size_t Expected>
bool HasLength(HMODULE provider, const void* object) {
    const void* slots[Expected + 1]{};
    if (!ReadImageSlots(provider, object, slots)) return false;
    // Replacing AllowThreading (or another slot) changes one destination in place. The next
    // table's RTTI pointer still targets non-executable data and terminates this table. Inspect
    // one extra word so an executable continuation also rejects a table longer than expected.
    const auto isCode = [](const void* target) {
        MEMORY_BASIC_INFORMATION page{};
        return ExecutableTarget(target, page);
    };
    return EngineLine::CountCodePointers(slots, Expected + 1, isCode) == Expected;
}

enum class Entry { Native, External, Unverified };

template<std::size_t Slot>
Entry CompareEntry(HMODULE provider, const void* object, const void* nativeEntry) {
    const void* slots[Slot + 1]{};
    MEMORY_BASIC_INFORMATION page{};
    if (!nativeEntry || !ReadImageSlots(provider, object, slots) || !ExecutableTarget(slots[Slot], page))
        return Entry::Unverified;
    if (page.AllocationBase != provider) return Entry::External;
    return slots[Slot] == nativeEntry ? Entry::Native : Entry::Unverified;
}

} // namespace LiveVTable
