#include "materials.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <iterator>
#include <string>

namespace nl::audio {
namespace {

// The absorption follows the usual tables (and the three-band table in Steam Audio's documentation, Apache-2.0), a little higher for hard walls: a map's
// rooms are empty, and an empty concrete room would ring longer than anybody expects of the picture. The loss is the mass law's for the density.
constexpr Material kMaterials[] = {
    //            low    middle high          low middle high
    {"generic", {{.10f, .12f, .15f}}, .30f, {{36, 48, 57}}, .8f},
    {"concrete", {{.05f, .07f, .10f}}, .20f, {{48, 62, 72}}, 1},
    {"brick", {{.04f, .06f, .09f}}, .35f, {{44, 58, 68}}, 1},
    {"tile", {{.02f, .03f, .04f}}, .10f, {{44, 58, 68}}, 1},
    {"rock", {{.08f, .12f, .16f}}, .55f, {{50, 64, 74}}, 1},
    {"plaster", {{.14f, .08f, .07f}}, .20f, {{26, 38, 46}}, .7f},
    {"wood", {{.15f, .10f, .09f}}, .25f, {{28, 38, 46}}, .8f},
    {"metal", {{.10f, .06f, .05f}}, .15f, {{32, 42, 50}}, .5f},
    {"glass", {{.18f, .07f, .04f}}, .05f, {{28, 34, 40}}, .7f},
    {"plastic", {{.12f, .10f, .09f}}, .20f, {{24, 34, 42}}, .6f},
    {"carpet", {{.12f, .35f, .60f}}, .30f, {{38, 52, 62}}, 1},
    {"cloth", {{.15f, .45f, .65f}}, .40f, {{8, 16, 24}}, .6f},
    {"dirt", {{.25f, .45f, .60f}}, .60f, {{50, 66, 76}}, 1},
    {"grass", {{.25f, .55f, .70f}}, .70f, {{50, 66, 76}}, 1},
    {"sand", {{.20f, .50f, .65f}}, .60f, {{50, 66, 76}}, 1},
    {"gravel", {{.35f, .60f, .70f}}, .70f, {{50, 66, 76}}, 1},
    {"snow", {{.45f, .80f, .92f}}, .60f, {{30, 50, 64}}, 1},
    {"water", {{.01f, .01f, .02f}}, .10f, {{30, 34, 40}}, .2f},
    {"foliage", {{.15f, .40f, .65f}}, .80f, {{4, 8, 14}}, .8f},
    {"paper", {{.15f, .20f, .28f}}, .30f, {{12, 20, 28}}, .6f},
    {"ceiling", {{.40f, .65f, .70f}}, .30f, {{16, 28, 36}}, .6f},
    {"flesh", {{.20f, .45f, .60f}}, .60f, {{30, 44, 54}}, .8f},
    {"rubber", {{.10f, .20f, .30f}}, .30f, {{34, 46, 56}}, .8f},
    {"grate", {{.02f, .03f, .04f}}, .50f, {{0, 1, 2}}, 0},
    {"sky", {{1, 1, 1}}, 0, {{0, 0, 0}}, 0},
};
static_assert(std::size(kMaterials) == static_cast<std::size_t>(Matter::count));

struct Word {
  const char* text;
  Matter matter;
};
// A part of a name is enough, the first that fits. Both lists go from the special to the general.
constexpr Word kSurfaceWords[] = {
    {"chainlink", Matter::grate}, {"grate", Matter::grate}, {"metalgrate", Matter::grate}, {"vent", Matter::metal},
    {"ceiling_tile", Matter::ceiling}, {"ceilingtile", Matter::ceiling}, {"tile", Matter::tile}, {"porcelain", Matter::tile},
    {"pottery", Matter::tile}, {"brick", Matter::brick}, {"cinderblock", Matter::concrete}, {"concrete", Matter::concrete},
    {"asphalt", Matter::concrete}, {"rock", Matter::rock}, {"boulder", Matter::rock}, {"stone", Matter::rock}, {"plaster", Matter::plaster},
    {"drywall", Matter::plaster}, {"glass", Matter::glass}, {"window", Matter::glass}, {"wood", Matter::wood}, {"ladder", Matter::metal},
    {"metal", Matter::metal}, {"canister", Matter::metal}, {"weapon", Matter::metal}, {"grenade", Matter::metal}, {"crowbar", Matter::metal},
    {"computer", Matter::plastic}, {"plastic", Matter::plastic}, {"carpet", Matter::carpet}, {"mudslipperyslime", Matter::dirt},
    {"mud", Matter::dirt}, {"dirt", Matter::dirt}, {"grass", Matter::grass}, {"antlionsand", Matter::sand}, {"sand", Matter::sand},
    {"gravel", Matter::gravel}, {"snow", Matter::snow}, {"ice", Matter::glass}, {"foliage", Matter::foliage}, {"watermelon", Matter::flesh},
    {"water", Matter::water}, {"slime", Matter::water}, {"wade", Matter::water}, {"cardboard", Matter::paper}, {"paper", Matter::paper},
    {"flesh", Matter::flesh}, {"alien", Matter::flesh}, {"zombie", Matter::flesh}, {"player", Matter::flesh}, {"rubber", Matter::rubber},
    {"tire", Matter::rubber}, {"brakingrubber", Matter::rubber}, {"cloth", Matter::cloth}, {"mattress", Matter::cloth},
    {"upholstery", Matter::cloth}, {"solid", Matter::metal}, {"popcan", Matter::metal}, {"paintcan", Matter::metal},
};
constexpr Word kTextureWords[] = {
    {"toolsskybox", Matter::sky}, {"chainlink", Matter::grate}, {"fence", Matter::grate}, {"grate", Matter::grate}, {"foliage", Matter::foliage},
    {"tree", Matter::foliage}, {"bark", Matter::wood}, {"hedge", Matter::foliage}, {"ceilingtile", Matter::ceiling}, {"ceiling_tile", Matter::ceiling},
    {"carpet", Matter::carpet}, {"rug", Matter::carpet}, {"curtain", Matter::cloth}, {"cloth", Matter::cloth}, {"fabric", Matter::cloth},
    {"tile", Matter::tile}, {"marble", Matter::tile}, {"brick", Matter::brick}, {"concrete", Matter::concrete}, {"asphalt", Matter::concrete},
    {"road", Matter::concrete}, {"cement", Matter::concrete}, {"stone", Matter::rock}, {"rock", Matter::rock}, {"cliff", Matter::rock},
    {"plaster", Matter::plaster}, {"wallpaper", Matter::plaster}, {"drywall", Matter::plaster}, {"glass", Matter::glass},
    {"window", Matter::glass}, {"wood", Matter::wood}, {"plank", Matter::wood}, {"metal", Matter::metal},
    {"steel", Matter::metal}, {"iron", Matter::metal}, {"door", Matter::wood}, {"plastic", Matter::plastic}, {"grass", Matter::grass}, {"dirt", Matter::dirt},
    {"mud", Matter::dirt}, {"sand", Matter::sand}, {"gravel", Matter::gravel}, {"snow", Matter::snow}, {"ice", Matter::glass},
    {"water", Matter::water}, {"nature", Matter::dirt}, {"wall", Matter::plaster}, {"floor", Matter::concrete},
};

template <std::size_t N>
Matter find(const Word (&words)[N], std::string_view text) {
  std::string low(text);
  std::ranges::transform(low, low.begin(), [](char c) { return c >= 'A' && c <= 'Z' ? static_cast<char>(c + 32) : c; });
  for (const Word& word : words)
    if (low.find(word.text) != std::string::npos) return word.matter;
  return Matter::count;
}

}  // namespace

const Material& material(Matter matter) {
  const auto i = static_cast<std::size_t>(matter);
  return kMaterials[i < std::size(kMaterials) ? i : 0];
}
Matter matter_of_surface(std::string_view property) {
  if (property.empty() || property == "default" || property == "default_silent") return Matter::count;
  return find(kSurfaceWords, property);
}
Matter matter_of_texture(std::string_view path) { return find(kTextureWords, path); }

Bands loss_through(Matter matter, float metres) {
  const Material& m = material(matter);
  const float more = 20 * std::log10(std::clamp(metres, .004f, 20.0f) / .15f) * m.by_depth;
  Bands loss;
  for (int b = 0; b < kBands; ++b) loss[b] = m.loss[b] <= 0 ? 0 : std::max(m.loss[b] + more, m.loss[b] * .15f);
  return loss;
}

}  // namespace nl::audio
