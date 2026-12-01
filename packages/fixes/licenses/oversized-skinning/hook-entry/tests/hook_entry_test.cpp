#include "../source/hook_entry.h"

#include <cassert>
#include <cstdio>
#include <string_view>

#ifdef NDEBUG
#error The hook entry regression requires assertions.
#endif

int main()
{
    constexpr std::uintptr_t begin = 0x40A0;
    assert(HookEntry::Allows(begin, begin));
    assert(!HookEntry::Allows(begin + 5, begin));
    assert(HookEntry::Allows(begin, 0));
    assert(!HookEntry::Allows(0, 0));

    constexpr auto required = HookEntry::Unwind::Required;
    assert(HookEntry::Allows(begin, begin, required));
    assert(!HookEntry::Allows(begin + 5, begin, required));
    assert(!HookEntry::Allows(begin, 0, required));

    constexpr std::string_view full = HookEntry::SkinAndLightingX64;
    constexpr std::string_view earlier = HookEntry::EarlierSkinAndLightingX64;
    constexpr std::string_view saveRbx = "48 89 5C 24 ? ";
    assert(earlier == "48 89 54 24 ? 48 89 4C 24 ? 55 56");
    assert(full.substr(0, saveRbx.size()) == saveRbx);
    assert(full.substr(saveRbx.size()) == earlier);

    std::puts("PASS hook entry: unwind records, leaves and both skin-and-lighting signatures");
}
