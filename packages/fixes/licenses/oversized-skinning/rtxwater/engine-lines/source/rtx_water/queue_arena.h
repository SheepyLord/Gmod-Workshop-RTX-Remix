// SPDX-License-Identifier: GPL-2.0-only
#pragma once
#include <cstddef>
#include <cstdint>
#include <limits>

namespace WaterArena {
struct Node { Node* next; void* functor; };
struct Header { Node* head; Node* tail; Node* cursor; };
static_assert(sizeof(Header) == 24 && sizeof(Node) == 16);
constexpr std::size_t Capacity = 0x1000000;
enum class Space { Invalid, Full, Ready };

// The engine allocates each link at an increasing, pointer-aligned arena address.
// The caller supplies a readable header, and guards the inspection of link memory.
inline Space Inspect(const Header& header, uintptr_t first, std::size_t capacity) {
    const auto cursor = reinterpret_cast<uintptr_t>(header.cursor);
    const auto head = reinterpret_cast<uintptr_t>(header.head);
    const auto tail = reinterpret_cast<uintptr_t>(header.tail);
    if (first % alignof(Node) || cursor % alignof(Node) || cursor < first ||
        capacity > (std::numeric_limits<uintptr_t>::max)() - first || cursor - first > capacity ||
        ((head == 0) != (tail == 0)) || (!head && cursor != first)) return Space::Invalid;
    if (head) {
        if (head < first || head > tail || tail >= cursor || cursor - tail < sizeof(Node)) return Space::Invalid;
        auto at = head;
        for (;;) {
            if (at % alignof(Node) || at > tail) return Space::Invalid;
            const auto next = reinterpret_cast<uintptr_t>(reinterpret_cast<const Node*>(at)->next);
            if (at == tail) {
                if (next) return Space::Invalid;
                break;
            }
            if (next <= at || next - at < sizeof(Node)) return Space::Invalid;
            at = next;
        }
    }
    return capacity - (cursor - first) < sizeof(Node) ? Space::Full : Space::Ready;
}
template<class Validate, class MakeJob>
bool Append(Header* header, Validate validate, MakeJob makeJob) {
    const auto space = validate(header);
    if (space == Space::Invalid) return false;
    if (space == Space::Full) return true;
    void* job = makeJob();
    if (!job) return false;
    auto* node = header->cursor;
    *node = {nullptr, job};
    if (header->tail) header->tail->next = node;
    else header->head = node;
    header->tail = node;
    header->cursor = node + 1;
    return true;
}

}

