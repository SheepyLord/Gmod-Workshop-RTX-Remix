#pragma once
#include "rtx_optics_api.h"
#include <cstdint>
#include <span>
#include <string>

namespace nl::glass {
// What the game's things are made of, for the path tracer (d3d9.dll's rtxoptics_* exports; rtx_optics_api.h is the renderer's own header, byte for byte). The tool
// "Glass & Optics" draws each look with one of ninety-six textures, its slots, whose only job is a name; the renderer is told what each of them stands for.
// Nothing here touches the engine or its render thread.
inline constexpr unsigned kOpticSlots=96;
std::uint64_t optic_slot(unsigned slot); // the name that the renderer has for a slot's texture (optic_tags.inl, written by tools/glass/tags.py)
struct OpticsRenderer { rtxoptics_GetApiVersionFn version=nullptr; rtxoptics_SetMaterialsFn set=nullptr; };
OpticsRenderer optics_renderer(); // of the d3d9.dll that runs; empty with an older one, or the game's own
// The whole list, in the place of the one before; none forgets them all. False: why, and whether asking again later may help.
bool optics_send(std::span<const rtxoptics_Material> all,const OpticsRenderer& renderer,std::string& why,bool& later);
}
