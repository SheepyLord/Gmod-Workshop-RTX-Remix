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

// The same without the links between: for a queue whose whole list has been walked before. A
// frame queues tens of thousands of calls.
inline Space InspectEnds(const Header& header, uintptr_t first, std::size_t capacity) {
    const auto cursor = reinterpret_cast<uintptr_t>(header.cursor);
    const auto head = reinterpret_cast<uintptr_t>(header.head);
    const auto tail = reinterpret_cast<uintptr_t>(header.tail);
    if (first % alignof(Node) || cursor % alignof(Node) || cursor < first ||
        capacity > (std::numeric_limits<uintptr_t>::max)() - first || cursor - first > capacity ||
        ((head == 0) != (tail == 0)) || (!head && cursor != first)) return Space::Invalid;
    if (head) {
        if (head % alignof(Node) || tail % alignof(Node) || head < first || head > tail || tail >= cursor ||
            cursor - tail < sizeof(Node) || reinterpret_cast<const Node*>(tail)->next) return Space::Invalid;
        const auto second = reinterpret_cast<uintptr_t>(reinterpret_cast<const Node*>(head)->next);
        if (head == tail ? second != 0 : (second <= head || second > tail || second % alignof(Node))) return Space::Invalid;
    }
    return capacity - (cursor - first) < sizeof(Node) ? Space::Full : Space::Ready;
}

// Which queues have been proven: their memory asked for and their whole list walked, often enough
// with something in it. Asking Windows how far 16 MB can be written costs as much as the walk.
class Known {
public:
    static constexpr int Walks = 8;
    // How far a proven queue's memory can be written, 0 for any other.
    uintptr_t proven(const Header* queue) const {
        for (const Seen& s : seen_)
            if (s.queue == queue) return s.walks >= Walks ? s.end : 0;
        return 0;
    }
    // The whole of `queue` was looked at: whether it was sound, whether its list was empty, and how
    // far its memory can be written.
    void walked(const Header* queue, bool sound, bool empty, uintptr_t end) {
        Seen* at = nullptr;
        for (Seen& s : seen_)
            if (s.queue == queue) at = &s;
        if (!at) {
            at = &seen_[next_++ % (sizeof seen_ / sizeof *seen_)];
            *at = {queue, 0, end};
        }
        if (!sound || at->end != end) at->walks = 0;
        at->end = end;
        if (sound && !empty && at->walks < Walks) ++at->walks;
    }
    void forget() { *this = Known(); }
private:
    struct Seen { const Header* queue; int walks; uintptr_t end; };
    Seen seen_[4] {};
    unsigned next_ = 0;
};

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

