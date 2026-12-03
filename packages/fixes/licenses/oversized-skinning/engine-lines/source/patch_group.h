// SPDX-License-Identifier: GPL-2.0-only
#pragma once

#include <cstddef>
#include <cstdint>
#include <cctype>
#include <cstdlib>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

namespace PatchGroup {

// Keep the bytes in the table object itself. In particular, no initializer_list
// temporary has to outlive the static table or be copied when a row is selected.
class Bytes {
public:
    template<class... Values>
    constexpr Bytes(Values... values) : values_{static_cast<std::uint8_t>(values)...}, size_(sizeof...(values)) {}
    constexpr const std::uint8_t* begin() const { return values_; }
    constexpr const std::uint8_t* end() const { return values_ + size_; }
    constexpr const std::uint8_t* data() const { return values_; }
    constexpr std::size_t size() const { return size_; }
private:
    std::uint8_t values_[16];
    std::size_t size_;
};

struct Locator {
    const char* patch;
    const char* module;
    const char* part;
    const char* description;
    const char* signature;
    int offset;
    int offsetSearchRadius;
    Bytes expectedBytes;
    Bytes patchBytes;
};

struct SignatureByte {
    std::uint8_t value;
    bool wildcard;
};

inline bool ParseSignature(const std::string& signature, std::vector<SignatureByte>& parsed) {
    parsed.clear();
    std::istringstream stream(signature);
    std::string token;
    while (stream >> token) {
        if (parsed.size() == 512) return false;
        if (token == "?" || token == "??") {
            parsed.push_back({0, true});
        } else {
            if (token.size() != 2 ||
                !std::isxdigit(static_cast<unsigned char>(token[0])) ||
                !std::isxdigit(static_cast<unsigned char>(token[1]))) return false;
            parsed.push_back({static_cast<std::uint8_t>(std::strtoul(token.c_str(), nullptr, 16)), false});
        }
    }
    return !parsed.empty();
}

// The caller establishes that at least signature.size() bytes are readable.
inline bool MatchesAt(const std::uint8_t* bytes, const std::vector<SignatureByte>& signature) {
    for (const auto& byte : signature) {
        if (!byte.wildcard && byte.value != *bytes) return false;
        ++bytes;
    }
    return !signature.empty();
}

template<class Match>
void ScanRange(const std::uint8_t* begin, std::size_t length,
               const std::vector<SignatureByte>& signature, Match match) {
    if (signature.empty() || signature.size() > length) return;
    const std::size_t last = length - signature.size();
    for (std::size_t offset = 0; offset <= last; ++offset) {
        if (MatchesAt(begin + offset, signature)) match(offset);
    }
}

// Publish the complete group at once. The resolver can reject overlaps with
// earlier parts using pending, which never becomes visible on a failed scan.
template<class Target, class Resolve>
std::size_t ResolveParts(std::size_t count, std::vector<Target>& targets, Resolve resolve) {
    targets.clear();
    std::vector<Target> pending;
    pending.reserve(count);
    for (std::size_t i = 0; i < count; ++i) {
        Target target{};
        if (!resolve(i, pending, target)) return i;
        pending.push_back(std::move(target));
    }
    targets.swap(pending);
    return count;
}

// Acquire validates ownership and makes one range writable. A failure at any
// part leaves all original bytes intact. If verification after a write fails,
// undo even that write while the complete group is still writable. Release in
// reverse order because different branches can share the same protection page.
template<class Acquire, class Write, class Undo, class Release>
std::size_t ChangeParts(std::size_t count, Acquire acquire, Write write, Undo undo, Release release) {
    std::size_t acquired = 0;
    while (acquired < count && acquire(acquired)) ++acquired;
    std::size_t result = acquired;
    if (acquired == count) {
        for (std::size_t i = 0; i < count; ++i) {
            if (write(i)) continue;
            result = i;
            for (std::size_t touched = i + 1; touched > 0; --touched) undo(touched - 1);
            break;
        }
    }
    while (acquired > 0) release(--acquired);
    return result;
}

} // namespace PatchGroup
