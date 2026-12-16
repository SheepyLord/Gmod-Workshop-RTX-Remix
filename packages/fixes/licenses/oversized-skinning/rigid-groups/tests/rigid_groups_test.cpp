// SPDX-License-Identifier: GPL-2.0-only
// Rigid oversized groups: a one-bone model's group of 32,768 vertices or more is drawn through the scoped hardware
// path without a strip certificate; a model of several bones still needs one. Standalone C++17, no SDK or game.
#include "../source/oversized_skinning_policy.h"
#include <cassert>
#include <iostream>

int main() {
    using namespace OversizedSkinning;

    // gm_frutiger_aero's globe (sphere.mdl: one bone, one group of 38,095 vertices, VTX flags 0x02, no flexes), its
    // escalators (34,257 and 34,297) and a sculpture's group (55,903): the scope takes them, as any oversized
    // non-flex hardware group, and they need no certificate.
    for (int vertices : {32768, 34257, 34297, 38095, 55903, 65535}) {
        assert(NeedsHardwareProtection(vertices, HardwareSkinned, 0));
        assert(NeedsHardwareScope(vertices, HardwareSkinned, 0, false, false));
    }
    assert(!NeedsPaletteCertificate(1));

    // Its fish schools (61 and 97 bones, palettes of up to 53 slots per strip) still need one, and so does any
    // model that reports no bone: it fails closed.
    for (int bones : {0, 2, 61, 97, 233, 256}) assert(NeedsPaletteCertificate(bones));

    // Below the limit nothing changes: the software path draws the group.
    assert(!NeedsHardwareProtection(32767, HardwareSkinned, 0));
    assert(!NeedsHardwareScope(32767, HardwareSkinned, 0, false, false));
    // A flexed or software-only group is not taken, rigid or not.
    assert(!NeedsHardwareScope(38095, HardwareSkinned | Flexed, 0, false, false));
    assert(!NeedsHardwareScope(38095, HardwareSkinned, 4, false, false));
    assert(!NeedsHardwareScope(38095, 0, 0, false, false));
    // A group already in the scope is not wrapped twice.
    assert(!NeedsHardwareScope(38095, HardwareSkinned, 0, false, true));

    // studiomdl writes a $staticprop's vertices with no bone: usable in a one-bone model only.
    assert(VertexBonesUsable(0, 1));
    assert(!VertexBonesUsable(0, 61));
    assert(!VertexBonesUsable(0, 0));
    for (int bones : {1, 2, 3}) {
        assert(VertexBonesUsable(bones, 1));
        assert(VertexBonesUsable(bones, 61));
    }
    assert(!VertexBonesUsable(4, 61));
    assert(!VertexBonesUsable(4, 1));
    assert(!VertexBonesUsable(-1, 1));
    assert(!VertexBonesUsable(255, 97));

    // A zero-bone vertex adds no slot: an empty strip palette covers it.
    BoneSlotMask used, provided;
    assert(StripProvidesUsedSlots(used, provided));
    // The rule for several bones is unchanged: a slot used but not assigned by the strip fails.
    assert(used.Add(3));
    assert(!StripProvidesUsedSlots(used, provided));
    assert(provided.Add(3));
    assert(StripProvidesUsedSlots(used, provided));

    std::cout << "PASS rigid groups: one-bone oversized groups drawn without a certificate, several bones still "
                 "certified, zero-bone vertices only in one-bone models\n";
    return 0;
}
