#include "optics.h"
#include <array>
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

namespace nl::glass {
namespace {
constexpr std::array<std::uint64_t,kOpticSlots> kSlots{
#include "optic_tags.inl"
};
template<class T> void find(HMODULE module,const char* name,T& out) { out=reinterpret_cast<T>(reinterpret_cast<void*>(GetProcAddress(module,name))); }
}
std::uint64_t optic_slot(unsigned slot) { return slot<kOpticSlots?kSlots[slot]:0; }
OpticsRenderer optics_renderer() {
  OpticsRenderer r;
  if(const auto d3d9=GetModuleHandleW(L"d3d9.dll")) { find(d3d9,"rtxoptics_GetApiVersion",r.version);find(d3d9,"rtxoptics_SetMaterials",r.set); }
  return r;
}
bool optics_send(std::span<const rtxoptics_Material> all,const OpticsRenderer& renderer,std::string& why,bool& later) {
  later=false;
  if(!renderer.version || !renderer.set || renderer.version()<RTXOPTICS_API_VERSION) { why="the renderer is an older one";return false; }
  if(all.size()>RTXOPTICS_MATERIALS) { why="more looks than the renderer takes";return false; }
  switch(renderer.set(all.empty()?nullptr:all.data(),static_cast<std::uint32_t>(all.size()))) {
    case RTXOPTICS_OK:return true;
    case RTXOPTICS_E_NO_DEVICE:why="the renderer has no picture yet";later=true;return false;
    case RTXOPTICS_E_ARGUMENT:why="the renderer refused the numbers";return false;
    default:why="the renderer refused the looks";return false;
  }
}
}
