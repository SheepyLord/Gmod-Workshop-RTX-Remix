// SPDX-License-Identifier: GPL-2.0-only
#pragma once
#include <array>
#include <cassert>
#include <cstdint>
#include <cstring>
#include <vector>
#include "../source/hook_entry.h"
#include "../source/patch_group.h"
#include "../source/studio_draw_policy.h"

namespace StudioModelRegression {
template<std::size_t N>
bool MatchesAtEntry(const char* signature, const std::uint8_t (&bytes)[N]) {
    std::vector<PatchGroup::SignatureByte> parsed;
    assert(PatchGroup::ParseSignature(signature, parsed));
    return parsed.size() <= N && PatchGroup::MatchesAt(bytes, parsed);
}

inline void CheckStudioLayout(std::size_t headerOffset, std::size_t otherOffset) {
    std::array<std::uint8_t, 0x118> studio{};
    std::array<std::uint8_t, 0xA0> header{};
    const std::int32_t id = StudioDrawPolicy::StudioHeaderId;
    const std::int32_t count = 36;
    std::memcpy(header.data(), &id, sizeof(id));
    std::memcpy(header.data() + 0x9C, &count, sizeof(count));
    const auto* headerPtr = header.data();
    std::memcpy(studio.data() + headerOffset, &headerPtr, sizeof(headerPtr));
    assert(StudioDrawPolicy::BoneCount(studio.data(), studio.data(), headerOffset) == count);
    assert(StudioDrawPolicy::BoneCount(studio.data(), studio.data(), otherOffset) == -1);
}
} // namespace StudioModelRegression

inline void TestStudioModel() {
    using StudioModelRegression::MatchesAtEntry;

    // Adjacent .pdata records of ProcessFlexedMesh. On each build the first
    // unwind header is 01, the following fragment's header is 21.
    constexpr std::uint32_t unwindRvas[][2] = {
        {0xA7A28, 0xA7A38}, {0xA3774, 0xA3784}, {0xA37FC, 0xA380C}
    };
    for (const auto& rvas : unwindRvas) {
        auto readHeader = [&](std::uint32_t rva, std::uint8_t& byte) {
            if (rva != rvas[0] && rva != rvas[1]) return false;
            byte = rva == rvas[0] ? 0x01 : 0x21;
            return true;
        };
        assert(HookEntry::IsPrimaryUnwind(rvas[0], readHeader));
        assert(!HookEntry::IsPrimaryUnwind(rvas[1], readHeader));
        assert(!HookEntry::IsPrimaryUnwind(rvas[1] + 2, readHeader));
    }
    bool readIndirect = false;
    assert(!HookEntry::IsPrimaryUnwind(0x101, [&](std::uint32_t, std::uint8_t&) {
        readIndirect = true;
        return true;
    }));
    assert(!readIndirect);

    // Real BLENDINDICES instruction groups from shaderapidx9: X 0x2F9CA,
    // P 0x30411 and D 0x30491. The extra prefix moves only the classic patch.
    constexpr std::uint8_t blendX[] = {
        0x66,0xC7,0x44,0xC7,0x05,0x00,0x02,0x88,0x54,0xC7,0x07,0xC6,0x44,0xC7,0x04,0x04};
    constexpr std::uint8_t blendClassic[] = {
        0x66,0xC7,0x44,0xC2,0x05,0x00,0x02,0x40,0x88,0x74,0xC2,0x07,0xC6,0x44,0xC2,0x04,0x04};
    assert(MatchesAtEntry(HookEntry::blendIndicesTypeSigX, blendX));
    assert(MatchesAtEntry(HookEntry::blendIndicesTypeSigClassic, blendClassic));
    assert(!MatchesAtEntry(HookEntry::blendIndicesTypeSigX, blendClassic));
    assert(!MatchesAtEntry(HookEntry::blendIndicesTypeSigClassic, blendX));
    static_assert(blendX[15] == 4 && blendClassic[16] == 4);

    // Real AsyncReadMultipleCreditAlloc entries. P and D differ in the RIP
    // displacement, then agree on the instructions that identify this method.
    constexpr std::uint8_t asyncX[] = {
        0x40,0x53,0x56,0x41,0x55,0x48,0x83,0xEC,0x40,0x48,0x8B,0xF1,0x41,0x8B,0xD8};
    constexpr std::uint8_t asyncP[] = {
        0x40,0x53,0x56,0x41,0x55,0x48,0x83,0xEC,0x50,0x48,0x8B,0x05,0xF8,0x8C,0x0B,0x00,
        0x48,0x8B,0xF1,0x4C,0x8B,0x48,0x78};
    constexpr std::uint8_t asyncD[] = {
        0x40,0x53,0x56,0x41,0x55,0x48,0x83,0xEC,0x50,0x48,0x8B,0x05,0xD8,0xB8,0x0B,0x00,
        0x48,0x8B,0xF1,0x4C,0x8B,0x48,0x78};
    assert(MatchesAtEntry(HookEntry::expectedAsyncReadMultipleCreditAllocPrologueX, asyncX));
    assert(MatchesAtEntry(HookEntry::expectedAsyncReadMultipleCreditAllocPrologueClassic, asyncP));
    assert(MatchesAtEntry(HookEntry::expectedAsyncReadMultipleCreditAllocPrologueClassic, asyncD));
    assert(!MatchesAtEntry(HookEntry::expectedAsyncReadMultipleCreditAllocPrologueX, asyncP));
    assert(!MatchesAtEntry(HookEntry::expectedAsyncReadMultipleCreditAllocPrologueClassic, asyncX));

    StudioModelRegression::CheckStudioLayout(0x108, 0x110);
    StudioModelRegression::CheckStudioLayout(0x110, 0x108);

    struct Config {
        bool bFlex : 1;
        bool bSoftwareSkin : 1;
        bool bDrawNormals : 1;
        bool bWireframe : 1;
        bool bDrawTangentFrame : 1;
        bool bSoftwareLighting : 1;
        int drawEntities;
    } config{true, true, false, false, true, true, 3};
    const auto saved = StudioDrawPolicy::ConfigFlags::Read(config);
    StudioDrawPolicy::ConfigFlags{}.Write(config);
    assert(!config.bSoftwareSkin && !config.bSoftwareLighting && !config.bDrawNormals && !config.bDrawTangentFrame);
    assert(config.bFlex && !config.bWireframe && config.drawEntities == 3);
    config.bWireframe = true;
    config.drawEntities = 5;
    saved.Write(config);
    assert(config.bSoftwareSkin && config.bSoftwareLighting && !config.bDrawNormals && config.bDrawTangentFrame);
    assert(config.bFlex && config.bWireframe && config.drawEntities == 5);
}
