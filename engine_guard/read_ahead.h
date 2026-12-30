// What a renderer switch reads again from a packed map is unpacked ahead, by several threads.
#pragma once

#include <windows.h>

#include <cstddef>
#include <cstdint>
#include <span>

namespace nl::engine_guard::read_ahead {

// The archive inside a map can hold its files compressed. For every read of such a file, however short, the file system
// unpacks all of it on the thread that asks, at about 100 MB a second. A reload of all materials reads the vertices and
// meshes of every model again, the light of every static prop, and the textures that only one renderer uses. On
// gm_frutiger_aero that is 650, 118 and 280 MB, and the game stood still for it.
//
// While a reload runs, the archive's read function goes through this module. It knows the order in which the engine asks
// (models by their names, props from the last to the first, textures of one sort together) and has a few threads read the
// same files a little ahead, through the file system's own functions. The engine then gets a copy. What they hold is
// limited, and nothing of it stays when the reload is over.

// Looks for the archive's class in filesystem_stdio.dll and for the places its read function uses. Changes nothing.
// Returns nullptr when all of it was recognised, or the reason. Without it a switch reads as before, only slower.
const char* prepare(HMODULE file_system) noexcept;

// One reload of all materials, on the engine's own thread. The light of the props comes a little later on a thread of the
// file system, so the threads end by themselves, soon after the last file that anybody asked for.
class During {
 public:
  During() noexcept;
  ~During();
  During(const During&) = delete;
  During& operator=(const During&) = delete;
};

// The engine's reads of packed files in the last reload.
struct Counts {
  unsigned ahead = 0;   // of a file that was ready, or nearly
  unsigned asked = 0;   // of one that was unpacked for it
  unsigned waited = 0;  // milliseconds that it waited for one of the threads
};
Counts counts() noexcept;

// Whether the threads have ended and the archive has its own function again.
bool idle() noexcept;

// The offsets in the archive that the code of its read function uses: where its files begin, and its list of them. Zeros
// for a function that reads another way.
inline constexpr std::size_t kCode = 0x400;  // of its first bytes
struct Places {
  std::uint32_t base = 0, list = 0;
};
Places places(std::span<const std::uint8_t> code) noexcept;

// Tests only: how many bytes may lie ready, and how many milliseconds the threads stay after the last question.
void limits_for_test(std::size_t hold, unsigned linger) noexcept;

}  // namespace nl::engine_guard::read_ahead
