#pragma once
// Four rendering fixes whose instructions differ on the default and dev branches (ADR 0309).
// Each open reports its own pass. The matched bytes distinguish a previous open from another game build.
// install() does nothing unless the renderer is Remix and the engine is the classic line's (it registers
// VEngineCvar004 and not VEngineCvar007): on the x86-64 branch every recipe reports absent, unread.
#include <array>
#include <filesystem>
#include <cstddef>

namespace nl::engine_guard::render_recipes {

enum class Recipe : std::size_t { world_lights, vertex_size, vertex_format, vertex_limit, count };
enum class Outcome { absent, applied, already, ambiguous, busy, failed };
using Report = std::array<Outcome, static_cast<std::size_t>(Recipe::count)>;

const char* name(Recipe recipe) noexcept;
const char* describe(Outcome outcome) noexcept;
// Scan one mapped PE32+ image. The caller owns a reference to it through the scan and write.
Outcome apply(Recipe recipe, void* image) noexcept;
bool player_allows(const std::filesystem::path& root) noexcept;
Report install(bool allowed = true) noexcept;

}  // namespace nl::engine_guard::render_recipes
