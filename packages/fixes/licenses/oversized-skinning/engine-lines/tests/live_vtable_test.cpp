// SPDX-License-Identifier: GPL-2.0-only
// The Windows memory classifier used at open, with real image and private page protections.
#include "../source/live_vtable.h"
#include <algorithm>
#include <array>
#include <cassert>
#include <cstdio>

namespace {
std::array<const void*, 154> storage;
const int rtti = 42;
int NativeMethod() { return 1; }
int DifferentMethod() { return 2; }

template<std::size_t Expected, std::size_t AllowSlot>
void TestMaterialTable(HMODULE provider, const void* foreignCode, void* privatePage) {
    const auto native = reinterpret_cast<const void*>(&NativeMethod);
    storage.fill(native);
    storage[Expected] = &rtti; // A separate non-executable type record precedes the next vtable.
    const void* table = storage.data();
    assert(LiveVTable::HasLength<Expected>(provider, &table));
    storage[AllowSlot] = foreignCode;
    assert(LiveVTable::HasLength<Expected>(provider, &table));
    storage[AllowSlot] = privatePage;
    DWORD old{};
    assert(VirtualProtect(privatePage, 1, PAGE_EXECUTE_READ, &old));
    assert(LiveVTable::HasLength<Expected>(provider, &table));
    for (const DWORD access : {DWORD(PAGE_READWRITE), DWORD(PAGE_NOACCESS), DWORD(PAGE_EXECUTE_READ | PAGE_GUARD)}) {
        assert(VirtualProtect(privatePage, 1, access, &old));
        assert(!LiveVTable::HasLength<Expected>(provider, &table));
    }
    storage[AllowSlot] = native;
    storage[Expected] = foreignCode;
    assert(!LiveVTable::HasLength<Expected>(provider, &table));
    storage[Expected] = &rtti;
    assert(!LiveVTable::HasLength<Expected>(GetModuleHandleW(L"kernel32.dll"), &table));
    auto clone = storage; // Correct entries, but the table itself is on the stack.
    table = clone.data();
    assert(!LiveVTable::HasLength<Expected>(provider, &table));
    assert(!LiveVTable::HasLength<Expected>(provider, nullptr));
    assert(VirtualProtect(privatePage, 1, PAGE_READWRITE, &old));
}

template<std::size_t Slot>
void TestFlush(HMODULE provider, const void* foreignCode) {
    using LiveVTable::Entry;
    const auto native = reinterpret_cast<const void*>(&NativeMethod);
    const void* table = storage.data();
    storage[Slot] = native;
    assert(LiveVTable::CompareEntry<Slot>(provider, &table, native) == Entry::Native);
    storage[Slot] = foreignCode;
    assert(LiveVTable::CompareEntry<Slot>(provider, &table, native) == Entry::External);
    storage[Slot] = &rtti;
    assert(LiveVTable::CompareEntry<Slot>(provider, &table, native) == Entry::Unverified);
    storage[Slot] = reinterpret_cast<const void*>(&DifferentMethod);
    assert(LiveVTable::CompareEntry<Slot>(provider, &table, native) == Entry::Unverified);
    storage[Slot] = native; // The original becomes usable again when its owner restores the slot.
    assert(LiveVTable::CompareEntry<Slot>(provider, &table, native) == Entry::Native);
    assert(LiveVTable::CompareEntry<Slot>(provider, &table, nullptr) == Entry::Unverified);
}
} // namespace

int main() {
    const auto provider = GetModuleHandleW(nullptr);
    const auto foreignCode = reinterpret_cast<const void*>(GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "GetTickCount"));
    assert(provider && foreignCode && !LiveVTable::ImageAddress(provider, foreignCode));
    void* privatePage = VirtualAlloc(nullptr, 4096, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
    assert(privatePage);
    // No instruction is written to or executed from this page.
    TestMaterialTable<147, 118>(provider, foreignCode, privatePage);
    TestMaterialTable<151, 122>(provider, foreignCode, privatePage);
    TestFlush<23>(provider, foreignCode);
    TestFlush<27>(provider, foreignCode);
    assert(VirtualFree(privatePage, 0, MEM_RELEASE));
    std::puts("PASS live material tables and interposed model-cache slots");
}
