// SPDX-License-Identifier: GPL-2.0-only
// Rigid models on the hardware path: a model of one bone draws without studiorender's software-skin bit while
// r_hwskin_rigid is on; every other model, and one whose bone count is unknown, keeps the engine's byte. The bone
// count comes from studiorender's own header pointer, with or without a renderable. Standalone C++17, no SDK or game.
#include "../source/rigid_draw_policy.h"
#include "../source/studio_draw_policy.h"
#include <cassert>
#include <cstdint>
#include <cstring>
#include <iostream>

namespace {

// A stand-in for CStudioRender: its studio header pointer at the engine line's offset.
struct FakeStudioRender {
    unsigned char bytes[0x400] = {};
    void SetHeader(std::size_t offset, const void* header) { std::memcpy(bytes + offset, &header, sizeof(header)); }
};

// A studio header with the fields the policy reads: id at 0, numbones at 0x9C.
struct FakeHeader {
    unsigned char bytes[0x100] = {};
    FakeHeader(std::int32_t id, std::int32_t bones) {
        std::memcpy(bytes + StudioDrawPolicy::StudioHdrIdOffset, &id, sizeof(id));
        std::memcpy(bytes + StudioDrawPolicy::StudioHdrNumBonesOffset, &bones, sizeof(bones));
    }
};

}  // namespace

int main() {
    using namespace RigidDraw;

    // The console start's byte: gm_frutiger_aero's static props drew with config byte 0x24 = 0x33 (ADR 0400's log),
    // software skin (bit 1) set.
    const unsigned char console = 0x33;
    // A static prop (one bone): drawn without the software-skin bit, every other bit of the byte kept.
    assert(DrawByte(true, 1, console) == 0x31);
    // Switch off: the engine's byte.
    assert(DrawByte(false, 1, console) == console);
    // Models of several bones (a fish school: 61, 97; a character: 80) and of no bone keep software skinning; so
    // does a model whose bone count could not be read (-1).
    for (int bones : {0, 2, 61, 80, 97, 256, -1}) assert(DrawByte(true, bones, console) == console);
    // A start from the main menu (mat_softwareskin 0): the byte has no software-skin bit, nothing changes.
    assert(DrawByte(true, 1, 0x31) == 0x31);
    assert(DrawByte(true, 61, 0x31) == 0x31);
    // Only bit 1 is ever cleared, whatever else the byte holds.
    for (int byte = 0; byte < 256; ++byte) {
        const unsigned char value = static_cast<unsigned char>(byte);
        assert(DrawByte(true, 1, value) == static_cast<unsigned char>(value & ~SoftwareSkinBit));
        assert((DrawByte(true, 1, value) | SoftwareSkinBit) == (value | SoftwareSkinBit));
    }
    static_assert(ConfigSoftwareSkinByte == 0x24 && SoftwareSkinBit == 0x02, "ADR 0400's measured layout");

    // The bone count is read from studiorender's own header, at the line's offset, with no renderable.
    const std::size_t offset = 0x288;
    FakeStudioRender render;
    FakeHeader prop(StudioDrawPolicy::StudioHeaderId, 1);
    FakeHeader school(StudioDrawPolicy::StudioHeaderId, 61);
    FakeHeader wrongId(0x12345678, 1);
    FakeHeader tooMany(StudioDrawPolicy::StudioHeaderId, StudioDrawPolicy::MaxBones + 1);
    render.SetHeader(offset, &prop);
    assert(StudioDrawPolicy::HeaderBoneCount(&render, offset) == 1);
    render.SetHeader(offset, &school);
    assert(StudioDrawPolicy::HeaderBoneCount(&render, offset) == 61);
    render.SetHeader(offset, &wrongId);
    assert(StudioDrawPolicy::HeaderBoneCount(&render, offset) == -1);
    render.SetHeader(offset, &tooMany);
    assert(StudioDrawPolicy::HeaderBoneCount(&render, offset) == -1);
    render.SetHeader(offset, nullptr);
    assert(StudioDrawPolicy::HeaderBoneCount(&render, offset) == -1);
    assert(StudioDrawPolicy::HeaderBoneCount(nullptr, offset) == -1);

    // The lighting hook's BoneCount is unchanged: the same header read, and -1 without a renderable.
    render.SetHeader(offset, &prop);
    const int renderable = 1;
    assert(StudioDrawPolicy::BoneCount(&render, &renderable, offset) == 1);
    assert(StudioDrawPolicy::BoneCount(&render, nullptr, offset) == -1);
    render.SetHeader(offset, &school);
    assert(StudioDrawPolicy::BoneCount(&render, &renderable, offset) == 61);

    std::cout << "PASS rigid hardware: one-bone models draw without the software-skin bit, other models and "
                 "unknown counts keep the engine's byte, the header read needs no renderable\n";
    return 0;
}
