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
    std::mutex mutex;

public:
    struct Reader {
        std::unordered_map<Object*, Copy> facts;
        Object* last = nullptr;
        Copy* lastCopy = nullptr;
    };

    template<class Build>
    const Value& Read(Reader& reader, Object* live, const char* name, const char* group,
                      Build build, bool& hit) {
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
            slot.serial.fetch_add(1, std::memory_order_acq_rel);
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
        }
        auto& copy = reader.facts[live];
        copy = {&slot, slot.serial.load(std::memory_order_relaxed), name, group, slot.facts};
        reader.last = live;
        reader.lastCopy = &copy;
        return copy.facts;
    }

    void Clear() {
        std::lock_guard<std::mutex> lock(mutex);
        held.clear();
        next = 0;
        for (auto& slot : slots) {
            if (!slot.owner) continue;
            slot.serial.fetch_add(1, std::memory_order_acq_rel);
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

    bool Candidate(std::uint64_t current, const void* texture, unsigned sampler,
                   const Name* bound) const {
        return epoch == current && d3d == texture && stage == sampler && name.get() == bound;
    }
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
    std::unordered_map<Key, Entry, Hash> entries;
    std::array<const Entry*, 256> recent{};
    std::uint64_t epoch = 0;

    void Reset(std::uint64_t current) {
        recent.fill(nullptr);
        entries.clear();
        epoch = current;
    }
public:
    const Entry* Find(std::uint64_t current, const void* d3d, unsigned stage, const Name* name) {
        if (current != epoch) Reset(current);
        auto& hint = recent[SlotFor<256>(d3d)];
        if (hint && hint->Candidate(current, d3d, stage, name)) return hint;
        const auto it = entries.find({d3d, name, stage});
        if (it == entries.end()) return nullptr;
        return hint = &it->second;
    }

    void Remember(Entry entry) {
        if (epoch != entry.epoch || entries.size() >= Limit) Reset(entry.epoch);
        const Key key{entry.d3d, entry.name.get(), entry.stage};
        auto& saved = entries[key];
        saved = std::move(entry);
        recent[SlotFor<256>(key.d3d)] = &saved;
    }
};

// FindVar reports absence separately. Some SDK implementations supply a dummy
// variable for an unknown name. Learn the engine's numeric symbol from the
// ordinary lookup before accepting a fast result; never save the variable.
struct SamplerLookup {
    unsigned token = 0;
    int validSymbol = -1;
    int missingSymbol = -1;

    static bool SameParameter(const char* actual, const char* wanted) {
        if (!actual) return false;
        for (; *actual && *wanted; ++actual, ++wanted) {
            const char ch = *actual >= 'A' && *actual <= 'Z' ? static_cast<char>(*actual - 'A' + 'a') : *actual;
            if (ch != *wanted) return false;
        }
        return *actual == *wanted;
    }

    template<class Material>
    auto Find(Material* material, const char* name) -> decltype(material->FindVarFast(name, &token)) {
        bool found = false;
        if (!material->IsPrecached()) {
            auto* exact = material->FindVar(name, &found, false);
            return found ? exact : nullptr;
        }
        auto* candidate = material->FindVarFast(name, &token);
        if (!candidate) return nullptr;
        const int symbol = candidate->GetNameAsSymbol();
        if (symbol == validSymbol) return candidate;
        if (symbol == missingSymbol) return nullptr;
        auto* exact = material->FindVar(name, &found, false);
        const bool named = SameParameter(candidate->GetName(), name);
        if (found && exact == candidate && named) validSymbol = symbol;
        if (!found && !named) missingSymbol = symbol;
        return found ? exact : nullptr;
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
