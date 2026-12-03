// The classic-line render recipes are applied while the engine can be drawing on another thread (ADR 0309).
#pragma once

#include <cstddef>
#include <cstdint>
#include <span>

namespace nl::engine_guard::render_recipes {

enum class WriteOutcome { applied, already, busy, failed };
struct WriteResult {
  WriteOutcome outcome;
  unsigned attempts;
};

// The caller counts matches in the pinned game DLL and serializes that scan across the two realms. observed
// is a separate copy of the *whole* match, including the actual bytes at wildcards and any required padding.
// Only replacement.size() bytes at match + write_offset change. There is no address or byte input from Lua.
WriteResult write_verified(std::uint8_t* match, std::span<const std::uint8_t> observed, std::size_t write_offset,
                           std::span<const std::uint8_t> replacement) noexcept;

}  // namespace nl::engine_guard::render_recipes
