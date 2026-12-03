#pragma once
// Four rendering fixes whose instructions differ on the default and dev branches (ADR 0309).
// Each open reports its own pass. The matched bytes distinguish a previous open from another game build.
// install() does nothing unless the renderer is Remix and the engine is the classic line's (it registers
// VEngineCvar004 and not VEngineCvar007): on the x86-64 branch every recipe reports absent, unread.
#include <array>
#include <cstddef>

namespace nl::engine_guard::render_recipes {

enum class Recipe : std::size_t { world_lights, vertex_size, vertex_format, vertex_limit, count };
enum class Outcome { absent, applied, already, ambiguous, busy, failed };
using Report = std::array<Outcome, static_cast<std::size_t>(Recipe::count)>;

const char* name(Recipe recipe) noexcept;
const char* describe(Outcome outcome) noexcept;
// Scan one mapped PE32+ image. The caller owns a reference to it through the scan and write.
Outcome apply(Recipe recipe, void* image) noexcept;
Report install() noexcept;

}  // namespace nl::engine_guard::render_recipes
