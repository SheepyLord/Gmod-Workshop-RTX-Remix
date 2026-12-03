// SPDX-License-Identifier: GPL-2.0-only
#pragma once

#include "../source/culling_sites.h"

#include <algorithm>
#include <cassert>
#include <cstring>
#include <vector>

namespace CullingTest {
using Bytes = std::vector<std::uint8_t>;
using Rows = std::vector<const PatchGroup::Locator*>;

// Only first-choice signatures occur in these excerpts of the three known builds.
template<std::size_t N>
Rows PrimaryParts(const PatchGroup::Locator (&table)[N], const char* patch) {
    Rows result;
    for (const auto& row : table) {
        if (std::strcmp(row.patch, patch) == 0 &&
            (result.empty() || std::strcmp(result.back()->part, row.part) != 0)) result.push_back(&row);
    }
    return result;
}

inline std::size_t Resolve(const Rows& parts, const Bytes& code, std::vector<std::size_t>& targets) {
    return PatchGroup::ResolveParts(parts.size(), targets, [&](std::size_t i, const auto& pending, std::size_t& at) {
        const auto& row = *parts[i];
        std::vector<PatchGroup::SignatureByte> parsed;
        assert(PatchGroup::ParseSignature(row.signature, parsed));
        std::vector<std::size_t> found;
        PatchGroup::ScanRange(code.data(), code.size(), parsed, [&](std::size_t match) { found.push_back(match); });
        if (found.size() != 1) return false;
        assert(row.offset >= 0 && row.offsetSearchRadius == 0);
        at = found.front() + static_cast<std::size_t>(row.offset);
        return at <= code.size() && row.expectedBytes.size() <= code.size() - at &&
            std::equal(row.expectedBytes.begin(), row.expectedBytes.end(), code.begin() + at) &&
            std::find(pending.begin(), pending.end(), at) == pending.end();
    });
}

inline void CheckGroup(const Rows& parts, const std::vector<Bytes>& excerpts) {
    const auto count = parts.size();
    assert(count > 0 && count == excerpts.size());
    Bytes code;
    std::vector<std::size_t> expected;
    for (std::size_t i = 0; i < count; ++i) {
        expected.push_back(code.size() + static_cast<std::size_t>(parts[i]->offset));
        code.insert(code.end(), excerpts[i].begin(), excerpts[i].end());
        code.push_back(0xCC);
    }
    const Bytes original = code;
    std::vector<std::size_t> targets;
    assert(Resolve(parts, code, targets) == count && targets == expected);
    code.insert(code.end(), excerpts.back().begin(), excerpts.back().end());
    assert(Resolve(parts, code, targets) == count - 1 && targets.empty()); // duplicate final part
    code = original;
    code[expected.back()] ^= 0xFF;
    assert(Resolve(parts, code, targets) == count - 1 && targets.empty()); // missing final part
    code = original;
    assert(Resolve(parts, code, targets) == count);

    // Multiple branches can share a writable page. Model the nested protection
    // changes and verify reverse-order release, including after a failed acquire.
    std::vector<std::size_t> writable;
    auto change = [&](bool enable, std::size_t failAcquire, std::size_t failWrite) {
        auto acquire = [&](std::size_t i) {
            if (i == failAcquire) return false;
            const auto& before = enable ? parts[i]->expectedBytes : parts[i]->patchBytes;
            if (!std::equal(before.begin(), before.end(), code.begin() + targets[i])) return false;
            writable.push_back(i);
            return true;
        };
        auto write = [&](std::size_t i, bool patch) {
            assert(writable.size() == count);
            auto it = code.begin() + targets[i];
            if (patch)
                std::copy(parts[i]->patchBytes.begin(), parts[i]->patchBytes.end(), it);
            else
                std::copy_n(original.begin() + targets[i], parts[i]->patchBytes.size(), it);
        };
        const auto result = PatchGroup::ChangeParts(count, acquire, [&](std::size_t i) {
            write(i, enable);
            return i != failWrite; // verification can fail after the bytes were written
        }, [&](std::size_t i) { write(i, !enable); }, [&](std::size_t i) {
            assert(!writable.empty() && writable.back() == i);
            writable.pop_back();
        });
        assert(writable.empty());
        return result;
    };
    for (std::size_t i = 0; i < count; ++i) {
        assert(change(true, i, count) == i && code == original);
        assert(change(true, count, i) == i && code == original);
    }
    assert(change(true, count, count) == count);
    const Bytes applied = code;
    assert(applied != original);
    for (std::size_t i = 0; i < count; ++i) {
        assert(std::equal(parts[i]->patchBytes.begin(), parts[i]->patchBytes.end(), code.begin() + targets[i]));
        assert(change(false, i, count) == i && code == applied);
        assert(change(false, count, i) == i && code == applied);
    }
    code[targets.back()] ^= 0xFF; // another owner changed the last patched instruction
    const Bytes intervening = code;
    assert(change(false, count, count) == count - 1 && code == intervening);
    code = applied;
    assert(change(false, count, count) == count && code == original);
}
} // namespace CullingTest

