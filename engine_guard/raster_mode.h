#pragma once

#include <cstdint>
#include <string_view>
#include <windows.h>

namespace nl::engine_guard::raster {

// The loader owns the runtime. Never load a library here. An older package has no switch.
// NativeLoaderRasterV1 also suspends a request between maps without losing the choice. Its return value
// holds flags in the low word followed by the two 16-bit input dimensions.
constexpr std::uint32_t read = 0, request_rtx = 1, request_source = 2, leave_map = 3;
constexpr std::uint32_t prefer_rtx = 4, prefer_source = 5;
// Source's materials follow a request in this session: until they are there the runtime shows no picture made with RTX's
// (runtime patch 0245). An older runtime takes this for a question.
constexpr std::uint32_t materials_follow = 6;
constexpr std::uint64_t active = 1, dlss = 2, fsr = 4, dlfg = 8, fsr_fg = 16, requested = 32, preferred = 64;
// Reported only after a world draw with both 3.0 programs in this visit (runtime patch 0214).
constexpr std::uint64_t observed_sm3 = 128;
using Control = std::uint64_t(__cdecl*)(std::uint32_t);
inline Control control() noexcept {
  const auto library = GetModuleHandleW(L"d3d9.dll");
  return library ? reinterpret_cast<Control>(GetProcAddress(library, "NativeLoaderRasterV1")) : nullptr;
}

// Runtime patch 0267. Old runtimes answer an unrecognised action with their ordinary 48-bit frame status.
namespace intent {
constexpr std::uint32_t inspect = 0xc0000000U;
constexpr std::uint32_t ticket_mask = 0xffffffU;

constexpr std::uint32_t choice(std::string_view action, bool source) noexcept {
  if (action == "open") return source ? 0xc2000000U : 0xc1000000U;
  if (action == "choose") return source ? 0xc4000000U : 0xc3000000U;
  return 0;
}

constexpr std::uint32_t reply(std::string_view action, double number, bool source = false) noexcept {
  if (!(number >= 1 && number <= ticket_mask)) return 0;
  const auto id = static_cast<std::uint32_t>(number);
  if (number != id) return 0;
  if (action == "confirm") return (source ? 0xc6000000U : 0xc5000000U) | id;
  if (action == "frame") return 0xc7000000U | id;
  if (action == "shaders") return 0xc8000000U | id;
  if (action == "replay") return 0xc9000000U | id;
  return 0;
}

struct Snapshot {
  std::uint64_t bits;
  constexpr std::uint32_t ticket() const noexcept { return static_cast<std::uint32_t>(bits & ticket_mask); }
  constexpr bool source() const noexcept { return (bits & (1ULL << 32)) != 0; }
  constexpr bool effective() const noexcept { return (bits & (1ULL << 33)) != 0; }
  constexpr bool submitted() const noexcept { return (bits & (1ULL << 34)) != 0; }
  constexpr const char* state() const noexcept {
    constexpr const char* names[] = {"offline", "pending", "ready", "frame", "shaders", "replay"};
    const auto index = (bits >> 24) & 0xff;
    if ((bits >> 35) != (0x5256000000000000ULL >> 35) || index >= 6 || (index && !ticket())) return nullptr;
    return names[index];
  }
};
}  // namespace intent

using Profile = std::uint32_t(__cdecl*)(std::uint32_t);
inline Profile profile() noexcept {
  const auto library = GetModuleHandleW(L"d3d9.dll");
  return library ? reinterpret_cast<Profile>(GetProcAddress(library, "NativeLoaderSourceProfileV1")) : nullptr;
}

}  // namespace nl::engine_guard::raster
