#pragma once

#include <array>
#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>

namespace BindDecisionCache {

template<std::size_t Count>
std::size_t SlotFor(const void* pointer) {
    static_assert(Count && !(Count & (Count - 1)), "power-of-two table");
    auto bits = reinterpret_cast<std::uintptr_t>(pointer) >> 3;
    return (bits ^ (bits >> 11) ^ (bits >> 22)) & (Count - 1);
}

// The engine can reuse the object, both name addresses and the shader-parameter
// array together. Only a retained object certifies its immutable resource name.
// Every slot retires its serial BEFORE releasing the reference. A reader owns
// its immutable facts independently, never a pointer into the shared table.
template<class Object, class Facts, std::size_t Count>
class PinnedFacts {
    static_assert(Count > 0, "at least one retained resource");
    using Value = std::shared_ptr<const Facts>;
    struct Slot {
        std::atomic<std::uint64_t> serial{1};
        Object* owner = nullptr;
        const char* name = nullptr;
        const char* group = nullptr;
        Value facts;
    };
    struct Copy {
        const Slot* slot = nullptr;
        std::uint64_t serial = 0;
        const char* name = nullptr;
        const char* group = nullptr;
        Value facts;
    };
    std::array<Slot, Count> slots{};
    std::unordered_map<Object*, std::size_t> held;
    std::size_t next = 0;
    std::atomic<std::uint64_t> evictions{0};
    std::atomic<std::uint64_t> released{1};
    std::mutex mutex;

    // A slot's facts end here: first its own readers learn it, then everyone who recalls an object by its address, and
    // only then may the caller let the reference go. A thread that reads the new count therefore finds the new serial.
    void Retire(Slot& slot) {
        slot.serial.fetch_add(1, std::memory_order_acq_rel);
        released.fetch_add(1, std::memory_order_acq_rel);
    }

public:
    struct Reader {
        std::unordered_map<Object*, Copy> facts;
        Object* last = nullptr;
        Copy* lastCopy = nullptr;
        // What this thread read last, by address (the twenty-ninth patch, draw-cost).
        struct Recent {
            const Object* object = nullptr;
            std::uint64_t released = 0;
            const Facts* facts = nullptr;
        };
        std::array<Recent, 2048> recent{};
        Recent latest;  // the last one recalled, in front of the table: most binds repeat the material before
    };

    // The facts of an object this thread has read, by its address alone, or null: ask Read then. The object is still
    // retained (no reference has been let go since it was read, or not its own), so what lies at the address is the
    // object that was read, and a retained resource keeps its name and its group: the engine writes both in the
    // constructor only. The facts live until this thread's next Read.
    const Facts* Recall(Reader& reader, Object* live) const {
        const auto current = released.load(std::memory_order_acquire);  // before the serial is looked at (Retire)
        if (reader.latest.object == live && reader.latest.released == current) return reader.latest.facts;
        auto& known = reader.recent[SlotFor<2048>(live)];
        if (known.object != live || known.released != current) {
            const auto it = reader.facts.find(live);
            if (it == reader.facts.end() ||
                it->second.serial != it->second.slot->serial.load(std::memory_order_acquire))
                return nullptr;
            known = {live, current, it->second.facts.get()};
        }
        reader.latest = known;
        return known.facts;
    }

    template<class Build>
    const Value& Read(Reader& reader, Object* live, const char* name, const char* group,
                      Build build, bool& hit) {
        const auto current = released.load(std::memory_order_acquire);  // before the serial is looked at (Retire)
        Copy* local = reader.lastCopy;
        if (reader.last != live) {
            const auto it = reader.facts.find(live);
            local = it == reader.facts.end() ? nullptr : &it->second;
        }
        if (local && local->name == name && local->group == group &&
            local->serial == local->slot->serial.load(std::memory_order_acquire)) {
            hit = true;
            reader.last = live;
            reader.lastCopy = local;
            reader.recent[SlotFor<2048>(live)] = {live, current, local->facts.get()};
            return local->facts;
        }

        std::lock_guard<std::mutex> lock(mutex);
        const auto it = held.find(live);
        const bool retained = it != held.end();
        const auto index = retained ? it->second : next;
        auto& slot = slots[index];
        hit = retained && slot.name == name && slot.group == group;
        if (!hit) {
            auto facts = std::make_shared<const Facts>(build());
            if (!retained) {
                held.emplace(live, index);
                live->IncrementReferenceCount();
            }
            if (slot.owner) Retire(slot);
            else slot.serial.fetch_add(1, std::memory_order_acq_rel);
            if (!retained) {
                if (slot.owner) {
                    held.erase(slot.owner);
                    slot.owner->DecrementReferenceCount();
                    evictions.fetch_add(1, std::memory_order_relaxed);
                }
                slot.owner = live;
                next = (index + 1) % Count;
            }
            slot.name = name;
            slot.group = group;
            slot.facts = std::move(facts);
        }
        // Dead local copies contain just immutable data. Bound their accumulation
        // if a long-running map streams many more resources than the resident set.
        if (!local && reader.facts.size() >= 2 * Count) {
            reader.last = nullptr;
            reader.lastCopy = nullptr;
            reader.facts.clear();
            reader.recent.fill({});
            reader.latest = {};
        }
        auto& copy = reader.facts[live];
        copy = {&slot, slot.serial.load(std::memory_order_relaxed), name, group, slot.facts};
        reader.last = live;
        reader.lastCopy = &copy;
        // Under the mutex nobody retires a slot, so the count and the facts belong together.
        reader.recent[SlotFor<2048>(live)] = {live, released.load(std::memory_order_relaxed), copy.facts.get()};
        return copy.facts;
    }