inline void TestCulling() {
    using namespace CullingTest;
    // X engine.dll, RVA 0xeb128.
    const Bytes BrushX = {
        0x85, 0xF6, 0x75, 0x3C, 0xF3, 0x0F, 0x10, 0x15, 0x90, 0x17, 0x5F, 0x00,
        0xF3, 0x0F, 0x59, 0x51, 0x04, 0xF3, 0x0F, 0x10, 0x05, 0x7F, 0x17, 0x5F,
        0x00
    };
    // X engine.dll, RVA 0x29dd10.
    const Bytes BoxX = {
        0x48, 0x83, 0xEC, 0x48, 0x0F, 0x10, 0x22, 0x33, 0xC0, 0x48, 0x8D, 0x51,
        0x20, 0x41, 0x0F, 0x10, 0x28
    };
    // engine.dll, P RVA 0xf2160 and D RVA 0xf28d0 (identical bytes).
    const Bytes brush1 = {
        0x48, 0x8B, 0x42, 0xF0, 0x45, 0x85, 0xED, 0x75, 0x37, 0x0F, 0x28, 0xD4,
        0x0F, 0x28, 0xC5, 0xF3, 0x0F, 0x59, 0x50, 0x04
    };
    // engine.dll, P RVA 0xf21a4 and D RVA 0xf2914 (identical bytes).
    const Bytes brush2 = {
        0xC6, 0x84, 0x0D, 0x90, 0x02, 0x00, 0x00, 0x00, 0x45, 0x85, 0xED, 0x75,
        0x36, 0x0F, 0x28, 0xD4, 0x0F, 0x28, 0xC5, 0xF3, 0x0F, 0x59, 0x50, 0x04
    };
    // engine.dll, P RVA 0xf21ea and D RVA 0xf295a (identical bytes).
    const Bytes brush3 = {
        0xC6, 0x84, 0x0D, 0x91, 0x02, 0x00, 0x00, 0x00, 0x45, 0x85, 0xED, 0x75,
        0x37, 0x0F, 0x28, 0xD4, 0x0F, 0x28, 0xC5, 0xF3, 0x0F, 0x59, 0x50, 0x04
    };
    // engine.dll, P RVA 0xf2232 and D RVA 0xf29a2 (identical bytes).
    const Bytes brush4 = {
        0xC6, 0x84, 0x0D, 0x92, 0x02, 0x00, 0x00, 0x00, 0x45, 0x85, 0xED, 0x75,
        0x2D, 0x0F, 0x28, 0xD4, 0x0F, 0x28, 0xC5, 0xF3, 0x0F, 0x59, 0x50, 0x04
    };
    // engine.dll, P RVA 0xf22ad and D RVA 0xf2a1d (identical bytes).
    const Bytes brush5 = {
        0x48, 0x8B, 0x02, 0x45, 0x85, 0xED, 0x75, 0x2D, 0x0F, 0x28, 0xD4, 0x0F,
        0x28, 0xC5, 0xF3, 0x0F, 0x59, 0x50, 0x04
    };
    // engine.dll, P RVA 0x2a0110 and D RVA 0x298fc0 (identical bytes).
    const Bytes box = {
        0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x74, 0x24, 0x10, 0x57, 0x48,
        0x83, 0xEC, 0x20, 0x49, 0x8B, 0xD8, 0x48, 0x8B, 0xFA, 0x48, 0x8B, 0xF1,
        0xE8, 0x93, 0xDB, 0xFF, 0xFF, 0x83, 0xF8, 0x02, 0x74, 0x76, 0x4C, 0x8D,
        0x43, 0x14, 0x48, 0x8B, 0xD7, 0x48, 0x8B, 0xCE, 0xE8, 0x7F, 0xDB, 0xFF,
        0xFF, 0x83, 0xF8, 0x02, 0x74, 0x62, 0x4C, 0x8D, 0x43, 0x28, 0x48, 0x8B,
        0xD7, 0x48, 0x8B, 0xCE, 0xE8, 0x6B, 0xDB, 0xFF, 0xFF, 0x83, 0xF8, 0x02,
        0x74, 0x4E, 0x4C, 0x8D, 0x43, 0x3C, 0x48, 0x8B, 0xD7, 0x48, 0x8B, 0xCE,
        0xE8, 0x57, 0xDB, 0xFF, 0xFF, 0x83, 0xF8, 0x02, 0x74, 0x3A, 0x4C, 0x8D,
        0x43, 0x50
    };
    // engine.dll, P RVA 0x2a01c0 and D RVA 0x299070 (identical bytes).
    const Bytes skipNear = {
        0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x74, 0x24, 0x10, 0x57, 0x48,
        0x83, 0xEC, 0x20, 0x49, 0x8B, 0xD8, 0x48, 0x8B, 0xFA, 0x48, 0x8B, 0xF1,
        0xE8, 0xE3, 0xDA, 0xFF, 0xFF, 0x83, 0xF8, 0x02, 0x74, 0x62, 0x4C, 0x8D,
        0x43, 0x14, 0x48, 0x8B, 0xD7, 0x48, 0x8B, 0xCE, 0xE8, 0xCF, 0xDA, 0xFF,
        0xFF, 0x83, 0xF8, 0x02, 0x74, 0x4E, 0x4C, 0x8D, 0x43, 0x28, 0x48, 0x8B,
        0xD7, 0x48, 0x8B, 0xCE, 0xE8, 0xBB, 0xDA, 0xFF, 0xFF, 0x83, 0xF8, 0x02,
        0x74, 0x3A, 0x4C, 0x8D, 0x43, 0x3C, 0x48, 0x8B, 0xD7, 0x48, 0x8B, 0xCE,
        0xE8, 0xA7, 0xDA, 0xFF, 0xFF, 0x83, 0xF8, 0x02, 0x74, 0x26, 0x4C, 0x8D,
        0x43, 0x64
    };
    const auto xBrush = PrimaryParts(CullingSites::X, "rtx_patch_brush_backfaces");
    const auto xBox = PrimaryParts(CullingSites::X, "rtx_patch_frustumcull_engine");
    const auto classicBrush = PrimaryParts(CullingSites::Classic, "rtx_patch_brush_backfaces");
    const auto classicBox = PrimaryParts(CullingSites::Classic, "rtx_patch_frustumcull_engine");
    CheckGroup(xBrush, {BrushX});
    CheckGroup(xBox, {BoxX});
    CheckGroup(classicBrush, {brush1, brush2, brush3, brush4, brush5});
    CheckGroup(classicBox, {box, skipNear});
}
