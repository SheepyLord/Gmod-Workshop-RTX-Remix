// SPDX-License-Identifier: GPL-2.0-only
#include "engine_open.h"
#include "../engine_line.h"
#include "../live_vtable.h"

namespace {
void* Registered(HMODULE provider, const char* version) {
    using Factory = void* (*)(const char*, int*);
    const auto factory = provider ? reinterpret_cast<Factory>(GetProcAddress(provider, "CreateInterface")) : nullptr;
    __try { return factory ? factory(version, nullptr) : nullptr; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return nullptr; }
}
}

namespace OptionalEngine {
bool IsClassic() { return EngineLine::IsClassic; }

void* RegisteredCvar() {
    return Registered(GetModuleHandleW(L"vstdlib.dll"), CVAR_INTERFACE_VERSION);
}
void* VerifiedMaterials() {
    if (!RegisteredCvar()) return nullptr;
    const auto provider = GetModuleHandleW(L"materialsystem.dll");
    void* materials = Registered(provider, "VMaterialSystem080");
    return LiveVTable::HasLength<EngineLine::MaterialSystemSlots>(provider, materials) ? materials : nullptr;
}
}