    void Clear() {
        std::lock_guard<std::mutex> lock(mutex);
        held.clear();
        next = 0;
        for (auto& slot : slots) {
            if (!slot.owner) continue;
            Retire(slot);
            slot.owner->DecrementReferenceCount();
            slot.owner = nullptr;
            slot.facts.reset();
        }
    }

    std::uint64_t Evictions() const { return evictions.load(std::memory_order_relaxed); }
};

// Facts that follow from a resource's name text (and one flag) alone, for resources that must not be retained: their
// owners delete them while the game runs (menu and web panels' generated materials), and a retained reference kept
// them past that delete (the native loader's code validation of 2026-12-01, F1). A slot answers only for the object,
// the exact text and the flag it read, so a recycled object or name is read again. Nothing here touches a reference
// count. One table per thread: no lock.
template<class Object, class Facts, std::size_t Count>
class TextFacts {
    using Value = std::shared_ptr<const Facts>;
    struct Slot {
        const Object* owner = nullptr;
        bool flag = false;
        std::string text;
        Value facts;
    };
    std::array<Slot, Count> slots{};

public:
    template<class Build>
    const Value& Read(const Object* live, const char* name, bool flag, Build build, bool& hit) {
        auto& slot = slots[SlotFor<Count>(live)];
        const char* text = name ? name : "";
        hit = slot.facts && slot.owner == live && slot.flag == flag && slot.text == text;
        if (!hit) {
            slot.facts = std::make_shared<const Facts>(build());
            slot.owner = live;
            slot.flag = flag;
            slot.text = text;
        }
        return slot.facts;
    }

    void Clear() {
        for (auto& slot : slots) slot = Slot{};
    }
};

// Which materials the bind cache may pin (F1): never the VGUI texture group's, never a non-scene name's. The caller
// passes both answers; the non-scene rule is MaterialPipeline::MaterialFilter's.
constexpr bool PinnedMaterial(bool vguiGroup, bool nonSceneName) {
    return !vguiGroup && !nonSceneName;
}

// Only the authoritative tracker owns the D3D reference. It invalidates these
// observations before erasing any accepted identity or releasing any variant.
// The name owns only copied text. The serial identifies one retained Source texture.
template<class Name>
struct Accepted {
    std::uint64_t epoch = 0;
    const void* d3d = nullptr;
    unsigned stage = 0;
    std::shared_ptr<const Name> name;
    std::uint64_t source = 0;
    int detail = 0;
    unsigned width = 0, height = 0;  // level zero's: a D3D9 texture never changes size, and the tracker holds this one
};

// The same atlas can serve many logical materials and both samplers. Index the
// complete key so alternating those draws never displaces the other decision.
template<class Name, std::size_t Limit = 16384>
class AcceptedTable {
    using Entry = Accepted<Name>;
    struct Key {
        const void* d3d;
        const Name* name;
        unsigned stage;
        bool operator==(const Key& that) const {
            return d3d == that.d3d && name == that.name && stage == that.stage;
        }
    };
    struct Hash {
        std::size_t operator()(const Key& key) const {
            return (reinterpret_cast<std::uintptr_t>(key.d3d) >> 3) ^
                   (reinterpret_cast<std::uintptr_t>(key.name) * 31) ^ key.stage;
        }
    };
    // What a repeated draw needs of an entry, in one cache line. The entry beside it holds the name.
    struct alignas(64) Recent {
        const void* d3d = nullptr;
        const Name* name = nullptr;
        std::uint64_t source = 0;
        unsigned stage = 0;
        int detail = 0;
        unsigned width = 0, height = 0;
        std::uint64_t unused[3] = {};
    };
    std::unordered_map<Key, Entry, Hash> entries;
    std::array<Recent, 2048> recent{};
    std::uint64_t epoch = 0;

    // Many logical names share one D3D texture (a material page, a prop's skins): both choose the place.
    static std::size_t Place(const void* d3d, const Name* name) {
        return SlotFor<2048>(d3d) ^ (SlotFor<2048>(name) >> 1);
    }

    void Reset(std::uint64_t current) {
        recent.fill({});
        entries.clear();
        epoch = current;
    }

    static Recent Short(const Entry& entry) {
        return {entry.d3d, entry.name.get(), entry.source, entry.stage, entry.detail, entry.width, entry.height};
    }
public:
    // The entry as a repeated draw needs it; it stays until the next call.
    const Recent* Find(std::uint64_t current, const void* d3d, unsigned stage, const Name* name) {
        if (current != epoch) Reset(current);
        auto& hint = recent[Place(d3d, name)];
        if (hint.d3d == d3d && hint.name == name && hint.stage == stage && d3d) return &hint;
        const auto it = entries.find({d3d, name, stage});
        if (it == entries.end()) return nullptr;
        hint = Short(it->second);
        return &hint;
    }

    void Remember(Entry entry) {
        if (epoch != entry.epoch || entries.size() >= Limit) Reset(entry.epoch);
        const Key key{entry.d3d, entry.name.get(), entry.stage};
        auto& saved = entries[key];
        saved = std::move(entry);
        recent[Place(key.d3d, key.name)] = Short(saved);
    }
};

constexpr bool DimensionsMatch(unsigned width, unsigned height, int actualWidth, int actualHeight) {
    return (actualWidth <= 0 || width == static_cast<unsigned>(actualWidth)) &&
           (actualHeight <= 0 || height == static_cast<unsigned>(actualHeight));
}

constexpr bool LiveDetail(unsigned stage, int detail, bool sameAsStageZero) {
    return (stage == 1 && (detail == 1 || (detail == 3 && sameAsStageZero))) ||
           (stage == 2 && detail == 2);
}

} // namespace BindDecisionCache
