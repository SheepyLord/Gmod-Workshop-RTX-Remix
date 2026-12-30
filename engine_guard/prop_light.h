// The light that the engine keeps for each static prop of a map, computed once in a renderer switch and not four times.
#pragma once

#include <windows.h>

#include <cstddef>
#include <cstdint>

namespace nl::engine_guard::prop_light {

// After a reload of all materials the engine empties its light cache and computes the static light of every prop again,
// each with up to 162 rays through the map, and the model renderer has it do so once more right after that. Source lights
// models by other values of two console variables than RTX. A change of either made the engine compute everything a third
// and a fourth time, before the reload and a second after it. On a map with 3,204 props each time took 1.1 seconds.
//
// One time is enough, and it comes by itself: in the first picture the engine loads all lightmaps again and asks for the
// light of every prop, which is computed when it is not there. So the engine finds no props during the reload, and the
// variables change right before it: as it empties the cache the engine takes note of their values.

// Finds the engine's list of props by the code of the model renderer's function that restores their colours, whose first
// call goes through that list. Returns nullptr when both functions are as expected, or the reason.
const char* prepare(HMODULE engine, const void* restore) noexcept;
// Finds the two variables in the engine's console, on the x86-64 branch with its `modern` interface.
const char* prepare_variables(HMODULE vstdlib, bool modern) noexcept;

// Around the reload, on the engine's own thread.
class During {
 public:
  explicit During(bool source) noexcept;
  ~During();
  During(const During&) = delete;
  During& operator=(const During&) = delete;
};

// Where the image keeps the first prop of the list, or nullptr for other code than expected.
using IsCode = bool (*)(const void* p, std::size_t bytes);
const void* list_of(const std::uint8_t* restore, IsCode is_code) noexcept;

}  // namespace nl::engine_guard::prop_light
